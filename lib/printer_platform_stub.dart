// Stub non-web (Android / Desktop) untuk bridge printer Web
Future<Map<String, dynamic>> platformConnectBluetooth() async => {
      'ok': false,
      'error': 'Koneksi Bluetooth langsung di versi Web. Versi Android Bluetooth segera menyusul di update berikutnya!',
    };

Future<Map<String, dynamic>> platformConnectSerial() async => {
      'ok': false,
      'error': 'Koneksi Serial COM khusus untuk browser Chrome/Edge di Laptop/PC.',
    };

Future<void> platformDisconnect() async {}

bool platformIsConnected() => false;

String platformConnectedName() => '';

Future<Map<String, dynamic>> platformPrintBytes(String base64Bytes) async => {
      'ok': false,
      'error': 'Printer Bluetooth belum terhubung.',
    };

Map<String, dynamic> platformPrintHtml(String htmlContent) => {
      'ok': false,
      'error': 'Cetak browser hanya tersedia di versi Web.',
    };
