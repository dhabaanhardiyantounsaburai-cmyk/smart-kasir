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
        colorSchemeSeed: Colors.indigo,
        scaffoldBackgroundColor: const Color(0xFFF8FAFC),
        cardTheme: CardThemeData(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: Colors.grey.shade200),
          ),
          color: Colors.white,
        ),
        appBarTheme: const AppBarTheme(
          elevation: 0,
          backgroundColor: Colors.white,
          foregroundColor: Color(0xFF1E293B),
        ),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        brightness: Brightness.dark,
        colorSchemeSeed: Colors.indigo,
        scaffoldBackgroundColor: const Color(0xFF0F172A),
        cardTheme: CardThemeData(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: Colors.grey.shade800),
          ),
          color: const Color(0xFF1E293B),
        ),
        appBarTheme: const AppBarTheme(
          elevation: 0,
          backgroundColor: Color(0xFF1E293B),
          foregroundColor: Colors.white,
        ),
        useMaterial3: true,
      ),
      home: SessionGate(toggleTheme: toggleTheme, isDarkMode: _isDarkMode),
    );
  }
}

// Wrapper untuk menjaga sesi tetap aktif saat browser di-refresh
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
          _targetScreen = SuperUserDashboard(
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

    // 3. Jika tidak ada sesi
    if (mounted) {
      setState(() {
        _targetScreen = LoginSelectionScreen(toggleTheme: widget.toggleTheme, isDarkMode: widget.isDarkMode);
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
    return _targetScreen ?? LoginSelectionScreen(toggleTheme: widget.toggleTheme, isDarkMode: widget.isDarkMode);
  }
}

// ==========================================
// 1. HALAMAN PILIHAN LOGIN (MODERN UI)
// ==========================================
class LoginSelectionScreen extends StatelessWidget {
  final VoidCallback toggleTheme;
  final bool isDarkMode;
  const LoginSelectionScreen({Key? key, required this.toggleTheme, required this.isDarkMode}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        actions: [
          IconButton(
            icon: Icon(isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded),
            tooltip: 'Ganti Tema',
            onPressed: toggleTheme,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Container(
            width: 440,
            padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 40),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: isDark ? Colors.grey.shade800 : Colors.grey.shade200),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(isDark ? 0.3 : 0.05),
                  blurRadius: 25,
                  offset: const Offset(0, 10),
                )
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Colors.indigo.withOpacity(0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.point_of_sale_rounded, size: 52, color: Colors.indigo),
                ),
                const SizedBox(height: 20),
                const Text(
                  'Smart Kasir POS',
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold, letterSpacing: -0.5),
                ),
                const SizedBox(height: 6),
                Text(
                  'Sistem Kasir & Manajemen Toko Modern',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: isDark ? Colors.grey.shade400 : Colors.grey.shade600, fontSize: 14),
                ),
                const SizedBox(height: 36),
                
                // Tombol Login Owner
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.indigo,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    icon: const Icon(Icons.admin_panel_settings_rounded),
                    label: const Text('Login sebagai Owner', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => OwnerLoginScreen(toggleTheme: toggleTheme, isDarkMode: isDarkMode)),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 14),

                // Tombol Login Staff
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: isDark ? Colors.indigo.shade300 : Colors.indigo,
                      side: BorderSide(color: isDark ? Colors.indigo.shade400 : Colors.indigo, width: 1.5),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    icon: const Icon(Icons.badge_rounded),
                    label: const Text('Login sebagai Staff', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => StaffLoginScreen(toggleTheme: toggleTheme, isDarkMode: isDarkMode)),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 28),
                Text('v2.0 Modern POS UI', style: TextStyle(fontSize: 12, color: Colors.grey.shade500)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}


