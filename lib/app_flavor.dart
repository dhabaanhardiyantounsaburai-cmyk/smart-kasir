import 'package:flutter/foundation.dart' show kIsWeb;

/// Konfigurasi Flavor Aplikasi SMART KASIR (1 Codebase -> 2 APK Terpisah + Web Portal + Web POS Desktop)
/// - `pos`   : SMART KASIR POS (Khusus Tablet Bundling & Jalur POS Desktop `?pos=ryustudio` — hanya Kasir & Admin, TANPA Login Owner)
/// - `owner` : SMART KASIR Owner (Khusus HP Owner & Admin + Web Utama — Monitoring & Manajemen, TANPA Mesin Kasir)
const String kAppFlavor = String.fromEnvironment('APP_FLAVOR', defaultValue: 'all');

bool get isWebPosMode =>
    kIsWeb && (Uri.base.queryParameters['pos']?.toLowerCase() == 'ryustudio');

bool get isPosTabletApp => (!kIsWeb && kAppFlavor == 'pos') || isWebPosMode;
bool get isOwnerMobileApp => (kIsWeb && !isWebPosMode) || (!kIsWeb && kAppFlavor == 'owner');
bool get isFullApp => !isPosTabletApp && !isOwnerMobileApp;

String get appDisplayTitle {
  if (isPosTabletApp) return 'SMART KASIR POS';
  if (isOwnerMobileApp) return 'SMART KASIR';
  return 'SMART KASIR';
}

String get appFlavorBadge {
  if (isWebPosMode) return 'DESKTOP POS';
  if (isPosTabletApp) return 'TABLET KASIR';
  if (isOwnerMobileApp) return 'OWNER & ADMIN';
  return '';
}

String get androidReleaseDocId {
  if (isPosTabletApp) return 'android_release_pos';
  if (isOwnerMobileApp) return 'android_release_owner';
  return 'android_release';
}
