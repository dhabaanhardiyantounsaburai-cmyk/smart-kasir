import 'package:flutter/services.dart';

// Bridge Android Native Bluetooth Classic (SPP) untuk Printer Thermal (RPP02N, Eppos, Panda, VSC, MPT-II, dll)
const MethodChannel _btChannel = MethodChannel('com.ryustudio.smartkasir/bt_printer');

bool _isConnected = false;
String _connectedName = '';

Future<Map<String, dynamic>> platformConnectBluetooth() async => {
      'ok': false,
      'error': 'Gunakan daftar Printer Bluetooth (Paired) di Android.',
    };

Future<Map<String, dynamic>> platformConnectSerial() async => {
      'ok': false,
      'error': 'Koneksi Serial COM khusus untuk browser Chrome/Edge di Laptop/PC.',
    };

Future<Map<String, dynamic>> platformGetPairedDevices() async {
  try {
    final res = await _btChannel.invokeMethod('getPairedDevices');
    if (res is Map) {
      final map = Map<String, dynamic>.from(res);
      if (map['devices'] is List) {
        map['devices'] = (map['devices'] as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      }
      return map;
    }
    return {'ok': false, 'error': 'Respon Bluetooth tidak valid.'};
  } on PlatformException catch (e) {
    return {'ok': false, 'error': e.message ?? 'Gagal membaca Bluetooth HP.'};
  } catch (e) {
    return {'ok': false, 'error': '$e'};
  }
}

Future<Map<String, dynamic>> platformConnectDevice(String address, String name) async {
  try {
    final res = await _btChannel.invokeMethod('connectDevice', {
      'address': address,
      'name': name,
    });
    if (res is Map) {
      final map = Map<String, dynamic>.from(res);
      if (map['ok'] == true) {
        _isConnected = true;
        _connectedName = (map['name'] ?? name).toString();
      } else {
        _isConnected = false;
        _connectedName = '';
      }
      return map;
    }
    return {'ok': false, 'error': 'Gagal menyambungkan ke printer.'};
  } catch (e) {
    _isConnected = false;
    _connectedName = '';
    return {'ok': false, 'error': '$e'};
  }
}

Future<void> platformOpenBluetoothSettings() async {
  try {
    await _btChannel.invokeMethod('openBluetoothSettings');
  } catch (_) {}
}

Future<void> platformDisconnect() async {
  try {
    await _btChannel.invokeMethod('disconnect');
  } catch (_) {}
  _isConnected = false;
  _connectedName = '';
}

bool platformIsConnected() => _isConnected;

String platformConnectedName() => _connectedName;

Future<Map<String, dynamic>> platformPrintBytes(String base64Bytes) async {
  try {
    final res = await _btChannel.invokeMethod('printBytes', {'base64': base64Bytes});
    if (res is Map) {
      final map = Map<String, dynamic>.from(res);
      if (map['ok'] != true) {
        _isConnected = false;
      }
      return map;
    }
    return {'ok': false, 'error': 'Gagal mengirim data ke printer.'};
  } catch (e) {
    _isConnected = false;
    return {'ok': false, 'error': '$e'};
  }
}

Map<String, dynamic> platformPrintHtml(String htmlContent) => {
      'ok': false,
      'error': 'Cetak browser hanya tersedia di versi Web.',
    };
