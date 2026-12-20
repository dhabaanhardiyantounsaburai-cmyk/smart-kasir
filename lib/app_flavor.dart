/// Konfigurasi Flavor Aplikasi SMART KASIR (1 Codebase -> 2 APK Terpisah + Web)
/// - `pos`   : SMART KASIR POS (Khusus Tablet Bundling — hanya Login Kasir & Admin, TANPA Login Owner)
/// - `owner` : SMART KASIR Owner (Khusus HP Owner & Admin — Monitoring & Manajemen, TANPA Mesin Kasir)
/// - `all`   : Versi Web / Full (semua fitur tersedia)
const String kAppFlavor = String.fromEnvironment('APP_FLAVOR', defaultValue: 'all');

bool get isPosTabletApp => kAppFlavor == 'pos';
bool get isOwnerMobileApp => kAppFlavor == 'owner';
bool get isFullApp => kAppFlavor == 'all';

String get appDisplayTitle {
  if (isPosTabletApp) return 'SMART KASIR POS';
  if (isOwnerMobileApp) return 'SMART KASIR';
  return 'SMART KASIR';
}

String get appFlavorBadge {
  if (isPosTabletApp) return 'TABLET KASIR';
  if (isOwnerMobileApp) return 'OWNER & ADMIN';
  return '';
}

String get androidReleaseDocId {
  if (isPosTabletApp) return 'android_release_pos';
  if (isOwnerMobileApp) return 'android_release_owner';
  return 'android_release';
}
