import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:url_launcher/url_launcher.dart';

const String kAppVersion = '1.0.1';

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

/// Cek apakah ada versi APK terbaru di Firestore (app_config/android_release)
Future<void> checkForAppUpdate(BuildContext context, {bool showUpToDateMessage = false}) async {
  try {
    final doc = await FirebaseFirestore.instance.collection('app_config').doc('android_release').get();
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
    final downloadUrl = (data['downloadUrl'] ?? '').toString().trim();
    final notes = (data['notes'] ?? 'Perbaikan performa dan fitur baru.').toString().trim();

    if (latestVersion != kAppVersion && downloadUrl.isNotEmpty && context.mounted) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              const Icon(Icons.system_update_rounded, color: Color(0xFF4F46E5)),
              const SizedBox(width: 8),
              Text('Update Tersedia (v$latestVersion)'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Versi saat ini: v$kAppVersion'),
              const SizedBox(height: 10),
              Text(notes, style: const TextStyle(fontSize: 13)),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Nanti')),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF4F46E5), foregroundColor: Colors.white),
              icon: const Icon(Icons.download_rounded, size: 18),
              label: const Text('Update Sekarang'),
              onPressed: () async {
                Navigator.pop(ctx);
                final uri = Uri.parse(downloadUrl);
                if (await canLaunchUrl(uri)) {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                }
              },
            ),
          ],
        ),
      );
    } else if (showUpToDateMessage && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Aplikasi sudah versi terbaru (v$kAppVersion)')),
      );
    }
  } catch (_) {}
}
