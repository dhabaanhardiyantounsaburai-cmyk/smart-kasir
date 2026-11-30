import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'firebase_options.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  runApp(const SmartKasirApp());
}

// ==========================================
// HELPER FORMAT RUPIAH & TANGGAL
// ==========================================
String formatRupiah(num value) {
  final intVal = value.round();
  final isNegative = intVal < 0;
  final str = intVal.abs().toString();
  final buffer = StringBuffer();
  for (int i = 0; i < str.length; i++) {
    if (i > 0 && (str.length - i) % 3 == 0) {
      buffer.write('.');
    }
    buffer.write(str[i]);
  }
  return '${isNegative ? '-' : ''}Rp ${buffer.toString()}';
}

String formatTanggalSekarang() {
  final now = DateTime.now();
  const hari = ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'];
  const bulan = [
    'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
    'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'
  ];
  return '${hari[now.weekday - 1]}, ${now.day} ${bulan[now.month - 1]} ${now.year}';
}

String formatWaktu(Timestamp? ts) {
  if (ts == null) return '-';
  final d = ts.toDate();
  final hh = d.hour.toString().padLeft(2, '0');
  final mm = d.minute.toString().padLeft(2, '0');
  return '${d.day}/${d.month} $hh:$mm';
}

bool isSameDay(DateTime a, DateTime b) {
  return a.year == b.year && a.month == b.month && a.day == b.day;
}

// ==========================================
// ROOT APP
// ==========================================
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
      home: SessionGate(toggleTheme: toggleTheme, isDarkMode: _isDarkMode),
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
    // 1. Cek sesi Owner (Firebase Auth)
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser != null) {
      if (mounted) {
        setState(() {
          _targetScreen = OwnerDashboardShell(
            ownerId: currentUser.uid,
            toggleTheme: widget.toggleTheme,
            isDarkMode: widget.isDarkMode,
          );
          _checking = false;
        });
      }
      return;
    }

    // 2. Cek sesi Staff (SharedPreferences)
    final prefs = await SharedPreferences.getInstance();
    final staffRole = prefs.getString('staff_role');
    final ownerId = prefs.getString('staff_owner_id');
    final storeName = prefs.getString('staff_store_name');
    final staffName = prefs.getString('staff_name');

    if (staffRole != null && ownerId != null && storeName != null && staffName != null) {
      if (staffRole.toLowerCase() == 'admin') {
        _targetScreen = AdminSingleMenuScreen(
          ownerId: ownerId,
          storeName: storeName,
          staffName: staffName,
          toggleTheme: widget.toggleTheme,
          isDarkMode: widget.isDarkMode,
        );
      } else {
        _targetScreen = KasirSingleMenuScreen(
          ownerId: ownerId,
          storeName: storeName,
          staffName: staffName,
          toggleTheme: widget.toggleTheme,
          isDarkMode: widget.isDarkMode,
        );
      }
      if (mounted) {
        setState(() => _checking = false);
      }
      return;
    }

    // 3. Jika belum login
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
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    return _targetScreen ??
        LoginSelectionScreen(
          toggleTheme: widget.toggleTheme,
          isDarkMode: widget.isDarkMode,
        );
  }
}

