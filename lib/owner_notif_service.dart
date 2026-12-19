import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Layanan Notifikasi Real-Time HP Owner (Tampil di Lock Screen & Status Bar Android)
/// Listener Firestore berjalan langsung di Native Android Foreground Service (OwnerMonitorService)
/// sehingga tetap bunyi & tampil di Lock Screen meskipun HP dikunci atau aplikasi dibersihkan dari RAM!
class OwnerNotificationService {
  static const MethodChannel _channel = MethodChannel('com.ryustudio.smartkasir/owner_notif');
  static String? _listeningOwnerId;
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

  /// Catat aktivitas toko ke Firestore agar HP Owner langsung menerima notifikasi lock-screen real-time
  static Future<void> logStoreActivity({
    required String ownerId,
    required String type,
    required String title,
    required String body,
    String actorName = '',
  }) async {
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
        'createdAt': FieldValue.serverTimestamp(),
        'clientTimeMs': DateTime.now().millisecondsSinceEpoch,
      }).timeout(const Duration(seconds: 3));
    } catch (_) {}
  }

  /// Jalankan Native Android Foreground Monitor Service untuk HP Owner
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

    _listeningOwnerId = ownerId;
    await requestPermission();
    try {
      await _channel.invokeMethod('startBackgroundMonitor', {
        'ownerId': ownerId,
        'storeName': storeName,
      });
    } catch (_) {}
  }

  static Future<void> stopListening() async {
    _listeningOwnerId = null;
    if (!kIsWeb) {
      try {
        await _channel.invokeMethod('stopBackgroundMonitor');
      } catch (_) {}
    }
  }
}
