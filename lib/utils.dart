import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'printer_service.dart';

/// Ambil atau buat ID unik permanen untuk perangkat ini (untuk lock 1 perangkat per staff)
Future<String> getOrCreateDeviceId() async {
  final prefs = await SharedPreferences.getInstance();
  var id = prefs.getString('smart_kasir_device_id');
  if (id == null || id.isEmpty) {
    final rng = Random();
    final numPart = 100000 + rng.nextInt(900000);
    final tsPart = DateTime.now().millisecondsSinceEpoch.toRadixString(36).toUpperCase();
    id = 'DEV-$numPart-$tsPart';
    await prefs.setString('smart_kasir_device_id', id);
  }
  return id;
}

/// Cek apakah staff sedang aktif ONLINE (isOnline == true & heartbeat < 90 detik terakhir)
bool isStaffCurrentlyOnline(Map<String, dynamic> data) {
  final onlineFlag = data['isOnline'] == true;
  if (!onlineFlag) return false;
  final lastSeen = data['lastSeen'] as Timestamp?;
  if (lastSeen == null) return false;
  final diff = DateTime.now().difference(lastSeen.toDate()).inSeconds;
  return diff <= 95;
}

/// Format angka menjadi Rupiah bertitik setiap 3 digit (contoh: Rp 15.000)
String formatRupiah(num value) {
  final intVal = value.round();
  final isNegative = intVal < 0;
  final str = intVal.abs().toString();
  final buffer = StringBuffer();
  for (int i = 0; i < str.length; i++) {
    if (i > 0 && (str.length - i) % 3 == 0) {
      buffer.write('.');
    }
    buffer.write(str[i]);
  }
  return '${isNegative ? '-' : ''}Rp ${buffer.toString()}';
}

/// Format angka polos bertitik setiap 3 digit tanpa "Rp " (contoh: 15.000)
String formatRibuan(num value) {
  final intVal = value.round();
  final str = intVal.abs().toString();
  final buffer = StringBuffer();
  for (int i = 0; i < str.length; i++) {
    if (i > 0 && (str.length - i) % 3 == 0) {
      buffer.write('.');
    }
    buffer.write(str[i]);
  }
  return buffer.toString();
}

/// Parse string input bertitik (misal "15.000") menjadi double (15000.0)
double parseRupiahInput(String text) {
  final cleaned = text.replaceAll('.', '').replaceAll(',', '').replaceAll(' ', '').trim();
  return double.tryParse(cleaned) ?? 0;
}

/// TextInputFormatter untuk otomatis menambah titik setiap 3 digit saat mengetik angka
class ThousandsSeparatorInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digitsOnly = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digitsOnly.isEmpty) {
      return const TextEditingValue(text: '', selection: TextSelection.collapsed(offset: 0));
    }

    // Hilangkan nol di depan kecuali angka 0 tunggal
    final normalized = digitsOnly.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    final buffer = StringBuffer();
    for (int i = 0; i < normalized.length; i++) {
      if (i > 0 && (normalized.length - i) % 3 == 0) {
        buffer.write('.');
      }
      buffer.write(normalized[i]);
    }
    final formatted = buffer.toString();
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}

/// Format jumlah barang: pakai titik ribuan untuk bilangan bulat (contoh: 10.050), dan desimal rapi untuk pecahan (Kg/Liter)
String formatQty(num value) {
  if (value == value.roundToDouble()) {
    final isNeg = value < 0;
    return '${isNeg ? '-' : ''}${formatRibuan(value.abs())}';
  }
  final isNeg = value < 0;
  final absVal = value.abs();
  final intPart = absVal.floor();
  String fracPart = (absVal - intPart).toStringAsFixed(2).substring(1); // ".50"
  while (fracPart.endsWith('0')) {
    fracPart = fracPart.substring(0, fracPart.length - 1);
  }
  if (fracPart == '.') fracPart = '';
  return '${isNeg ? '-' : ''}${formatRibuan(intPart)}$fracPart';
}

