import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:url_launcher/url_launcher.dart';
import 'app_flavor.dart';

const String kAppVersion = '2.7.1';

/// Notifier progres unduhan update di latar belakang (tampil di footer tanpa mengganggu kasir)
final ValueNotifier<String?> appUpdateBannerNotifier = ValueNotifier<String?>(null);
const MethodChannel _appUpdaterChannel = MethodChannel('com.ryustudio.smartkasir/app_updater');
bool _updaterHandlerAttached = false;

/// Buka layar scanner kamera (Android & Web) dan kembalikan kode barcode yang terbaca
Future<String?> showCameraBarcodeScanner(BuildContext context) async {
  return Navigator.push<String>(
    context,
    MaterialPageRoute(builder: (_) => const _BarcodeScannerScreen()),
  );
}

class _BarcodeScannerScreen extends StatefulWidget {
  const _BarcodeScannerScreen({Key? key}) : super(key: key);

  @override
  State<_BarcodeScannerScreen> createState() => _BarcodeScannerScreenState();
}

class _BarcodeScannerScreenState extends State<_BarcodeScannerScreen> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool _hasScanned = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Scan Barcode Produk'),
        actions: [
          IconButton(
            icon: const Icon(Icons.flash_on_rounded),
            tooltip: 'Lampu Flash',
            onPressed: () => _controller.toggleTorch(),
          ),
          IconButton(
            icon: const Icon(Icons.cameraswitch_rounded),
            tooltip: 'Ganti Kamera',
            onPressed: () => _controller.switchCamera(),
          ),
        ],
      ),
      body: Stack(
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: (capture) {
              if (_hasScanned) return;
              final barcodes = capture.barcodes;
              for (final b in barcodes) {
                final raw = b.rawValue?.trim();
                if (raw != null && raw.isNotEmpty) {
                  _hasScanned = true;
                  Navigator.pop(context, raw);
                  break;
                }
              }
            },
          ),
          Center(
            child: Container(
              width: 260,
              height: 150,
              decoration: BoxDecoration(
                border: Border.all(color: const Color(0xFF10B981), width: 3),
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
          Positioned(
            bottom: 36,
            left: 24,
            right: 24,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.7),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                'Arahkan kotak hijau ke barcode kemasan produk',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Helper untuk query keluarga Open*Facts (Food, Beauty, Products, PetFood)
Future<String?> _queryOpenFacts(String host, String barcode) async {
  try {
    final uri = Uri.parse(
      'https://$host/api/v2/product/$barcode.json?fields=product_name,product_name_id,brands,quantity',
    );
    final resp = await http.get(
      uri,
      headers: {'User-Agent': 'SmartKasirApp/1.0 (Android; Kelontong POS)'},
    ).timeout(const Duration(seconds: 5));

    if (resp.statusCode == 200) {
      final json = jsonDecode(resp.body) as Map<String, dynamic>;
      if (json['status'] == 1 && json['product'] is Map) {
        final product = json['product'] as Map<String, dynamic>;
        final nameId = (product['product_name_id'] ?? '').toString().trim();
        final nameGlobal = (product['product_name'] ?? '').toString().trim();
        final pName = nameId.isNotEmpty ? nameId : nameGlobal;
        final brand = (product['brands'] ?? '').toString().trim();
        final qty = (product['quantity'] ?? '').toString().trim();

        if (pName.isNotEmpty) {
          String result = pName;
          if (brand.isNotEmpty && !result.toLowerCase().contains(brand.toLowerCase())) {
            result = '$brand $result';
          }
          if (qty.isNotEmpty && !result.toLowerCase().contains(qty.toLowerCase())) {
            result = '$result ($qty)';
          }
          return result;
        }
      }
    }
  } catch (_) {}
  return null;
}

/// Helper untuk query UPCitemdb (Database EAN/UPC umum: barang rumah tangga, minuman, ATK, dll)
Future<String?> _queryUpcItemDb(String barcode) async {
  try {
    final uri = Uri.parse('https://api.upcitemdb.com/prod/trial/lookup?upc=$barcode');
    final resp = await http.get(
      uri,
      headers: {'Accept': 'application/json'},
    ).timeout(const Duration(seconds: 5));

    if (resp.statusCode == 200) {
      final json = jsonDecode(resp.body) as Map<String, dynamic>;
      final items = json['items'] as List<dynamic>?;
      if (items != null && items.isNotEmpty) {
        final first = items.first as Map<String, dynamic>;
        final title = (first['title'] ?? '').toString().trim();
        if (title.isNotEmpty) return title;
      }
    }
  } catch (_) {}
  return null;
}

/// Pencarian nama produk otomatis 6 LAPIS (Paralel & Cepat!):
/// 1) Katalog Bersama Smart Kasir (Firestore global_catalog)
/// 2) Open Food Facts Indonesia (Makanan, Minuman, Snack, Bumbu)
/// 3) Open Beauty Facts (Sabun, Shampo, Pasta Gigi, Skincare)
/// 4) Open Products Facts (Deterjen, Tisu, Rumah Tangga, ATK)
/// 5) Open Pet Food Facts (Pakan Kucing/Hewan di Kelontong)
/// 6) UPCitemdb (Database EAN-13/UPC Umum Internasional)
Future<String?> lookupProductByBarcode(String barcode) async {
  final code = barcode.trim();
  if (code.isEmpty) return null;

  // Lapis 1: Katalog Bersama Smart Kasir (tercepat)
  try {
    final doc = await FirebaseFirestore.instance.collection('global_catalog').doc(code).get();
    if (doc.exists) {
      final name = (doc.data()?['name'] ?? '').toString().trim();
      if (name.isNotEmpty) return name;
    }
  } catch (_) {}

  // Lapis 2-6: Cari paralel di 5 database global sekaligus agar cepat (~1-2 detik)
  final results = await Future.wait<String?>([
    _queryOpenFacts('id.openfoodfacts.org', code),
    _queryOpenFacts('world.openbeautyfacts.org', code),
    _queryOpenFacts('world.openproductsfacts.org', code),
    _queryOpenFacts('world.openpetfoodfacts.org', code),
    _queryUpcItemDb(code),
  ]);

  for (final found in results) {
    if (found != null && found.trim().isNotEmpty) {
      // Otomatis simpan ke Katalog Bersama Smart Kasir biar scan berikutnya instan!
      saveToGlobalCatalog(code, found.trim());
      return found.trim();
    }
  }

  return null;
}

/// Simpan barcode & nama produk ke Katalog Bersama Smart Kasir
Future<void> saveToGlobalCatalog(String barcode, String name) async {
  final code = barcode.trim();
  final cleanName = name.trim();
  if (code.isEmpty || cleanName.isEmpty) return;
  try {
    await FirebaseFirestore.instance.collection('global_catalog').doc(code).set({
      'name': cleanName,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  } catch (_) {}
}

/// Cek apakah ada versi terbaru di Firestore (app_config/android_release)
/// - Di Web: tidak pernah memunculkan pop-up download APK (Web otomatis update saat refresh).
/// - Di Android: menampilkan pop-up update dengan status progres unduhan yang jelas.
Future<void> checkForAppUpdate(BuildContext context, {bool showUpToDateMessage = false}) async {
  try {
    // Versi Web tidak perlu download APK — cukup refresh halaman browser!
    if (kIsWeb) {
      if (!showUpToDateMessage) return;
      final doc = await FirebaseFirestore.instance.collection('app_config').doc('android_release').get();
      final latestVersion = doc.exists
          ? (doc.data()?['latestVersion'] ?? kAppVersion).toString().trim()
          : kAppVersion;
      if (!context.mounted) return;
      if (latestVersion != kAppVersion) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Versi Web baru (v$latestVersion) tersedia! Silakan Refresh browser (F5 / muat ulang) untuk memperbarui.'),
            backgroundColor: const Color(0xFF0891B2),
            duration: const Duration(seconds: 5),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Versi Web sudah yang terbaru (v$kAppVersion)'),
            backgroundColor: Color(0xFF10B981),
          ),
        );
      }
      return;
    }

    DocumentSnapshot<Map<String, dynamic>> doc;
    try {
      doc = await FirebaseFirestore.instance
          .collection('app_config')
          .doc(androidReleaseDocId)
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 6));
    } catch (_) {
      doc = await FirebaseFirestore.instance.collection('app_config').doc(androidReleaseDocId).get();
    }
    if (!doc.exists && androidReleaseDocId != 'android_release') {
      try {
        doc = await FirebaseFirestore.instance
            .collection('app_config')
            .doc('android_release')
            .get(const GetOptions(source: Source.server))
            .timeout(const Duration(seconds: 6));
      } catch (_) {
        doc = await FirebaseFirestore.instance.collection('app_config').doc('android_release').get();
      }
    }
    if (!doc.exists) {
      if (showUpToDateMessage && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Aplikasi sudah versi terbaru (v$kAppVersion)')),
        );
      }
      return;
    }

    final data = doc.data()!;
    final latestVersion = (data['latestVersion'] ?? kAppVersion).toString().trim();
    final downloadUrl = (data['downloadUrl'] ?? data['apkUrl'] ?? '').toString().trim();
    final notes = (data['notes'] ?? data['releaseNotes'] ?? 'Perbaikan performa dan fitur baru.').toString().trim();

    if (latestVersion != kAppVersion && downloadUrl.isNotEmpty && context.mounted) {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) {
          // 0 = siap update, 1 = sedang memulai unduhan, 2 = unduhan berjalan, 3 = gagal
          int step = 0;
          String statusMsg = '';

          return StatefulBuilder(
            builder: (context, setDialogState) {
              return AlertDialog(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                title: Row(
                  children: [
                    Icon(
                      step == 2
                          ? Icons.check_circle_rounded
                          : step == 3
                              ? Icons.error_outline_rounded
                              : Icons.system_update_rounded,
                      color: step == 2
                          ? const Color(0xFF10B981)
                          : step == 3
                              ? Colors.redAccent
                              : const Color(0xFF4F46E5),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        step == 0
                            ? 'Update Tersedia (v$latestVersion)'
                            : step == 1
                                ? 'Memproses Update...'
                                : step == 2
                                    ? 'Unduhan Sedang Berjalan'
                                    : 'Gagal Memulai Update',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                      ),
                    ),
                  ],
                ),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (step == 0) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xFF06B6D4).withOpacity(0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          'Versi saat ini: v$kAppVersion  →  Baru: v$latestVersion',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: Color(0xFF0891B2)),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(notes, style: const TextStyle(fontSize: 13, height: 1.4)),
                    ] else if (step == 1) ...[
                      const LinearProgressIndicator(color: Color(0xFF4F46E5)),
                      const SizedBox(height: 14),
                      Text(
                        'Sedang menyiapkan & memulai unduhan SMART KASIR v$latestVersion...\nMohon tunggu sebentar.',
                        style: const TextStyle(fontSize: 13, height: 1.4),
                      ),
                    ] else if (step == 2) ...[
                      const LinearProgressIndicator(value: 1.0, color: Color(0xFF10B981)),
                      const SizedBox(height: 14),
                      Text(
                        'File update SMART KASIR v$latestVersion sedang diunduh di HP Anda!',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: Color(0xFF059669)),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'Langkah selanjutnya:\n'
                        '1. Cek bar notifikasi di bagian atas HP untuk melihat progres unduhan hingga 100%.\n'
                        '2. Setelah selesai, ketuk file APK tersebut.\n'
                        '3. Ketuk tombol "Update / Install" (data toko tetap aman).',
                        style: TextStyle(fontSize: 12.5, height: 1.45),
                      ),
                    ] else ...[
                      Text(
                        statusMsg.isNotEmpty ? statusMsg : 'Tidak dapat membuka link unduhan. Periksa koneksi internet Anda.',
                        style: const TextStyle(fontSize: 13, color: Colors.redAccent),
                      ),
                    ],
                  ],
                ),
                actions: [
                  if (step == 0) ...[
                    TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Nanti')),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4F46E5),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.download_rounded, size: 18),
                      label: const Text('Update di Latar Belakang'),
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.maybeOf(context);
                        Navigator.pop(ctx);

                        if (!_updaterHandlerAttached) {
                          _updaterHandlerAttached = true;
                          _appUpdaterChannel.setMethodCallHandler((call) async {
                            if (call.method == 'onDownloadProgress') {
                              final args = Map<String, dynamic>.from(call.arguments as Map);
                              final pct = args['progress'] ?? 0;
                              final ver = args['version'] ?? latestVersion;
                              appUpdateBannerNotifier.value = 'Unduh v$ver ($pct%)';
                            } else if (call.method == 'onDownloadComplete') {
                              final args = Map<String, dynamic>.from(call.arguments as Map);
                              final ver = (args['version'] ?? latestVersion).toString();
                              final path = (args['path'] ?? '').toString();
                              appUpdateBannerNotifier.value = null;
                              messenger?.showSnackBar(
                                SnackBar(
                                  content: Text('✅ Update v$ver selesai diunduh! Siap dipasang.'),
                                  backgroundColor: const Color(0xFF10B981),
                                  duration: const Duration(seconds: 8),
                                  action: path.isNotEmpty
                                      ? SnackBarAction(
                                          label: 'PASANG',
                                          textColor: Colors.white,
                                          onPressed: () {
                                            _appUpdaterChannel.invokeMethod('installApk', {'path': path});
                                          },
                                        )
                                      : null,
                                ),
                              );
                            } else if (call.method == 'onDownloadError') {
                              final args = Map<String, dynamic>.from(call.arguments as Map);
                              appUpdateBannerNotifier.value = null;
                              messenger?.showSnackBar(
                                SnackBar(
                                  content: Text('⚠️ Gagal unduh update: ${args['error'] ?? 'Cek internet'}'),
                                  backgroundColor: Colors.orange,
                                  action: SnackBarAction(
                                    label: 'Browser',
                                    textColor: Colors.white,
                                    onPressed: () {
                                      launchUrl(Uri.parse(downloadUrl), mode: LaunchMode.externalApplication);
                                    },
                                  ),
                                ),
                              );
                            }
                          });
                        }

                        appUpdateBannerNotifier.value = 'Unduh v$latestVersion (0%)';
                        messenger?.showSnackBar(
                          SnackBar(
                            content: Text('⬇️ Mengunduh update v$latestVersion di belakang layar... Anda tetap bisa pakai aplikasi!'),
                            backgroundColor: const Color(0xFF4F46E5),
                            duration: const Duration(seconds: 4),
                          ),
                        );
                        try {
                          await _appUpdaterChannel.invokeMethod('downloadAndInstallApk', {
                            'url': downloadUrl,
                            'version': latestVersion,
                          });
                        } catch (_) {
                          appUpdateBannerNotifier.value = null;
                          await launchUrl(Uri.parse(downloadUrl), mode: LaunchMode.externalApplication);
                        }
                      },
                    ),
                  ] else if (step == 2 || step == 3) ...[
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: step == 2 ? const Color(0xFF10B981) : const Color(0xFF0A1632),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Selesai / Tutup'),
                    ),
                  ],
                ],
              );
            },
          );
        },
      );
    } else if (showUpToDateMessage && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Aplikasi sudah versi terbaru (v$kAppVersion)'),
          backgroundColor: Color(0xFF10B981),
        ),
      );
    }
  } catch (_) {}
}
