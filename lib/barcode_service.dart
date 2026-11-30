import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:url_launcher/url_launcher.dart';

const String kAppVersion = '1.0.0';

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

/// Pencarian nama produk otomatis 2 lapis:
/// 1) Katalog Bersama Smart Kasir (Firestore: global_catalog)
/// 2) Database Produk Global Gratis (Open Food Facts)
Future<String?> lookupProductByBarcode(String barcode) async {
  final code = barcode.trim();
  if (code.isEmpty) return null;

  // Lapis 1: Katalog Bersama Smart Kasir
  try {
    final doc = await FirebaseFirestore.instance.collection('global_catalog').doc(code).get();
    if (doc.exists) {
      final name = (doc.data()?['name'] ?? '').toString().trim();
      if (name.isNotEmpty) return name;
    }
  } catch (_) {}

  // Lapis 2: Open Food Facts API (Gratis)
  try {
    final uri = Uri.parse('https://world.openfoodfacts.org/api/v2/product/$code.json?fields=product_name,brands');
    final resp = await http.get(uri).timeout(const Duration(seconds: 5));
    if (resp.statusCode == 200) {
      final json = jsonDecode(resp.body) as Map<String, dynamic>;
      if (json['status'] == 1 && json['product'] is Map) {
        final product = json['product'] as Map<String, dynamic>;
        final pName = (product['product_name'] ?? '').toString().trim();
        final brand = (product['brands'] ?? '').toString().trim();
        if (pName.isNotEmpty) {
          if (brand.isNotEmpty && !pName.toLowerCase().contains(brand.toLowerCase())) {
            return '$brand $pName';
          }
          return pName;
        }
      }
    }
  } catch (_) {}

  return null;
}

/// Simpan barcode & nama produk ke Katalog Bersama Smart Kasir agar toko lain/scan berikutnya otomatis terisi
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