/// Format tampilan stok secara cerdas (contoh: "8 Pak 2 Pcs", "1.050 Pak", "10.050 Pcs", "50 Kg")
String formatStockDisplay({
  required num stock,
  required String unit,
  String packUnit = '',
  num packQty = 0,
}) {
  if (packUnit.isNotEmpty && packQty > 1 && !isFractionalUnit(unit)) {
    final totalInt = stock.round();
    if (totalInt <= 0) return '${formatQty(totalInt)} $unit';
    final pQty = packQty.toInt();
    final packs = totalInt ~/ pQty;
    final rem = totalInt % pQty;
    if (packs > 0 && rem > 0) {
      return '${formatRibuan(packs)} $packUnit ${formatRibuan(rem)} $unit';
    } else if (packs > 0) {
      return '${formatRibuan(packs)} $packUnit';
    } else {
      return '${formatRibuan(rem)} $unit';
    }
  }
  return '${formatQty(stock)} $unit';
}

bool isFractionalUnit(String unit) {
  final u = unit.toLowerCase().trim();
  return u == 'kg' || u == 'liter' || u == 'l' || u == 'gram' || u == 'ons';
}

String formatTanggalSekarang() {
  return formatTanggalLengkap(DateTime.now());
}

String formatTanggalLengkap(DateTime d) {
  const hari = ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'];
  const bulan = [
    'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
    'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'
  ];
  return '${hari[d.weekday - 1]}, ${d.day} ${bulan[d.month - 1]} ${d.year}';
}

String formatTanggalPendek(DateTime d) {
  const bulan = [
    'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
    'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'
  ];
  return '${d.day} ${bulan[d.month - 1]} ${d.year}';
}

String formatJam(DateTime d) {
  final hh = d.hour.toString().padLeft(2, '0');
  final mm = d.minute.toString().padLeft(2, '0');
  return '$hh:$mm';
}

String formatWaktu(Timestamp? ts) {
  if (ts == null) return '-';
  final d = ts.toDate();
  return '${d.day}/${d.month}/${d.year} ${formatJam(d)}';
}

bool isSameDay(DateTime a, DateTime b) {
  return a.year == b.year && a.month == b.month && a.day == b.day;
}

/// Widget Logo Toko (mendukung upload Base64, fallback URL lama, atau ikon default)
class StoreLogoWidget extends StatelessWidget {
  final String logoBase64;
  final String logoUrl;
  final double size;
  final double borderRadius;
  final Color? fallbackBgColor;
  final Color? fallbackIconColor;

  const StoreLogoWidget({
    Key? key,
    this.logoBase64 = '',
    this.logoUrl = '',
    this.size = 56,
    this.borderRadius = 14,
    this.fallbackBgColor,
    this.fallbackIconColor,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    Widget? imageWidget;

    if (logoBase64.isNotEmpty) {
      try {
        final Uint8List bytes = base64Decode(logoBase64);
        imageWidget = Image.memory(bytes, fit: BoxFit.cover, width: size, height: size);
      } catch (_) {}
    } else if (logoUrl.isNotEmpty) {
      imageWidget = Image.network(
        logoUrl,
        fit: BoxFit.cover,
        width: size,
        height: size,
        errorBuilder: (_, __, ___) => _fallbackIcon(),
      );
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: fallbackBgColor ?? Colors.indigo.withOpacity(0.12),
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: Colors.white.withOpacity(0.25)),
      ),
      clipBehavior: Clip.antiAlias,
      child: imageWidget ?? _fallbackIcon(),
    );
  }

  Widget _fallbackIcon() {
    return Icon(
      Icons.storefront_rounded,
      color: fallbackIconColor ?? const Color(0xFF4F46E5),
      size: size * 0.55,
    );
  }
}

