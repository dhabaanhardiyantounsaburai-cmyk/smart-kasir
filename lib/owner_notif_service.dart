import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Layanan Push Notification Resmi HP Owner (OneSignal -> Google Play Services FCM)
/// Tembus Lock Screen, Hemat Baterai, dan Clear RAM di semua merk HP (Infinix, Xiaomi, OPPO, Vivo, Samsung)!
class OwnerNotificationService {
  static const MethodChannel _channel = MethodChannel('com.ryustudio.smartkasir/owner_notif');
  static const String _oneSignalAppId = 'a1ede7ac-e7e1-48e6-a4e8-87c67ec43b91';
  static String? _cachedRestApiKey;

  static Future<String> _getRestApiKey() async {
    if (_cachedRestApiKey != null && _cachedRestApiKey!.isNotEmpty) {
      return _cachedRestApiKey!;
    }
    try {
      final doc = await FirebaseFirestore.instance
          .collection('app_config')
          .doc('push_config')
          .get()
          .timeout(const Duration(seconds: 4));
      final key = (doc.data()?['oneSignalRestKey'] ?? '').toString().trim();
      if (key.isNotEmpty) {
        _cachedRestApiKey = key;
        return key;
      }
    } catch (_) {}
    return '';
  }

  static int _notifSeq = 3000;

  static Future<bool> isEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('smart_kasir_owner_notif_enabled') ?? true;
  }

  static Future<void> setEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('smart_kasir_owner_notif_enabled', enabled);
    if (!enabled) {
      await stopListening();
    }
  }

  static Future<bool> requestPermission() async {
    if (kIsWeb) return false;
    try {
      final res = await _channel.invokeMethod<bool>('requestNotificationPermission');
      return res ?? true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> isBatteryOptimizationIgnored() async {
    if (kIsWeb) return true;
    try {
      final res = await _channel.invokeMethod<bool>('isBatteryOptimizationIgnored');
      return res ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<void> requestIgnoreBatteryOptimization() async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod('requestIgnoreBatteryOptimization');
    } catch (_) {}
  }

  static Future<void> openBatterySettings() async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod('openBatterySettings');
    } catch (_) {}
  }

  static Future<void> showLocalLockScreenNotification({
    required String title,
    required String body,
    int? id,
  }) async {
    if (kIsWeb) return;
    try {
      _notifSeq++;
      if (_notifSeq == 9001) _notifSeq++;
      await _channel.invokeMethod('showNotification', {
        'title': title,
        'body': body,
        'id': id ?? _notifSeq,
      });
    } catch (_) {}
  }

  /// Kirim Push Notification resmi lewat OneSignal -> Google Play Services FCM langsung ke HP Owner
  static Future<void> _sendOneSignalPush({
    required String ownerId,
    required String type,
    required String title,
    required String body,
    String refId = '',
  }) async {
    if (ownerId.isEmpty) return;
    try {
      final apiKey = await _getRestApiKey();
      if (apiKey.isEmpty) return;
      await http
          .post(
            Uri.parse('https://api.onesignal.com/notifications'),
            headers: {
              'Content-Type': 'application/json; charset=utf-8',
              'Authorization': 'Key $apiKey',
            },
            body: jsonEncode({
              'app_id': _oneSignalAppId,
              'target_channel': 'push',
              'include_aliases': {
                'external_id': [ownerId],
              },
              'headings': {'en': title},
              'contents': {'en': body},
              'data': {
                'type': type,
                'ownerId': ownerId,
                'refId': refId,
              },
              'priority': 10,
              'ttl': 3600,
            }),
          )
          .timeout(const Duration(seconds: 6));
    } catch (_) {}
  }

  /// Catat aktivitas toko ke Firestore & (opsional) kirim Push Notification FCM ke HP Owner
  static Future<void> logStoreActivity({
    required String ownerId,
    required String type,
    required String title,
    required String body,
    String actorName = '',
    String refId = '',
    bool sendPush = true,
  }) async {
    // 1. Kirim Push Notification Resmi (tembus Lock Screen & Clear RAM di Infinix, Xiaomi, OPPO, Samsung!)
    if (sendPush) {
      unawaited(_sendOneSignalPush(
        ownerId: ownerId,
        type: type,
        title: title,
        body: body,
        refId: refId,
      ));
    }

    // 2. Simpan juga ke Firestore sebagai arsip log aktivitas toko
    try {
      await FirebaseFirestore.instance
          .collection('stores')
          .doc(ownerId)
          .collection('activity_logs')
          .add({
        'type': type,
        'title': title,
        'body': body,
        'actorName': actorName,
        'refId': refId,
        'createdAt': FieldValue.serverTimestamp(),
        'clientTimeMs': DateTime.now().millisecondsSinceEpoch,
      }).timeout(const Duration(seconds: 3));
    } catch (_) {}
  }

  /// Pasang listener saat Owner mengetuk notifikasi (membuka struk pembelian / info update barang otomatis)
  static Future<void> registerClickListener(void Function(Map<String, String> payload) onClick) async {
    if (kIsWeb) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onNotificationClicked' && call.arguments is Map) {
        final raw = Map<String, dynamic>.from(call.arguments as Map);
        onClick(raw.map((k, v) => MapEntry(k, (v ?? '').toString())));
      }
    });

    // Cek juga apakah aplikasi baru saja dibuka dari klik notifikasi saat posisi Clear RAM
    try {
      final pending = await _channel.invokeMethod('consumePendingNotificationClick');
      if (pending is Map) {
        final raw = Map<String, dynamic>.from(pending);
        onClick(raw.map((k, v) => MapEntry(k, (v ?? '').toString())));
      }
    } catch (_) {}
  }

  static void clearClickListener() {
    if (!kIsWeb) {
      _channel.setMethodCallHandler(null);
    }
  }

  /// Daftarkan HP Owner ke OneSignal Push (External ID = ownerId)
  static Future<void> startListeningForOwner({
    required String ownerId,
    String storeName = 'SMART KASIR',
  }) async {
    if (kIsWeb) return;
    final enabled = await isEnabled();
    if (!enabled) {
      await stopListening();
      return;
    }

    await requestPermission();
    try {
      await _channel.invokeMethod('startBackgroundMonitor', {
        'ownerId': ownerId,
        'storeName': storeName,
      });
    } catch (_) {}
  }

  /// Lepas pendaftaran OneSignal saat Owner logout atau mematikan notifikasi
  static Future<void> stopListening() async {
    if (!kIsWeb) {
      try {
        await _channel.invokeMethod('stopBackgroundMonitor');
      } catch (_) {}
    }
  }
}
