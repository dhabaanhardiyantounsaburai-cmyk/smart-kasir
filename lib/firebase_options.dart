import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Konfigurasi Firebase resmi untuk Smart Kasir
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      default:
        return web;
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: "AIzaSyCWFN7HlFlz68g8L0Dg2Sv1gtX530abLxU",
    authDomain: "smart-kasir-948e8.firebaseapp.com",
    projectId: "smart-kasir-948e8",
    storageBucket: "smart-kasir-948e8.firebasestorage.app",
    messagingSenderId: "797411612223",
    appId: "1:797411612223:web:18ee783bfeeab3df0f4a8a",
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: "AIzaSyAngrIhRC01lbT85y8hEnfpDXwrQuEpONw",
    appId: "1:797411612223:android:ac541f7d654025570f4a8a",
    messagingSenderId: "797411612223",
    projectId: "smart-kasir-948e8",
    storageBucket: "smart-kasir-948e8.firebasestorage.app",
  );
}
