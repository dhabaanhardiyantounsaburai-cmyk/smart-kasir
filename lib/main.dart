import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'firebase_options.dart';
import 'utils.dart';
import 'barcode_service.dart';
import 'voice_qris_service.dart';
import 'owner_notif_service.dart';
import 'splash_screen.dart';
import 'app_flavor.dart';
import 'printer_service.dart';
import 'views/dashboard_view.dart';
import 'views/cashier_view.dart';
import 'views/history_view.dart';
import 'views/cashbook_view.dart';
import 'views/product_management_view.dart';
import 'views/staff_and_profile_views.dart';
import 'views/global_branch_dashboard_view.dart';
import 'views/super_admin_view.dart';
import 'views/activity_log_view.dart';

bool isStoreSubscriptionBlocked(Map<String, dynamic> storeData, {bool isSuperAdmin = false}) {
  if (isSuperAdmin) return false;
  final status = (storeData['subscriptionStatus'] ?? 'active').toString().toLowerCase();
  if (status == 'suspended') return true;
  final expiryTs = storeData['subscriptionExpiry'] as Timestamp?;
  if (expiryTs != null && DateTime.now().isAfter(expiryTs.toDate())) return true;
  return false;
}

bool isVersionOlder(String current, String minimum) {
  final cParts = current.split('.').map((e) => int.tryParse(e) ?? 0).toList();
  final mParts = minimum.split('.').map((e) => int.tryParse(e) ?? 0).toList();
  for (int i = 0; i < 3; i++) {
    final cv = i < cParts.length ? cParts[i] : 0;
    final mv = i < mParts.length ? mParts[i] : 0;
    if (cv < mv) return true;
    if (cv > mv) return false;
  }
  return false;
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  // Aktifkan Mode Offline-First (data tersimpan di lokal saat internet mati & sinkron otomatis saat online)
  try {
    FirebaseFirestore.instance.settings = const Settings(
      persistenceEnabled: true,
      cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
    );
  } catch (_) {}
  runApp(const SmartKasirApp());
}

class SmartKasirApp extends StatefulWidget {
  const SmartKasirApp({Key? key}) : super(key: key);

  @override
  State<SmartKasirApp> createState() => _SmartKasirAppState();
}

class _SmartKasirAppState extends State<SmartKasirApp> {
  bool _isDarkMode = false;

  void toggleTheme() {
    setState(() => _isDarkMode = !_isDarkMode);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Smart Kasir',
      debugShowCheckedModeBanner: false,
      themeMode: _isDarkMode ? ThemeMode.dark : ThemeMode.light,
      theme: ThemeData(
        brightness: Brightness.light,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF4F46E5),
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFF1F5F9),
        cardTheme: CardThemeData(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: Colors.grey.shade200),
          ),
          color: Colors.white,
        ),
        appBarTheme: const AppBarTheme(
          elevation: 0,
          scrolledUnderElevation: 0.5,
          backgroundColor: Colors.white,
          foregroundColor: Color(0xFF0F172A),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFFF8FAFC),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: Colors.grey.shade300),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: Colors.grey.shade300),
          ),
        ),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF6366F1),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF0B1120),
        cardTheme: CardThemeData(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: Color(0xFF1E293B)),
          ),
          color: const Color(0xFF151F32),
        ),
        appBarTheme: const AppBarTheme(
          elevation: 0,
          scrolledUnderElevation: 0.5,
          backgroundColor: Color(0xFF151F32),
          foregroundColor: Colors.white,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFF0F172A),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFF334155)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFF334155)),
          ),
        ),
        useMaterial3: true,
      ),
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        final clampedScaler = mq.textScaler.clamp(
          minScaleFactor: 0.94,
          maxScaleFactor: 1.08,
        );
        return MediaQuery(
          data: mq.copyWith(textScaler: clampedScaler),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: SmartKasirSplashScreen(
        nextScreen: SessionGate(toggleTheme: toggleTheme, isDarkMode: _isDarkMode),
      ),
    );
  }
}

// ==========================================
// SESSION GATE (ANTI-LOGOUT SAAT REFRESH)
// ==========================================
class SessionGate extends StatefulWidget {
  final VoidCallback toggleTheme;
  final bool isDarkMode;
  const SessionGate({Key? key, required this.toggleTheme, required this.isDarkMode}) : super(key: key);

  @override
  State<SessionGate> createState() => _SessionGateState();
}

class _SessionGateState extends State<SessionGate> {
  bool _checking = true;
  Widget? _targetScreen;

  @override
  void initState() {
    super.initState();
    _checkActiveSession();
  }

  Future<void> _checkActiveSession() async {
    final prefs = await SharedPreferences.getInstance();

    // 1. Cek sesi Owner yang tersimpan lokal terlebih dahulu (hanya untuk bukan Tablet POS)
    if (!isPosTabletApp) {
      final savedOwnerUid = prefs.getString('owner_uid');
      if (savedOwnerUid != null && savedOwnerUid.isNotEmpty) {
        if (mounted) {
          setState(() {
            _targetScreen = OwnerDashboardShell(
              ownerId: savedOwnerUid,
              toggleTheme: widget.toggleTheme,
              isDarkMode: widget.isDarkMode,
            );
            _checking = false;
          });
        }
        return;
      }

      // 2. Jika belum ada di prefs (misal baru upgrade dari versi lama), tunggu FirebaseAuth pulihkan user non-null
      User? currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser == null) {
        try {
          currentUser = await FirebaseAuth.instance
              .authStateChanges()
              .firstWhere((u) => u != null)
              .timeout(const Duration(seconds: 3));
        } catch (_) {}
      }

      if (currentUser != null) {
        await prefs.setString('owner_uid', currentUser.uid);
        if (mounted) {
          setState(() {
            _targetScreen = OwnerDashboardShell(
              ownerId: currentUser!.uid,
              toggleTheme: widget.toggleTheme,
              isDarkMode: widget.isDarkMode,
            );
            _checking = false;
          });
        }
        return;
      }
    }

    final staffRole = prefs.getString('staff_role');
    final ownerId = prefs.getString('staff_owner_id');
    final storeName = prefs.getString('staff_store_name');
    final staffName = prefs.getString('staff_name');
    final staffDocId = prefs.getString('staff_doc_id') ?? '';

    if (staffRole != null && ownerId != null && storeName != null && staffName != null) {
      if (staffRole.toLowerCase() == 'admin') {
        _targetScreen = AdminSingleMenuScreen(
          ownerId: ownerId,
          staffDocId: staffDocId,
          storeName: storeName,
          staffName: staffName,
          toggleTheme: widget.toggleTheme,
          isDarkMode: widget.isDarkMode,
        );
        if (mounted) setState(() => _checking = false);
        return;
      } else if (!isOwnerMobileApp) {
        _targetScreen = KasirSingleMenuScreen(
          ownerId: ownerId,
          staffDocId: staffDocId,
          storeName: storeName,
          staffName: staffName,
          toggleTheme: widget.toggleTheme,
          isDarkMode: widget.isDarkMode,
        );
        if (mounted) setState(() => _checking = false);
        return;
      }
    }

