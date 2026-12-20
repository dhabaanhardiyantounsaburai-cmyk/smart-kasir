// SMART KASIR - Web Bluetooth (BLE) + Web Serial (Bluetooth Classic / USB COM) + Thermal Print Bridge
(function () {
  let bleDevice = null;
  let bleCharacteristic = null;
  let serialPort = null;
  let connectedName = '';
  let connectedType = ''; // 'BLE' | 'SERIAL'

  const THERMAL_SERVICE_UUIDS = [
    '000018f0-0000-1000-8000-00805f9b34fb', // RPP02N, Panda, Eppos, VSC, Iware, Blueprint, Goojprt
    'e7810a71-73ae-499d-8c15-faa9aef0c3f2', // Star, Epson, Xprinter BLE
    '49535343-fe7d-4ae5-8fa9-9fafd205e455', // ISSC / Microchip BLE
    '0000ff00-0000-1000-8000-00805f9b34fb', // Generic thermal BLE
    '0000fee7-0000-1000-8000-00805f9b34fb', // Generic thermal BLE 2
    '0000ae30-0000-1000-8000-00805f9b34fb', // Generic thermal BLE 3
  ];

  function base64ToUint8Array(base64) {
    const binaryString = window.atob(base64);
    const len = binaryString.length;
    const bytes = new Uint8Array(len);
    for (let i = 0; i < len; i++) {
      bytes[i] = binaryString.charCodeAt(i);
    }
    return bytes;
  }

  window.SmartKasirPrinter = {
    isConnected: function () {
      if (connectedType === 'BLE') {
        return !!(bleDevice && bleDevice.gatt && bleDevice.gatt.connected && bleCharacteristic);
      }
      if (connectedType === 'SERIAL') {
        return !!(serialPort && serialPort.writable);
      }
      return false;
    },

    getConnectedName: function () {
      return this.isConnected() ? connectedName : '';
    },

    connectBluetooth: async function () {
      if (!navigator.bluetooth) {
        return JSON.stringify({
          ok: false,
          error: 'Browser ini tidak mendukung Web Bluetooth. Gunakan Google Chrome atau Microsoft Edge terbaru.'
        });
      }
      try {
        const device = await navigator.bluetooth.requestDevice({
          acceptAllDevices: true,
          optionalServices: THERMAL_SERVICE_UUIDS
        });

        const server = await device.gatt.connect();
        const services = await server.getPrimaryServices();
        let foundChar = null;
        let fallbackChar = null;

        for (const service of services) {
          try {
            const chars = await service.getCharacteristics();
            for (const c of chars) {
              const uuid = (c.uuid || '').toLowerCase();
              const canWriteNoResp = !!c.properties.writeWithoutResponse;
              const canWrite = !!c.properties.write;
              if (!canWriteNoResp && !canWrite) continue;

              // Prioritaskan karakteristik cetak thermal standar (RPP02N / Panda / Eppos = 00002af1)
              if (uuid.indexOf('2af1') !== -1 || uuid.indexOf('bef8d6c9') !== -1 || uuid.indexOf('ff02') !== -1) {
                foundChar = c;
                break;
              }
              if (!fallbackChar) {
                fallbackChar = c;
              } else if (!fallbackChar.properties.writeWithoutResponse && canWriteNoResp) {
                fallbackChar = c;
              }
            }
          } catch (_) {}
          if (foundChar) break;
        }
        if (!foundChar) foundChar = fallbackChar;

        if (!foundChar) {
          try { device.gatt.disconnect(); } catch (_) {}
          return JSON.stringify({
            ok: false,
            error: 'Printer terdeteksi tetapi tidak mendukung BLE tulis langsung. Coba tombol "Bluetooth Classic / USB (COM)"!'
          });
        }

        // Putus koneksi lama jika ada
        await this.disconnect();

        bleDevice = device;
        bleCharacteristic = foundChar;
        connectedName = (device.name || 'Printer Bluetooth BLE') + ' (BLE)';
        connectedType = 'BLE';

        device.addEventListener('gattserverdisconnected', function () {
          if (bleDevice === device) {
            bleCharacteristic = null;
            connectedName = '';
            connectedType = '';
          }
        });

        return JSON.stringify({ ok: true, name: connectedName, type: 'BLE' });
      } catch (e) {
        return JSON.stringify({ ok: false, error: (e && e.message) ? e.message : String(e) });
      }
    },

    connectSerial: async function () {
      if (!navigator.serial) {
        return JSON.stringify({
          ok: false,
          error: 'Browser ini tidak mendukung Web Serial. Gunakan Chrome/Edge di Laptop/PC Windows atau Mac.'
        });
      }
      try {
        const port = await navigator.serial.requestPort();
        await port.open({ baudRate: 9600 });

        await this.disconnect();

        serialPort = port;
        connectedName = 'Printer Bluetooth / USB (COM)';
        connectedType = 'SERIAL';

        return JSON.stringify({ ok: true, name: connectedName, type: 'SERIAL' });
      } catch (e) {
        return JSON.stringify({ ok: false, error: (e && e.message) ? e.message : String(e) });
      }
    },

    disconnect: async function () {
      try {
        if (bleDevice && bleDevice.gatt && bleDevice.gatt.connected) {
          bleDevice.gatt.disconnect();
        }
      } catch (_) {}
      try {
        if (serialPort) {
          await serialPort.close();
        }
      } catch (_) {}
      bleDevice = null;
      bleCharacteristic = null;
      serialPort = null;
      connectedName = '';
      connectedType = '';
      return true;
    },

    printBytes: async function (base64Bytes) {
      try {
        const data = base64ToUint8Array(base64Bytes);

        if (connectedType === 'BLE' && bleCharacteristic && bleDevice && bleDevice.gatt.connected) {
          // 20 byte per paket = aman 100% untuk MTU BLE standar Windows & RPP02N/Kassen/Eppos!
          const chunkSize = 20;
          for (let offset = 0; offset < data.length; offset += chunkSize) {
            const chunk = data.slice(offset, offset + chunkSize);
            if (bleCharacteristic.properties.writeWithoutResponse && bleCharacteristic.writeValueWithoutResponse) {
              try {
                await bleCharacteristic.writeValueWithoutResponse(chunk);
              } catch (_) {
                await bleCharacteristic.writeValue(chunk);
              }
            } else if (bleCharacteristic.writeValueWithResponse) {
              await bleCharacteristic.writeValueWithResponse(chunk);
            } else {
              await bleCharacteristic.writeValue(chunk);
            }
            await new Promise((r) => setTimeout(r, 15));
          }
          return JSON.stringify({ ok: true });
        }

        if (connectedType === 'SERIAL' && serialPort && serialPort.writable) {
          const writer = serialPort.writable.getWriter();
          try {
            await writer.write(data);
          } finally {
            writer.releaseLock();
          }
          return JSON.stringify({ ok: true });
        }

        return JSON.stringify({ ok: false, error: 'Printer belum terhubung.' });
      } catch (e) {
        return JSON.stringify({ ok: false, error: (e && e.message) ? e.message : String(e) });
      }
    },

    printHtmlReceipt: function (htmlContent) {
      try {
        const win = window.open('', '_blank', 'width=360,height=620');
        if (!win) {
          return JSON.stringify({ ok: false, error: 'Pop-up diblokir browser. Izinkan pop-up untuk mencetak struk.' });
        }
        win.document.open();
        win.document.write(htmlContent);
        win.document.close();
        win.focus();
        setTimeout(function () {
          try {
            win.print();
          } catch (_) {}
        }, 300);
        return JSON.stringify({ ok: true });
      } catch (e) {
        return JSON.stringify({ ok: false, error: (e && e.message) ? e.message : String(e) });
      }
    }
  };
})();
