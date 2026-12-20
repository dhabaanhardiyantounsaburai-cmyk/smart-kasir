import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'owner_notif_service.dart';
import 'utils.dart';

// ==========================================
// 1. SUARA PEMBAYARAN OTOMATIS (TTS BAHASA INDONESIA)
// ==========================================
final FlutterTts _tts = FlutterTts();
bool _ttsInitialized = false;

Future<void> _ensureTtsReady() async {
  try {
    await _tts.setLanguage('id-ID');
    await _tts.setSpeechRate(kIsWeb ? 0.95 : 0.48);
    await _tts.setVolume(1.0);
    await _tts.setPitch(1.0);

    // Cari & pilih suara Bahasa Indonesia asli (bukan suara Inggris baca teks Indonesia!)
    final dynamic rawVoices = await _tts.getVoices;
    if (rawVoices is List && rawVoices.isNotEmpty) {
      Map<String, String>? bestVoice;
      for (final v in rawVoices) {
        if (v is! Map) continue;
        final name = (v['name'] ?? '').toString();
        final locale = (v['locale'] ?? '').toString();
        final lowerLocale = locale.toLowerCase().replaceAll('_', '-');
        final lowerName = name.toLowerCase();

        final isIndo = lowerLocale.startsWith('id') ||
            lowerLocale.startsWith('in-id') ||
            lowerName.contains('indonesia') ||
            lowerName.contains('gadis') ||
            lowerName.contains('ardi') ||
            lowerName.contains('id-id');

        if (isIndo) {
          bestVoice = {'name': name, 'locale': locale};
          // Prioritaskan Google Bahasa Indonesia / Microsoft Gadis (suara paling natural!)
          if (lowerName.contains('google') || lowerName.contains('gadis') || lowerName.contains('natural')) {
            break;
          }
        }
      }
      if (bestVoice != null) {
        await _tts.setVoice(bestVoice);
        _ttsInitialized = true;
      }
    }
  } catch (_) {}
}

/// Konversi angka ke terbilang Bahasa Indonesia agar suara terdengar alami & jelas
String terbilangIndonesia(int angka) {
  if (angka == 0) return 'nol';
  if (angka < 0) return 'minus ${terbilangIndonesia(angka.abs())}';

  const satuan = [
    '',
    'satu',
    'dua',
    'tiga',
    'empat',
    'lima',
    'enam',
    'tujuh',
    'delapan',
    'sembilan',
    'sepuluh',
    'sebelas',
  ];

  String convert(int n) {
    if (n < 12) return satuan[n];
    if (n < 20) return '${convert(n - 10)} belas';
    if (n < 100) {
      final puluh = n ~/ 10;
      final sisa = n % 10;
      return '${satuan[puluh]} puluh${sisa > 0 ? ' ${convert(sisa)}' : ''}';
    }
    if (n < 200) {
      final sisa = n - 100;
      return 'seratus${sisa > 0 ? ' ${convert(sisa)}' : ''}';
    }
    if (n < 1000) {
      final ratus = n ~/ 100;
      final sisa = n % 100;
      return '${satuan[ratus]} ratus${sisa > 0 ? ' ${convert(sisa)}' : ''}';
    }
    if (n < 2000) {
      final sisa = n - 1000;
      return 'seribu${sisa > 0 ? ' ${convert(sisa)}' : ''}';
    }
    if (n < 1000000) {
      final ribu = n ~/ 1000;
      final sisa = n % 1000;
      return '${convert(ribu)} ribu${sisa > 0 ? ' ${convert(sisa)}' : ''}';
    }
    if (n < 1000000000) {
      final juta = n ~/ 1000000;
      final sisa = n % 1000000;
      return '${convert(juta)} juta${sisa > 0 ? ' ${convert(sisa)}' : ''}';
    }
    return n.toString();
  }

  return convert(angka).trim();
}