    if (mounted) {
      setState(() {
        _targetScreen = LoginSelectionScreen(
          toggleTheme: widget.toggleTheme,
          isDarkMode: widget.isDarkMode,
        );
        _checking = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return _targetScreen ??
        LoginSelectionScreen(
          toggleTheme: widget.toggleTheme,
          isDarkMode: widget.isDarkMode,
        );
  }
}

// ==========================================
// 1. HALAMAN PILIHAN LOGIN (VISUAL PREMIUM)
// ==========================================
class LoginSelectionScreen extends StatelessWidget {
  final VoidCallback toggleTheme;
  final bool isDarkMode;
  const LoginSelectionScreen({Key? key, required this.toggleTheme, required this.isDarkMode}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final width = MediaQuery.of(context).size.width;
    final isWide = width >= 820;

    final heroPanel = Stack(
      fit: StackFit.expand,
      children: [
        Image.asset(
          'assets/images/login_hero.jpg',
          fit: BoxFit.cover,
        ),
        Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                const Color(0xFF0A1632).withOpacity(0.18),
                const Color(0xFF0A1632).withOpacity(0.82),
              ],
            ),
          ),
        ),
        Positioned(
          left: 22,
          right: 22,
          bottom: 22,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF06B6D4).withOpacity(0.25),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFF22D3EE).withOpacity(0.5)),
                ),
                child: const Text(
                  '⚡ POS TOKO KELONTONG MODERN',
                  style: TextStyle(color: Color(0xFF67E8F9), fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.6),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Kelola Stok, Kasir & Laba\nLebih Cepat dan Akurat',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Scan barcode instan • Grosir & Eceran • Buku Kas Real-Time',
                style: TextStyle(color: Colors.white.withOpacity(0.82), fontSize: 12),
              ),
            ],
          ),
        ),
      ],
    );

    final actionPanel = Padding(
      padding: EdgeInsets.symmetric(horizontal: isWide ? 36 : 26, vertical: isWide ? 38 : 26),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Logo resmi SMART KASIR
          Container(
            width: 96,
            height: 96,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF06B6D4).withOpacity(0.32),
                  blurRadius: 22,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Image.asset('assets/images/logo.png', fit: BoxFit.cover),
          ),
          const SizedBox(height: 18),
          Text(
            appDisplayTitle,
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.0,
            ),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFF06B6D4).withOpacity(0.12),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              isPosTabletApp
                  ? 'TABLET KASIR • Powered By RYU STUDIO'
                  : isOwnerMobileApp
                      ? 'OWNER & ADMIN • Powered By RYU STUDIO'
                      : 'Powered By RYU STUDIO',
              style: const TextStyle(
                color: Color(0xFF0891B2),
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
              ),
            ),
          ),
          const SizedBox(height: 28),

          if (isPosTabletApp) ...[
            // KHUSUS TABLET KASIR: TIDAK ADA PILIHAN LOGIN OWNER!
            SizedBox(
              width: double.infinity,
              height: 54,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0A1632),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.point_of_sale_rounded, color: Color(0xFF22D3EE)),
                label: const Text(
                  'Masuk sebagai Kasir / Admin',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => StaffLoginScreen(toggleTheme: toggleTheme, isDarkMode: isDarkMode),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Perangkat Tablet Khusus Operasional Kasir & Admin Toko',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500),
            ),
          ] else ...[
            // Tombol Masuk sebagai Owner
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0A1632),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.store_rounded, color: Color(0xFF22D3EE)),
                label: const Text('Masuk sebagai Owner', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => OwnerLoginScreen(toggleTheme: toggleTheme, isDarkMode: isDarkMode),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),

            // Tombol Masuk sebagai Staff / Admin
            SizedBox(
              width: double.infinity,
              height: 52,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: isDark ? const Color(0xFF22D3EE) : const Color(0xFF0A1632),
                  side: BorderSide(
                    color: isDark ? const Color(0xFF22D3EE) : const Color(0xFF0A1632),
                    width: 1.5,
                  ),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.badge_rounded),
                label: Text(
                  isOwnerMobileApp ? 'Masuk sebagai Admin (Stok)' : 'Masuk sebagai Staff',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => StaffLoginScreen(toggleTheme: toggleTheme, isDarkMode: isDarkMode),
                    ),
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: 20),
          Text(
            isPosTabletApp
                ? 'v$kAppVersion • Tablet POS Edition'
                : isOwnerMobileApp
                    ? (kIsWeb ? 'v$kAppVersion • Web Portal Owner & Admin' : 'v$kAppVersion • Owner & Admin Mobile')
                    : 'v$kAppVersion • Web & Android POS',
            style: TextStyle(fontSize: 11, color: Colors.grey.shade500, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? [const Color(0xFF070D1D), const Color(0xFF0F2142), const Color(0xFF0A1632)]
                : [const Color(0xFFE0F2FE), const Color(0xFFF1F5F9), const Color(0xFFE0E7FF)],
          ),
        ),
        child: SafeArea(
          child: Stack(
            children: [
              Positioned(
                top: 12,
                right: 16,
                child: IconButton.filledTonal(
                  icon: Icon(isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded),
                  tooltip: 'Ganti Tema',
                  onPressed: toggleTheme,
                ),
              ),
              Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Container(
                    width: isWide ? 880 : 420,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF131D31) : Colors.white,
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(
                        color: isDark
                            ? const Color(0xFF22D3EE).withOpacity(0.18)
                            : Colors.indigo.withOpacity(0.1),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF0A1632).withOpacity(isDark ? 0.45 : 0.12),
                          blurRadius: 36,
                          offset: const Offset(0, 16),
                        ),
                      ],
                    ),
                    child: isWide
                        ? IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(flex: 11, child: heroPanel),
                                Expanded(flex: 9, child: Center(child: actionPanel)),
                              ],
                            ),
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(height: 210, width: double.infinity, child: heroPanel),
                              actionPanel,
                            ],
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


// ==========================================
// 2. HALAMAN LOGIN OWNER
// ==========================================
class OwnerLoginScreen extends StatefulWidget {
  final VoidCallback toggleTheme;
  final bool isDarkMode;
  const OwnerLoginScreen({Key? key, required this.toggleTheme, required this.isDarkMode}) : super(key: key);

  @override
  State<OwnerLoginScreen> createState() => _OwnerLoginScreenState();
}

class _OwnerLoginScreenState extends State<OwnerLoginScreen> {
  bool _isLoading = false;

  Future<void> _loginWithGoogle() async {
    setState(() => _isLoading = true);
    try {
      UserCredential userCredential;
      if (kIsWeb) {
        final googleProvider = GoogleAuthProvider();
        userCredential = await FirebaseAuth.instance.signInWithPopup(googleProvider);
      } else {
        final googleSignIn = GoogleSignIn();
        final googleUser = await googleSignIn.signIn();
        if (googleUser == null) {
          setState(() => _isLoading = false);
          return;
        }
        final googleAuth = await googleUser.authentication;
        final credential = GoogleAuthProvider.credential(
          accessToken: googleAuth.accessToken,
          idToken: googleAuth.idToken,
        );
        userCredential = await FirebaseAuth.instance.signInWithCredential(credential);
      }
      final user = userCredential.user;

      if (user != null) {
        final storeRef = FirebaseFirestore.instance.collection('stores').doc(user.uid);
        final storeDoc = await storeRef.get();
        if (!storeDoc.exists) {
          await storeRef.set({
            'ownerUid': user.uid,
            'ownerEmail': user.email,
            'storeName': 'Toko Saya',
            'address': '',
            'phone': '',
            'logoBase64': '',
            'logoUrl': '',
            'subscriptionStatus': 'active',
            'subscriptionPlan': 'Trial',
            'createdAt': FieldValue.serverTimestamp(),
          });
        } else {
          final d = storeDoc.data();
          if (d != null && (d['ownerUid'] ?? '').toString().isEmpty) {
            await storeRef.update({'ownerUid': user.uid});
          }
        }

        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('owner_uid', user.uid);

        if (mounted) {
          Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute(
              builder: (_) => OwnerDashboardShell(
                ownerId: user.uid,
                toggleTheme: widget.toggleTheme,
                isDarkMode: widget.isDarkMode,
              ),
            ),
            (route) => false,
          );
        }
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal login: $e'), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const AppBrandHeaderTitle(subtitle: 'Login Owner'),
      ),
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Container(
                  width: 400,
                  padding: const EdgeInsets.all(32),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF151F32) : Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: isDark ? const Color(0xFF26334D) : Colors.grey.shade200),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF06B6D4).withOpacity(0.25),
                              blurRadius: 14,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Image.asset('assets/images/logo.png', fit: BoxFit.cover),
                      ),
                      const SizedBox(height: 16),
                      const Text('Portal Owner Toko', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Text(
                        'Masuk dengan Akun Google untuk mengelola dashboard, histori, buku kas, barang, dan staff toko Anda.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: isDark ? Colors.grey.shade400 : Colors.grey.shade600, fontSize: 13),
                      ),
                      const SizedBox(height: 30),
                      _isLoading
                          ? const CircularProgressIndicator()
                          : SizedBox(
                              width: double.infinity,
                              height: 52,
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFFDC2626),
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                ),
                                icon: const Icon(Icons.g_mobiledata_rounded, size: 30),
                                label: const Text('Lanjutkan dengan Google', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                                onPressed: _loginWithGoogle,
                              ),
                            ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const AppBrandFooterBar(),
        ],
      ),
    );
  }
}

// ==========================================
// 3. HALAMAN LOGIN STAFF (3 KOLOM)
// ==========================================
class StaffLoginScreen extends StatefulWidget {
  final VoidCallback toggleTheme;
  final bool isDarkMode;
  const StaffLoginScreen({Key? key, required this.toggleTheme, required this.isDarkMode}) : super(key: key);

  @override
  State<StaffLoginScreen> createState() => _StaffLoginScreenState();
}

class _StaffLoginScreenState extends State<StaffLoginScreen> {
  final _storeNameCtrl = TextEditingController();
  final _userCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  bool _isLoading = false;
  bool _obscurePassword = true;
  String _debugLog = '';

