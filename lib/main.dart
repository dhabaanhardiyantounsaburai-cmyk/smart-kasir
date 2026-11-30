import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'firebase_options.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  runApp(const SmartKasirApp());
}

class SmartKasirApp extends StatelessWidget {
  const SmartKasirApp({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Smart Kasir',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
        useMaterial3: true,
      ),
      home: const LoginSelectionScreen(),
    );
  }
}

// ==========================================
// 1. HALAMAN PILIHAN LOGIN (OWNER / STAFF)
// ==========================================
class LoginSelectionScreen extends StatelessWidget {
  const LoginSelectionScreen({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[100],
      body: Center(
        child: Container(
          width: 420,
          padding: const EdgeInsets.all(32),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 15)],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.point_of_sale_rounded, size: 70, color: Colors.indigo),
              const SizedBox(height: 12),
              const Text(
                'Smart Kasir',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: Colors.indigo),
              ),
              const Text('Aplikasi Kasir & Inventaris Pintar', style: TextStyle(color: Colors.grey)),
              const SizedBox(height: 36),
              
              // Tombol Login Owner
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.indigo,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.admin_panel_settings),
                  label: const Text('Login sebagai Owner', style: TextStyle(fontSize: 16)),
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const OwnerLoginScreen()),
                    );
                  },
                ),
              ),
              const SizedBox(height: 16),

              // Tombol Login Staff
              SizedBox(
                width: double.infinity,
                height: 50,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.indigo,
                    side: const BorderSide(color: Colors.indigo, width: 1.5),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.badge_outlined),
                  label: const Text('Login sebagai Staff', style: TextStyle(fontSize: 16)),
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const StaffLoginScreen()),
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
// 2. HALAMAN LOGIN OWNER (BY GOOGLE)
// ==========================================
class OwnerLoginScreen extends StatefulWidget {
  const OwnerLoginScreen({Key? key}) : super(key: key);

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
        // Ambil data toko atau buat default jika belum ada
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
            MaterialPageRoute(builder: (_) => SuperUserDashboard(ownerId: user.uid)),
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
    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(title: const Text('Login Owner')),
      body: Center(
        child: Container(
          width: 380,
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 10)],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.shield, size: 60, color: Colors.indigo),
              const SizedBox(height: 12),
              const Text('Akses Owner / Super User', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              const Text('Silakan masuk dengan akun Google terdaftar', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey)),
              const SizedBox(height: 32),
              _isLoading
                  ? const CircularProgressIndicator()
                  : SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.red[600],
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        icon: const Icon(Icons.g_mobiledata, size: 28),
                        label: const Text('Sign in with Google', style: TextStyle(fontSize: 16)),
                        onPressed: _loginWithGoogle,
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
// 3. HALAMAN LOGIN STAFF (3 KOLOM)
// ==========================================
class StaffLoginScreen extends StatefulWidget {
  const StaffLoginScreen({Key? key}) : super(key: key);

  @override
  State<StaffLoginScreen> createState() => _StaffLoginScreenState();
}

class _StaffLoginScreenState extends State<StaffLoginScreen> {
  final _storeNameCtrl = TextEditingController();
  final _userCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  bool _isLoading = false;