Future<bool> isVoiceNotificationEnabled() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getBool('smart_kasir_voice_enabled') ?? true;
}

Future<void> setVoiceNotificationEnabled(bool enabled) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool('smart_kasir_voice_enabled', enabled);
}

/// Putar suara: "Diterima pembayaran sebesar ... rupiah. Terima kasih."
Future<void> speakPaymentReceived(double amount, {bool forceSpeak = false}) async {
  try {
    if (!forceSpeak && !(await isVoiceNotificationEnabled())) return;
    await _ensureTtsReady();
    final nominalText = terbilangIndonesia(amount.round());
    final kalimat = 'Diterima pembayaran sebesar $nominalText rupiah. Terima kasih.';
    await _tts.stop();
    await _tts.speak(kalimat);
  } catch (_) {}
}

// ==========================================
// 2. GENERATOR QRIS DINAMIS GRATIS (EMVCo CRC-16)
//    Mengubah QRIS Statis Toko -> QRIS Nominal Terkunci!
// ==========================================
String _computeCrc16Ccitt(String input) {
  final bytes = utf8.encode(input);
  int crc = 0xFFFF;
  for (final b in bytes) {
    crc ^= (b << 8);
    for (int i = 0; i < 8; i++) {
      if ((crc & 0x8000) != 0) {
        crc = ((crc << 1) ^ 0x1021) & 0xFFFF;
      } else {
        crc = (crc << 1) & 0xFFFF;
      }
    }
  }
  return crc.toRadixString(16).toUpperCase().padLeft(4, '0');
}

/// Parse TLV EMVCo QRIS dan suntikkan nominal (Tag 54) + ubah jadi dinamis (010212) + hitung ulang CRC-16
String? generateDynamicQris(String staticPayload, double amount) {
  final raw = staticPayload.trim();
  if (raw.length < 20 || !raw.startsWith('000201')) return null;

  try {
    // Parse TLV hingga sebelum tag 63 (CRC)
    final List<MapEntry<String, String>> tags = [];
    int idx = 0;
    while (idx + 4 <= raw.length) {
      final tag = raw.substring(idx, idx + 2);
      final len = int.tryParse(raw.substring(idx + 2, idx + 4));
      if (len == null || idx + 4 + len > raw.length) break;
      final value = raw.substring(idx + 4, idx + 4 + len);
      idx += 4 + len;
      if (tag == '63') break; // CRC akan dihitung ulang
      if (tag == '54') continue; // Nominal lama diganti nominal baru
      if (tag == '01') {
        tags.add(const MapEntry('01', '12')); // Ubah ke Dinamis
      } else {
        tags.add(MapEntry(tag, value));
      }
    }

    final amountStr = amount.round().toString();
    final amountLen = amountStr.length.toString().padLeft(2, '0');
    final amountTag = '54$amountLen$amountStr';

    final buffer = StringBuffer();
    bool insertedAmount = false;
    for (final entry in tags) {
      // Letakkan Tag 54 tepat sebelum Tag 58 (Country Code ID) sesuai standar EMVCo QRIS
      if (!insertedAmount && entry.key == '58') {
        buffer.write(amountTag);
        insertedAmount = true;
      }
      final vLen = entry.value.length.toString().padLeft(2, '0');
      buffer.write('${entry.key}$vLen${entry.value}');
    }
    if (!insertedAmount) {
      buffer.write(amountTag);
    }

    final payloadWithoutCrc = '${buffer.toString()}6304';
    final crc = _computeCrc16Ccitt(payloadWithoutCrc);
    return '$payloadWithoutCrc$crc';
  } catch (_) {
    return null;
  }
}

// ==========================================
// 3. JEMBATAN AUTO-VERIFIKASI QRIS (HP OWNER ANDROID -> FIREBASE -> TABLET KASIR)
// ==========================================
class QrisOwnerBridge {
  static const MethodChannel _channel = MethodChannel('com.ryustudio.smartkasir/qris_bridge');
  static String? _activeOwnerId;
  static bool _handlerRegistered = false;