// ==========================================
// 1. HALAMAN PILIHAN LOGIN (MODERN GRADIENT)
// ==========================================
class LoginSelectionScreen extends StatelessWidget {
  final VoidCallback toggleTheme;
  final bool isDarkMode;
  const LoginSelectionScreen({Key? key, required this.toggleTheme, required this.isDarkMode}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? [const Color(0xFF0F172A), const Color(0xFF1E1B4B)]
                : [const Color(0xFFEEF2FF), const Color(0xFFF8FAFC)],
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
                  padding: const EdgeInsets.all(24),
                  child: Container(
                    width: 430,
                    padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 38),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF151F32) : Colors.white,
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(
                        color: isDark ? const Color(0xFF26334D) : Colors.indigo.withOpacity(0.1),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.indigo.withOpacity(isDark ? 0.25 : 0.08),
                          blurRadius: 32,
                          offset: const Offset(0, 14),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF4F46E5), Color(0xFF7C3AED)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(20),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF4F46E5).withOpacity(0.35),
                                blurRadius: 16,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: const Icon(Icons.point_of_sale_rounded, size: 46, color: Colors.white),
                        ),
                        const SizedBox(height: 22),
                        const Text(
                          'Smart Kasir',
                          style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.6),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Aplikasi Kasir & Kelontong Modern',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 36),

                        // Tombol Login Owner
                        SizedBox(
                          width: double.infinity,
                          height: 54,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF4F46E5),
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            ),
                            icon: const Icon(Icons.store_rounded),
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
                        const SizedBox(height: 14),

                        // Tombol Login Staff
                        SizedBox(
                          width: double.infinity,
                          height: 54,
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: isDark ? Colors.indigo.shade300 : const Color(0xFF4F46E5),
                              side: BorderSide(
                                color: isDark ? Colors.indigo.shade400 : const Color(0xFF4F46E5),
                                width: 1.5,
                              ),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            ),
                            icon: const Icon(Icons.badge_rounded),
                            label: const Text('Masuk sebagai Staff', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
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
                        const SizedBox(height: 26),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: isDark ? Colors.white.withOpacity(0.05) : Colors.grey.shade100,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            'Smart Kasir • Edisi Toko Kelontong',
                            style: TextStyle(fontSize: 11, color: Colors.grey.shade500, fontWeight: FontWeight.w600),
                          ),
                        ),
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
      final googleProvider = GoogleAuthProvider();
      final userCredential = await FirebaseAuth.instance.signInWithPopup(googleProvider);
      final user = userCredential.user;

      if (user != null) {
        final storeDoc = await FirebaseFirestore.instance.collection('stores').doc(user.uid).get();
        if (!storeDoc.exists) {
          await FirebaseFirestore.instance.collection('stores').doc(user.uid).set({
            'ownerEmail': user.email,
            'storeName': 'Toko Saya',
            'address': '',
            'phone': '',
            'logoUrl': '',
            'createdAt': FieldValue.serverTimestamp(),
          });
        }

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
      appBar: AppBar(title: const Text('Login Owner')),
      body: Center(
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
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.indigo.withOpacity(0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.verified_user_rounded, size: 46, color: Color(0xFF4F46E5)),
                ),
                const SizedBox(height: 18),
                const Text('Portal Owner Toko', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Text(
                  'Masuk dengan Akun Google untuk mengelola dashboard, stok barang, staff, dan kasir toko Anda.',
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

    setState(() {
      _debugLog = 'Mencari toko: "$storeName"...\n';
    });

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
        throw '❌ Toko "$storeName" tidak ditemukan!\nDaftar toko yang terdaftar:\n${availableStoreNames.map((e) => '• "$e"').join('\n')}';
      }

      final ownerId = matchedStore.id;
      final realStoreName = (matchedStore.data() as Map<String, dynamic>)['storeName'] ?? storeName;

      setState(() {
        _debugLog += '✅ Toko ditemukan: "$realStoreName"\nMengecek staff...\n';
      });

      final staffSnap = await FirebaseFirestore.instance
          .collection('stores')
          .doc(ownerId)
          .collection('staffs')
          .get();

      if (staffSnap.docs.isEmpty) {
        throw '❌ Toko "$realStoreName" belum memiliki staff terdaftar!\nSilakan tambahkan di dashboard Owner.';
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
        throw '❌ Username "$username" tidak terdaftar!\nUsername yang terdaftar:\n${existingUsernames.map((e) => '• "$e"').join('\n')}';
      }

      if (matchedStaffDoc == null) {
        throw '❌ Password untuk username "$username" salah!';
      }

      final staffData = matchedStaffDoc.data() as Map<String, dynamic>;
      final role = (staffData['role'] ?? 'kasir').toString();
      final staffName = (staffData['name'] ?? username).toString();

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('staff_role', role);
      await prefs.setString('staff_owner_id', ownerId);
      await prefs.setString('staff_store_name', realStoreName);
      await prefs.setString('staff_name', staffName);

      if (!mounted) return;

      if (role.toLowerCase() == 'admin') {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(
            builder: (_) => AdminSingleMenuScreen(
              ownerId: ownerId,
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
      setState(() {
        _debugLog += '\n$e';
      });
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
      appBar: AppBar(title: const Text('Login Staff')),
      body: Center(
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
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.indigo.withOpacity(0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.badge_rounded, size: 46, color: Color(0xFF4F46E5)),
                ),
                const SizedBox(height: 16),
                const Text('Portal Karyawan', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Text('Masuk menggunakan Nama Toko, Username & Password', style: TextStyle(color: Colors.grey.shade500, fontSize: 13)),
                const SizedBox(height: 28),
                TextField(
                  controller: _storeNameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nama Toko',
                    prefixIcon: Icon(Icons.storefront_rounded),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _userCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Username',
                    prefixIcon: Icon(Icons.person_rounded),
                  ),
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
                        Text(
                          _debugLog,
                          style: const TextStyle(color: Colors.white70, fontSize: 11, fontFamily: 'monospace'),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ==========================================
// 4. SHELL NAVIGASI OWNER (5 MENU LENGKAP)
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

  void _navigateTo(int index) {
    setState(() => _selectedIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isMobile = MediaQuery.of(context).size.width < 820;

    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance.collection('stores').doc(widget.ownerId).snapshots(),
      builder: (context, storeSnap) {
        final storeData = storeSnap.hasData && storeSnap.data!.exists
            ? (storeSnap.data!.data() as Map<String, dynamic>)
            : <String, dynamic>{};
        final storeName = (storeData['storeName'] ?? 'Toko Saya').toString();
        final storeAddress = (storeData['address'] ?? '').toString();
        final storePhone = (storeData['phone'] ?? '').toString();
        final logoUrl = (storeData['logoUrl'] ?? '').toString();

        final screens = [
          OwnerDashboardHomeView(
            ownerId: widget.ownerId,
            storeName: storeName,
            storeAddress: storeAddress,
            storePhone: storePhone,
            logoUrl: logoUrl,
            onNavigate: _navigateTo,
          ),
          CashierView(ownerId: widget.ownerId, storeName: storeName),
          ProductManagementView(ownerId: widget.ownerId),
          StaffManagementView(ownerId: widget.ownerId),
          StoreProfileView(ownerId: widget.ownerId),
        ];

        return Scaffold(
          appBar: AppBar(
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [Color(0xFF4F46E5), Color(0xFF7C3AED)]),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'OWNER',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white, letterSpacing: 0.8),
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    storeName,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                icon: Icon(isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded),
                tooltip: 'Ganti Tema',
                onPressed: widget.toggleTheme,
              ),
              IconButton(
                icon: const Icon(Icons.logout_rounded, color: Colors.redAccent),
                tooltip: 'Logout',
                onPressed: () async {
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
              const SizedBox(width: 8),
            ],
          ),
          bottomNavigationBar: isMobile
              ? NavigationBar(
                  selectedIndex: _selectedIndex,
                  onDestinationSelected: _navigateTo,
                  destinations: const [
                    NavigationDestination(icon: Icon(Icons.dashboard_rounded), label: 'Dashboard'),
                    NavigationDestination(icon: Icon(Icons.point_of_sale_rounded), label: 'Kasir'),
                    NavigationDestination(icon: Icon(Icons.inventory_2_rounded), label: 'Barang'),
                    NavigationDestination(icon: Icon(Icons.badge_rounded), label: 'Staff'),
                    NavigationDestination(icon: Icon(Icons.storefront_rounded), label: 'Profil'),
                  ],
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
                  child: NavigationRail(
                    backgroundColor: Colors.transparent,
                    selectedIndex: _selectedIndex,
                    onDestinationSelected: _navigateTo,
                    labelType: NavigationRailLabelType.all,
                    minWidth: 84,
                    indicatorColor: const Color(0xFF4F46E5).withOpacity(0.14),
                    selectedIconTheme: const IconThemeData(color: Color(0xFF4F46E5)),
                    selectedLabelTextStyle: const TextStyle(color: Color(0xFF4F46E5), fontWeight: FontWeight.bold, fontSize: 12),
                    destinations: const [
                      NavigationRailDestination(icon: Icon(Icons.dashboard_outlined), selectedIcon: Icon(Icons.dashboard_rounded), label: Text('Dashboard')),
                      NavigationRailDestination(icon: Icon(Icons.point_of_sale_outlined), selectedIcon: Icon(Icons.point_of_sale_rounded), label: Text('Kasir')),
                      NavigationRailDestination(icon: Icon(Icons.inventory_2_outlined), selectedIcon: Icon(Icons.inventory_2_rounded), label: Text('Barang')),
                      NavigationRailDestination(icon: Icon(Icons.badge_outlined), selectedIcon: Icon(Icons.badge_rounded), label: Text('Staff')),
                      NavigationRailDestination(icon: Icon(Icons.storefront_outlined), selectedIcon: Icon(Icons.storefront_rounded), label: Text('Profil Toko')),
                    ],
                  ),
                ),
              Expanded(child: screens[_selectedIndex]),
            ],
          ),
        );
      },
    );
  }
}

// ==========================================
// MENU 0: DASHBOARD UTAMA OWNER (REAL DASHBOARD)
// ==========================================
class OwnerDashboardHomeView extends StatelessWidget {
  final String ownerId;
  final String storeName;
  final String storeAddress;
  final String storePhone;
  final String logoUrl;
  final ValueChanged<int> onNavigate;

  const OwnerDashboardHomeView({
    Key? key,
    required this.ownerId,
    required this.storeName,
    required this.storeAddress,
    required this.storePhone,
    required this.logoUrl,
    required this.onNavigate,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final width = MediaQuery.of(context).size.width;
    final isWide = width >= 900;

    final storeRef = FirebaseFirestore.instance.collection('stores').doc(ownerId);

    return StreamBuilder<QuerySnapshot>(
      stream: storeRef.collection('transactions').orderBy('createdAt', descending: true).snapshots(),
      builder: (context, txSnap) {
        return StreamBuilder<QuerySnapshot>(
          stream: storeRef.collection('products').snapshots(),
          builder: (context, prodSnap) {
            return StreamBuilder<QuerySnapshot>(
              stream: storeRef.collection('staffs').snapshots(),
              builder: (context, staffSnap) {
                final now = DateTime.now();
                final txDocs = txSnap.data?.docs ?? [];
                final prodDocs = prodSnap.data?.docs ?? [];
                final staffCount = staffSnap.data?.docs.length ?? 0;

                double omzetHariIni = 0;
                double totalOmzet = 0;
                int transaksiHariIni = 0;

                for (final doc in txDocs) {
                  final d = doc.data() as Map<String, dynamic>;
                  final total = (d['total'] ?? 0).toDouble();
                  totalOmzet += total;
                  final ts = d['createdAt'] as Timestamp?;
                  if (ts != null && isSameDay(ts.toDate(), now)) {
                    omzetHariIni += total;
                    transaksiHariIni++;
                  }
                }

                final lowStockProducts = prodDocs.where((doc) {
                  final d = doc.data() as Map<String, dynamic>;
                  final stock = (d['stock'] ?? 0) as num;
                  return stock <= 5;
                }).toList();

                return SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1200),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // 1. HERO BANNER SAPAAN OWNER
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(24),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFF4F46E5), Color(0xFF6366F1), Color(0xFF7C3AED)],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              borderRadius: BorderRadius.circular(22),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF4F46E5).withOpacity(0.28),
                                  blurRadius: 20,
                                  offset: const Offset(0, 10),
                                ),
                              ],
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 60,
                                  height: 60,
                                  decoration: BoxDecoration(
                                    color: Colors.white.withOpacity(0.18),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: Colors.white.withOpacity(0.3)),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: logoUrl.isNotEmpty
                                      ? Image.network(
                                          logoUrl,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) => const Icon(Icons.storefront_rounded, color: Colors.white, size: 32),
                                        )
                                      : const Icon(Icons.storefront_rounded, color: Colors.white, size: 32),
                                ),
                                const SizedBox(width: 18),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: Colors.white.withOpacity(0.2),
                                          borderRadius: BorderRadius.circular(20),
                                        ),
                                        child: Text(
                                          formatTanggalSekarang(),
                                          style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        'Halo, Owner $storeName 👋',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 22,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: -0.3,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        storeAddress.isNotEmpty
                                            ? '$storeAddress${storePhone.isNotEmpty ? ' • $storePhone' : ''}'
                                            : 'Pantau omzet, stok barang, dan transaksi toko Anda secara real-time.',
                                        style: TextStyle(color: Colors.white.withOpacity(0.88), fontSize: 13),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),

                          // 2. RINGKASAN STATISTIK (4 KPI CARDS)
                          LayoutBuilder(
                            builder: (context, constraints) {
                              int crossAxisCount = 2;
                              double aspect = 1.65;
                              if (constraints.maxWidth >= 900) {
                                crossAxisCount = 4;
                                aspect = 1.65;
                              } else if (constraints.maxWidth < 500) {
                                crossAxisCount = 2;
                                aspect = 1.35;
                              }
                              return GridView.count(
                                crossAxisCount: crossAxisCount,
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                mainAxisSpacing: 14,
                                crossAxisSpacing: 14,
                                childAspectRatio: aspect,
                                children: [
                                  _StatCard(
                                    title: 'Omzet Hari Ini',
                                    value: formatRupiah(omzetHariIni),
                                    subtitle: '$transaksiHariIni transaksi hari ini',
                                    icon: Icons.payments_rounded,
                                    color: const Color(0xFF10B981),
                                  ),
                                  _StatCard(
                                    title: 'Total Omzet',
                                    value: formatRupiah(totalOmzet),
                                    subtitle: '${txDocs.length} total transaksi',
                                    icon: Icons.trending_up_rounded,
                                    color: const Color(0xFF4F46E5),
                                  ),
                                  _StatCard(
                                    title: 'Total Produk',
                                    value: '${prodDocs.length} Item',
                                    subtitle: lowStockProducts.isEmpty
                                        ? 'Semua stok aman'
                                        : '${lowStockProducts.length} barang stok menipis',
                                    icon: Icons.inventory_2_rounded,
                                    color: lowStockProducts.isEmpty ? const Color(0xFF0EA5E9) : const Color(0xFFEF4444),
                                  ),
                                  _StatCard(
                                    title: 'Total Staff',
                                    value: '$staffCount Orang',
                                    subtitle: 'Admin & Kasir aktif',
                                    icon: Icons.groups_rounded,
                                    color: const Color(0xFFF59E0B),
                                  ),
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: 22),

                          // 3. AKSI CEPAT (QUICK ACTIONS)
                          const Text('Aksi Cepat', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            children: [
                              _QuickActionButton(
                                icon: Icons.point_of_sale_rounded,
                                label: 'Buka Kasir',
                                color: const Color(0xFF10B981),
                                onTap: () => onNavigate(1),
                              ),
                              _QuickActionButton(
                                icon: Icons.add_box_rounded,
                                label: 'Kelola Barang',
                                color: const Color(0xFF4F46E5),
                                onTap: () => onNavigate(2),
                              ),
                              _QuickActionButton(
                                icon: Icons.person_add_alt_1_rounded,
                                label: 'Kelola Staff',
                                color: const Color(0xFFF59E0B),
                                onTap: () => onNavigate(3),
                              ),
                              _QuickActionButton(
                                icon: Icons.settings_rounded,
                                label: 'Profil Toko',
                                color: const Color(0xFF64748B),
                                onTap: () => onNavigate(4),
                              ),
                            ],
                          ),
                          const SizedBox(height: 24),

                          // 4. TRANSAKSI TERAKHIR & STOK MENIPIS
                          if (isWide)
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(flex: 3, child: _buildRecentTransactionsCard(txDocs, isDark)),
                                const SizedBox(width: 16),
                                Expanded(flex: 2, child: _buildLowStockCard(lowStockProducts, isDark)),
                              ],
                            )
                          else ...[
                            _buildRecentTransactionsCard(txDocs, isDark),
                            const SizedBox(height: 16),
                            _buildLowStockCard(lowStockProducts, isDark),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildRecentTransactionsCard(List<QueryDocumentSnapshot> txDocs, bool isDark) {
    final recent = txDocs.take(5).toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Row(
                  children: [
                    Icon(Icons.receipt_long_rounded, color: Color(0xFF4F46E5), size: 20),
                    SizedBox(width: 8),
                    Text('Transaksi Terakhir', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  ],
                ),
                TextButton(
                  onPressed: () => onNavigate(1),
                  child: const Text('Buka Kasir →'),
                ),
              ],
            ),
            const Divider(),
            if (recent.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Center(
                  child: Text('Belum ada transaksi penjualan.', style: TextStyle(color: Colors.grey.shade500)),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: recent.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, i) {
                  final d = recent[i].data() as Map<String, dynamic>;
                  final total = (d['total'] ?? 0) as num;
                  final itemCount = d['itemCount'] ?? 0;
                  final ts = d['createdAt'] as Timestamp?;
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      radius: 18,
                      backgroundColor: const Color(0xFF10B981).withOpacity(0.14),
                      child: const Icon(Icons.check_rounded, color: Color(0xFF10B981), size: 18),
                    ),
                    title: Text('Penjualan ($itemCount item)', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                    subtitle: Text(formatWaktu(ts), style: TextStyle(fontSize: 12, color: Colors.grey.shade500)),
                    trailing: Text(
                      formatRupiah(total),
                      style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF10B981), fontSize: 14),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildLowStockCard(List<QueryDocumentSnapshot> lowStockProducts, bool isDark) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Row(
                  children: [
                    Icon(Icons.warning_amber_rounded, color: Color(0xFFEF4444), size: 20),
                    SizedBox(width: 8),
                    Text('Stok Menipis (≤ 5)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  ],
                ),
                TextButton(
                  onPressed: () => onNavigate(2),
                  child: const Text('Restok →'),
                ),
              ],
            ),
            const Divider(),
            if (lowStockProducts.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Center(
                  child: Column(
                    children: [
                      const Icon(Icons.verified_rounded, color: Color(0xFF10B981), size: 34),
                      const SizedBox(height: 6),
                      Text('Semua stok barang aman!', style: TextStyle(color: Colors.grey.shade500)),
                    ],
                  ),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: lowStockProducts.length > 5 ? 5 : lowStockProducts.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, i) {
                  final d = lowStockProducts[i].data() as Map<String, dynamic>;
                  final stock = d['stock'] ?? 0;
                  final price = (d['price'] ?? 0) as num;
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(d['name'] ?? '', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                    subtitle: Text(formatRupiah(price), style: TextStyle(fontSize: 12, color: Colors.grey.shade500)),
                    trailing: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEF4444).withOpacity(0.12),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        'Sisa $stock',
                        style: const TextStyle(color: Color(0xFFEF4444), fontWeight: FontWeight.bold, fontSize: 12),
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String title;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color color;

  const _StatCard({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    title,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.grey.shade500),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.13),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: color, size: 18),
                ),
              ],
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.4),
              ),
            ),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _QuickActionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: color.withOpacity(0.1),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withOpacity(0.25)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(width: 8),
            Text(label, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 13)),
          ],
        ),
      ),
    );
  }
}