  Future<void> _loginStaff() async {
    final storeName = _storeNameCtrl.text.trim();
    final username = _userCtrl.text.trim();
    final password = _passwordCtrl.text.trim();

    if (storeName.isEmpty || username.isEmpty || password.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Semua kolom wajib diisi!')),
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      // 1. Cari Toko berdasarkan Nama Toko
      final storeSnap = await FirebaseFirestore.instance
          .collection('stores')
          .where('storeName', isEqualTo: storeName)
          .limit(1)
          .get();

      if (storeSnap.docs.isEmpty) {
        throw 'Toko dengan nama "$storeName" tidak ditemukan!';
      }

      final ownerId = storeSnap.docs.first.id;

      // 2. Cari Staff di dalam toko tersebut
      final staffSnap = await FirebaseFirestore.instance
          .collection('stores')
          .doc(ownerId)
          .collection('staffs')
          .where('username', isEqualTo: username)
          .where('password', isEqualTo: password)
          .limit(1)
          .get();

      if (staffSnap.docs.isEmpty) {
        throw 'Username atau Password salah!';
      }

      final staffData = staffSnap.docs.first.data();
      final role = staffData['role'] as String; // "admin" atau "kasir"
      final staffName = staffData['name'] as String;

      if (!mounted) return;

      // 3. Routing sesuai Role
      if (role.toLowerCase() == 'admin') {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(
            builder: (_) => AdminSingleMenuScreen(
              ownerId: ownerId,
              storeName: storeName,
              staffName: staffName,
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
              storeName: storeName,
              staffName: staffName,
            ),
          ),
          (route) => false,
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(title: const Text('Login Staff')),
      body: Center(
        child: Container(
          width: 400,
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 10)],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.people_alt, size: 55, color: Colors.indigo),
              const SizedBox(height: 12),
              const Text('Portal Masuk Staff', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 24),
              TextField(
                controller: _storeNameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nama Toko',
                  prefixIcon: Icon(Icons.store),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _userCtrl,
                decoration: const InputDecoration(
                  labelText: 'Username',
                  prefixIcon: Icon(Icons.person),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _passwordCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Password',
                  prefixIcon: Icon(Icons.lock),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 28),
              _isLoading
                  ? const CircularProgressIndicator()
                  : SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.indigo,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        onPressed: _loginStaff,
                        child: const Text('Masuk Sekarang', style: TextStyle(fontSize: 16)),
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
// 4. DASHBOARD SUPER USER (OWNER - 4 MENU)
// ==========================================
class SuperUserDashboard extends StatefulWidget {
  final String ownerId;
  const SuperUserDashboard({Key? key, required this.ownerId}) : super(key: key);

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
    final screens = [
      StoreProfileView(ownerId: widget.ownerId, onUpdate: _loadStoreInfo),
      StaffManagementView(ownerId: widget.ownerId),
      ProductManagementView(ownerId: widget.ownerId),
      CashierView(ownerId: widget.ownerId, storeName: _storeName),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text('Owner: $_storeName'),
        backgroundColor: Colors.indigo,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Logout',
            onPressed: () async {
              await FirebaseAuth.instance.signOut();
              if (mounted) {
                Navigator.pushAndRemoveUntil(
                  context,
                  MaterialPageRoute(builder: (_) => const LoginSelectionScreen()),
                  (route) => false,
                );
              }
            },
          ),
        ],
      ),
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: _selectedIndex,
            onDestinationSelected: (idx) => setState(() => _selectedIndex = idx),
            labelType: NavigationRailLabelType.all,
            destinations: const [
              NavigationRailDestination(icon: Icon(Icons.store), label: Text('Profil Toko')),
              NavigationRailDestination(icon: Icon(Icons.badge), label: Text('Staff')),
              NavigationRailDestination(icon: Icon(Icons.inventory_2), label: Text('Barang')),
              NavigationRailDestination(icon: Icon(Icons.point_of_sale), label: Text('Kasir')),
            ],
          ),
          const VerticalDivider(thickness: 1, width: 1),
          Expanded(child: screens[_selectedIndex]),
        ],
      ),
    );
  }
}

// ==========================================
// MENU 1: PROFIL TOKO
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
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Profil Toko Disimpan!')));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return const Center(child: CircularProgressIndicator());
    return Padding(
      padding: const EdgeInsets.all(28.0),
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 550),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Pengaturan Profil Toko', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
              const SizedBox(height: 20),
              TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Nama Toko', border: OutlineInputBorder())),
              const SizedBox(height: 14),
              TextField(controller: _addressCtrl, decoration: const InputDecoration(labelText: 'Alamat Toko', border: OutlineInputBorder())),
              const SizedBox(height: 14),
              TextField(controller: _phoneCtrl, decoration: const InputDecoration(labelText: 'No HP Toko', border: OutlineInputBorder())),
              const SizedBox(height: 14),
              TextField(controller: _logoUrlCtrl, decoration: const InputDecoration(labelText: 'URL Logo Toko (Gambar)', border: OutlineInputBorder())),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.indigo,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                ),
                icon: const Icon(Icons.save),
                label: const Text('Simpan Perubahan'),
                onPressed: _save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ==========================================
