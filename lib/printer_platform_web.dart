import 'dart:convert';
import 'dart:js_interop';

@JS('SmartKasirPrinter.connectBluetooth')
external JSPromise<JSString> _jsConnectBluetooth();

@JS('SmartKasirPrinter.connectSerial')
external JSPromise<JSString> _jsConnectSerial();

@JS('SmartKasirPrinter.disconnect')
external JSPromise<JSBoolean> _jsDisconnect();

@JS('SmartKasirPrinter.isConnected')
external JSBoolean _jsIsConnected();

@JS('SmartKasirPrinter.getConnectedName')
external JSString _jsGetConnectedName();

@JS('SmartKasirPrinter.printBytes')
external JSPromise<JSString> _jsPrintBytes(JSString base64Bytes);

@JS('SmartKasirPrinter.printHtmlReceipt')
external JSString _jsPrintHtmlReceipt(JSString htmlContent);

Map<String, dynamic> _parseResult(String raw) {
  try {
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  } catch (_) {
    return {'ok': false, 'error': 'Gagal membaca respon printer.'};
  }
}

Future<Map<String, dynamic>> platformConnectBluetooth() async {
  try {
    final res = await _jsConnectBluetooth().toDart;
    return _parseResult(res.toDart);
  } catch (e) {
    return {'ok': false, 'error': '$e'};
  }
}

Future<Map<String, dynamic>> platformConnectSerial() async {
  try {
    final res = await _jsConnectSerial().toDart;
    return _parseResult(res.toDart);
  } catch (e) {
    return {'ok': false, 'error': '$e'};
  }
}

Future<void> platformDisconnect() async {
  try {
    await _jsDisconnect().toDart;
  } catch (_) {}
}

bool platformIsConnected() {
  try {
    return _jsIsConnected().toDart;
  } catch (_) {
    return false;
  }
}

String platformConnectedName() {
  try {
    return _jsGetConnectedName().toDart;
  } catch (_) {
    return '';
  }
}

Future<Map<String, dynamic>> platformPrintBytes(String base64Bytes) async {
  try {
    final res = await _jsPrintBytes(base64Bytes.toJS).toDart;
    return _parseResult(res.toDart);
  } catch (e) {
    return {'ok': false, 'error': '$e'};
  }
}

Map<String, dynamic> platformPrintHtml(String htmlContent) {
  try {
    final res = _jsPrintHtmlReceipt(htmlContent.toJS);
    return _parseResult(res.toDart);
  } catch (e) {
    return {'ok': false, 'error': '$e'};
  }
}

Future<Map<String, dynamic>> platformGetPairedDevices() async => {
      'ok': false,
      'error': 'Daftar Paired Bluetooth khusus versi Aplikasi Android.',
    };

Future<Map<String, dynamic>> platformConnectDevice(String address, String name) async => {
      'ok': false,
      'error': 'Gunakan tombol Bluetooth (BLE) atau Port COM di versi Web.',
    };

Future<void> platformOpenBluetoothSettings() async {}