// ==========================================
// 2. HALAMAN LOGIN OWNER (MODERN)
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
              builder: (_) => SuperUserDashboard(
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
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: isDark ? Colors.grey.shade800 : Colors.grey.shade200),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.red.withOpacity(0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.shield_rounded, size: 48, color: Colors.red),
                ),
                const SizedBox(height: 16),
                const Text('Portal Pemilik Toko', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Text(
                  'Masuk dengan Akun Google untuk mengelola seluruh sistem kasir dan toko Anda.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: isDark ? Colors.grey.shade400 : Colors.grey.shade600, fontSize: 13),
                ),
                const SizedBox(height: 32),
                _isLoading
                    ? const CircularProgressIndicator()
                    : SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.red.shade600,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          icon: const Icon(Icons.g_mobiledata_rounded, size: 28),
                          label: const Text('Sign in with Google', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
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
// 3. HALAMAN LOGIN STAFF (MODERN + DIAGNOSTIK)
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
      setState(() => _debugLog += 'Gagal: Kolom input belum lengkap!\n');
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

      // Simpan sesi staff ke SharedPreferences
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
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: isDark ? Colors.grey.shade800 : Colors.grey.shade200),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.indigo.withOpacity(0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.people_alt_rounded, size: 48, color: Colors.indigo),
                ),
                const SizedBox(height: 16),
                const Text('Portal Karyawan', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Text('Masuk sesuai role tugas Anda (Admin / Kasir)', style: TextStyle(color: Colors.grey.shade500, fontSize: 13)),
                const SizedBox(height: 28),
                TextField(
                  controller: _storeNameCtrl,
                  decoration: InputDecoration(
                    labelText: 'Nama Toko',
                    prefixIcon: const Icon(Icons.storefront_rounded),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _userCtrl,
                  decoration: InputDecoration(
                    labelText: 'Username',
                    prefixIcon: const Icon(Icons.person_rounded),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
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
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 26),
                _isLoading
                    ? const CircularProgressIndicator()
                    : SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.indigo,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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
                      borderRadius: BorderRadius.circular(10),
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
// 4. DASHBOARD SUPER USER (MODERN RESPONSIVE)
// ==========================================
class SuperUserDashboard extends StatefulWidget {
  final String ownerId;
  final VoidCallback toggleTheme;
  final bool isDarkMode;
  const SuperUserDashboard({
    Key? key,
    required this.ownerId,
    required this.toggleTheme,
    required this.isDarkMode,
  }) : super(key: key);

  @override
  State<SuperUserDashboard> createState() => _SuperUserDashboardState();
}

class _SuperUserDashboardState extends State<SuperUserDashboard> {
  int _selectedIndex = 0;
  String _storeName = 'Memuat...';

  @override
  void initState() {
    super.initState();
    _loadStoreInfo();
  }

  void _loadStoreInfo() async {
    final doc = await FirebaseFirestore.instance.collection('stores').doc(widget.ownerId).get();
    if (doc.exists && mounted) {
      setState(() {
        _storeName = doc.data()?['storeName'] ?? 'Toko Saya';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isMobile = MediaQuery.of(context).size.width < 768;

    final screens = [
      StoreProfileView(ownerId: widget.ownerId, onUpdate: _loadStoreInfo),
      StaffManagementView(ownerId: widget.ownerId),
      ProductManagementView(ownerId: widget.ownerId),
      CashierView(ownerId: widget.ownerId, storeName: _storeName),
    ];

    final screenTitles = ['Profil Toko', 'Kelola Staff', 'Stok & Barang', 'Kasir POS'];

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.indigo.withOpacity(0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text('SUPER USER', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Colors.indigo)),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(_storeName, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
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
                    builder: (_) => LoginSelectionScreen(toggleTheme: widget.toggleTheme, isDarkMode: widget.isDarkMode),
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
              onDestinationSelected: (idx) => setState(() => _selectedIndex = idx),
              destinations: const [
                NavigationDestination(icon: Icon(Icons.storefront_rounded), label: 'Profil'),
                NavigationDestination(icon: Icon(Icons.badge_rounded), label: 'Staff'),
                NavigationDestination(icon: Icon(Icons.inventory_2_rounded), label: 'Barang'),
                NavigationDestination(icon: Icon(Icons.point_of_sale_rounded), label: 'Kasir'),
              ],
            )
          : null,
      body: Row(
        children: [
          if (!isMobile)
            NavigationRail(
              backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
              selectedIndex: _selectedIndex,
              onDestinationSelected: (idx) => setState(() => _selectedIndex = idx),
              labelType: NavigationRailLabelType.all,
              destinations: const [
                NavigationRailDestination(icon: Icon(Icons.storefront_rounded), label: Text('Profil')),
                NavigationRailDestination(icon: Icon(Icons.badge_rounded), label: Text('Staff')),
                NavigationRailDestination(icon: Icon(Icons.inventory_2_rounded), label: Text('Barang')),
                NavigationRailDestination(icon: Icon(Icons.point_of_sale_rounded), label: Text('Kasir')),
              ],
            ),
          if (!isMobile) const VerticalDivider(thickness: 1, width: 1),
          Expanded(child: screens[_selectedIndex]),
        ],
      ),
    );
  }
}

// ==========================================
// MENU 1: PROFIL TOKO (MODERN CARD)
// ==========================================
class StoreProfileView extends StatefulWidget {
  final String ownerId;
  final VoidCallback onUpdate;
  const StoreProfileView({Key? key, required this.ownerId, required this.onUpdate}) : super(key: key);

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
    widget.onUpdate();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profil Toko Berhasil Diperbarui!'), backgroundColor: Colors.green),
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
          constraints: const BoxConstraints(maxWidth: 600),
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
                        decoration: BoxDecoration(color: Colors.indigo.withOpacity(0.1), borderRadius: BorderRadius.circular(12)),
                        child: const Icon(Icons.storefront_rounded, color: Colors.indigo, size: 28),
                      ),
                      const SizedBox(width: 14),
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Informasi Toko', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                          Text('Data ini tampil di bukti struk dan identitas toko', style: TextStyle(color: Colors.grey, fontSize: 12)),
                        ],
                      ),
                    ],
                  ),
                  const Divider(height: 32),
                  TextField(controller: _nameCtrl, decoration: InputDecoration(labelText: 'Nama Toko', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)))),
                  const SizedBox(height: 16),
                  TextField(controller: _addressCtrl, maxLines: 2, decoration: InputDecoration(labelText: 'Alamat Toko', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)))),
                  const SizedBox(height: 16),
                  TextField(controller: _phoneCtrl, decoration: InputDecoration(labelText: 'Nomor WhatsApp / HP', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)))),
                  const SizedBox(height: 16),
                  TextField(controller: _logoUrlCtrl, decoration: InputDecoration(labelText: 'URL Gambar Logo Toko', helperText: 'Opsional: masukkan tautan link gambar logo', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)))),
                  const SizedBox(height: 28),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.indigo,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.save_rounded),
                      label: const Text('Simpan Perubahan', style: TextStyle(fontWeight: FontWeight.bold)),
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
// MENU 2: MANAJEMEN STAFF (RESPONSIVE)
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
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Staff Berhasil Ditambahkan!'), backgroundColor: Colors.green));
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
            TextField(controller: _nameCtrl, decoration: InputDecoration(labelText: 'Nama Karyawan', border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)))),
            const SizedBox(height: 12),
            TextField(controller: _userCtrl, decoration: InputDecoration(labelText: 'Username Login', border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)))),
            const SizedBox(height: 12),
            TextField(controller: _passwordCtrl, decoration: InputDecoration(labelText: 'Password', border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)))),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _selectedRole,
              decoration: InputDecoration(labelText: 'Hak Akses / Posisi', border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
              items: const [
                DropdownMenuItem(value: 'Admin', child: Text('Admin (Kelola Barang)')),
                DropdownMenuItem(value: 'Kasir', child: Text('Kasir (Transaksi)')),
              ],
              onChanged: (v) => setState(() => _selectedRole = v!),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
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
                        backgroundColor: isKasir ? Colors.green.withOpacity(0.15) : Colors.blue.withOpacity(0.15),
                        child: Icon(isKasir ? Icons.point_of_sale_rounded : Icons.admin_panel_settings_rounded,
                            color: isKasir ? Colors.green.shade700 : Colors.blue.shade700),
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
      padding: const EdgeInsets.all(24.0),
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
// MENU 3: MANAJEMEN BARANG (MODERN LIST)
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
      _priceCtrl.text = (d['price'] ?? 0).toString();
      _stockCtrl.text = (d['stock'] ?? 0).toString();
    } else {
      _nameCtrl.clear();
      _priceCtrl.clear();
      _stockCtrl.clear();
    }

    showDialog(
      context: context,
      builder: (c) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(doc == null ? 'Input Barang Baru' : 'Edit Barang / Stok'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: _nameCtrl, decoration: InputDecoration(labelText: 'Nama Produk', border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)))),
            const SizedBox(height: 12),
            TextField(controller: _priceCtrl, decoration: InputDecoration(labelText: 'Harga Jual (Rp)', border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))), keyboardType: TextInputType.number),
            const SizedBox(height: 12),
            TextField(controller: _stockCtrl, decoration: InputDecoration(labelText: 'Jumlah Stok', border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))), keyboardType: TextInputType.number),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo, foregroundColor: Colors.white),
            onPressed: () async {
              final name = _nameCtrl.text.trim();
              final price = double.tryParse(_priceCtrl.text) ?? 0;
              final stock = int.tryParse(_stockCtrl.text) ?? 0;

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
              Navigator.pop(c);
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: InputDecoration(
                    hintText: 'Cari barang...',
                    prefixIcon: const Icon(Icons.search_rounded),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onChanged: (v) => setState(() => _searchQuery = v.toLowerCase()),
                ),
              ),
              const SizedBox(width: 14),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.indigo,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Tambah Barang', style: TextStyle(fontWeight: FontWeight.bold)),
                onPressed: () => _showAddOrEditDialog(),
              ),
            ],
          ),
          const SizedBox(height: 16),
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
                    final stock = d['stock'] ?? 0;
                    return ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
                      title: Text(d['name'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                      subtitle: Text('Rp ${(d['price'] ?? 0).toInt()}  |  Stok: $stock unit',
                          style: TextStyle(color: stock <= 0 ? Colors.red : Colors.grey.shade700, fontWeight: FontWeight.w500)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.edit_rounded, size: 20, color: Colors.blue),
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
    );
  }
}