  Future<void> _loginStaff() async {
    final storeName = _storeNameCtrl.text.trim();
    final username = _userCtrl.text.trim();
    final password = _passwordCtrl.text.trim();

    setState(() => _debugLog = 'Mencari toko: "$storeName"...\n');

    if (storeName.isEmpty || username.isEmpty || password.isEmpty) {
      setState(() => _debugLog += 'Gagal: Semua kolom wajib diisi!\n');
      return;
    }

    setState(() => _isLoading = true);

    try {
      final storesSnap = await FirebaseFirestore.instance.collection('stores').get();

      DocumentSnapshot? matchedStore;
      List<String> availableStoreNames = [];

      for (final doc in storesSnap.docs) {
        final data = doc.data();
        final sName = (data['storeName'] ?? '').toString().trim();
        availableStoreNames.add(sName);
        if (sName.toLowerCase() == storeName.toLowerCase()) {
          matchedStore = doc;
          break;
        }
      }

      if (matchedStore == null) {
        throw '❌ Toko "$storeName" tidak ditemukan!\nDaftar toko:\n${availableStoreNames.map((e) => '• "$e"').join('\n')}';
      }

      final ownerId = matchedStore.id;
      final matchedStoreData = matchedStore.data() as Map<String, dynamic>;
      final realStoreName = matchedStoreData['storeName'] ?? storeName;

      // CEK STATUS LANGGANAN TOKO
      if (isStoreSubscriptionBlocked(matchedStoreData)) {
        throw '⛔ Masa aktif langganan toko "$realStoreName" telah berakhir / dinonaktifkan.\nSilakan hubungi Owner untuk perpanjangan ke RYU Studio.';
      }

      // CEK LISENSI TABLET BUNDLING (Jika diaktifkan oleh Super Admin RYU Studio)
      final myDeviceId = await getOrCreateDeviceId();
      try {
        final licDoc = await FirebaseFirestore.instance.collection('app_config').doc('licensing').get();
        final requireAct = licDoc.exists && (licDoc.data()?['requireDeviceActivation'] == true);
        if (requireAct) {
          final devDoc = await FirebaseFirestore.instance.collection('licensed_devices').doc(myDeviceId).get();
          final isLicensed = devDoc.exists && (devDoc.data()?['active'] != false);
          if (!isLicensed) {
            if (mounted) {
              setState(() => _debugLog += '\n⛔ Perangkat belum teraktivasi lisensi RYU Studio!');
              await showDialog(
                context: context,
                builder: (c) => AlertDialog(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  title: const Row(
                    children: [
                      Icon(Icons.tablet_android_rounded, color: Colors.redAccent),
                      SizedBox(width: 8),
                      Expanded(child: Text('Perangkat Belum Teraktivasi', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
                    ],
                  ),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Perangkat ini belum terdaftar sebagai Tablet Bundling resmi RYU Studio.\nKirimkan ID Perangkat di bawah ini ke Admin RYU Studio untuk aktivasi:',
                        style: TextStyle(fontSize: 13, height: 1.4),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.indigo.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: SelectableText(
                                myDeviceId,
                                style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.bold, fontSize: 13),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.copy_rounded, size: 18),
                              tooltip: 'Salin ID',
                              onPressed: () {
                                Clipboard.setData(ClipboardData(text: myDeviceId));
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('ID Perangkat disalin!')),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  actions: [
                    ElevatedButton(onPressed: () => Navigator.pop(c), child: const Text('Tutup')),
                  ],
                ),
              );
            }
            return;
          }
        }
      } catch (_) {}

      setState(() => _debugLog += '✅ Toko ditemukan: "$realStoreName"\nMengecek staff...\n');

      final staffSnap = await FirebaseFirestore.instance
          .collection('stores')
          .doc(ownerId)
          .collection('staffs')
          .get();

      if (staffSnap.docs.isEmpty) {
        throw '❌ Toko "$realStoreName" belum memiliki staff terdaftar!';
      }

      DocumentSnapshot? matchedStaffDoc;
      bool usernameFound = false;
      List<String> existingUsernames = [];

      for (final doc in staffSnap.docs) {
        final d = doc.data();
        final u = (d['username'] ?? '').toString().trim();
        final p = (d['password'] ?? '').toString().trim();
        existingUsernames.add(u);

        if (u.toLowerCase() == username.toLowerCase()) {
          usernameFound = true;
          if (p == password) {
            matchedStaffDoc = doc;
            break;
          }
        }
      }

      if (!usernameFound) {
        throw '❌ Username "$username" tidak terdaftar!\nUsername terdaftar:\n${existingUsernames.map((e) => '• "$e"').join('\n')}';
      }

      if (matchedStaffDoc == null) {
        throw '❌ Password untuk username "$username" salah!';
      }

      final staffData = matchedStaffDoc.data() as Map<String, dynamic>;
      final role = (staffData['role'] ?? 'kasir').toString();
      final staffName = (staffData['name'] ?? username).toString();
      final staffDocId = matchedStaffDoc.id;

      // BLOKIR LOGIN KASIR DI APLIKASI HP OWNER & ADMIN / VERSI WEB
      if (isOwnerMobileApp && role.toLowerCase() == 'kasir') {
        throw '⛔ Akun Kasir hanya bisa login di Tablet SMART KASIR POS!\n${kIsWeb ? 'Versi Web' : 'Aplikasi HP'} ini khusus untuk Owner & Admin (Kelola Stok & Monitoring).';
      }

      // SINGLE-DEVICE LOCK (Khusus Admin & Kasir: 1 akun hanya bisa login di 1 perangkat)
      final activeDeviceId = (staffData['activeDeviceId'] ?? '').toString().trim();
      final activePlatform = (staffData['devicePlatform'] ?? 'Perangkat lain').toString();

      if (activeDeviceId.isNotEmpty && activeDeviceId != myDeviceId) {
        if (mounted) {
          setState(() => _debugLog += '\n⛔ Akun sedang aktif di perangkat lain ($activePlatform)!');
          await showDialog(
            context: context,
            builder: (c) => AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              title: const Row(
                children: [
                  Icon(Icons.phonelink_lock_rounded, color: Colors.redAccent),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Akun Sedang Aktif di Perangkat Lain',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                  ),
                ],
              ),
              content: Text(
                'Akun "$staffName" (${role.toUpperCase()}) saat ini sedang login di perangkat lain ($activePlatform).\n\n'
                '• Silakan Logout terlebih dahulu di perangkat sebelumnya, ATAU\n'
                '• Minta Owner klik tombol Reset Sesi di menu Staff untuk memutus perangkat lama.',
                style: const TextStyle(fontSize: 13.5, height: 1.4),
              ),
              actions: [
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0A1632),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () => Navigator.pop(c),
                  child: const Text('Mengerti'),
                ),
              ],
            ),
          );
        }
        return;
      }

      // Kunci perangkat ini & set status ONLINE
      try {
        await matchedStaffDoc.reference.update({
          'activeDeviceId': myDeviceId,
          'isOnline': true,
          'lastSeen': FieldValue.serverTimestamp(),
          'devicePlatform': kIsWeb ? 'Web' : 'Android',
        }).timeout(const Duration(seconds: 4));
      } catch (_) {}

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('staff_role', role);
      await prefs.setString('staff_owner_id', ownerId);
      await prefs.setString('staff_store_name', realStoreName);
      await prefs.setString('staff_name', staffName);
      await prefs.setString('staff_doc_id', staffDocId);

      if (!mounted) return;

      if (role.toLowerCase() == 'admin') {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(
            builder: (_) => AdminSingleMenuScreen(
              ownerId: ownerId,
              staffDocId: staffDocId,
              storeName: realStoreName,
              staffName: staffName,
              toggleTheme: widget.toggleTheme,
              isDarkMode: widget.isDarkMode,
            ),
          ),
          (route) => false,
        );
      } else {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(
            builder: (_) => KasirSingleMenuScreen(
              ownerId: ownerId,
              staffDocId: staffDocId,
              storeName: realStoreName,
              staffName: staffName,
              toggleTheme: widget.toggleTheme,
              isDarkMode: widget.isDarkMode,
            ),
          ),
          (route) => false,
        );
      }
    } catch (e) {
      setState(() => _debugLog += '\n$e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Colors.red, duration: const Duration(seconds: 4)),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const AppBrandHeaderTitle(subtitle: 'Login Staff'),
      ),
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Container(
                  width: 440,
                  padding: const EdgeInsets.all(32),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF151F32) : Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: isDark ? const Color(0xFF26334D) : Colors.grey.shade200),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF06B6D4).withOpacity(0.25),
                              blurRadius: 14,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Image.asset('assets/images/logo.png', fit: BoxFit.cover),
                      ),
                      const SizedBox(height: 16),
                      const Text('Portal Karyawan', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      Text('Masuk menggunakan Nama Toko, Username & Password', style: TextStyle(color: Colors.grey.shade500, fontSize: 13)),
                      const SizedBox(height: 28),
                      TextField(
                        controller: _storeNameCtrl,
                        decoration: const InputDecoration(labelText: 'Nama Toko', prefixIcon: Icon(Icons.storefront_rounded)),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _userCtrl,
                        decoration: const InputDecoration(labelText: 'Username', prefixIcon: Icon(Icons.person_rounded)),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _passwordCtrl,
                        obscureText: _obscurePassword,
                        decoration: InputDecoration(
                          labelText: 'Password',
                          prefixIcon: const Icon(Icons.lock_rounded),
                          suffixIcon: IconButton(
                            icon: Icon(_obscurePassword ? Icons.visibility_off : Icons.visibility),
                            onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                          ),
                        ),
                      ),
                      const SizedBox(height: 26),
                      _isLoading
                          ? const CircularProgressIndicator()
                          : SizedBox(
                              width: double.infinity,
                              height: 52,
                              child: ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF4F46E5),
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                ),
                                onPressed: _loginStaff,
                                child: const Text('Masuk Sekarang', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                              ),
                            ),
                      if (_debugLog.isNotEmpty) ...[
                        const SizedBox(height: 20),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: isDark ? Colors.black45 : Colors.grey.shade900,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Row(
                                children: [
                                  Icon(Icons.info_outline, color: Colors.amber, size: 16),
                                  SizedBox(width: 6),
                                  Text('Status Validasi:', style: TextStyle(color: Colors.amber, fontWeight: FontWeight.bold, fontSize: 12)),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(_debugLog, style: const TextStyle(color: Colors.white70, fontSize: 11, fontFamily: 'monospace')),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          const AppBrandFooterBar(),
        ],
      ),
    );
  }
}

// ==========================================
// 4. SHELL NAVIGASI OWNER (7 MENU LENGKAP)
// ==========================================
class OwnerDashboardShell extends StatefulWidget {
  final String ownerId;
  final VoidCallback toggleTheme;
  final bool isDarkMode;
  const OwnerDashboardShell({
    Key? key,
    required this.ownerId,
    required this.toggleTheme,
    required this.isDarkMode,
  }) : super(key: key);

  @override
  State<OwnerDashboardShell> createState() => _OwnerDashboardShellState();
}

class _OwnerDashboardShellState extends State<OwnerDashboardShell> {
  int _selectedIndex = 0;
  late String _activeStoreId;
  bool _isGlobalMode = false;
  StreamSubscription<QuerySnapshot>? _txSub;
  Timer? _ownerHeartbeatTimer;
  bool _txListenerInitialized = false;
  int _unreadTxCount = 0;
  Map<String, dynamic> _latestStoreData = {};

  bool get _isSuperAdmin =>
      (FirebaseAuth.instance.currentUser?.email ?? '').toLowerCase() == kSuperAdminEmail.toLowerCase();

