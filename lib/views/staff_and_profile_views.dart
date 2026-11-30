import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';
import '../utils.dart';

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
  String _logoBase64 = '';
  String _logoUrl = '';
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
      _logoBase64 = (data['logoBase64'] ?? '').toString();
      _logoUrl = (data['logoUrl'] ?? '').toString();
    }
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
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Profil & Logo Toko Berhasil Disimpan!'), backgroundColor: Color(0xFF10B981)),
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
                  const Text('Pengaturan Profil Toko', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(
                    'Identitas ini akan tampil di Dashboard, Struk Pembelian, dan digunakan untuk login Staff.',
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                  ),
                  const Divider(height: 28),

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
                      label: Text(_isSaving ? 'Menyimpan...' : 'Simpan Profil Toko', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                      onPressed: _isSaving ? null : _save,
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