// MENU 2: MANAJEMEN STAFF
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
  String _selectedRole = 'Admin'; // Admin atau Kasir

  void _addStaff() async {
    final name = _nameCtrl.text.trim();
    final user = _userCtrl.text.trim();
    final pass = _passwordCtrl.text.trim();

    if (name.isEmpty || user.isEmpty || pass.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Isi semua data staff!')));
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
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Staff Berhasil Ditambahkan!')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final staffRef = FirebaseFirestore.instance
        .collection('stores')
        .doc(widget.ownerId)
        .collection('staffs')
        .snapshots();

    return Padding(
      padding: const EdgeInsets.all(24.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Form Tambah Staff
          SizedBox(
            width: 320,
            child: Card(
              elevation: 2,
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Tambah Staff Baru', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 14),
                    TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Nama Karyawan', border: OutlineInputBorder())),
                    const SizedBox(height: 12),
                    TextField(controller: _userCtrl, decoration: const InputDecoration(labelText: 'User / ID Login', border: OutlineInputBorder())),
                    const SizedBox(height: 12),
                    TextField(controller: _passwordCtrl, decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder())),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: _selectedRole,
                      decoration: const InputDecoration(labelText: 'Posisi / Role', border: OutlineInputBorder()),
                      items: const [
                        DropdownMenuItem(value: 'Admin', child: Text('Admin (Kelola Barang)')),
                        DropdownMenuItem(value: 'Kasir', child: Text('Kasir (Transaksi)')),
                      ],
                      onChanged: (v) => setState(() => _selectedRole = v!),
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo, foregroundColor: Colors.white),
                        onPressed: _addStaff,
                        child: const Text('Buat Akun Staff'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 24),
          // Daftar Staff
          Expanded(
            child: Card(
              elevation: 2,
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Daftar Karyawan / Staff', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    const Divider(),
                    Expanded(
                      child: StreamBuilder<QuerySnapshot>(
                        stream: staffRef,
                        builder: (context, snap) {
                          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                          final docs = snap.data!.docs;
                          if (docs.isEmpty) return const Center(child: Text('Belum ada staff. Tambahkan staff di sebelah kiri.'));
                          return ListView.builder(
                            itemCount: docs.length,
                            itemBuilder: (context, i) {
                              final d = docs[i].data() as Map<String, dynamic>;
                              final isKasir = (d['role'] ?? '') == 'kasir';
                              return ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: isKasir ? Colors.green[100] : Colors.blue[100],
                                  child: Icon(isKasir ? Icons.point_of_sale : Icons.admin_panel_settings,
                                      color: isKasir ? Colors.green[800] : Colors.blue[800]),
                                ),
                                title: Text('${d['name']} (${d['username']})'),
                                subtitle: Text('Posisi: ${(d['role'] ?? '').toUpperCase()}  |  Password: ${d['password']}'),
                                trailing: IconButton(
                                  icon: const Icon(Icons.delete, color: Colors.red),
                                  onPressed: () => docs[i].reference.delete(),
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
          ),
        ],
      ),
    );
  }
}

// ==========================================
// MENU 3: MANAJEMEN BARANG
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
        title: Text(doc == null ? 'Input Barang Baru' : 'Ubah Barang / Stok / Harga'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Nama Barang')),
            TextField(controller: _priceCtrl, decoration: const InputDecoration(labelText: 'Harga Satuan (Rp)'), keyboardType: TextInputType.number),
            TextField(controller: _stockCtrl, decoration: const InputDecoration(labelText: 'Stok Barang'), keyboardType: TextInputType.number),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
          ElevatedButton(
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
      padding: const EdgeInsets.all(24.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Stok & Manajemen Barang', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo, foregroundColor: Colors.white),
                icon: const Icon(Icons.add),
                label: const Text('Input Barang Baru'),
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
                final docs = snap.data!.docs;
                if (docs.isEmpty) return const Center(child: Text('Belum ada barang di toko ini.'));

                return ListView.separated(
                  itemCount: docs.length,
                  separatorBuilder: (_, __) => const Divider(),
                  itemBuilder: (context, i) {
                    final d = docs[i].data() as Map<String, dynamic>;
                    final stock = d['stock'] ?? 0;
                    return ListTile(
                      leading: CircleAvatar(
                        backgroundColor: stock > 0 ? Colors.indigo[50] : Colors.red[50],
                        child: Icon(Icons.inventory, color: stock > 0 ? Colors.indigo : Colors.red),
                      ),
                      title: Text(d['name'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      subtitle: Text('Harga: Rp ${(d['price'] ?? 0).toInt()}  |  Sisa Stok: $stock unit',
                          style: TextStyle(color: stock <= 5 ? Colors.red : Colors.black87)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.edit, color: Colors.blue),
                            tooltip: 'Ubah Harga / Stok',
                            onPressed: () => _showAddOrEditDialog(docs[i]),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete, color: Colors.red),
                            tooltip: 'Hapus Barang',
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
// MENU 4: KASIR (TRANSAKSI)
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

  _CashierItem({
    required this.id,
    required this.name,
    required this.price,
    required this.qty,
    required this.maxStock,
  });

  double get subTotal => price * qty;
}

class _CashierViewState extends State<CashierView> {
  final List<_CashierItem> _cart = [];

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

    // Kurangi stok barang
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
        title: const Icon(Icons.check_circle, color: Colors.green, size: 55),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Pembayaran Berhasil!', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text('Total Bayar: Rp ${_totalPrice.toInt()}'),
          ],
        ),
        actions: [
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context);
              setState(() => _cart.clear());
            },
            child: const Text('Selesai / Transaksi Baru'),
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

    return Padding(
      padding: const EdgeInsets.all(20.0),
      child: Row(
        children: [
          // Kiri: Daftar Barang
          Expanded(
            flex: 3,
            child: Card(
              elevation: 2,
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Pilih Produk', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    const Divider(),
                    Expanded(
                      child: StreamBuilder<QuerySnapshot>(
                        stream: prodRef,
                        builder: (context, snap) {
                          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                          final docs = snap.data!.docs;
                          if (docs.isEmpty) return const Center(child: Text('Belum ada barang.'));

                          return GridView.builder(
                            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 180,
                              childAspectRatio: 0.9,
                              crossAxisSpacing: 10,
                              mainAxisSpacing: 10,
                            ),
                            itemCount: docs.length,
                            itemBuilder: (context, i) {
                              final d = docs[i].data() as Map<String, dynamic>;
                              final stock = d['stock'] ?? 0;
                              return InkWell(
                                onTap: () => _addToCart(docs[i].id, d['name'] ?? '', (d['price'] ?? 0).toDouble(), stock),
                                child: Container(
                                  decoration: BoxDecoration(
                                    border: Border.all(color: Colors.grey.shade300),
                                    borderRadius: BorderRadius.circular(8),
                                    color: stock > 0 ? Colors.white : Colors.grey[200],
                                  ),
                                  padding: const EdgeInsets.all(8),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Icon(Icons.fastfood, size: 36, color: Colors.indigo),
                                      const SizedBox(height: 6),
                                      Text(d['name'] ?? '', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold)),
                                      Text('Rp ${(d['price'] ?? 0).toInt()}', style: const TextStyle(color: Colors.green, fontWeight: FontWeight.w600)),
                                      Text('Stok: $stock', style: TextStyle(fontSize: 12, color: stock > 0 ? Colors.grey : Colors.red)),
                                    ],
                                  ),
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
          ),
          const SizedBox(width: 16),
          // Kanan: Keranjang & Pembayaran
          Expanded(
            flex: 2,
            child: Card(
              elevation: 3,
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Detail Transaksi Kasir', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    const Divider(),
                    Expanded(
                      child: _cart.isEmpty
                          ? const Center(child: Text('Keranjang masih kosong'))
                          : ListView.builder(
                              itemCount: _cart.length,
                              itemBuilder: (context, i) {
                                final item = _cart[i];
                                return ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(item.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                                  subtitle: Text('Rp ${item.price.toInt()} x ${item.qty} = Rp ${item.subTotal.toInt()}'),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        icon: const Icon(Icons.remove_circle_outline),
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
                                      Text('${item.qty}'),
                                      IconButton(
                                        icon: const Icon(Icons.add_circle_outline),
                                        onPressed: () {
                                          if (item.qty < item.maxStock) {
                                            setState(() => item.qty++);
                                          }
                                        },
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                    const Divider(thickness: 2),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Total Harga:', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                        Text('Rp ${_totalPrice.toInt()}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.green)),
                      ],
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.green,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        onPressed: _cart.isEmpty ? null : _processPayment,
                        child: const Text('BAYAR SEKARANG', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ==========================================
// 5. ROLE STAFF ADMIN: HANYA MENU BARANG
// ==========================================
class AdminSingleMenuScreen extends StatelessWidget {
  final String ownerId;
  final String storeName;
  final String staffName;

  const AdminSingleMenuScreen({
    Key? key,
    required this.ownerId,
    required this.storeName,
    required this.staffName,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Admin Barang: $staffName ($storeName)'),
        backgroundColor: Colors.blue[800],
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Logout',
            onPressed: () {
              Navigator.pushAndRemoveUntil(
                context,
                MaterialPageRoute(builder: (_) => const LoginSelectionScreen()),
                (route) => false,
              );
            },
          ),
        ],
      ),
      body: ProductManagementView(ownerId: ownerId),
    );
  }
}

// ==========================================
// 6. ROLE STAFF KASIR: HANYA MENU KASIR
// ==========================================
class KasirSingleMenuScreen extends StatelessWidget {
  final String ownerId;
  final String storeName;
  final String staffName;

  const KasirSingleMenuScreen({
    Key? key,
    required this.ownerId,
    required this.storeName,
    required this.staffName,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Kasir: $staffName ($storeName)'),
        backgroundColor: Colors.green[800],
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Logout',
            onPressed: () {
              Navigator.pushAndRemoveUntil(
                context,
                MaterialPageRoute(builder: (_) => const LoginSelectionScreen()),
                (route) => false,
              );
            },
          ),
        ],
      ),
      body: CashierView(ownerId: ownerId, storeName: storeName),
    );
  }
}