  @override
  void initState() {
    super.initState();
    _activeStoreId = widget.ownerId;
    _ensureOwnerUidBackfill();
    _startTransactionNotificationListener();
    _startOwnerHeartbeat();
    QrisOwnerBridge.startForOwner(_activeStoreId);
    OwnerNotificationService.startListeningForOwner(ownerId: _activeStoreId);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      checkForAppUpdate(context);
      _promptBatteryExemptionIfNeeded();
      OwnerNotificationService.registerClickListener(_handleNotificationClick);
    });
  }

  void _startOwnerHeartbeat() {
    _ownerHeartbeatTimer?.cancel();
    _pushOwnerPresence();
    _ownerHeartbeatTimer = Timer.periodic(const Duration(seconds: 45), (_) {
      _pushOwnerPresence();
    });
  }

  Future<void> _pushOwnerPresence() async {
    try {
      final updateData = <String, dynamic>{
        'ownerOnline': true,
        'ownerLastSeen': FieldValue.serverTimestamp(),
      };
      if (!kIsWeb) {
        final enabled = await QrisOwnerBridge.isEnabled();
        final granted = await QrisOwnerBridge.isAndroidNotificationAccessGranted();
        updateData['qrisBridgeEnabled'] = enabled && granted;
      }
      await FirebaseFirestore.instance
          .collection('stores')
          .doc(_activeStoreId)
          .update(updateData);
    } catch (_) {}
  }

  Future<void> _setOwnerOffline() async {
    try {
      await FirebaseFirestore.instance.collection('stores').doc(_activeStoreId).update({
        'ownerOnline': false,
        'ownerLastSeen': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
  }

  Future<void> _handleNotificationClick(Map<String, String> payload) async {
    if (!mounted) return;
    final type = (payload['type'] ?? '').trim();
    final refId = (payload['refId'] ?? '').trim();
    final targetOwnerId = (payload['ownerId'] ?? '').trim().isNotEmpty
        ? payload['ownerId']!.trim()
        : _activeStoreId;
    final title = (payload['title'] ?? 'Notifikasi SMART KASIR').trim();
    final body = (payload['body'] ?? '').trim();

    if (type == 'sale' && refId.isNotEmpty) {
      try {
        final storeSnap = await FirebaseFirestore.instance
            .collection('stores')
            .doc(targetOwnerId)
            .get();
        final storeData = storeSnap.data() ?? _latestStoreData;
        final txSnap = await FirebaseFirestore.instance
            .collection('stores')
            .doc(targetOwnerId)
            .collection('transactions')
            .doc(refId)
            .get();

        if (txSnap.exists && mounted) {
          final d = txSnap.data()!;
          final total = (d['total'] ?? 0).toDouble();
          final cashier = (d['cashierName'] ?? 'Kasir').toString();
          final payMethod = (d['paymentMethod'] ?? 'Tunai').toString();
          final ts = d['createdAt'] as Timestamp?;
          final dt = ts?.toDate() ?? DateTime.now();
          final rawItems = (d['items'] as List<dynamic>? ?? [])
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();

          showReceiptDialog(
            context: context,
            storeName: (storeData['storeName'] ?? 'Toko Saya').toString(),
            storeAddress: (storeData['address'] ?? '').toString(),
            storePhone: (storeData['phone'] ?? '').toString(),
            logoBase64: (storeData['logoBase64'] ?? '').toString(),
            logoUrl: (storeData['logoUrl'] ?? '').toString(),
            cashierName: cashier,
            timestamp: dt,
            items: rawItems,
            total: total,
            cashReceived: (d['cashReceived'] as num?)?.toDouble(),
            changeAmount: (d['changeAmount'] as num?)?.toDouble(),
            transactionId: txSnap.id,
            paymentMethod: payMethod,
            showPrintButton: false,
          );
          return;
        }
      } catch (_) {}
    }

    if (type.startsWith('product_')) {
      _navigateTo(4); // Langsung buka tab Manajemen Barang
    }

    if (mounted && (title.isNotEmpty || body.isNotEmpty)) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              const Icon(Icons.notifications_active_rounded, color: Color(0xFF4F46E5)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title.isNotEmpty ? title : 'Info Aktivitas Toko',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
            ],
          ),
          content: Text(
            body.isNotEmpty ? body : 'Aktivitas baru tercatat di toko Anda.',
            style: const TextStyle(fontSize: 13.5, height: 1.45),
          ),
          actions: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF4F46E5),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK / Mengerti'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _promptBatteryExemptionIfNeeded() async {
    if (kIsWeb) return;
    try {
      final ignored = await OwnerNotificationService.isBatteryOptimizationIgnored();
      if (ignored) return;
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('smart_kasir_battery_prompted') == true) return;
      await prefs.setBool('smart_kasir_battery_prompted', true);
      if (!mounted) return;

      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.notifications_active_rounded, color: Color(0xFF4F46E5)),
              SizedBox(width: 8),
              Expanded(
                child: Text('Aktifkan Notifikasi Real-Time?', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              ),
            ],
          ),
          content: const Text(
            'Izinkan SMART KASIR berjalan tanpa batasan baterai agar notifikasi transaksi, perubahan harga, dan QRIS tetap masuk meski layar HP terkunci.',
            style: TextStyle(fontSize: 13, height: 1.4),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Nanti')),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              icon: const Icon(Icons.bolt_rounded, size: 18),
              label: const Text('Izinkan (1 Klik)'),
              onPressed: () {
                Navigator.pop(ctx);
                OwnerNotificationService.requestIgnoreBatteryOptimization();
              },
            ),
          ],
        ),
      );
    } catch (_) {}
  }

  Future<void> _ensureOwnerUidBackfill() async {
    try {
      final ref = FirebaseFirestore.instance.collection('stores').doc(widget.ownerId);
      final doc = await ref.get();
      if (doc.exists && (doc.data()?['ownerUid'] ?? '').toString().isEmpty) {
        await ref.update({'ownerUid': widget.ownerId});
      }
    } catch (_) {}
  }

  void _switchBranch(String storeId) {
    setState(() {
      _activeStoreId = storeId;
      _isGlobalMode = false;
      _selectedIndex = 0;
      _unreadTxCount = 0;
    });
    _txSub?.cancel();
    _txListenerInitialized = false;
    _startTransactionNotificationListener();
    _startOwnerHeartbeat();
    QrisOwnerBridge.startForOwner(_activeStoreId);
    OwnerNotificationService.startListeningForOwner(ownerId: _activeStoreId);
  }

  void _showAddBranchDialog() {
    final nameCtrl = TextEditingController();
    final addrCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (c) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.add_business_rounded, color: Color(0xFF0891B2)),
            SizedBox(width: 8),
            Expanded(child: Text('Tambah Toko / Cabang Baru', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17))),
          ],
        ),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Nama Toko / Cabang',
                  hintText: 'Contoh: Toko Riyo Cabang 2',
                  prefixIcon: Icon(Icons.storefront_rounded),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: addrCtrl,
                decoration: const InputDecoration(
                  labelText: 'Alamat Cabang (Opsional)',
                  prefixIcon: Icon(Icons.location_on_outlined),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'No HP / WA Cabang (Opsional)',
                  prefixIcon: Icon(Icons.phone_outlined),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0891B2),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            icon: const Icon(Icons.check_rounded, size: 18),
            label: const Text('Buat Cabang'),
            onPressed: () async {
              final bName = nameCtrl.text.trim();
              if (bName.isEmpty) return;
              final newRef = await FirebaseFirestore.instance.collection('stores').add({
                'ownerUid': widget.ownerId,
                'ownerEmail': FirebaseAuth.instance.currentUser?.email ?? '',
                'storeName': bName,
                'address': addrCtrl.text.trim(),
                'phone': phoneCtrl.text.trim(),
                'logoBase64': '',
                'logoUrl': '',
                'isBranch': true,
                'subscriptionStatus': 'active',
                'subscriptionPlan': 'Enterprise',
                'createdAt': FieldValue.serverTimestamp(),
              });
              if (c.mounted) Navigator.pop(c);
              _switchBranch(newRef.id);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Cabang "$bName" berhasil dibuat!'),
                    backgroundColor: const Color(0xFF10B981),
                  ),
                );
              }
            },
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _ownerHeartbeatTimer?.cancel();
    _setOwnerOffline();
    _txSub?.cancel();
    QrisOwnerBridge.stop();
    super.dispose();
  }

  void _startTransactionNotificationListener() {
    _txSub = FirebaseFirestore.instance
        .collection('stores')
        .doc(_activeStoreId)
        .collection('transactions')
        .orderBy('createdAt', descending: true)
        .limit(10)
        .snapshots()
        .listen((snap) {
      if (!_txListenerInitialized) {
        _txListenerInitialized = true;
        return;
      }
      for (final change in snap.docChanges) {
        if (change.type == DocumentChangeType.added) {
          final doc = change.doc;
          final d = doc.data();
          if (d == null) continue;
          final total = (d['total'] ?? 0).toDouble();
          final cashier = (d['cashierName'] ?? 'Kasir').toString();
          final payMethod = (d['paymentMethod'] ?? 'Tunai').toString();
          final rawItems = (d['items'] as List<dynamic>? ?? [])
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();

          if (mounted) {
            setState(() => _unreadTxCount++);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                behavior: SnackBarBehavior.floating,
                backgroundColor: const Color(0xFF0F172A),
                duration: const Duration(seconds: 5),
                content: Row(
                  children: [
                    const Icon(Icons.notifications_active_rounded, color: Color(0xFF10B981), size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Transaksi Baru • ${formatRupiah(total)} ($payMethod)',
                            style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
                          ),
                          Text(
                            'Kasir: $cashier (${rawItems.length} item)',
                            style: const TextStyle(fontSize: 12, color: Colors.white70),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }
        }
      }
    });
  }

  void _openNotificationsSheet({
    required String storeName,
    required String storeAddress,
    required String storePhone,
    required String logoBase64,
    required String logoUrl,
  }) {
    setState(() => _unreadTxCount = 0);
    final storeRef = FirebaseFirestore.instance.collection('stores').doc(widget.ownerId);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.65,
        maxChildSize: 0.9,
        minChildSize: 0.4,
        builder: (_, scrollCtrl) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.notifications_rounded, color: Color(0xFF4F46E5)),
                      SizedBox(width: 8),
                      Text('Notifikasi Owner', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    ],
                  ),
                  IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(ctx)),
                ],
              ),
              const Divider(),
              Expanded(
                child: ListView(
                  controller: scrollCtrl,
                  children: [
                    // 1. Peringatan Barang Menggantung
                    StreamBuilder<QuerySnapshot>(
                      stream: storeRef.collection('products').where('pendingReview', isEqualTo: true).snapshots(),
                      builder: (context, pSnap) {
                        final pending = pSnap.data?.docs ?? [];
                        if (pending.isEmpty) return const SizedBox.shrink();
                        return Container(
                          margin: const EdgeInsets.only(bottom: 14),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.amber.withOpacity(0.14),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: Colors.amber.withOpacity(0.5)),
                          ),
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.warning_amber_rounded, color: Color(0xFFD97706), size: 28),
                            title: Text(
                              '${pending.length} Barang Menggantung dari Kasir',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFFD97706)),
                            ),
                            subtitle: const Text('Harga beli & stok belum diisi. Ketuk untuk melengkapi.'),
                            trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 16),
                            onTap: () {
                              Navigator.pop(ctx);
                              _navigateTo(4); // Tab Barang
                            },
                          ),
                        );
                      },
                    ),

                    const Text('Transaksi Terbaru', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.grey)),
                    const SizedBox(height: 8),
                    StreamBuilder<QuerySnapshot>(
                      stream: storeRef.collection('transactions').orderBy('createdAt', descending: true).limit(15).snapshots(),
                      builder: (context, txSnap) {
                        if (!txSnap.hasData) return const Center(child: CircularProgressIndicator());
                        final docs = txSnap.data!.docs;
                        if (docs.isEmpty) {
                          return const Padding(
                            padding: EdgeInsets.all(24),
                            child: Center(child: Text('Belum ada notifikasi transaksi.')),
                          );
                        }
                        return Column(
                          children: docs.map((doc) {
                            final d = doc.data() as Map<String, dynamic>;
                            final total = (d['total'] ?? 0).toDouble();
                            final cashier = (d['cashierName'] ?? 'Owner').toString();
                            final payMethod = (d['paymentMethod'] ?? 'Tunai').toString();
                            final ts = d['createdAt'] as Timestamp?;
                            final dt = ts?.toDate() ?? DateTime.now();
                            final rawItems = (d['items'] as List<dynamic>? ?? [])
                                .map((e) => Map<String, dynamic>.from(e as Map))
                                .toList();

                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: CircleAvatar(
                                backgroundColor: const Color(0xFF10B981).withOpacity(0.14),
                                child: const Icon(Icons.receipt_long_rounded, color: Color(0xFF10B981), size: 20),
                              ),
                              title: Text('Transaksi ${formatRupiah(total)} ($payMethod)', style: const TextStyle(fontWeight: FontWeight.bold)),
                              subtitle: Text('Kasir: $cashier • ${rawItems.length} item • ${formatTanggalPendek(dt)} ${formatJam(dt)}'),
                              trailing: const Text('Detail →', style: TextStyle(color: Color(0xFF4F46E5), fontWeight: FontWeight.bold, fontSize: 12)),
                              onTap: () {
                                Navigator.pop(ctx);
                                showReceiptDialog(
                                  context: context,
                                  storeName: storeName,
                                  storeAddress: storeAddress,
                                  storePhone: storePhone,
                                  logoBase64: logoBase64,
                                  logoUrl: logoUrl,
                                  cashierName: cashier,
                                  timestamp: dt,
                                  items: rawItems,
                                  total: total,
                                  cashReceived: (d['cashReceived'] as num?)?.toDouble(),
                                  changeAmount: (d['changeAmount'] as num?)?.toDouble(),
                                  transactionId: doc.id,
                                  paymentMethod: payMethod,
                                  showPrintButton: false,
                                );
                              },
                            );
                          }).toList(),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _navigateTo(int index) {
    final safeIdx = (isOwnerMobileApp && index == 1) ? 0 : index;
    setState(() => _selectedIndex = safeIdx);
  }

  static const _menuTitles = [
    'Dashboard',
    'Kasir',
    'Histori',
    'Buku Kas',
    'Barang',
    'Staff',
    'Setting',
    'Log',
  ];

  static const _menuIcons = [
    Icons.dashboard_rounded,
    Icons.point_of_sale_rounded,
    Icons.receipt_long_rounded,
    Icons.account_balance_wallet_rounded,
    Icons.inventory_2_rounded,
    Icons.badge_rounded,
    Icons.settings_rounded,
    Icons.history_edu_rounded,
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isMobile = MediaQuery.of(context).size.width < 860;

    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('stores')
          .where('ownerUid', isEqualTo: widget.ownerId)
          .snapshots(),
      builder: (context, branchesSnap) {
        final branchDocs = branchesSnap.data?.docs ?? [];

        return StreamBuilder<DocumentSnapshot>(
          stream: FirebaseFirestore.instance.collection('stores').doc(_activeStoreId).snapshots(),
          builder: (context, storeSnap) {
            final storeData = storeSnap.hasData && storeSnap.data!.exists
                ? (storeSnap.data!.data() as Map<String, dynamic>)
                : <String, dynamic>{};
            _latestStoreData = storeData;
            final storeName = (storeData['storeName'] ?? 'Toko Saya').toString();
            final storeAddress = (storeData['address'] ?? '').toString();
            final storePhone = (storeData['phone'] ?? '').toString();
            final logoBase64 = (storeData['logoBase64'] ?? '').toString();
            final logoUrl = (storeData['logoUrl'] ?? '').toString();
            final qrisPayload = (storeData['qrisPayload'] ?? '').toString();

            // CEK LANGGANAN TOKO (Super Admin tidak pernah dikunci)
            if (storeSnap.hasData && isStoreSubscriptionBlocked(storeData, isSuperAdmin: _isSuperAdmin)) {
              return Scaffold(
                appBar: AppBar(
                  title: StoreHeaderTitle(
                    storeName: storeName,
                    logoBase64: logoBase64,
                    logoUrl: logoUrl,
                    roleLabel: 'NONAKTIF',
                    roleColor: Colors.redAccent,
                    subtitle: 'Langganan Berakhir',
                  ),
                  actions: [
                    IconButton(
                      icon: const Icon(Icons.logout_rounded, color: Colors.redAccent),
                      onPressed: () async {
                        final prefs = await SharedPreferences.getInstance();
                        await prefs.remove('owner_uid');
                        await OwnerNotificationService.stopListening();
                        await FirebaseAuth.instance.signOut();
                        if (mounted) {
                          Navigator.pushAndRemoveUntil(
                            context,
                            MaterialPageRoute(
                              builder: (_) => LoginSelectionScreen(
                                toggleTheme: widget.toggleTheme,
                                isDarkMode: widget.isDarkMode,
                              ),
                            ),
                            (route) => false,
                          );
                        }
                      },
                    ),
                  ],
                ),
                body: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.lock_clock_rounded, size: 56, color: Colors.redAccent),
                              const SizedBox(height: 16),
                              const Text(
                                'Masa Aktif Langganan Berakhir',
                                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Akses untuk toko "$storeName" sedang dinonaktifkan sementara. Tenang, seluruh data barang, stok, dan keuangan Anda 100% aman.\n\nHubungi Admin RYU Studio untuk perpanjangan langganan.',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 13.5, color: Colors.grey.shade600, height: 1.45),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }

            final screens = [
              OwnerDashboardHomeView(
                key: ValueKey('dash_$_activeStoreId'),
                ownerId: _activeStoreId,
                storeName: storeName,
                storeAddress: storeAddress,
                storePhone: storePhone,
                logoBase64: logoBase64,
                logoUrl: logoUrl,
                onNavigate: _navigateTo,
              ),
              CashierView(
                key: ValueKey('kasir_$_activeStoreId'),
                ownerId: _activeStoreId,
                storeName: storeName,
                storeAddress: storeAddress,
                storePhone: storePhone,
                logoBase64: logoBase64,
                logoUrl: logoUrl,
                qrisPayload: qrisPayload,
                cashierName: 'Owner',
              ),
              TransactionHistoryView(
                key: ValueKey('hist_$_activeStoreId'),
                ownerId: _activeStoreId,
                storeName: storeName,
                storeAddress: storeAddress,
                storePhone: storePhone,
                logoBase64: logoBase64,
                logoUrl: logoUrl,
              ),
              CashbookView(key: ValueKey('cash_$_activeStoreId'), ownerId: _activeStoreId),
              ProductManagementView(key: ValueKey('prod_$_activeStoreId'), ownerId: _activeStoreId, actorName: 'Owner'),
              StaffManagementView(key: ValueKey('staff_$_activeStoreId'), ownerId: _activeStoreId),
              StoreProfileView(key: ValueKey('prof_$_activeStoreId'), ownerId: _activeStoreId),
              ActivityLogView(key: ValueKey('log_$_activeStoreId'), ownerId: _activeStoreId),
            ];

            final safeSelectedIndex = (isOwnerMobileApp && _selectedIndex == 1) ? 0 : _selectedIndex;
            final visibleMenuIndices = isOwnerMobileApp ? const [0, 2, 3, 4, 5, 7, 6] : const [0, 1, 2, 3, 4, 5, 7, 6];
            final bottomNavIndices = isOwnerMobileApp ? const [0, 2, 3, 4, 6] : const [0, 1, 2, 3, 4];
            final bottomNavPos = bottomNavIndices.indexOf(safeSelectedIndex);
            final railPos = visibleMenuIndices.indexOf(safeSelectedIndex);

            final activeBody = _isGlobalMode
                ? GlobalBranchDashboardView(
                    ownerUid: widget.ownerId,
                    branches: branchDocs,
                    onSelectBranch: _switchBranch,
                    onAddBranch: _showAddBranchDialog,
                  )
                : screens[safeSelectedIndex];

            return Scaffold(
              appBar: AppBar(
                title: StoreHeaderTitle(
                  storeName: _isGlobalMode ? 'Semua Cabang (Global)' : storeName,
                  logoBase64: _isGlobalMode ? '' : logoBase64,
                  logoUrl: _isGlobalMode ? '' : logoUrl,
                  roleLabel: _isGlobalMode ? 'GLOBAL' : 'OWNER',
                  roleColor: _isGlobalMode ? const Color(0xFF0891B2) : const Color(0xFF4F46E5),
                  subtitle: _isGlobalMode
                      ? '${branchDocs.length} Toko / Cabang'
                      : _menuTitles[safeSelectedIndex],
                ),
                actions: [
                  // PEMILIH CABANG / MULTI-TOKO
                  PopupMenuButton<String>(
                    tooltip: 'Ganti Cabang / Pantauan Global',
                    icon: const Icon(Icons.store_mall_directory_rounded, color: Color(0xFF0891B2)),
                    onSelected: (val) {
                      if (val == '__global__') {
                        setState(() => _isGlobalMode = true);
                      } else if (val == '__add_branch__') {
                        _showAddBranchDialog();
                      } else {
                        _switchBranch(val);
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: '__global__',
                        child: Row(
                          children: [
                            Icon(Icons.public_rounded, size: 18, color: _isGlobalMode ? const Color(0xFF0891B2) : null),
                            const SizedBox(width: 8),
                            Text(
                              'Semua Cabang (Global)',
                              style: TextStyle(fontWeight: _isGlobalMode ? FontWeight.bold : FontWeight.normal),
                            ),
                          ],
                        ),
                      ),
                      const PopupMenuDivider(),
                      ...branchDocs.map((bDoc) {
                        final bd = bDoc.data() as Map<String, dynamic>;
                        final bName = (bd['storeName'] ?? 'Toko').toString();
                        final isCurrent = !_isGlobalMode && bDoc.id == _activeStoreId;
                        return PopupMenuItem(
                          value: bDoc.id,
                          child: Row(
                            children: [
                              Icon(
                                isCurrent ? Icons.check_circle_rounded : Icons.storefront_rounded,
                                size: 18,
                                color: isCurrent ? const Color(0xFF10B981) : null,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  bName,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontWeight: isCurrent ? FontWeight.bold : FontWeight.normal),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                      const PopupMenuDivider(),
                      const PopupMenuItem(
                        value: '__add_branch__',
                        child: Row(
                          children: [
                            Icon(Icons.add_business_rounded, size: 18, color: Color(0xFF4F46E5)),
                            SizedBox(width: 8),
                            Text('Tambah Cabang Baru', style: TextStyle(color: Color(0xFF4F46E5), fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ),
                    ],
                  ),

                  // TOMBOL SUPER ADMIN RYU STUDIO (KHUSUS EMAIL PEMILIK APLIKASI)
                  if (_isSuperAdmin)
                    IconButton(
                      tooltip: 'Panel Super Admin RYU Studio',
                      icon: const Icon(Icons.workspace_premium_rounded, color: Color(0xFFF59E0B)),
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const SuperAdminPanelView()),
                        );
                      },
                    ),

                  // Lonceng Notifikasi Real-Time + Badge Barang Menggantung
                  StreamBuilder<QuerySnapshot>(
                    stream: FirebaseFirestore.instance
                        .collection('stores')
                        .doc(_activeStoreId)
                        .collection('products')
                        .where('pendingReview', isEqualTo: true)
                        .snapshots(),
                    builder: (context, pSnap) {
                      final pendingCount = pSnap.data?.docs.length ?? 0;
                      final totalBadge = _unreadTxCount + pendingCount;
                      return IconButton(
                        tooltip: 'Notifikasi Transaksi & Barang Menggantung',
                        onPressed: () => _openNotificationsSheet(
                          storeName: storeName,
                          storeAddress: storeAddress,
                          storePhone: storePhone,
                          logoBase64: logoBase64,
                          logoUrl: logoUrl,
                        ),
                        icon: Badge(
                          isLabelVisible: totalBadge > 0,
                          label: Text('$totalBadge'),
                          child: const Icon(Icons.notifications_rounded),
                        ),
                      );
                    },
                  ),
                  IconButton(
                    icon: Icon(isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded),
                    tooltip: 'Ganti Tema',
                    onPressed: widget.toggleTheme,
                  ),
                  IconButton(
                    icon: const Icon(Icons.logout_rounded, color: Colors.redAccent),
                    tooltip: 'Logout',
                    onPressed: () async {
                      final prefs = await SharedPreferences.getInstance();
                      await prefs.remove('owner_uid');
                      await OwnerNotificationService.stopListening();
                      await FirebaseAuth.instance.signOut();
                      if (!kIsWeb) {
                        try {
                          await GoogleSignIn().signOut();
                        } catch (_) {}
                      }
                      if (mounted) {
                        Navigator.pushAndRemoveUntil(
                          context,
                          MaterialPageRoute(
                            builder: (_) => LoginSelectionScreen(
                              toggleTheme: widget.toggleTheme,
                              isDarkMode: widget.isDarkMode,
                            ),
                          ),
                          (route) => false,
                        );
                      }
                    },
                  ),
                  const SizedBox(width: 8),
                ],
              ),
              drawer: isMobile
                  ? Drawer(
                      child: SafeArea(
                        child: Column(
                          children: [
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(20),
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(colors: [Color(0xFF0A1632), Color(0xFF0891B2)]),
                              ),
                              child: Row(
                                children: [
                                  StoreLogoWidget(
                                    logoBase64: logoBase64,
                                    logoUrl: logoUrl,
                                    size: 48,
                                    borderRadius: 12,
                                    fallbackBgColor: Colors.white.withOpacity(0.18),
                                    fallbackIconColor: Colors.white,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(storeName, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900)),
                                        const Text('OWNER MENU', style: TextStyle(color: Colors.white70, fontSize: 11.5, fontWeight: FontWeight.w600)),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: ListView.builder(
                                itemCount: visibleMenuIndices.length,
                                itemBuilder: (context, pos) {
                                  final idx = visibleMenuIndices[pos];
                                  final selected = !_isGlobalMode && safeSelectedIndex == idx;
                                  return ListTile(
                                    leading: Icon(_menuIcons[idx], color: selected ? const Color(0xFF4F46E5) : null),
                                    title: Text(
                                      _menuTitles[idx],
                                      style: TextStyle(
                                        fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                                        color: selected ? const Color(0xFF4F46E5) : null,
                                      ),
                                    ),
                                    selected: selected,
                                    onTap: () {
                                      Navigator.pop(context);
                                      setState(() => _isGlobalMode = false);
                                      _navigateTo(idx);
                                    },
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : null,
              bottomNavigationBar: isMobile
                  ? NavigationBar(
                      selectedIndex: bottomNavPos >= 0 ? bottomNavPos : 0,
                      onDestinationSelected: (pos) {
                        setState(() => _isGlobalMode = false);
                        _navigateTo(bottomNavIndices[pos]);
                      },
                      destinations: bottomNavIndices
                          .map(
                            (idx) => NavigationDestination(
                              icon: Icon(_menuIcons[idx]),
                              label: _menuTitles[idx],
                            ),
                          )
                          .toList(),
                    )
                  : null,
              body: Row(
                children: [
                  if (!isMobile)
                    Container(
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF151F32) : Colors.white,
                        border: Border(
                          right: BorderSide(color: isDark ? const Color(0xFF1E293B) : Colors.grey.shade200),
                        ),
                      ),
                      child: SingleChildScrollView(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(minHeight: MediaQuery.of(context).size.height - 64),
                          child: IntrinsicHeight(
                            child: NavigationRail(
                              backgroundColor: Colors.transparent,
                              selectedIndex: railPos >= 0 ? railPos : 0,
                              onDestinationSelected: (pos) {
                                setState(() => _isGlobalMode = false);
                                _navigateTo(visibleMenuIndices[pos]);
                              },
                              labelType: NavigationRailLabelType.all,
                              minWidth: 86,
                              indicatorColor: const Color(0xFF4F46E5).withOpacity(0.14),
                              selectedIconTheme: const IconThemeData(color: Color(0xFF4F46E5)),
                              selectedLabelTextStyle: const TextStyle(color: Color(0xFF4F46E5), fontWeight: FontWeight.bold, fontSize: 12),
                              destinations: visibleMenuIndices
                                  .map(
                                    (idx) => NavigationRailDestination(
                                      icon: Icon(_menuIcons[idx]),
                                      label: Text(_menuTitles[idx]),
                                    ),
                                  )
                                  .toList(),
                            ),
                          ),
                        ),
                      ),
                    ),
                  Expanded(
                    child: Column(
                      children: [
                        Expanded(child: activeBody),
                        const AppBrandFooterBar(),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

// ==========================================
// WRAPPER SESI STAFF (HEARTBEAT ONLINE + LOCK 1 PERANGKAT)
// ==========================================
class StaffSessionWrapper extends StatefulWidget {
  final String ownerId;
  final String staffDocId;
  final VoidCallback toggleTheme;
  final bool isDarkMode;
  final Widget Function(Future<void> Function() onLogout) builder;

  const StaffSessionWrapper({
    Key? key,
    required this.ownerId,
    required this.staffDocId,
    required this.toggleTheme,
    required this.isDarkMode,
    required this.builder,
  }) : super(key: key);

  @override
  State<StaffSessionWrapper> createState() => _StaffSessionWrapperState();
}

class _StaffSessionWrapperState extends State<StaffSessionWrapper> with WidgetsBindingObserver {
  Timer? _heartbeatTimer;
  StreamSubscription<DocumentSnapshot>? _sessionSub;
  String? _myDeviceId;
  bool _isLoggingOut = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initSession();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      checkForAppUpdate(context);
    });
  }

  Future<void> _initSession() async {
    _myDeviceId = await getOrCreateDeviceId();
    if (widget.staffDocId.isEmpty) return;

    await _sendHeartbeat(isOnline: true);

    // Kirim heartbeat tiap 30 detik agar Owner tahu staff masih ONLINE
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      _sendHeartbeat(isOnline: true);
    });

    // Pantau jika Owner klik Reset Sesi (Paksa Logout)
    _sessionSub = FirebaseFirestore.instance
        .collection('stores')
        .doc(widget.ownerId)
        .collection('staffs')
        .doc(widget.staffDocId)
        .snapshots()
        .listen((doc) async {
      if (_isLoggingOut || !mounted) return;
      if (!doc.exists) {
        await _forceLogout('Akun staff Anda telah dihapus oleh Owner.');
        return;
      }
      final data = doc.data();
      if (data == null) return;
      final activeDev = (data['activeDeviceId'] ?? '').toString().trim();
      if (_myDeviceId != null && (activeDev.isEmpty || activeDev != _myDeviceId)) {
        await _forceLogout('Sesi Anda telah di-reset oleh Owner atau dialihkan ke perangkat lain.');
      }
    });
  }

  Future<void> _sendHeartbeat({required bool isOnline}) async {
    if (widget.staffDocId.isEmpty || _isLoggingOut) return;
    try {
      await FirebaseFirestore.instance
          .collection('stores')
          .doc(widget.ownerId)
          .collection('staffs')
          .doc(widget.staffDocId)
          .update({
        'isOnline': isOnline,
        'lastSeen': FieldValue.serverTimestamp(),
        'devicePlatform': kIsWeb ? 'Web' : 'Android',
      }).timeout(const Duration(seconds: 3));
    } catch (_) {
      // Abaikan jika sedang offline — akan otomatis sinkron saat online lagi
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _sendHeartbeat(isOnline: true);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.inactive) {
      _sendHeartbeat(isOnline: false);
    }
  }

  Future<void> _forceLogout(String reason) async {
    if (_isLoggingOut) return;
    _isLoggingOut = true;
    _heartbeatTimer?.cancel();
    _sessionSub?.cancel();

    final prefs = await SharedPreferences.getInstance();
    final savedDeviceId = prefs.getString('smart_kasir_device_id');
    await prefs.clear();
    if (savedDeviceId != null) {
      await prefs.setString('smart_kasir_device_id', savedDeviceId);
    }

    if (mounted) {
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(
          builder: (_) => LoginSelectionScreen(
            toggleTheme: widget.toggleTheme,
            isDarkMode: widget.isDarkMode,
          ),
        ),
        (route) => false,
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(reason),
          backgroundColor: Colors.redAccent,
          duration: const Duration(seconds: 5),
        ),
      );
    }
  }

  Future<void> _handleManualLogout() async {
    if (_isLoggingOut) return;
    _isLoggingOut = true;
    _heartbeatTimer?.cancel();
    _sessionSub?.cancel();

    if (widget.staffDocId.isNotEmpty) {
      try {
        await FirebaseFirestore.instance
            .collection('stores')
            .doc(widget.ownerId)
            .collection('staffs')
            .doc(widget.staffDocId)
            .update({
          'activeDeviceId': '',
          'isOnline': false,
          'lastSeen': FieldValue.serverTimestamp(),
        }).timeout(const Duration(seconds: 2));
      } catch (_) {}
    }

    final prefs = await SharedPreferences.getInstance();
    final savedDeviceId = prefs.getString('smart_kasir_device_id');
    await prefs.clear();
    if (savedDeviceId != null) {
      await prefs.setString('smart_kasir_device_id', savedDeviceId);
    }

    if (mounted) {
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(
          builder: (_) => LoginSelectionScreen(
            toggleTheme: widget.toggleTheme,
            isDarkMode: widget.isDarkMode,
          ),
        ),
        (route) => false,
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _heartbeatTimer?.cancel();
    _sessionSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.builder(_handleManualLogout);
  }
}

// ==========================================
// 5. ROLE STAFF ADMIN (HANYA MENU BARANG)
// ==========================================
class AdminSingleMenuScreen extends StatelessWidget {
  final String ownerId;
  final String staffDocId;
  final String storeName;
  final String staffName;
  final VoidCallback toggleTheme;
  final bool isDarkMode;

  const AdminSingleMenuScreen({
    Key? key,
    required this.ownerId,
    this.staffDocId = '',
    required this.storeName,
    required this.staffName,
    required this.toggleTheme,
    required this.isDarkMode,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return StaffSessionWrapper(
      ownerId: ownerId,
      staffDocId: staffDocId,
      toggleTheme: toggleTheme,
      isDarkMode: isDarkMode,
      builder: (onLogout) => StreamBuilder<DocumentSnapshot>(
        stream: FirebaseFirestore.instance.collection('stores').doc(ownerId).snapshots(),
        builder: (context, storeSnap) {
          final storeData = storeSnap.hasData && storeSnap.data!.exists
              ? (storeSnap.data!.data() as Map<String, dynamic>)
              : <String, dynamic>{};
          final liveStoreName = (storeData['storeName'] ?? storeName).toString();
          final logoBase64 = (storeData['logoBase64'] ?? '').toString();
          final logoUrl = (storeData['logoUrl'] ?? '').toString();

          return Scaffold(
            appBar: AppBar(
              title: StoreHeaderTitle(
                storeName: liveStoreName,
                logoBase64: logoBase64,
                logoUrl: logoUrl,
                roleLabel: 'ADMIN',
                roleColor: const Color(0xFF4F46E5),
                subtitle: 'Staff: $staffName • Manajemen Barang',
              ),
              actions: [
                IconButton(
                  icon: Icon(isDarkMode ? Icons.light_mode_rounded : Icons.dark_mode_rounded),
                  onPressed: toggleTheme,
                ),
                IconButton(
                  icon: const Icon(Icons.logout_rounded, color: Colors.redAccent),
                  tooltip: 'Logout',
                  onPressed: onLogout,
                ),
                const SizedBox(width: 8),
              ],
            ),
            body: Column(
              children: [
                Expanded(child: ProductManagementView(ownerId: ownerId, actorName: 'Admin $staffName')),
                const AppBrandFooterBar(),
              ],
            ),
          );
        },
      ),
    );
  }
}

// ==========================================
// 6. ROLE STAFF KASIR (HANYA MENU KASIR)
// ==========================================
class KasirSingleMenuScreen extends StatefulWidget {
  final String ownerId;
  final String staffDocId;
  final String storeName;
  final String staffName;
  final VoidCallback toggleTheme;
  final bool isDarkMode;

  const KasirSingleMenuScreen({
    Key? key,
    required this.ownerId,
    this.staffDocId = '',
    required this.storeName,
    required this.staffName,
    required this.toggleTheme,
    required this.isDarkMode,
  }) : super(key: key);

  @override
  State<KasirSingleMenuScreen> createState() => _KasirSingleMenuScreenState();
}

class _KasirSingleMenuScreenState extends State<KasirSingleMenuScreen> {
  Timer? _tickTimer;

  @override
  void initState() {
    super.initState();
    _tickTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    super.dispose();
  }

  Widget _buildStatusPills(BuildContext context, Map<String, dynamic> storeData, String liveStoreName) {
    final liveQris = (storeData['qrisPayload'] ?? '').toString().trim();
    final qrisBridgeActive = storeData['qrisBridgeEnabled'] == true;
    final hasQris = liveQris.isNotEmpty;
    final qrisAutoReady = hasQris && qrisBridgeActive;

    final ownerOnlineFlag = storeData['ownerOnline'] == true;
    final ownerLastSeenTs = storeData['ownerLastSeen'] as Timestamp?;
    final ownerIsOnline = ownerOnlineFlag &&
        ownerLastSeenTs != null &&
        DateTime.now().difference(ownerLastSeenTs.toDate()).inSeconds <= 180;

    final Color qrisColor = qrisAutoReady
        ? const Color(0xFF10B981)
        : hasQris
            ? const Color(0xFFF59E0B)
            : const Color(0xFF64748B);
    final String qrisLabel = qrisAutoReady
        ? 'QRIS Otomatis: Siap'
        : hasQris
            ? 'QRIS: Manual'
            : 'QRIS: Belum Diatur';

    final Color ownerColor = ownerIsOnline ? const Color(0xFF10B981) : const Color(0xFFEF4444);
    final String ownerLabel = ownerIsOnline ? 'Owner: Online' : 'Owner: Offline';

    Widget buildChip({
      required Color color,
      required Widget leading,
      required String label,
      VoidCallback? onTap,
    }) {
      final box = Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
        decoration: BoxDecoration(
          color: color.withOpacity(0.12),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withOpacity(0.42)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            leading,
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ],
        ),
      );
      if (onTap == null) return box;
      return InkWell(borderRadius: BorderRadius.circular(20), onTap: onTap, child: box);
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 1. QRIS Otomatis
        buildChip(
          color: qrisColor,
          leading: Icon(qrisAutoReady ? Icons.qr_code_2_rounded : Icons.qr_code_rounded, size: 13.5, color: qrisColor),
          label: qrisLabel,
        ),
        const SizedBox(width: 6),
        // 2. Owner Online / Offline
        buildChip(
          color: ownerColor,
          leading: Container(
            width: 7.5,
            height: 7.5,
            decoration: BoxDecoration(color: ownerColor, shape: BoxShape.circle),
          ),
          label: ownerLabel,
        ),
        const SizedBox(width: 6),
        // 3. Printer Thermal (Klik untuk hubungkan / atur printer)
        ValueListenableBuilder<int>(
          valueListenable: ThermalPrinterService.statusNotifier,
          builder: (_, __, ___) {
            final connected = ThermalPrinterService.isConnected;
            final pColor = connected ? const Color(0xFF059669) : const Color(0xFF4F46E5);
            return buildChip(
              color: pColor,
              leading: Icon(
                connected ? Icons.print_rounded : Icons.bluetooth_searching_rounded,
                size: 13.5,
                color: pColor,
              ),
              label: connected ? ThermalPrinterService.connectedPrinterName : 'Printer',
              onTap: () => showQuickPrinterSetupDialog(
                context: context,
                storeName: liveStoreName,
                onStateChanged: () {
                  ThermalPrinterService.notifyStatusChanged();
                  if (mounted) setState(() {});
                },
              ),
            );
          },
        ),
        const SizedBox(width: 6),
        // 4. Indikator Barcode Scanner (Bluetooth HID / USB)
        ValueListenableBuilder<DateTime?>(
          valueListenable: lastBarcodeScanNotifier,
          builder: (_, lastScan, __) {
            final hasScanned = lastScan != null;
            final sColor = hasScanned ? const Color(0xFF059669) : const Color(0xFF0891B2);
            return buildChip(
              color: sColor,
              leading: Icon(Icons.qr_code_scanner_rounded, size: 13.5, color: sColor),
              label: hasScanned ? 'Scanner: Aktif' : 'Scanner: Siap',
              onTap: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      hasScanned
                          ? '✅ Barcode Scanner terdeteksi aktif! Scan terakhir pukul ${formatJam(lastScan)}. Langsung tembak barcode produk kapan saja.'
                          : '🔫 Mode Auto-Scan Bluetooth/USB aktif! Pastikan scanner sudah terhubung Bluetooth/USB ke perangkat ini lalu langsung tembak barcode.',
                    ),
                    backgroundColor: sColor,
                    duration: const Duration(seconds: 3),
                  ),
                );
              },
            );
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width >= 820;

    return StaffSessionWrapper(
      ownerId: widget.ownerId,
      staffDocId: widget.staffDocId,
      toggleTheme: widget.toggleTheme,
      isDarkMode: widget.isDarkMode,
      builder: (onLogout) => StreamBuilder<DocumentSnapshot>(
        stream: FirebaseFirestore.instance.collection('stores').doc(widget.ownerId).snapshots(),
        builder: (context, storeSnap) {
          final storeData = storeSnap.hasData && storeSnap.data!.exists
              ? (storeSnap.data!.data() as Map<String, dynamic>)
              : <String, dynamic>{};
          final liveStoreName = (storeData['storeName'] ?? widget.storeName).toString();
          final storeAddress = (storeData['address'] ?? '').toString();
          final storePhone = (storeData['phone'] ?? '').toString();
          final logoBase64 = (storeData['logoBase64'] ?? '').toString();
          final logoUrl = (storeData['logoUrl'] ?? '').toString();
          final qrisPayload = (storeData['qrisPayload'] ?? '').toString();

          final statusPills = _buildStatusPills(context, storeData, liveStoreName);

          return Scaffold(
            appBar: AppBar(
              title: Row(
                children: [
                  Flexible(
                    flex: isWide ? 0 : 1,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: isWide ? 240 : double.infinity),
                      child: StoreHeaderTitle(
                        storeName: liveStoreName,
                        logoBase64: logoBase64,
                        logoUrl: logoUrl,
                        roleLabel: 'KASIR',
                        roleColor: const Color(0xFF10B981),
                        subtitle: 'Kasir: ${widget.staffName}',
                      ),
                    ),
                  ),
                  if (isWide) ...[
                    const SizedBox(width: 14),
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: statusPills,
                      ),
                    ),
                  ],
                ],
              ),
              bottom: !isWide
                  ? PreferredSize(
                      preferredSize: const Size.fromHeight(38),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: statusPills,
                        ),
                      ),
                    )
                  : null,
              actions: [
                IconButton(
                  icon: Icon(widget.isDarkMode ? Icons.light_mode_rounded : Icons.dark_mode_rounded),
                  onPressed: widget.toggleTheme,
                ),
                IconButton(
                  icon: const Icon(Icons.logout_rounded, color: Colors.redAccent),
                  tooltip: 'Logout',
                  onPressed: onLogout,
                ),
                const SizedBox(width: 8),
              ],
            ),
            body: Column(
              children: [
                Expanded(
                  child: CashierView(
                    ownerId: widget.ownerId,
                    storeName: liveStoreName,
                    storeAddress: storeAddress,
                    storePhone: storePhone,
                    logoBase64: logoBase64,
                    logoUrl: logoUrl,
                    qrisPayload: qrisPayload,
                    cashierName: widget.staffName,
                  ),
                ),
                const AppBrandFooterBar(),
              ],
            ),
          );
        },
      ),
    );
  }
}

// ==========================================
// KOMPONEN HEADER TOKO (LOGO TOKO + NAMA TOKO)
// ==========================================
class StoreHeaderTitle extends StatelessWidget {
  final String storeName;
  final String logoBase64;
  final String logoUrl;
  final String roleLabel;
  final Color roleColor;
  final String subtitle;

  const StoreHeaderTitle({
    Key? key,
    required this.storeName,
    this.logoBase64 = '',
    this.logoUrl = '',
    required this.roleLabel,
    required this.roleColor,
    required this.subtitle,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      children: [
        StoreLogoWidget(
          logoBase64: logoBase64,
          logoUrl: logoUrl,
          size: 36,
          borderRadius: 10,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      storeName,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: roleColor.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      roleLabel,
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        color: roleColor,
                      ),
                    ),
                  ),
                ],
              ),
              Text(
                subtitle,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ==========================================
// KOMPONEN BRANDING GLOBAL (HEADER LOGIN & FOOTER SMART KASIR)
// ==========================================
class AppBrandHeaderTitle extends StatelessWidget {
  final String? roleLabel;
  final Color? roleColor;
  final String subtitle;

  const AppBrandHeaderTitle({
    Key? key,
    this.roleLabel,
    this.roleColor,
    required this.subtitle,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: const Color(0xFF06B6D4).withOpacity(0.4),
              width: 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Image.asset('assets/images/logo.png', fit: BoxFit.cover),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'SMART KASIR',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.4,
                    ),
                  ),
                  if (roleLabel != null) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: (roleColor ?? const Color(0xFF4F46E5)).withOpacity(0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        roleLabel!,
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          color: roleColor ?? const Color(0xFF4F46E5),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF06B6D4).withOpacity(0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text(
                      'v$kAppVersion',
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0891B2),
                      ),
                    ),
                  ),
                ],
              ),
              Text(
                subtitle,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class AppBrandFooterBar extends StatelessWidget {
  const AppBrandFooterBar({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF10192B) : Colors.white,
        border: Border(
          top: BorderSide(
            color: isDark ? const Color(0xFF1E293B) : Colors.grey.shade200,
          ),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: Image.asset('assets/images/logo.png', width: 18, height: 18, fit: BoxFit.cover),
          ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              '$appDisplayTitle • Powered By RYU STUDIO • v$kAppVersion',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: isDark ? Colors.grey.shade400 : const Color(0xFF475569),
                letterSpacing: 0.2,
              ),
            ),
          ),
          const SizedBox(width: 8),
          ValueListenableBuilder<String?>(
            valueListenable: appUpdateBannerNotifier,
            builder: (context, progressLabel, _) {
              final isDownloading = progressLabel != null && progressLabel.isNotEmpty;
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: isDownloading
                    ? null
                    : () => checkForAppUpdate(context, showUpToDateMessage: true),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                  decoration: BoxDecoration(
                    color: isDownloading
                        ? const Color(0xFF10B981).withOpacity(0.15)
                        : const Color(0xFF4F46E5).withOpacity(0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isDownloading
                          ? const Color(0xFF10B981)
                          : const Color(0xFF4F46E5).withOpacity(0.35),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isDownloading ? Icons.downloading_rounded : Icons.system_update_rounded,
                        size: 12,
                        color: isDownloading ? const Color(0xFF059669) : const Color(0xFF4F46E5),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        isDownloading ? progressLabel : 'Cek Update',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: isDownloading ? const Color(0xFF059669) : const Color(0xFF4F46E5),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