// ==========================================
// MENU 1: KASIR TOKO KELONTONG (CEPAT & RINGKAS)
// ==========================================
class CashierView extends StatefulWidget {
  final String ownerId;
  final String storeName;
  const CashierView({Key? key, required this.ownerId, required this.storeName}) : super(key: key);

  @override
  State<CashierView> createState() => _CashierViewState();
}

class _CashierItem {
  final String id;
  final String name;
  final double price;
  int qty;
  final int maxStock;

  _CashierItem({required this.id, required this.name, required this.price, required this.qty, required this.maxStock});

  double get subTotal => price * qty;
}

class _CashierViewState extends State<CashierView> {
  final List<_CashierItem> _cart = [];
  String _searchFilter = '';

  void _addToCart(String id, String name, double price, int stock) {
    final index = _cart.indexWhere((e) => e.id == id);
    if (index >= 0) {
      if (_cart[index].qty < stock) {
        setState(() => _cart[index].qty++);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Stok tidak mencukupi!')));
      }
    } else {
      if (stock > 0) {
        setState(() => _cart.add(_CashierItem(id: id, name: name, price: price, qty: 1, maxStock: stock)));
      } else {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Stok habis!')));
      }
    }
  }

  double get _totalPrice => _cart.fold(0, (sum, item) => sum + item.subTotal);
  int get _totalQty => _cart.fold(0, (sum, item) => sum + item.qty);