/// Dialog Struk Pembelian (dipakai setelah bayar di Kasir & saat melihat detail di Histori)
void showReceiptDialog({
  required BuildContext context,
  required String storeName,
  String storeAddress = '',
  String storePhone = '',
  String logoBase64 = '',
  String logoUrl = '',
  required String cashierName,
  required DateTime timestamp,
  required List<Map<String, dynamic>> items,
  required double total,
  double? cashReceived,
  double? changeAmount,
  String? transactionId,
  String paymentMethod = 'Tunai',
  bool showPrintButton = true,
  VoidCallback? onClose,
}) {
  bool isPrinting = false;

  showDialog(
    context: context,
    barrierDismissible: onClose == null,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (context, setDialogState) {
          Future<void> handlePrint() async {
            setDialogState(() => isPrinting = true);
            final res = await ThermalPrinterService.printReceipt(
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
              allowBrowserFallback: true,
            );
            if (ctx.mounted) setDialogState(() => isPrinting = false);
            if (context.mounted) {
              if (res['ok'] == true) {
                final mode = res['mode'] == 'direct'
                    ? 'Printer Thermal (${ThermalPrinterService.connectedPrinterName})'
                    : 'Cetak Browser (58mm/80mm)';
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('🖨️ Struk dikirim ke $mode'),
                    backgroundColor: const Color(0xFF10B981),
                    duration: const Duration(seconds: 2),
                  ),
                );
              } else {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Gagal cetak: ${res['error'] ?? 'Cek koneksi printer'}'),
                    backgroundColor: Colors.redAccent,
                  ),
                );
              }
            }
          }

          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            contentPadding: EdgeInsets.zero,
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: SingleChildScrollView(
                child: Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: DefaultTextStyle(
                    style: const TextStyle(color: Color(0xFF0F172A), fontFamily: 'monospace'),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (logoBase64.isNotEmpty || logoUrl.isNotEmpty) ...[
                          StoreLogoWidget(
                            logoBase64: logoBase64,
                            logoUrl: logoUrl,
                            size: 54,
                            borderRadius: 12,
                          ),
                          const SizedBox(height: 10),
                        ],
                        Text(
                          storeName.toUpperCase(),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.5,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        if (storeAddress.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            storeAddress,
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
                          ),
                        ],
                        if (storePhone.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            'Telp: $storePhone',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
                          ),
                        ],
                        const SizedBox(height: 12),
                        _dashedDivider(),
                        const SizedBox(height: 8),
                        _receiptMetaRow('Tanggal', formatTanggalPendek(timestamp)),
                        _receiptMetaRow('Jam', formatJam(timestamp)),
                        _receiptMetaRow('Kasir', cashierName),
                        _receiptMetaRow('Bayar', paymentMethod),
                        if (transactionId != null && transactionId.isNotEmpty)
                          _receiptMetaRow('No. Struk', '#${transactionId.substring(0, transactionId.length > 6 ? 6 : transactionId.length).toUpperCase()}'),
                        const SizedBox(height: 8),
                        _dashedDivider(),
                        const SizedBox(height: 8),

                        ...items.map((item) {
                          final name = (item['name'] ?? '').toString();
                          final qty = (item['qty'] ?? 0) as num;
                          final unit = (item['unit'] ?? 'Pcs').toString();
                          final price = (item['price'] ?? 0) as num;
                          final subTotal = (item['subTotal'] ?? (price * qty)) as num;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                const SizedBox(height: 2),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      '${formatQty(qty)} $unit x ${formatRupiah(price)}',
                                      style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
                                    ),
                                    Text(
                                      formatRupiah(subTotal),
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        }),

                        const SizedBox(height: 4),
                        _dashedDivider(),
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('TOTAL', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
                            Text(
                              formatRupiah(total),
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFF059669)),
                            ),
                          ],
                        ),
                        if (cashReceived != null && cashReceived > 0) ...[
                          const SizedBox(height: 4),
                          _receiptMetaRow('Bayar $paymentMethod', formatRupiah(cashReceived)),
                          _receiptMetaRow('Kembalian', formatRupiah(changeAmount ?? (cashReceived - total))),
                        ],
                        const SizedBox(height: 12),
                        _dashedDivider(),
                        const SizedBox(height: 10),
                        Text(
                          'Terima kasih telah berbelanja!',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 11, color: Colors.grey.shade600, fontStyle: FontStyle.italic),
                        ),
                        const SizedBox(height: 16),
                        if (showPrintButton) ...[
                          SizedBox(
                            width: double.infinity,
                            height: 44,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF10B981),
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              icon: isPrinting
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                    )
                                  : const Icon(Icons.print_rounded, size: 18),
                              label: Text(
                                isPrinting
                                    ? 'Mencetak...'
                                    : (ThermalPrinterService.isConnected ? 'Cetak ke Printer Thermal' : 'Cetak Struk'),
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                              onPressed: isPrinting ? null : handlePrint,
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                        SizedBox(
                          width: double.infinity,
                          height: 44,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF4F46E5),
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            icon: const Icon(Icons.check_rounded, size: 18),
                            label: Text(onClose != null ? 'Selesai / Transaksi Baru' : 'Tutup Struk'),
                            onPressed: () {
                              Navigator.pop(ctx);
                              if (onClose != null) onClose();
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

/// Dialog cepat koneksi Printer Thermal (Android Bluetooth SPP & Web BLE / COM / Tes Cetak)
void showQuickPrinterSetupDialog({
  required BuildContext context,
  String storeName = 'SMART KASIR',
  VoidCallback? onStateChanged,
}) async {
  int paperMm = await ThermalPrinterService.getPaperWidthMm();
  bool autoPrint = await ThermalPrinterService.isAutoPrintEnabled();
  bool isBusy = false;
  String statusNote = '';
  List<Map<String, dynamic>> pairedDevices = [];
  bool loadedInitialDevices = false;

  if (!context.mounted) return;

  showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (context, setDialogState) {
        final connected = ThermalPrinterService.isConnected;
        final printerName = ThermalPrinterService.connectedPrinterName;

        Future<void> loadAndroidPairedDevices() async {
          setDialogState(() {
            isBusy = true;
            statusNote = 'Membaca daftar Bluetooth HP...';
          });
          final res = await ThermalPrinterService.getPairedBluetoothDevices();
          if (!ctx.mounted) return;
          setDialogState(() {
            isBusy = false;
            if (res['ok'] == true) {
              pairedDevices = List<Map<String, dynamic>>.from(res['devices'] as List? ?? []);
              statusNote = pairedDevices.isEmpty
                  ? '⚠️ Belum ada printer yang di-pair. Klik "Pengaturan Bluetooth HP" lalu pairing RPP02N (PIN 0000).'
                  : 'Pilih printer thermal Anda di daftar bawah (misal RPP02N):';
            } else {
              statusNote = '⚠️ ${res['error'] ?? 'Gagal membaca Bluetooth'}';
            }
          });
        }

        if (!kIsWeb && !loadedInitialDevices) {
          loadedInitialDevices = true;
          Future.microtask(loadAndroidPairedDevices);
        }

        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.print_rounded, color: Color(0xFF4F46E5)),
              SizedBox(width: 8),
              Expanded(
                child: Text('Koneksi Printer Thermal', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
              ),
            ],
          ),
          content: SizedBox(
            width: 400,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: connected
                          ? const Color(0xFF10B981).withOpacity(0.12)
                          : Colors.grey.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: connected ? const Color(0xFF10B981) : Colors.grey.withOpacity(0.3),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          connected ? Icons.bluetooth_connected_rounded : Icons.bluetooth_disabled_rounded,
                          color: connected ? const Color(0xFF059669) : Colors.grey.shade600,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            connected ? 'Terhubung: $printerName' : 'Belum terhubung ke printer Bluetooth',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12.5,
                              color: connected ? const Color(0xFF059669) : Colors.grey.shade700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text('Ukuran Kertas Thermal:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      ChoiceChip(
                        label: const Text('58 mm (Mini)'),
                        selected: paperMm == 58,
                        onSelected: (_) async {
                          await ThermalPrinterService.setPaperWidthMm(58);
                          setDialogState(() => paperMm = 58);
                        },
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        label: const Text('80 mm (Besar)'),
                        selected: paperMm == 80,
                        onSelected: (_) async {
                          await ThermalPrinterService.setPaperWidthMm(80);
                          setDialogState(() => paperMm = 80);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('Auto-Cetak saat Bayar & Cetak', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    value: autoPrint,
                    activeColor: const Color(0xFF10B981),
                    onChanged: (v) async {
                      await ThermalPrinterService.setAutoPrintEnabled(v);
                      setDialogState(() => autoPrint = v);
                    },
                  ),
                  const Divider(height: 18),
                  if (kIsWeb) ...[
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF4F46E5),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        icon: const Icon(Icons.bluetooth_searching_rounded, size: 18),
                        label: const Text('Sambungkan Bluetooth (BLE)', style: TextStyle(fontWeight: FontWeight.bold)),
                        onPressed: isBusy
                            ? null
                            : () async {
                                setDialogState(() {
                                  isBusy = true;
                                  statusNote = 'Mencari printer Bluetooth BLE...';
                                });
                                final res = await ThermalPrinterService.connectBluetooth();
                                setDialogState(() {
                                  isBusy = false;
                                  statusNote = res['ok'] == true
                                      ? '✅ Berhasil terhubung ke ${res['name']}!'
                                      : '⚠️ ${res['error']}';
                                });
                                onStateChanged?.call();
                              },
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF0891B2),
                          side: const BorderSide(color: Color(0xFF0891B2)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        icon: const Icon(Icons.usb_rounded, size: 18),
                        label: const Text('Bluetooth Classic / USB (Port COM)', style: TextStyle(fontWeight: FontWeight.bold)),
                        onPressed: isBusy
                            ? null
                            : () async {
                                setDialogState(() {
                                  isBusy = true;
                                  statusNote = 'Pilih port COM printer (RPP02N / Eppos / Panda / USB)...';
                                });
                                final res = await ThermalPrinterService.connectSerial();
                                setDialogState(() {
                                  isBusy = false;
                                  statusNote = res['ok'] == true
                                      ? '✅ Berhasil terhubung ke ${res['name']}!'
                                      : '⚠️ ${res['error']}';
                                });
                                onStateChanged?.call();
                              },
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '💡 Gunakan Chrome/Edge di Laptop/PC. Jika printer tidak muncul di BLE (misal RPP02N/Eppos/Panda), pairing dulu di Bluetooth Windows lalu klik tombol "Bluetooth Classic / USB (Port COM)".',
                      style: TextStyle(fontSize: 11, color: Colors.grey.shade600, height: 1.35),
                    ),
                  ] else ...[
                    // ANDROID NATIVE BLUETOOTH CLASSIC (SPP) — RPP02N, EPPOS, PANDA, VSC, MPT-II
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF4F46E5),
                              foregroundColor: Colors.white,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Cari / Refresh', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                            onPressed: isBusy ? null : loadAndroidPairedDevices,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFF0891B2),
                              side: const BorderSide(color: Color(0xFF0891B2)),
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            icon: const Icon(Icons.settings_bluetooth_rounded, size: 18),
                            label: const Text('Pairing BT HP', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                            onPressed: () => ThermalPrinterService.openBluetoothSettings(),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (isBusy)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
                      )
                    else if (pairedDevices.isNotEmpty)
                      Container(
                        constraints: const BoxConstraints(maxHeight: 200),
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.grey.withOpacity(0.28)),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: pairedDevices.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (_, idx) {
                            final dev = pairedDevices[idx];
                            final devName = (dev['name'] ?? 'Perangkat Bluetooth').toString();
                            final devAddr = (dev['address'] ?? '').toString();
                            final isThisConnected = connected && printerName == devName;

                            return ListTile(
                              dense: true,
                              leading: Icon(
                                Icons.print_rounded,
                                color: isThisConnected ? const Color(0xFF10B981) : const Color(0xFF4F46E5),
                                size: 20,
                              ),
                              title: Text(
                                devName,
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                              ),
                              subtitle: Text(devAddr, style: const TextStyle(fontSize: 11)),
                              trailing: isThisConnected
                                  ? const Chip(
                                      label: Text('Aktif', style: TextStyle(fontSize: 10, color: Colors.white, fontWeight: FontWeight.bold)),
                                      backgroundColor: Color(0xFF10B981),
                                      visualDensity: VisualDensity.compact,
                                    )
                                  : ElevatedButton(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: const Color(0xFF4F46E5),
                                        foregroundColor: Colors.white,
                                        elevation: 0,
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                        minimumSize: Size.zero,
                                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                      ),
                                      onPressed: () async {
                                        setDialogState(() {
                                          isBusy = true;
                                          statusNote = 'Menyambungkan ke $devName...';
                                        });
                                        final res = await ThermalPrinterService.connectAndroidDevice(devAddr, devName);
                                        if (!ctx.mounted) return;
                                        setDialogState(() {
                                          isBusy = false;
                                          statusNote = res['ok'] == true
                                              ? '✅ Berhasil terhubung ke ${res['name']}! Siap cetak struk.'
                                              : '⚠️ ${res['error']}';
                                        });
                                        onStateChanged?.call();
                                      },
                                      child: const Text('Sambung', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                                    ),
                            );
                          },
                        ),
                      ),
                    const SizedBox(height: 8),
                    Text(
                      '💡 Pastikan printer (misal RPP02N) sudah di-pair di Pengaturan Bluetooth HP (PIN: 0000), lalu tap "Sambung".',
                      style: TextStyle(fontSize: 11, color: Colors.grey.shade600, height: 1.35),
                    ),
                  ],
                  if (statusNote.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      statusNote,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: statusNote.startsWith('✅') ? const Color(0xFF059669) : Colors.orange.shade800,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            if (connected)
              TextButton(
                onPressed: isBusy
                    ? null
                    : () async {
                        await ThermalPrinterService.disconnect();
                        setDialogState(() => statusNote = 'Koneksi printer diputus.');
                        onStateChanged?.call();
                      },
                child: const Text('Putuskan', style: TextStyle(color: Colors.redAccent)),
              ),
            OutlinedButton.icon(
              icon: const Icon(Icons.receipt_long_rounded, size: 16),
              label: const Text('Tes Cetak'),
              onPressed: isBusy
                  ? null
                  : () async {
                      setDialogState(() {
                        isBusy = true;
                        statusNote = 'Mengirim struk uji coba...';
                      });
                      final res = await ThermalPrinterService.printTestReceipt(storeName: storeName);
                      if (!ctx.mounted) return;
                      setDialogState(() {
                        isBusy = false;
                        statusNote = res['ok'] == true
                            ? '✅ Struk tes berhasil dicetak!'
                            : '⚠️ ${res['error']}';
                      });
                    },
            ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Tutup')),
          ],
        );
      },
    ),
  );
}

Widget _receiptMetaRow(String label, String value) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 1.5),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(fontSize: 11, color: Colors.grey.shade700)),
        Text(value, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
      ],
    ),
  );
}

Widget _dashedDivider() {
  return LayoutBuilder(
    builder: (context, constraints) {
      final count = (constraints.maxWidth / 7).floor();
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: List.generate(
          count > 0 ? count : 20,
          (_) => Container(width: 4, height: 1, color: Colors.grey.shade400),
        ),
      );
    },
  );
}