// ==========================================
// MENU 4: KASIR MODERN (POS RESPONSIF)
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

  void _processPayment() async {
    if (_cart.isEmpty) return;

    final batch = FirebaseFirestore.instance.batch();
    final transRef = FirebaseFirestore.instance
        .collection('stores')
        .doc(widget.ownerId)
        .collection('transactions')
        .doc();

    batch.set(transRef, {
      'total': _totalPrice,
      'itemCount': _cart.fold<int>(0, (s, i) => s + i.qty),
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

    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: Colors.green.withOpacity(0.12), shape: BoxShape.circle),
              child: const Icon(Icons.check_circle_rounded, color: Colors.green, size: 54),
            ),
            const SizedBox(height: 16),
            const Text('Pembayaran Berhasil!', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text('Total Transaksi: Rp ${_totalPrice.toInt()}', style: const TextStyle(fontSize: 16, color: Colors.green, fontWeight: FontWeight.bold)),
          ],
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.indigo,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () {
              Navigator.pop(context);
              setState(() => _cart.clear());
            },
            child: const Text('Transaksi Baru'),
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
        .snapshots();

    final isMobile = MediaQuery.of(context).size.width < 800;

    final cartPanel = Card(
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Keranjang Kasir', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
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
                          Icon(Icons.shopping_cart_outlined, size: 48, color: Colors.grey.shade400),
                          const SizedBox(height: 8),
                          Text('Belum ada barang dipilih', style: TextStyle(color: Colors.grey.shade500)),
                        ],
                      ),
                    )
                  : ListView.builder(
                      itemCount: _cart.length,
                      itemBuilder: (context, i) {
                        final item = _cart[i];
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6.0),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(item.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                                    Text('Rp ${item.price.toInt()} x ${item.qty} = Rp ${item.subTotal.toInt()}',
                                        style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                                  ],
                                ),
                              ),
                              Row(
                                children: [
                                  IconButton(
                                    icon: const Icon(Icons.remove_circle_outline_rounded, size: 20),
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
                                  Text('${item.qty}', style: const TextStyle(fontWeight: FontWeight.bold)),
                                  IconButton(
                                    icon: const Icon(Icons.add_circle_outline_rounded, size: 20),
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
                const Text('Total Pembayaran', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                Text('Rp ${_totalPrice.toInt()}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.green)),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green.shade600,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _cart.isEmpty ? null : _processPayment,
                child: const Text('PROSES BAYAR (SELESAI)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    );

    final productGrid = Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              decoration: InputDecoration(
                hintText: 'Cari menu / produk...',
                prefixIcon: const Icon(Icons.search_rounded),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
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

                  if (docs.isEmpty) return const Center(child: Text('Barang tidak ditemukan.'));

                  return ListView.separated(
                    itemCount: docs.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final d = docs[i].data() as Map<String, dynamic>;
                      final stock = d['stock'] ?? 0;
                      return ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        title: Text(d['name'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                        subtitle: Text('Rp ${(d['price'] ?? 0).toInt()}  •  Stok: $stock',
                            style: TextStyle(color: stock <= 0 ? Colors.red : Colors.green.shade700, fontWeight: FontWeight.w600)),
                        trailing: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.indigo,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                          ),
                          onPressed: stock > 0 ? () => _addToCart(docs[i].id, d['name'] ?? '', (d['price'] ?? 0).toDouble(), stock) : null,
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
        child: Scaffold(
          appBar: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.grid_view_rounded), text: 'Produk'),
              Tab(icon: Icon(Icons.shopping_bag_outlined), text: 'Keranjang'),
            ],
          ),
          body: TabBarView(
            children: [
              Padding(padding: const EdgeInsets.all(12), child: productGrid),
              Padding(padding: const EdgeInsets.all(12), child: cartPanel),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Row(
        children: [
          Expanded(flex: 3, child: productGrid),
          const SizedBox(width: 14),
          Expanded(flex: 2, child: cartPanel),
        ],
      ),
    );
  }
}

// ==========================================
// 5. ROLE STAFF ADMIN (SINGLE MENU)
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
        title: Text('Admin Barang: $staffName ($storeName)'),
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
// 6. ROLE STAFF KASIR (SINGLE MENU)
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
        title: Text('Kasir: $staffName ($storeName)'),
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
