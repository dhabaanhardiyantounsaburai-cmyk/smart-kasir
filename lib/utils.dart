import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  VoidCallback? onClose,
}) {
  showDialog(
    context: context,
    barrierDismissible: onClose == null,
    builder: (ctx) {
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
                      _receiptMetaRow('Bayar Tunai', formatRupiah(cashReceived)),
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
                    const SizedBox(height: 18),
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