  void _processPayment() async {
    if (_cart.isEmpty) return;

    final paidTotal = _totalPrice;
    final batch = FirebaseFirestore.instance.batch();
    final transRef = FirebaseFirestore.instance
        .collection('stores')
        .doc(widget.ownerId)
        .collection('transactions')
        .doc();

    batch.set(transRef, {
      'total': paidTotal,
      'itemCount': _totalQty,
      'items': _cart.map((e) => {
        'id': e.id,
        'name': e.name,
        'price': e.price,
        'qty': e.qty,
        'subTotal': e.subTotal,
      }).toList(),
      'createdAt': FieldValue.serverTimestamp(),
    });

    for (final item in _cart) {
      final pRef = FirebaseFirestore.instance
          .collection('stores')
          .doc(widget.ownerId)
          .collection('products')
          .doc(item.id);
      batch.update(pRef, {'stock': FieldValue.increment(-item.qty)});
    }

    await batch.commit();

    if (!mounted) return;
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: const Color(0xFF10B981).withOpacity(0.12), shape: BoxShape.circle),
              child: const Icon(Icons.check_circle_rounded, color: Color(0xFF10B981), size: 54),
            ),
            const SizedBox(height: 16),
            const Text('Pembayaran Berhasil!', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text(
              'Total: ${formatRupiah(paidTotal)}',
              style: const TextStyle(fontSize: 18, color: Color(0xFF10B981), fontWeight: FontWeight.bold),
            ),
          ],
        ),
        actions: [
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF4F46E5),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () {
                Navigator.pop(context);
                setState(() => _cart.clear());
              },
              child: const Text('Selesai / Transaksi Baru'),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final prodRef = FirebaseFirestore.instance
        .collection('stores')
        .doc(widget.ownerId)
        .collection('products')
        .orderBy('name')
        .snapshots();

    final isMobile = MediaQuery.of(context).size.width < 820;

    final cartPanel = Card(
      child: Padding(
        padding: const EdgeInsets.all(18.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Icon(Icons.shopping_cart_rounded, color: Color(0xFF4F46E5), size: 20),
                    const SizedBox(width: 8),
                    Text('Keranjang ($_totalQty)', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                  ],
                ),
                if (_cart.isNotEmpty)
                  TextButton.icon(
                    icon: const Icon(Icons.delete_sweep_rounded, color: Colors.redAccent, size: 18),
                    label: const Text('Kosongkan', style: TextStyle(color: Colors.redAccent)),
                    onPressed: () => setState(() => _cart.clear()),
                  ),
              ],
            ),
            const Divider(),
            Expanded(
              child: _cart.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.shopping_cart_outlined, size: 46, color: Colors.grey.shade400),
                          const SizedBox(height: 8),
                          Text('Cari & tambah barang untuk transaksi', style: TextStyle(color: Colors.grey.shade500)),
                        ],
                      ),
                    )
                  : ListView.separated(
                      itemCount: _cart.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, i) {
                        final item = _cart[i];
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8.0),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(item.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${formatRupiah(item.price)} × ${item.qty} = ${formatRupiah(item.subTotal)}',
                                      style: TextStyle(fontSize: 12, color: Colors.grey.shade600, fontWeight: FontWeight.w500),
                                    ),
                                  ],
                                ),
                              ),
                              Row(
                                children: [
                                  IconButton(
                                    icon: const Icon(Icons.remove_circle_outline_rounded, size: 22),
                                    onPressed: () {
                                      setState(() {
                                        if (item.qty > 1) {
                                          item.qty--;
                                        } else {
                                          _cart.removeAt(i);
                                        }
                                      });
                                    },
                                  ),
                                  Text('${item.qty}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                                  IconButton(
                                    icon: const Icon(Icons.add_circle_outline_rounded, size: 22),
                                    onPressed: () {
                                      if (item.qty < item.maxStock) {
                                        setState(() => item.qty++);
                                      }
                                    },
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
            const Divider(thickness: 1.5),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Total Harga', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                Text(
                  formatRupiah(_totalPrice),
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Color(0xFF10B981)),
                ),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(Icons.payments_rounded),
                onPressed: _cart.isEmpty ? null : _processPayment,
                label: const Text('BAYAR SEKARANG', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    );

    final productList = Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              decoration: const InputDecoration(
                hintText: 'Ketik nama barang yang dicari...',
                prefixIcon: Icon(Icons.search_rounded),
                contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              ),
              onChanged: (v) => setState(() => _searchFilter = v.toLowerCase()),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: StreamBuilder<QuerySnapshot>(
                stream: prodRef,
                builder: (context, snap) {
                  if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                  var docs = snap.data!.docs;
                  if (_searchFilter.isNotEmpty) {
                    docs = docs.where((d) => (d['name'] ?? '').toString().toLowerCase().contains(_searchFilter)).toList();
                  }

                  if (docs.isEmpty) {
                    return const Center(child: Text('Barang tidak ditemukan.'));
                  }

                  return ListView.separated(
                    itemCount: docs.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final d = docs[i].data() as Map<String, dynamic>;
                      final stock = (d['stock'] ?? 0) as int;
                      final price = (d['price'] ?? 0).toDouble();
                      return ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        title: Text(d['name'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                        subtitle: Text(
                          '${formatRupiah(price)}  •  Stok: $stock',
                          style: TextStyle(
                            color: stock <= 0 ? Colors.red : const Color(0xFF10B981),
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                          ),
                        ),
                        trailing: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF4F46E5),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          onPressed: stock > 0 ? () => _addToCart(docs[i].id, d['name'] ?? '', price, stock) : null,
                          child: const Text('+ Tambah', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );

    if (isMobile) {
      return DefaultTabController(
        length: 2,
        child: Column(
          children: [
            TabBar(
              tabs: [
                const Tab(icon: Icon(Icons.list_alt_rounded), text: 'Cari Barang'),
                Tab(icon: const Icon(Icons.shopping_cart_rounded), text: 'Keranjang ($_totalQty)'),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  Padding(padding: const EdgeInsets.all(12), child: productList),
                  Padding(padding: const EdgeInsets.all(12), child: cartPanel),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Row(
        children: [
          Expanded(flex: 3, child: productList),
          const SizedBox(width: 14),
          Expanded(flex: 2, child: cartPanel),
        ],
      ),
    );
  }
}

// ==========================================
// MENU 2: MANAJEMEN BARANG (LIST RINGKAS KELONTONG)
// ==========================================
class ProductManagementView extends StatefulWidget {
  final String ownerId;
  const ProductManagementView({Key? key, required this.ownerId}) : super(key: key);

  @override
  State<ProductManagementView> createState() => _ProductManagementViewState();
}

class _ProductManagementViewState extends State<ProductManagementView> {
  final _nameCtrl = TextEditingController();
  final _priceCtrl = TextEditingController();
  final _stockCtrl = TextEditingController();
  String _searchQuery = '';

  void _showAddOrEditDialog([DocumentSnapshot? doc]) {
    if (doc != null) {
      final d = doc.data() as Map<String, dynamic>;
      _nameCtrl.text = d['name'] ?? '';
      _priceCtrl.text = (d['price'] ?? 0).toInt().toString();
      _stockCtrl.text = (d['stock'] ?? 0).toString();
    } else {
      _nameCtrl.clear();
      _priceCtrl.clear();
      _stockCtrl.clear();
    }

    showDialog(
      context: context,
      builder: (c) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(doc == null ? 'Input Barang Baru' : 'Ubah Barang / Harga / Stok'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Nama Barang')),
            const SizedBox(height: 12),
            TextField(controller: _priceCtrl, decoration: const InputDecoration(labelText: 'Harga Satuan (Angka saja, misal 15000)'), keyboardType: TextInputType.number),
            const SizedBox(height: 12),
            TextField(controller: _stockCtrl, decoration: const InputDecoration(labelText: 'Jumlah Stok'), keyboardType: TextInputType.number),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF4F46E5), foregroundColor: Colors.white),
            onPressed: () async {
              final name = _nameCtrl.text.trim();
              final price = double.tryParse(_priceCtrl.text.replaceAll('.', '').trim()) ?? 0;
              final stock = int.tryParse(_stockCtrl.text.trim()) ?? 0;

              if (name.isEmpty) return;

              if (doc == null) {
                await FirebaseFirestore.instance
                    .collection('stores')
                    .doc(widget.ownerId)
                    .collection('products')
                    .add({
                  'name': name,
                  'price': price,
                  'stock': stock,
                  'updatedAt': FieldValue.serverTimestamp(),
                });
              } else {
                await doc.reference.update({
                  'name': name,
                  'price': price,
                  'stock': stock,
                  'updatedAt': FieldValue.serverTimestamp(),
                });
              }
              if (c.mounted) Navigator.pop(c);
            },
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final prodRef = FirebaseFirestore.instance
        .collection('stores')
        .doc(widget.ownerId)
        .collection('products')
        .orderBy('name')
        .snapshots();

    return Padding(
      padding: const EdgeInsets.all(20.0),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(18.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      decoration: const InputDecoration(
                        hintText: 'Cari nama barang...',
                        prefixIcon: Icon(Icons.search_rounded),
                        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      ),
                      onChanged: (v) => setState(() => _searchQuery = v.toLowerCase()),
                    ),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF4F46E5),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Tambah', style: TextStyle(fontWeight: FontWeight.bold)),
                    onPressed: () => _showAddOrEditDialog(),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Expanded(
                child: StreamBuilder<QuerySnapshot>(
                  stream: prodRef,
                  builder: (context, snap) {
                    if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                    var docs = snap.data!.docs;
                    if (_searchQuery.isNotEmpty) {
                      docs = docs.where((d) => (d['name'] ?? '').toString().toLowerCase().contains(_searchQuery)).toList();
                    }

                    if (docs.isEmpty) return const Center(child: Text('Barang tidak ditemukan.'));

                    return ListView.separated(
                      itemCount: docs.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, i) {
                        final d = docs[i].data() as Map<String, dynamic>;
                        final stock = (d['stock'] ?? 0) as int;
                        final price = (d['price'] ?? 0) as num;
                        return ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          title: Text(d['name'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                          subtitle: Text(
                            '${formatRupiah(price)}  |  Stok: $stock unit',
                            style: TextStyle(
                              color: stock <= 5 ? Colors.red : Colors.grey.shade600,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.edit_rounded, size: 20, color: Color(0xFF4F46E5)),
                                tooltip: 'Ubah Harga/Stok',
                                onPressed: () => _showAddOrEditDialog(docs[i]),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline_rounded, size: 20, color: Colors.redAccent),
                                tooltip: 'Hapus',
                                onPressed: () => docs[i].reference.delete(),
                              ),
                            ],
                          ),
                        );
                      },
                    );
                  },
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
// MENU 3: MANAJEMEN STAFF
// ==========================================
class StaffManagementView extends StatefulWidget {
  final String ownerId;
  const StaffManagementView({Key? key, required this.ownerId}) : super(key: key);

  @override
  State<StaffManagementView> createState() => _StaffManagementViewState();
}

class _StaffManagementViewState extends State<StaffManagementView> {
  final _nameCtrl = TextEditingController();
  final _userCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  String _selectedRole = 'Admin';

  void _addStaff() async {
    final name = _nameCtrl.text.trim();
    final user = _userCtrl.text.trim();
    final pass = _passwordCtrl.text.trim();

    if (name.isEmpty || user.isEmpty || pass.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Lengkapi semua kolom!')));
      return;
    }

    await FirebaseFirestore.instance
        .collection('stores')
        .doc(widget.ownerId)
        .collection('staffs')
        .add({
      'name': name,
      'username': user,
      'password': pass,
      'role': _selectedRole.toLowerCase(),
      'createdAt': FieldValue.serverTimestamp(),
    });

    _nameCtrl.clear();
    _userCtrl.clear();
    _passwordCtrl.clear();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Staff Berhasil Ditambahkan!'), backgroundColor: Color(0xFF10B981)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final staffRef = FirebaseFirestore.instance
        .collection('stores')
        .doc(widget.ownerId)
        .collection('staffs')
        .snapshots();

    final isMobile = MediaQuery.of(context).size.width < 900;

    final formWidget = Card(
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Tambah Karyawan Baru', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Nama Karyawan')),
            const SizedBox(height: 12),
            TextField(controller: _userCtrl, decoration: const InputDecoration(labelText: 'Username Login')),
            const SizedBox(height: 12),
            TextField(controller: _passwordCtrl, decoration: const InputDecoration(labelText: 'Password')),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _selectedRole,
              decoration: const InputDecoration(labelText: 'Posisi / Role'),
              items: const [
                DropdownMenuItem(value: 'Admin', child: Text('Admin (Kelola Barang)')),
                DropdownMenuItem(value: 'Kasir', child: Text('Kasir (Transaksi)')),
              ],
              onChanged: (v) => setState(() => _selectedRole = v!),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(Icons.person_add_alt_1_rounded),
                onPressed: _addStaff,
                label: const Text('Buat Akun Staff', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    );

    final listWidget = Card(
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Daftar Staff Toko', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const Divider(),
            StreamBuilder<QuerySnapshot>(
              stream: staffRef,
              builder: (context, snap) {
                if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                final docs = snap.data!.docs;
                if (docs.isEmpty) return const Padding(padding: EdgeInsets.all(20), child: Center(child: Text('Belum ada staff.')));
                return ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: docs.length,
                  separatorBuilder: (_, __) => const Divider(),
                  itemBuilder: (context, i) {
                    final d = docs[i].data() as Map<String, dynamic>;
                    final isKasir = (d['role'] ?? '') == 'kasir';
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        backgroundColor: isKasir ? const Color(0xFF10B981).withOpacity(0.14) : const Color(0xFF4F46E5).withOpacity(0.14),
                        child: Icon(
                          isKasir ? Icons.point_of_sale_rounded : Icons.inventory_2_rounded,
                          color: isKasir ? const Color(0xFF10B981) : const Color(0xFF4F46E5),
                        ),
                      ),
                      title: Text(d['name'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text('User: ${d['username']}  •  Role: ${(d['role'] ?? '').toUpperCase()}  •  Pass: ${d['password']}'),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
                        onPressed: () => docs[i].reference.delete(),
                      ),
                    );
                  },
                );
              },
            ),
          ],
        ),
      ),
    );

    if (isMobile) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            formWidget,
            const SizedBox(height: 16),
            listWidget,
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(20.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 360, child: formWidget),
          const SizedBox(width: 20),
          Expanded(child: SingleChildScrollView(child: listWidget)),
        ],
      ),
    );
  }
}

