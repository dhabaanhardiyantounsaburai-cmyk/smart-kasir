import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Layanan Notifikasi Real-Time HP Owner (Tampil di Lock Screen & Status Bar Android)
/// Memantau transaksi kasir, input barang baru, perubahan harga/stok, dan konfirmasi QRIS otomatis!
class OwnerNotificationService {
  static const MethodChannel _channel = MethodChannel('com.ryustudio.smartkasir/owner_notif');

  static StreamSubscription<QuerySnapshot>? _activitySub;
  static String? _listeningOwnerId;
  static bool _initialSnapshotLoaded = false;
  static final Set<String> _notifiedDocIds = {};
  static int _notifSeq = 1000;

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

  static Future<void> showLocalLockScreenNotification({
    required String title,
    required String body,
    int? id,
  }) async {
    if (kIsWeb) return;
    try {
      _notifSeq++;
      if (_notifSeq == 9001) _notifSeq++; // Hindari tabrakan dengan ID foreground service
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
    required String type, // sale, product_add, product_edit, product_stock, product_price, qris_paid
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

  /// Mulai memantau aktivitas toko untuk HP Owner Android (aktif meski layar terkunci via Foreground Service)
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

    if (_listeningOwnerId == ownerId && _activitySub != null) return;
    await _activitySub?.cancel();
    _listeningOwnerId = ownerId;
    _initialSnapshotLoaded = false;
    _notifiedDocIds.clear();

    await requestPermission();
    try {
      await _channel.invokeMethod('startBackgroundMonitor', {'storeName': storeName});
    } catch (_) {}

    _activitySub = FirebaseFirestore.instance
        .collection('stores')
        .doc(ownerId)
        .collection('activity_logs')
        .orderBy('clientTimeMs', descending: true)
        .limit(15)
        .snapshots()
        .listen((snap) {
      // Snapshot pertama hanya menandai log lama agar tidak spam saat baru buka aplikasi
      if (!_initialSnapshotLoaded) {
        for (final d in snap.docs) {
          _notifiedDocIds.add(d.id);
        }
        _initialSnapshotLoaded = true;
        return;
      }

      for (final change in snap.docChanges) {
        if (change.type != DocumentChangeType.added) continue;
        final doc = change.doc;
        if (_notifiedDocIds.contains(doc.id)) continue;

        final d = doc.data();
        if (d == null) continue;
        _notifiedDocIds.add(doc.id);

        final title = (d['title'] ?? 'Aktivitas Toko').toString();
        final body = (d['body'] ?? '').toString();
        showLocalLockScreenNotification(
          title: title,
          body: body,
        );
      }
    }, onError: (_) {});
  }

  static Future<void> stopListening() async {
    await _activitySub?.cancel();
    _activitySub = null;
    _listeningOwnerId = null;
    _initialSnapshotLoaded = false;
    if (!kIsWeb) {
      try {
        await _channel.invokeMethod('stopBackgroundMonitor');
      } catch (_) {}
    }
  }
}
