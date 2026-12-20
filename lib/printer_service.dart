import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb, ValueNotifier;
import 'package:shared_preferences/shared_preferences.dart';
import 'utils.dart';
import 'printer_platform_stub.dart'
    if (dart.library.js_interop) 'printer_platform_web.dart';

/// Layanan Printer Thermal ESC/POS (58mm & 80mm) untuk SMART KASIR
/// Mendukung:
/// 1) Web Bluetooth (BLE) langsung dari Chrome/Edge
/// 2) Web Serial (Bluetooth Classic / USB COM) langsung dari Chrome/Edge PC/Mac
/// 3) Cetak Struk Thermal Browser (universal fallback untuk semua driver printer)
class ThermalPrinterService {
  static final ValueNotifier<int> statusNotifier = ValueNotifier<int>(0);
  static bool get isConnected => platformIsConnected();
  static String get connectedPrinterName => platformConnectedName();

  static void notifyStatusChanged() {
    statusNotifier.value++;
  }

  static Future<int> getPaperWidthMm() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt('smart_kasir_paper_mm') ?? 58;
  }

  static Future<void> setPaperWidthMm(int mm) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('smart_kasir_paper_mm', mm);
  }

  static Future<bool> isAutoPrintEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('smart_kasir_auto_print') ?? true;
  }

  static Future<void> setAutoPrintEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('smart_kasir_auto_print', enabled);
  }

  static Future<Map<String, dynamic>> connectBluetooth() async {
    final res = await platformConnectBluetooth();
    notifyStatusChanged();
    return res;
  }

  static Future<Map<String, dynamic>> connectSerial() async {
    final res = await platformConnectSerial();
    notifyStatusChanged();
    return res;
  }

  static Future<Map<String, dynamic>> getPairedBluetoothDevices() => platformGetPairedDevices();
  static Future<void> openBluetoothSettings() => platformOpenBluetoothSettings();

  static Future<Map<String, dynamic>> connectAndroidDevice(String address, String name) async {
    final res = await platformConnectDevice(address, name);
    if (res['ok'] == true) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('smart_kasir_bt_addr', address);
      await prefs.setString('smart_kasir_bt_name', (res['name'] ?? name).toString());
    }
    notifyStatusChanged();
    return res;
  }

  static Future<Map<String, String>?> getSavedAndroidPrinter() async {
    final prefs = await SharedPreferences.getInstance();
    final addr = prefs.getString('smart_kasir_bt_addr') ?? '';
    final name = prefs.getString('smart_kasir_bt_name') ?? '';
    if (addr.isEmpty) return null;
    return {'address': addr, 'name': name.isEmpty ? 'Printer Thermal' : name};
  }

  static Future<bool> canAutoPrint() async {
    if (!await isAutoPrintEnabled()) return false;
    if (isConnected) return true;
    if (!kIsWeb && await getSavedAndroidPrinter() != null) return true;
    return false;
  }

  static Future<void> disconnect() async {
    await platformDisconnect();
    notifyStatusChanged();
  }

  /// Rakit byte ESC/POS standar untuk printer thermal 58mm (32 karakter) atau 80mm (48 karakter)
  static Uint8List buildEscPosReceipt({
    required String storeName,
    String storeAddress = '',
    String storePhone = '',
    required String cashierName,
    required DateTime timestamp,
    required List<Map<String, dynamic>> items,
    required double total,
    double? cashReceived,
    double? changeAmount,
    String? transactionId,
    String paymentMethod = 'Tunai',
    int paperWidthMm = 58,
  }) {
    final int lineChars = paperWidthMm >= 80 ? 48 : 32;
    final List<int> bytes = [];

    void writeText(String s) {
      // Pastikan ASCII bersih agar semua printer thermal Indonesia tidak keluar karakter aneh
      final clean = s
          .replaceAll('×', 'x')
          .replaceAll('•', '-')
          .replaceAll('—', '-')
          .replaceAll('–', '-');
      bytes.addAll(latin1.encode(clean));
    }

    void line([String s = '']) {
      writeText('$s\n');
    }

    void alignCenter() => bytes.addAll([0x1B, 0x61, 0x01]);
    void alignLeft() => bytes.addAll([0x1B, 0x61, 0x00]);
    void boldOn() => bytes.addAll([0x1B, 0x45, 0x01]);
    void boldOff() => bytes.addAll([0x1B, 0x45, 0x00]);
    void doubleHeightOn() => bytes.addAll([0x1D, 0x21, 0x01]);
    void normalSize() => bytes.addAll([0x1D, 0x21, 0x00]);

    String padLeftRight(String left, String right) {
      final avail = lineChars - right.length - 1;
      final trimmedLeft = left.length > avail ? left.substring(0, avail.clamp(0, left.length)) : left;
      final spaces = (lineChars - trimmedLeft.length - right.length).clamp(1, lineChars);
      return '$trimmedLeft${' ' * spaces}$right';
    }

    final divider = '-' * lineChars;

    // 1. Initialize printer (ESC @)
    bytes.addAll([0x1B, 0x40]);

    // 2. Header Toko
    alignCenter();
    boldOn();
    doubleHeightOn();
    line(storeName.toUpperCase());
    normalSize();
    boldOff();
    if (storeAddress.trim().isNotEmpty) {
      line(storeAddress.trim());
    }
    if (storePhone.trim().isNotEmpty) {
      line('Telp: ${storePhone.trim()}');
    }

    // 3. Info Transaksi
    alignLeft();
    line(divider);
    line(padLeftRight('Tanggal', '${formatTanggalPendek(timestamp)} ${formatJam(timestamp)}'));
    line(padLeftRight('Kasir', cashierName));
    if (transactionId != null && transactionId.isNotEmpty) {
      final shortId = transactionId.substring(0, transactionId.length > 6 ? 6 : transactionId.length).toUpperCase();
      line(padLeftRight('No. Struk', '#$shortId'));
    }
    line(padLeftRight('Bayar', paymentMethod));
    line(divider);

    // 4. Daftar Item
    for (final item in items) {
      final name = (item['name'] ?? '').toString();
      final qty = (item['qty'] ?? 0) as num;
      final unit = (item['unit'] ?? 'Pcs').toString();
      final price = (item['price'] ?? 0) as num;
      final subTotal = (item['subTotal'] ?? (price * qty)) as num;

      line(name);
      line(padLeftRight('  ${formatQty(qty)} $unit x ${formatRupiah(price)}', formatRupiah(subTotal)));
    }

    // 5. Ringkasan Total
    line(divider);
    boldOn();
    doubleHeightOn();
    line(padLeftRight('TOTAL', formatRupiah(total)));
    normalSize();
    boldOff();

    if (cashReceived != null && cashReceived > 0) {
      line(padLeftRight('Diterima', formatRupiah(cashReceived)));
      line(padLeftRight('Kembalian', formatRupiah(changeAmount ?? (cashReceived - total))));
    }

    // 6. Footer
    line(divider);
    alignCenter();
    line('Terima kasih telah berbelanja!');
    line('SMART KASIR - RYU Studio');
    line();
    line();
    line();

    // Feed 3 baris & potong kertas (GS V 66 0 - diabaikan aman oleh printer tanpa auto-cutter)
    bytes.addAll([0x1B, 0x64, 0x03]);
    bytes.addAll([0x1D, 0x56, 0x42, 0x00]);

    return Uint8List.fromList(bytes);
  }

  /// Bangun HTML struk khusus ukuran 58mm / 80mm untuk fallback cetak via driver browser
  static String buildHtmlReceipt({
    required String storeName,
    String storeAddress = '',
    String storePhone = '',
    required String cashierName,
    required DateTime timestamp,
    required List<Map<String, dynamic>> items,
    required double total,
    double? cashReceived,
    double? changeAmount,
    String? transactionId,
    String paymentMethod = 'Tunai',
    int paperWidthMm = 58,
  }) {
    String esc(String s) => s
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;');

    final shortId = (transactionId != null && transactionId.isNotEmpty)
        ? '#${transactionId.substring(0, transactionId.length > 6 ? 6 : transactionId.length).toUpperCase()}'
        : '';

    final itemRows = items.map((item) {
      final name = esc((item['name'] ?? '').toString());
      final qty = (item['qty'] ?? 0) as num;
      final unit = esc((item['unit'] ?? 'Pcs').toString());
      final price = (item['price'] ?? 0) as num;
      final subTotal = (item['subTotal'] ?? (price * qty)) as num;
      return '''
        <div class="item">
          <div class="item-name">$name</div>
          <div class="row">
            <span>${formatQty(qty)} $unit x ${formatRupiah(price)}</span>
            <span class="bold">${formatRupiah(subTotal)}</span>
          </div>
        </div>
      ''';
    }).join('');

    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8" />
  <title>Struk ${esc(storeName)}</title>
  <style>
    @page { size: ${paperWidthMm}mm auto; margin: 2mm; }
    body {
      width: ${paperWidthMm - 4}mm;
      margin: 0 auto;
      font-family: 'Courier New', Courier, monospace;
      font-size: ${paperWidthMm >= 80 ? '12px' : '11px'};
      color: #000;
    }
    .center { text-align: center; }
    .bold { font-weight: bold; }
    .title { font-size: 15px; font-weight: 900; margin-bottom: 2px; }
    .divider { border-top: 1px dashed #000; margin: 6px 0; }
    .row { display: flex; justify-content: space-between; gap: 6px; }
    .item { margin-bottom: 5px; }
    .item-name { font-weight: bold; }
    .total-row { font-size: 14px; font-weight: 900; }
  </style>
</head>
<body>
  <div class="center">
    <div class="title">${esc(storeName.toUpperCase())}</div>
    ${storeAddress.isNotEmpty ? '<div>${esc(storeAddress)}</div>' : ''}
    ${storePhone.isNotEmpty ? '<div>Telp: ${esc(storePhone)}</div>' : ''}
  </div>
  <div class="divider"></div>
  <div class="row"><span>Tanggal</span><span>${formatTanggalPendek(timestamp)} ${formatJam(timestamp)}</span></div>
  <div class="row"><span>Kasir</span><span>${esc(cashierName)}</span></div>
  ${shortId.isNotEmpty ? '<div class="row"><span>No. Struk</span><span>$shortId</span></div>' : ''}
  <div class="row"><span>Bayar</span><span>${esc(paymentMethod)}</span></div>
  <div class="divider"></div>
  $itemRows
  <div class="divider"></div>
  <div class="row total-row"><span>TOTAL</span><span>${formatRupiah(total)}</span></div>
  ${(cashReceived != null && cashReceived > 0) ? '''
  <div class="row"><span>Diterima</span><span>${formatRupiah(cashReceived)}</span></div>
  <div class="row"><span>Kembalian</span><span>${formatRupiah(changeAmount ?? (cashReceived - total))}</span></div>
  ''' : ''}
  <div class="divider"></div>
  <div class="center">
    <div>Terima kasih telah berbelanja!</div>
    <div style="font-size:10px;margin-top:2px;">SMART KASIR - RYU Studio</div>
  </div>
</body>
</html>
''';
  }

  /// Cetak struk: otomatis kirim ESC/POS jika Bluetooth/Serial terhubung;
  /// jika belum terhubung & allowBrowserFallback == true (di Web), buka jendela print thermal 58mm/80mm.
  static Future<Map<String, dynamic>> printReceipt({
    required String storeName,
    String storeAddress = '',
    String storePhone = '',
    required String cashierName,
    required DateTime timestamp,
    required List<Map<String, dynamic>> items,
    required double total,
    double? cashReceived,
    double? changeAmount,
    String? transactionId,
    String paymentMethod = 'Tunai',
    bool allowBrowserFallback = true,
  }) async {
    final paperMm = await getPaperWidthMm();

    // Pada Android: jika belum tersambung tapi pernah pilih printer sebelumnya (misal RPP02N), coba sambung otomatis!
    if (!kIsWeb && !isConnected) {
      final saved = await getSavedAndroidPrinter();
      if (saved != null) {
        await connectAndroidDevice(saved['address']!, saved['name']!);
      }
    }

    if (isConnected) {
      final escBytes = buildEscPosReceipt(
        storeName: storeName,
        storeAddress: storeAddress,
        storePhone: storePhone,
        cashierName: cashierName,
        timestamp: timestamp,
        items: items,
        total: total,
        cashReceived: cashReceived,
        changeAmount: changeAmount,
        transactionId: transactionId,
        paymentMethod: paymentMethod,
        paperWidthMm: paperMm,
      );
      final res = await platformPrintBytes(base64Encode(escBytes));
      if (res['ok'] == true) {
        return {'ok': true, 'mode': 'direct'};
      }
      if (!allowBrowserFallback) return res;
    }

    if (kIsWeb && allowBrowserFallback) {
      final html = buildHtmlReceipt(
        storeName: storeName,
        storeAddress: storeAddress,
        storePhone: storePhone,
        cashierName: cashierName,
        timestamp: timestamp,
        items: items,
        total: total,
        cashReceived: cashReceived,
        changeAmount: changeAmount,
        transactionId: transactionId,
        paymentMethod: paymentMethod,
        paperWidthMm: paperMm,
      );
      final res = platformPrintHtml(html);
      if (res['ok'] == true) return {'ok': true, 'mode': 'browser'};
      return res;
    }

    return {
      'ok': false,
      'error': 'Printer Bluetooth belum terhubung. Hubungkan terlebih dahulu di menu Setting.',
    };
  }

  /// Cetak struk uji coba untuk memastikan printer thermal berjalan sempurna
  static Future<Map<String, dynamic>> printTestReceipt({required String storeName}) {
    return printReceipt(
      storeName: storeName.isEmpty ? 'SMART KASIR' : storeName,
      storeAddress: 'Tes Koneksi Printer Thermal',
      cashierName: 'Owner',
      timestamp: DateTime.now(),
      items: const [
        {'name': 'Tes Produk 1', 'qty': 2, 'unit': 'Pcs', 'price': 5000, 'subTotal': 10000},
        {'name': 'Tes Produk 2', 'qty': 1, 'unit': 'Bks', 'price': 6000, 'subTotal': 6000},
      ],
      total: 16000,
      cashReceived: 20000,
      changeAmount: 4000,
      transactionId: 'TEST01',
      paymentMethod: 'Tunai',
    );
  }
}
