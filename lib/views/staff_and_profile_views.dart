import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:image_picker/image_picker.dart';
import '../utils.dart';
import '../barcode_service.dart';
import '../voice_qris_service.dart';
import '../printer_service.dart';
import '../owner_notif_service.dart';

// ==========================================
// MANAJEMEN STAFF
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
  Timer? _presenceRefreshTimer;

  @override
  void initState() {
    super.initState();
    // Refresh tiap 25 detik agar status Online/Offline selalu akurat meski tidak ada perubahan Firestore
    _presenceRefreshTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _presenceRefreshTimer?.cancel();
    _nameCtrl.dispose();
    _userCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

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
      'activeDeviceId': '',
      'isOnline': false,
      'createdAt': FieldValue.serverTimestamp(),
    });

    OwnerNotificationService.logStoreActivity(
      ownerId: widget.ownerId,
      type: 'staff_add',
      title: 'Tambah User Staff: $name',
      body: 'Owner menambahkan akun $_selectedRole dengan username "$user".',
      actorName: 'Owner',
      sendPush: false,
    );

    _nameCtrl.clear();
    _userCtrl.clear();
    _passwordCtrl.clear();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Staff Berhasil Ditambahkan!'), backgroundColor: Color(0xFF10B981)),
      );
    }
  }

  Future<void> _resetDeviceSession(DocumentSnapshot doc, String staffName) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Row(
          children: [
            Icon(Icons.phonelink_erase_rounded, color: Color(0xFFF59E0B)),
            SizedBox(width: 8),
            Expanded(child: Text('Reset Sesi Perangkat?', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17))),
          ],
        ),
        content: Text(
          'Akun "$staffName" akan langsung logout otomatis dari perangkat sebelumnya sehingga bisa login di perangkat baru.',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFF59E0B),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Ya, Paksa Logout'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    await doc.reference.update({
      'activeDeviceId': '',
      'isOnline': false,
    });
    OwnerNotificationService.logStoreActivity(
      ownerId: widget.ownerId,
      type: 'staff_reset',
      title: 'Reset Sesi Perangkat: $staffName',
      body: 'Owner memutus sesi perangkat lama akun "$staffName".',
      actorName: 'Owner',
      sendPush: false,
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Sesi perangkat $staffName berhasil di-reset! Sekarang bisa login di perangkat baru.'),
          backgroundColor: const Color(0xFF10B981),
        ),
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
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF06B6D4).withOpacity(0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF06B6D4).withOpacity(0.3)),
              ),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.security_rounded, color: Color(0xFF0891B2), size: 18),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '1 Akun = 1 Perangkat. Jika staff ganti HP/browser tanpa logout, klik tombol Reset Sesi di daftar staff.',
                      style: TextStyle(fontSize: 11.5, color: Color(0xFF0E7490), fontWeight: FontWeight.w500),
                    ),
                  ),
                ],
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
            const Row(
              children: [
                Icon(Icons.groups_rounded, color: Color(0xFF4F46E5)),
                SizedBox(width: 8),
                Text('Daftar Staff & Status Online Live', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ],
            ),
            const Divider(),
            StreamBuilder<QuerySnapshot>(
              stream: staffRef,
              builder: (context, snap) {
                if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                final docs = snap.data!.docs;
                if (docs.isEmpty) {
                  return const Padding(padding: EdgeInsets.all(20), child: Center(child: Text('Belum ada staff.')));
                }
                return ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: docs.length,
                  separatorBuilder: (_, __) => const Divider(),
                  itemBuilder: (context, i) {
                    final d = docs[i].data() as Map<String, dynamic>;
                    final staffName = (d['name'] ?? '').toString();
                    final isKasir = (d['role'] ?? '') == 'kasir';
                    final isOnline = isStaffCurrentlyOnline(d);
                    final activeDeviceId = (d['activeDeviceId'] ?? '').toString();
                    final platform = (d['devicePlatform'] ?? '').toString();
                    final lastSeenTs = d['lastSeen'] as Timestamp?;
                    final lastSeenStr = lastSeenTs != null
                        ? '${formatTanggalPendek(lastSeenTs.toDate())} ${formatJam(lastSeenTs.toDate())}'
                        : 'Belum pernah login';

                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          CircleAvatar(
                            backgroundColor: isKasir
                                ? const Color(0xFF10B981).withOpacity(0.14)
                                : const Color(0xFF4F46E5).withOpacity(0.14),
                            child: Icon(
                              isKasir ? Icons.point_of_sale_rounded : Icons.inventory_2_rounded,
                              color: isKasir ? const Color(0xFF10B981) : const Color(0xFF4F46E5),
                            ),
                          ),
                          Positioned(
                            right: -2,
                            bottom: -2,
                            child: Container(
                              width: 13,
                              height: 13,
                              decoration: BoxDecoration(
                                color: isOnline ? const Color(0xFF10B981) : Colors.redAccent,
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white, width: 2),
                              ),
                            ),
                          ),
                        ],
                      ),
                      title: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Text(staffName, style: const TextStyle(fontWeight: FontWeight.bold)),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: isOnline
                                  ? const Color(0xFF10B981).withOpacity(0.14)
                                  : Colors.redAccent.withOpacity(0.12),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.circle,
                                  size: 8,
                                  color: isOnline ? const Color(0xFF10B981) : Colors.redAccent,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  isOnline
                                      ? 'ONLINE${platform.isNotEmpty ? ' ($platform)' : ''}'
                                      : 'OFFLINE',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: isOnline ? const Color(0xFF059669) : Colors.redAccent,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 2),
                          Text('User: ${d['username']}  •  Role: ${(d['role'] ?? '').toUpperCase()}  •  Pass: ${d['password']}'),
                          const SizedBox(height: 2),
                          Text(
                            isOnline
                                ? 'Aktif sekarang • Terkunci di 1 perangkat'
                                : 'Terakhir aktif: $lastSeenStr${activeDeviceId.isNotEmpty ? ' • Sesi masih terkunci' : ''}',
                            style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500),
                          ),
                        ],
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (activeDeviceId.isNotEmpty)
                            IconButton(
                              tooltip: 'Reset Sesi Perangkat (Paksa Logout)',
                              icon: const Icon(Icons.phonelink_erase_rounded, color: Color(0xFFF59E0B)),
                              onPressed: () => _resetDeviceSession(docs[i], staffName),
                            ),
                          IconButton(
                            tooltip: 'Hapus Staff',
                            icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
                            onPressed: () async {
                              final roleStr = isKasir ? 'Kasir' : 'Admin';
                              await docs[i].reference.delete();
                              OwnerNotificationService.logStoreActivity(
                                ownerId: widget.ownerId,
                                type: 'staff_delete',
                                title: 'Hapus User Staff: $staffName',
                                body: 'Owner menghapus akun $roleStr "$staffName".',
                                actorName: 'Owner',
                                sendPush: false,
                              );
                            },
                          ),
                        ],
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
// PROFIL TOKO (UPLOAD LOGO LANGSUNG)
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
  final _qrisCtrl = TextEditingController();
  String _logoBase64 = '';
  String _logoUrl = '';
  bool _voiceEnabled = true;
  bool _qrisBridgeEnabled = false;
  bool _notifAccessGranted = false;
  bool _ownerNotifEnabled = true;
  String _lastQrisLog = '';
  int _paperWidthMm = 58;
  bool _autoPrintEnabled = true;
  bool _isPrinterBusy = false;
  int _settingTab = 0; // 0: Toko, 1: Printer, 2: QRIS & Notif, 3: Reset Data
  bool _isLoading = true;
  bool _isSaving = false;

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
      _qrisCtrl.text = (data['qrisPayload'] ?? '').toString();
      _logoBase64 = (data['logoBase64'] ?? '').toString();
      _logoUrl = (data['logoUrl'] ?? '').toString();
    }
    _voiceEnabled = await isVoiceNotificationEnabled();
    _qrisBridgeEnabled = await QrisOwnerBridge.isEnabled();
    _notifAccessGranted = await QrisOwnerBridge.isAndroidNotificationAccessGranted();
    _ownerNotifEnabled = await OwnerNotificationService.isEnabled();
    _lastQrisLog = await QrisOwnerBridge.getLastQrisLog();
    _paperWidthMm = await ThermalPrinterService.getPaperWidthMm();
    _autoPrintEnabled = await ThermalPrinterService.isAutoPrintEnabled();
    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _pickLogoImage() async {
    try {
      final picker = ImagePicker();
      final XFile? file = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 320,
        maxHeight: 320,
        imageQuality: 72,
      );
      if (file == null) return;

      final bytes = await file.readAsBytes();
      if (bytes.lengthInBytes > 450 * 1024) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Ukuran gambar terlalu besar. Pilih gambar yang lebih kecil (< 450 KB).'),
              backgroundColor: Colors.orange,
            ),
          );
        }
        return;
      }

      setState(() {
        _logoBase64 = base64Encode(bytes);
        _logoUrl = '';
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal memilih gambar: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _save() async {
    setState(() => _isSaving = true);
    try {
      await FirebaseFirestore.instance.collection('stores').doc(widget.ownerId).update({
        'storeName': _nameCtrl.text.trim(),
        'address': _addressCtrl.text.trim(),
        'phone': _phoneCtrl.text.trim(),
        'logoBase64': _logoBase64,
        'logoUrl': _logoUrl,
        'qrisPayload': _qrisCtrl.text.trim(),
      });
      OwnerNotificationService.logStoreActivity(
        ownerId: widget.ownerId,
        type: 'settings_update',
        title: 'Perubahan Setting Toko',
        body: 'Owner memperbarui profil toko "${_nameCtrl.text.trim()}"${_qrisCtrl.text.trim().isNotEmpty ? ' & QRIS aktif' : ''}.',
        actorName: 'Owner',
        sendPush: false,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Profil, Logo & QRIS Toko Berhasil Disimpan!'), backgroundColor: Color(0xFF10B981)),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal menyimpan: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return const Center(child: CircularProgressIndicator());

    Widget buildTabPill(int idx, IconData icon, String label, {Color activeColor = const Color(0xFF4F46E5)}) {
      final active = _settingTab == idx;
      return InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => _settingTab = idx),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: active ? activeColor : activeColor.withOpacity(0.08),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: active ? activeColor : activeColor.withOpacity(0.28),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17, color: active ? Colors.white : activeColor),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: active ? Colors.white : activeColor,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20.0),
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(22.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.settings_rounded, color: Color(0xFF4F46E5), size: 24),
                      SizedBox(width: 8),
                      Text('Setting', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Atur identitas toko, printer thermal, QRIS & notifikasi, serta keamanan data.',
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 12.5),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      buildTabPill(0, Icons.storefront_rounded, 'Toko'),
                      buildTabPill(1, Icons.print_rounded, 'Printer'),
                      buildTabPill(2, Icons.qr_code_2_rounded, 'QRIS & Notif', activeColor: const Color(0xFF0891B2)),
                      buildTabPill(3, Icons.shield_outlined, 'Reset Data', activeColor: const Color(0xFFEF4444)),
                    ],
                  ),
                  const Divider(height: 28),

                  if (_settingTab == 0) ...[
                  // Bagian Upload Logo Toko
                  Row(
                    children: [
                      StoreLogoWidget(
                        logoBase64: _logoBase64,
                        logoUrl: _logoUrl,
                        size: 84,
                        borderRadius: 18,
                      ),
                      const SizedBox(width: 18),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Logo Toko', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                            const SizedBox(height: 4),
                            Text(
                              'Pilih gambar dari galeri HP atau komputer Anda.',
                              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF4F46E5),
                                    foregroundColor: Colors.white,
                                    elevation: 0,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                  ),
                                  icon: const Icon(Icons.upload_rounded, size: 18),
                                  label: const Text('Upload Logo'),
                                  onPressed: _pickLogoImage,
                                ),
                                if (_logoBase64.isNotEmpty || _logoUrl.isNotEmpty)
                                  OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: Colors.redAccent,
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                    ),
                                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                                    label: const Text('Hapus'),
                                    onPressed: () => setState(() {
                                      _logoBase64 = '';
                                      _logoUrl = '';
                                    }),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),

                  TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Nama Toko')),
                  const SizedBox(height: 16),
                  TextField(controller: _addressCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Alamat Toko')),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'No HP / WhatsApp Toko'),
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
                      icon: _isSaving
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.save_rounded),
                      label: Text(_isSaving ? 'Menyimpan...' : 'Simpan Setting Toko', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                      onPressed: _isSaving ? null : _save,
                    ),
                  ),
                  ],

                  if (_settingTab == 1) ...[
                  // ==========================================
                  // PENGATURAN PRINTER THERMAL (BLUETOOTH / USB)
                  // ==========================================
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: const Color(0xFF4F46E5).withOpacity(0.06),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFF4F46E5).withOpacity(0.32)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.print_rounded, color: Color(0xFF4F46E5), size: 22),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Printer Thermal (Bluetooth / USB)',
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF4F46E5)),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: ThermalPrinterService.isConnected
                                    ? const Color(0xFF10B981).withOpacity(0.15)
                                    : Colors.grey.withOpacity(0.16),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.circle,
                                    size: 8,
                                    color: ThermalPrinterService.isConnected ? const Color(0xFF10B981) : Colors.grey,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    ThermalPrinterService.isConnected
                                        ? 'Terhubung: ${ThermalPrinterService.connectedPrinterName}'
                                        : 'Belum Terhubung',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: ThermalPrinterService.isConnected
                                          ? const Color(0xFF059669)
                                          : Colors.grey.shade700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Hubungkan printer kasir thermal 58mm / 80mm langsung dari browser Chrome/Edge tanpa ribet. Mendukung Bluetooth BLE, Bluetooth Classic (Port COM), maupun USB.',
                          style: TextStyle(fontSize: 12, color: Colors.grey.shade600, height: 1.4),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            const Text('Ukuran Kertas: ', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                            const SizedBox(width: 8),
                            ChoiceChip(
                              label: const Text('58 mm'),
                              selected: _paperWidthMm == 58,
                              onSelected: (_) async {
                                await ThermalPrinterService.setPaperWidthMm(58);
                                if (mounted) setState(() => _paperWidthMm = 58);
                              },
                            ),
                            const SizedBox(width: 8),
                            ChoiceChip(
                              label: const Text('80 mm'),
                              selected: _paperWidthMm == 80,
                              onSelected: (_) async {
                                await ThermalPrinterService.setPaperWidthMm(80);
                                if (mounted) setState(() => _paperWidthMm = 80);
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Auto-Cetak Struk saat Bayar & Cetak', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                          subtitle: const Text('Begitu transaksi lunas, struk langsung tercetak otomatis ke printer thermal', style: TextStyle(fontSize: 12)),
                          value: _autoPrintEnabled,
                          activeColor: const Color(0xFF10B981),
                          onChanged: (v) async {
                            await ThermalPrinterService.setAutoPrintEnabled(v);
                            if (mounted) setState(() => _autoPrintEnabled = v);
                          },
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (kIsWeb) ...[
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF4F46E5),
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                                icon: const Icon(Icons.bluetooth_searching_rounded, size: 18),
                                label: const Text('Sambungkan Bluetooth (BLE)', style: TextStyle(fontWeight: FontWeight.bold)),
                                onPressed: _isPrinterBusy
                                    ? null
                                    : () async {
                                        setState(() => _isPrinterBusy = true);
                                        final res = await ThermalPrinterService.connectBluetooth();
                                        if (mounted) {
                                          setState(() => _isPrinterBusy = false);
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                res['ok'] == true
                                                    ? '✅ Printer Bluetooth terhubung: ${res['name']}'
                                                    : '⚠️ ${res['error']}',
                                              ),
                                              backgroundColor: res['ok'] == true ? const Color(0xFF10B981) : Colors.orange,
                                            ),
                                          );
                                        }
                                      },
                              ),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFF0891B2),
                                  side: const BorderSide(color: Color(0xFF0891B2)),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                                icon: const Icon(Icons.usb_rounded, size: 18),
                                label: const Text('Bluetooth Classic / USB (COM)', style: TextStyle(fontWeight: FontWeight.bold)),
                                onPressed: _isPrinterBusy
                                    ? null
                                    : () async {
                                        setState(() => _isPrinterBusy = true);
                                        final res = await ThermalPrinterService.connectSerial();
                                        if (mounted) {
                                          setState(() => _isPrinterBusy = false);
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                res['ok'] == true
                                                    ? '✅ Printer Serial/COM terhubung: ${res['name']}'
                                                    : '⚠️ ${res['error']}',
                                              ),
                                              backgroundColor: res['ok'] == true ? const Color(0xFF10B981) : Colors.orange,
                                            ),
                                          );
                                        }
                                      },
                              ),
                            ] else ...[
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF4F46E5),
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                                icon: const Icon(Icons.bluetooth_searching_rounded, size: 18),
                                label: const Text('Pilih Printer Bluetooth (RPP02N / Thermal)', style: TextStyle(fontWeight: FontWeight.bold)),
                                onPressed: () => showQuickPrinterSetupDialog(
                                  context: context,
                                  storeName: _nameCtrl.text.trim().isEmpty ? 'SMART KASIR' : _nameCtrl.text.trim(),
                                  onStateChanged: () {
                                    if (mounted) setState(() {});
                                  },
                                ),
                              ),
                            ],
                            OutlinedButton.icon(
                              icon: const Icon(Icons.receipt_long_rounded, size: 18),
                              label: const Text('Tes Cetak Struk'),
                              onPressed: _isPrinterBusy
                                  ? null
                                  : () async {
                                      setState(() => _isPrinterBusy = true);
                                      final res = await ThermalPrinterService.printTestReceipt(
                                        storeName: _nameCtrl.text.trim().isEmpty ? 'SMART KASIR' : _nameCtrl.text.trim(),
                                      );
                                      if (mounted) {
                                        setState(() => _isPrinterBusy = false);
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              res['ok'] == true
                                                  ? '🖨️ Struk uji coba berhasil dikirim!'
                                                  : '⚠️ ${res['error']}',
                                            ),
                                            backgroundColor: res['ok'] == true ? const Color(0xFF10B981) : Colors.orange,
                                          ),
                                        );
                                      }
                                    },
                            ),
                            if (ThermalPrinterService.isConnected)
                              TextButton.icon(
                                icon: const Icon(Icons.link_off_rounded, color: Colors.redAccent, size: 18),
                                label: const Text('Putuskan', style: TextStyle(color: Colors.redAccent)),
                                onPressed: () async {
                                  await ThermalPrinterService.disconnect();
                                  if (mounted) setState(() {});
                                },
                              ),
                          ],
                        ),
                        if (kIsWeb) ...[
                          const SizedBox(height: 8),
                          Text(
                            '💡 Tips: Printer thermal murah (RPP02N, Eppos, Panda, VSC) umumnya memakai Bluetooth Classic. Pairing dulu lewat pengaturan Bluetooth Windows/Mac, lalu klik "Bluetooth Classic / USB (COM)".',
                            style: TextStyle(fontSize: 11, color: Colors.grey.shade600, height: 1.35),
                          ),
                        ],
                      ],
                    ),
                  ),
                  ],

                  if (_settingTab == 2) ...[
                  // ==========================================
                  // PENGATURAN QRIS, SUARA & AUTO-VERIFIKASI
                  // ==========================================
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: const Color(0xFF06B6D4).withOpacity(0.06),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFF06B6D4).withOpacity(0.35)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.qr_code_2_rounded, color: Color(0xFF0891B2), size: 22),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'QRIS Nominal Otomatis & Suara Kasir',
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF0891B2)),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Scan kode QRIS statis milik toko Anda (GoPay Merchant / DANA Bisnis / BRI / BCA) 1 kali di sini. Saat pembayaran QRIS di Kasir, nominal otomatis terkunci (0% biaya gateway)!',
                          style: TextStyle(fontSize: 12, color: Colors.grey.shade600, height: 1.4),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _qrisCtrl,
                                decoration: InputDecoration(
                                  labelText: 'Kode QRIS Statis Toko',
                                  hintText: '00020101021126...',
                                  prefixIcon: const Icon(Icons.qr_code_rounded),
                                  suffixIcon: _qrisCtrl.text.isNotEmpty
                                      ? const Icon(Icons.verified_rounded, color: Color(0xFF10B981))
                                      : null,
                                ),
                                onChanged: (_) => setState(() {}),
                              ),
                            ),
                            const SizedBox(width: 8),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF0891B2),
                                foregroundColor: Colors.white,
                                elevation: 0,
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                              label: const Text('Scan QRIS', style: TextStyle(fontWeight: FontWeight.bold)),
                              onPressed: () async {
                                final scanned = await showCameraBarcodeScanner(context);
                                if (scanned != null && scanned.trim().startsWith('000201')) {
                                  setState(() => _qrisCtrl.text = scanned.trim());
                                  await _save();
                                } else if (scanned != null && mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Kode yang di-scan bukan QRIS standar (harus diawali 000201).'),
                                      backgroundColor: Colors.orange,
                                    ),
                                  );
                                }
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        const Divider(),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Suara Pembayaran Otomatis', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                          subtitle: const Text('Ucapkan "Diterima pembayaran sebesar Rp..., Terima kasih." saat transaksi lunas', style: TextStyle(fontSize: 12)),
                          value: _voiceEnabled,
                          activeColor: const Color(0xFF10B981),
                          onChanged: (v) async {
                            await setVoiceNotificationEnabled(v);
                            setState(() => _voiceEnabled = v);
                          },
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.volume_up_rounded, size: 18),
                            label: const Text('Tes Suara Pembayaran'),
                            onPressed: () => speakPaymentReceived(25000, forceSpeak: true),
                          ),
                        ),
                        if (!kIsWeb) ...[
                          const Divider(height: 22),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Notifikasi Real-Time HP Owner (Lock Screen)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                            subtitle: const Text(
                              'Tampilkan notifikasi di layar kunci & status bar HP Owner setiap ada transaksi kasir, input barang baru, tambah stok, atau perubahan harga.',
                              style: TextStyle(fontSize: 12),
                            ),
                            value: _ownerNotifEnabled,
                            activeColor: const Color(0xFF10B981),
                            onChanged: (v) async {
                              await OwnerNotificationService.setEnabled(v);
                              if (v) {
                                await OwnerNotificationService.startListeningForOwner(
                                  ownerId: widget.ownerId,
                                  storeName: _nameCtrl.text.trim().isEmpty ? 'SMART KASIR' : _nameCtrl.text.trim(),
                                );
                              }
                              if (mounted) setState(() => _ownerNotifEnabled = v);
                            },
                          ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                icon: const Icon(Icons.notifications_active_outlined, size: 18),
                                label: const Text('Tes Notifikasi Lock Screen'),
                                onPressed: () async {
                                  await OwnerNotificationService.requestPermission();
                                  await OwnerNotificationService.showLocalLockScreenNotification(
                                    title: '💰 Tes Notifikasi Owner • Rp 25.000',
                                    body: 'Transaksi & perubahan barang toko langsung muncul di Lock Screen HP Anda!',
                                  );
                                },
                              ),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.battery_saver_rounded, size: 18),
                                label: const Text('Bebaskan Hemat Baterai (1 Klik)'),
                                onPressed: () => OwnerNotificationService.requestIgnoreBatteryOptimization(),
                              ),
                            ],
                          ),
                          const Divider(height: 22),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Jembatan Auto-Verifikasi QRIS (HP Owner)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                            subtitle: const Text(
                              'Aktifkan di HP Owner Android yang terinstall GoPay Merchant / DANA Bisnis / BRI / BCA. Saat notif uang masuk diterima HP Owner, Tablet Kasir otomatis LUNAS!',
                              style: TextStyle(fontSize: 12),
                            ),
                            value: _qrisBridgeEnabled,
                            activeColor: const Color(0xFF0891B2),
                            onChanged: (v) async {
                              await QrisOwnerBridge.setEnabled(v);
                              final granted = await QrisOwnerBridge.isAndroidNotificationAccessGranted();
                              try {
                                await FirebaseFirestore.instance.collection('stores').doc(widget.ownerId).update({
                                  'qrisBridgeEnabled': v && granted,
                                });
                              } catch (_) {}
                              OwnerNotificationService.logStoreActivity(
                                ownerId: widget.ownerId,
                                type: 'settings_update',
                                title: 'Jembatan QRIS Otomatis ${v ? 'Diaktifkan' : 'Dimatikan'}',
                                body: 'Owner ${v ? 'mengaktifkan' : 'menonaktifkan'} auto-verifikasi QRIS dari notifikasi HP Owner.',
                                actorName: 'Owner',
                                sendPush: false,
                              );
                              setState(() {
                                _qrisBridgeEnabled = v;
                                _notifAccessGranted = granted;
                              });
                              if (v && !granted && mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Aktifkan "Akses Notifikasi" untuk Smart Kasir agar auto-verifikasi berjalan!'),
                                    backgroundColor: Colors.orange,
                                  ),
                                );
                              }
                            },
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _notifAccessGranted ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                                icon: Icon(_notifAccessGranted ? Icons.verified_rounded : Icons.notifications_active_rounded, size: 18),
                                label: Text(_notifAccessGranted ? 'Izin Notifikasi Aktif' : 'Buka Izin Notifikasi Android'),
                                onPressed: () async {
                                  await QrisOwnerBridge.openAndroidNotificationSettings();
                                  await Future.delayed(const Duration(seconds: 1));
                                  final granted = await QrisOwnerBridge.isAndroidNotificationAccessGranted();
                                  try {
                                    await FirebaseFirestore.instance.collection('stores').doc(widget.ownerId).update({
                                      'qrisBridgeEnabled': _qrisBridgeEnabled && granted,
                                    });
                                  } catch (_) {}
                                  if (mounted) setState(() => _notifAccessGranted = granted);
                                },
                              ),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.refresh_rounded, size: 16),
                                label: const Text('Cek Log QRIS'),
                                onPressed: () async {
                                  final log = await QrisOwnerBridge.getLastQrisLog();
                                  final granted = await QrisOwnerBridge.isAndroidNotificationAccessGranted();
                                  try {
                                    await FirebaseFirestore.instance.collection('stores').doc(widget.ownerId).update({
                                      'qrisBridgeEnabled': _qrisBridgeEnabled && granted,
                                    });
                                  } catch (_) {}
                                  if (mounted) {
                                    setState(() {
                                      _lastQrisLog = log;
                                      _notifAccessGranted = granted;
                                    });
                                  }
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.black.withOpacity(0.05),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              _lastQrisLog.isNotEmpty
                                  ? 'Log Terakhir: $_lastQrisLog'
                                  : 'Log Terakhir: Belum ada notifikasi uang masuk yang terbaca. Pastikan notifikasi GoPay Merchant/DANA aktif di HP ini.',
                              style: TextStyle(fontSize: 11.5, color: Colors.grey.shade700, height: 1.35),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  ],

                  if (_settingTab == 3) ...[
                  // ==========================================
                  // ZONA BAHAYA: RESET DATA (KHUSUS OWNER)
                  // ==========================================
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444).withOpacity(0.06),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFEF4444).withOpacity(0.35)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.shield_outlined, color: Color(0xFFEF4444), size: 22),
                            SizedBox(width: 8),
                            Text(
                              'Zona Bahaya • Reset Data (Khusus Owner)',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFFEF4444)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Tindakan reset bersifat permanen dan memerlukan verifikasi ulang akun Gmail Owner + kode keamanan 6-digit.',
                          style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                        ),
                        const SizedBox(height: 16),
                        _resetActionTile(
                          title: 'Reset Semua Stok Barang',
                          subtitle: 'Mengubah semua stok produk menjadi 0 (nama & harga barang tetap tersimpan).',
                          buttonText: 'Reset Stok',
                          onPressed: () => _openSecureResetDialog(
                            resetType: 'stock',
                            title: 'Reset Semua Stok Barang',
                            description: 'Semua stok barang akan diubah menjadi 0. Daftar nama & harga barang tidak dihapus.',
                          ),
                        ),
                        const Divider(height: 20),
                        _resetActionTile(
                          title: 'Reset Semua Keuangan',
                          subtitle: 'Menghapus seluruh histori transaksi penjualan dan catatan pengeluaran buku kas.',
                          buttonText: 'Reset Keuangan',
                          onPressed: () => _openSecureResetDialog(
                            resetType: 'finance',
                            title: 'Reset Semua Keuangan',
                            description: 'Seluruh histori transaksi dan catatan pengeluaran akan dihapus permanen.',
                          ),
                        ),
                        const Divider(height: 20),
                        _resetActionTile(
                          title: 'Reset All (Semua Data Toko)',
                          subtitle: 'Menghapus permanen seluruh barang, transaksi, buku kas, dan akun staff.',
                          buttonText: 'Reset All',
                          isSevere: true,
                          onPressed: () => _openSecureResetDialog(
                            resetType: 'all',
                            title: 'Reset Semua Data (Reset All)',
                            description: 'PERINGATAN: Semua barang, stok, histori transaksi, pengeluaran, dan akun staff akan dihapus permanen!',
                          ),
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
      ),
    );
  }

  Widget _resetActionTile({
    required String title,
    required String subtitle,
    required String buttonText,
    required VoidCallback onPressed,
    bool isSevere = false,
  }) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              const SizedBox(height: 2),
              Text(subtitle, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
            ],
          ),
        ),
        const SizedBox(width: 12),
        isSevere
            ? ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFDC2626),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: onPressed,
                child: Text(buttonText, style: const TextStyle(fontWeight: FontWeight.bold)),
              )
            : OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFEF4444),
                  side: const BorderSide(color: Color(0xFFEF4444)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: onPressed,
                child: Text(buttonText, style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
      ],
    );
  }

  void _openSecureResetDialog({
    required String resetType,
    required String title,
    required String description,
  }) {
    final ownerEmail = FirebaseAuth.instance.currentUser?.email ?? 'Gmail Owner';
    final otpCode = (100000 + Random().nextInt(900000)).toString();
    final otpInputCtrl = TextEditingController();

    bool isGoogleVerified = false;
    bool isVerifying = false;
    bool isExecuting = false;
    String errorMsg = '';

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final isCodeMatched = otpInputCtrl.text.trim() == otpCode;

          Future<void> verifyGmailOwner() async {
            setDialogState(() {
              isVerifying = true;
              errorMsg = '';
            });
            try {
              final user = FirebaseAuth.instance.currentUser;
              if (user == null) {
                throw 'Sesi Owner tidak ditemukan. Silakan login ulang.';
              }
              if (kIsWeb) {
                final googleProvider = GoogleAuthProvider();
                if (user.email != null) {
                  googleProvider.setCustomParameters({'login_hint': user.email!});
                }
                await user.reauthenticateWithPopup(googleProvider);
              } else {
                final googleSignIn = GoogleSignIn();
                await googleSignIn.signOut();
                final googleUser = await googleSignIn.signIn();
                if (googleUser == null) throw 'Verifikasi dibatalkan.';
                final googleAuth = await googleUser.authentication;
                final cred = GoogleAuthProvider.credential(
                  accessToken: googleAuth.accessToken,
                  idToken: googleAuth.idToken,
                );
                await user.reauthenticateWithCredential(cred);
              }
              setDialogState(() {
                isGoogleVerified = true;
                isVerifying = false;
              });
            } catch (e) {
              setDialogState(() {
                isVerifying = false;
                errorMsg = 'Verifikasi Gmail gagal: $e';
              });
            }
          }

          Future<void> executeReset() async {
            setDialogState(() {
              isExecuting = true;
              errorMsg = '';
            });
            try {
              final storeRef = FirebaseFirestore.instance.collection('stores').doc(widget.ownerId);

              Future<void> deleteCollection(String colName) async {
                final snap = await storeRef.collection(colName).get();
                WriteBatch batch = FirebaseFirestore.instance.batch();
                int count = 0;
                for (final doc in snap.docs) {
                  batch.delete(doc.reference);
                  count++;
                  if (count >= 400) {
                    await batch.commit();
                    batch = FirebaseFirestore.instance.batch();
                    count = 0;
                  }
                }
                if (count > 0) await batch.commit();
              }

              if (resetType == 'stock') {
                final snap = await storeRef.collection('products').get();
                WriteBatch batch = FirebaseFirestore.instance.batch();
                int count = 0;
                for (final doc in snap.docs) {
                  batch.update(doc.reference, {'stock': 0});
                  count++;
                  if (count >= 400) {
                    await batch.commit();
                    batch = FirebaseFirestore.instance.batch();
                    count = 0;
                  }
                }
                if (count > 0) await batch.commit();
              } else if (resetType == 'finance') {
                await deleteCollection('transactions');
                await deleteCollection('expenses');
              } else if (resetType == 'all') {
                await deleteCollection('products');
                await deleteCollection('transactions');
                await deleteCollection('expenses');
                await deleteCollection('staffs');
              }

              if (ctx.mounted) Navigator.pop(ctx);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('$title berhasil dilakukan!'),
                    backgroundColor: const Color(0xFF10B981),
                  ),
                );
              }
            } catch (e) {
              setDialogState(() {
                isExecuting = false;
                errorMsg = 'Gagal melakukan reset: $e';
              });
            }
          }

          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Row(
              children: [
                const Icon(Icons.warning_amber_rounded, color: Color(0xFFEF4444)),
                const SizedBox(width: 8),
                Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17))),
              ],
            ),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(description, style: const TextStyle(fontSize: 13)),
                    const SizedBox(height: 16),

                    // LANGKAH 1: VERIFIKASI ULANG GMAIL OWNER
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: isGoogleVerified
                            ? const Color(0xFF10B981).withOpacity(0.1)
                            : Colors.indigo.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isGoogleVerified
                              ? const Color(0xFF10B981).withOpacity(0.4)
                              : Colors.indigo.withOpacity(0.25),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Langkah 1: Verifikasi Akun Gmail Owner',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: isGoogleVerified ? const Color(0xFF059669) : const Color(0xFF4F46E5),
                            ),
                          ),
                          const SizedBox(height: 6),
                          if (isGoogleVerified)
                            Row(
                              children: [
                                const Icon(Icons.verified_rounded, color: Color(0xFF10B981), size: 18),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'Terverifikasi: $ownerEmail',
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF059669)),
                                  ),
                                ),
                              ],
                            )
                          else ...[
                            Text('Email Owner: $ownerEmail', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                            const SizedBox(height: 10),
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFFDC2626),
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                ),
                                icon: isVerifying
                                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                    : const Icon(Icons.g_mobiledata_rounded, size: 24),
                                label: Text(isVerifying ? 'Memverifikasi...' : 'Verifikasi Akun Gmail Sekarang'),
                                onPressed: isVerifying ? null : verifyGmailOwner,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),

                    // LANGKAH 2: KODE KONFIRMASI 6-DIGIT
                    if (isGoogleVerified) ...[
                      const SizedBox(height: 16),
                      const Text('Langkah 2: Masukkan Kode Konfirmasi 6-Digit', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      const SizedBox(height: 6),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          color: Colors.amber.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Center(
                          child: Text(
                            otpCode,
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 6,
                              color: Color(0xFFD97706),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: otpInputCtrl,
                        keyboardType: TextInputType.number,
                        maxLength: 6,
                        decoration: const InputDecoration(
                          labelText: 'Ketik ulang kode 6-digit di atas',
                          counterText: '',
                        ),
                        onChanged: (_) => setDialogState(() {}),
                      ),
                    ],

                    if (errorMsg.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(errorMsg, style: const TextStyle(color: Colors.red, fontSize: 12)),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isExecuting ? null : () => Navigator.pop(ctx),
                child: const Text('Batal'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFDC2626),
                  foregroundColor: Colors.white,
                ),
                onPressed: (isGoogleVerified && isCodeMatched && !isExecuting) ? executeReset : null,
                child: isExecuting
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Text('Konfirmasi Reset', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          );
        },
      ),
    );
  }
}