  static Future<bool> isEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('smart_kasir_qris_bridge_enabled') ?? false;
  }

  static Future<void> _syncNativeBridgeConfig({String? ownerId, bool? enabled}) async {
    if (kIsWeb) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final isEn = enabled ?? (prefs.getBool('smart_kasir_qris_bridge_enabled') ?? false);
      final uid = ownerId ?? _activeOwnerId ?? (prefs.getString('owner_uid') ?? '');
      await _channel.invokeMethod('saveBridgeConfig', {
        'ownerId': uid,
        'enabled': isEn,
      });
    } catch (_) {}
  }

  static Future<void> setEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('smart_kasir_qris_bridge_enabled', enabled);
    await _syncNativeBridgeConfig(enabled: enabled);
  }

  static Future<bool> isAndroidNotificationAccessGranted() async {
    if (kIsWeb) return false;
    try {
      final granted = await _channel.invokeMethod<bool>('isNotificationAccessGranted');
      return granted ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openAndroidNotificationSettings() async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod('openNotificationSettings');
    } catch (_) {}
  }

  static Future<String> getLastQrisLog() async {
    if (kIsWeb) return '';
    try {
      final log = await _channel.invokeMethod<String>('getLastQrisLog');
      return log ?? '';
    } catch (_) {
      return '';
    }
  }

  /// Mulai mendengarkan notifikasi QRIS masuk di HP Owner Android
  static void startForOwner(String ownerId) {
    _activeOwnerId = ownerId;
    _syncNativeBridgeConfig(ownerId: ownerId);
    if (kIsWeb || _handlerRegistered) return;
    _handlerRegistered = true;

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onQrisNotification') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final amount = (args['amount'] as num?)?.toDouble() ?? 0;
        final source = (args['title'] ?? args['packageName'] ?? 'Notif HP Owner').toString();
        if (amount > 0 && _activeOwnerId != null) {
          final enabled = await isEnabled();
          if (enabled) {
            await matchAndVerifyPendingQris(_activeOwnerId!, amount, source: source);
          }
        }
      }
    });
  }

  static void stop() {
    _activeOwnerId = null;
  }

  /// Cocokkan nominal uang masuk dengan tagihan QRIS yang sedang menunggu di kasir
  static Future<bool> matchAndVerifyPendingQris(
    String ownerId,
    double amount, {
    String source = 'HP Owner Auto-Notif',
  }) async {
    try {
      final snap = await FirebaseFirestore.instance
          .collection('stores')
          .doc(ownerId)
          .collection('qris_pending')
          .where('status', isEqualTo: 'pending')
          .get();

      if (snap.docs.isEmpty) return false;

      final now = DateTime.now();
      DocumentSnapshot? matchedDoc;
      DateTime? latestTime;

      for (final doc in snap.docs) {
        final d = doc.data();
        final pendingAmt = (d['amount'] ?? 0).toDouble();
        final ts = d['createdAt'] as Timestamp?;
        final dt = ts?.toDate() ?? now;
        final ageMinutes = now.difference(dt).inMinutes;

        if ((pendingAmt - amount).abs() < 1.0 && ageMinutes <= 15) {
          if (latestTime == null || dt.isAfter(latestTime)) {
            latestTime = dt;
            matchedDoc = doc;
          }
        }
      }

      if (matchedDoc != null) {
        await matchedDoc.reference.update({
          'status': 'paid',
          'verifiedBy': source,
          'paidAt': FieldValue.serverTimestamp(),
        });
        await OwnerNotificationService.showLocalLockScreenNotification(
          title: '✅ QRIS Terverifikasi Otomatis',
          body: 'Pembayaran ${formatRupiah(amount)} dari $source cocok! Kasir otomatis LUNAS & cetak struk.',
        );
        return true;
      }
    } catch (_) {}
    return false;
  }
}