// ==========================================
// MENU 4: PROFIL TOKO (TERPISAH DARI DASHBOARD)
// ==========================================
class StoreProfileView extends StatefulWidget {
  final String ownerId;
  const StoreProfileView({Key? key, required this.ownerId}) : super(key: key);

  @override
  State<StoreProfileView> createState() => _StoreProfileViewState();
}

class _StoreProfileViewState extends State<StoreProfileView> {
  final _nameCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _logoUrlCtrl = TextEditingController();
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  void _fetch() async {
    final doc = await FirebaseFirestore.instance.collection('stores').doc(widget.ownerId).get();
    if (doc.exists) {
      final data = doc.data()!;
      _nameCtrl.text = data['storeName'] ?? '';
      _addressCtrl.text = data['address'] ?? '';
      _phoneCtrl.text = data['phone'] ?? '';
      _logoUrlCtrl.text = data['logoUrl'] ?? '';
    }
    if (mounted) setState(() => _isLoading = false);
  }

  void _save() async {
    await FirebaseFirestore.instance.collection('stores').doc(widget.ownerId).update({
      'storeName': _nameCtrl.text.trim(),
      'address': _addressCtrl.text.trim(),
      'phone': _phoneCtrl.text.trim(),
      'logoUrl': _logoUrlCtrl.text.trim(),
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profil Toko Berhasil Disimpan!'), backgroundColor: Color(0xFF10B981)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return const Center(child: CircularProgressIndicator());
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24.0),
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(28.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF4F46E5).withOpacity(0.12),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(Icons.storefront_rounded, color: Color(0xFF4F46E5), size: 28),
                      ),
                      const SizedBox(width: 14),
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Pengaturan Profil Toko', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                          Text('Nama toko digunakan untuk login staff & identitas struk', style: TextStyle(color: Colors.grey, fontSize: 12)),
                        ],
                      ),
                    ],
                  ),
                  const Divider(height: 32),
                  TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Nama Toko')),
                  const SizedBox(height: 16),
                  TextField(controller: _addressCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Alamat Toko')),
                  const SizedBox(height: 16),
                  TextField(controller: _phoneCtrl, decoration: const InputDecoration(labelText: 'No HP / WhatsApp Toko')),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _logoUrlCtrl,
                    decoration: const InputDecoration(
                      labelText: 'URL Gambar Logo Toko (Opsional)',
                      helperText: 'Tempel link gambar logo toko jika ada',
                    ),
                  ),
                  const SizedBox(height: 28),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4F46E5),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: const Icon(Icons.save_rounded),
                      label: const Text('Simpan Profil Toko', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                      onPressed: _save,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ==========================================
// 5. ROLE STAFF ADMIN (HANYA MENU BARANG)
// ==========================================
class AdminSingleMenuScreen extends StatelessWidget {
  final String ownerId;
  final String storeName;
  final String staffName;
  final VoidCallback toggleTheme;
  final bool isDarkMode;

  const AdminSingleMenuScreen({
    Key? key,
    required this.ownerId,
    required this.storeName,
    required this.staffName,
    required this.toggleTheme,
    required this.isDarkMode,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF4F46E5).withOpacity(0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text('ADMIN', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF4F46E5))),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text('$staffName • $storeName', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(isDarkMode ? Icons.light_mode_rounded : Icons.dark_mode_rounded),
            onPressed: toggleTheme,
          ),
          IconButton(
            icon: const Icon(Icons.logout_rounded, color: Colors.redAccent),
            tooltip: 'Logout',
            onPressed: () async {
              final prefs = await SharedPreferences.getInstance();
              await prefs.clear();
              if (context.mounted) {
                Navigator.pushAndRemoveUntil(
                  context,
                  MaterialPageRoute(builder: (_) => LoginSelectionScreen(toggleTheme: toggleTheme, isDarkMode: isDarkMode)),
                  (route) => false,
                );
              }
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ProductManagementView(ownerId: ownerId),
    );
  }
}

// ==========================================
// 6. ROLE STAFF KASIR (HANYA MENU KASIR)
// ==========================================
class KasirSingleMenuScreen extends StatelessWidget {
  final String ownerId;
  final String storeName;
  final String staffName;
  final VoidCallback toggleTheme;
  final bool isDarkMode;

  const KasirSingleMenuScreen({
    Key? key,
    required this.ownerId,
    required this.storeName,
    required this.staffName,
    required this.toggleTheme,
    required this.isDarkMode,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withOpacity(0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text('KASIR', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF10B981))),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text('$staffName • $storeName', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(isDarkMode ? Icons.light_mode_rounded : Icons.dark_mode_rounded),
            onPressed: toggleTheme,
          ),
          IconButton(
            icon: const Icon(Icons.logout_rounded, color: Colors.redAccent),
            tooltip: 'Logout',
            onPressed: () async {
              final prefs = await SharedPreferences.getInstance();
              await prefs.clear();
              if (context.mounted) {
                Navigator.pushAndRemoveUntil(
                  context,
                  MaterialPageRoute(builder: (_) => LoginSelectionScreen(toggleTheme: toggleTheme, isDarkMode: isDarkMode)),
                  (route) => false,
                );
              }
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: CashierView(ownerId: ownerId, storeName: storeName),
    );
  }
}
