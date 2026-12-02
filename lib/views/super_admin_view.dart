import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils.dart';
import '../barcode_service.dart';

const String kSuperAdminEmail = 'dhabaanhardiyanto.unsaburai@gmail.com';

/// Panel Super Admin Khusus RYU Studio:
/// 1) Kelola Semua Toko & Langganan (Starter / Pro / Enterprise / Suspend / Perpanjang)
/// 2) Lisensi Tablet Bundling (Aktifkan/Matikan Wajib Aktivasi Perangkat + Daftar ID Tablet)
/// 3) Kontrol Versi & Shutdown Versi Trial Lama (Min Supported Version)
class SuperAdminPanelView extends StatefulWidget {
  const SuperAdminPanelView({Key? key}) : super(key: key);

  @override
  State<SuperAdminPanelView> createState() => _SuperAdminPanelViewState();
}

class _SuperAdminPanelViewState extends State<SuperAdminPanelView> with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  final _deviceIdCtrl = TextEditingController();
  final _deviceLabelCtrl = TextEditingController();
  final _minVersionCtrl = TextEditingController();
  final _whatsappAdminCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
    _loadConfig();
  }

  Future<void> _loadConfig() async {
    try {
      final doc = await FirebaseFirestore.instance.collection('app_config').doc('licensing').get();
      if (doc.exists && mounted) {
        final d = doc.data()!;
        _minVersionCtrl.text = (d['minSupportedVersion'] ?? '1.0.0').toString();
        _whatsappAdminCtrl.text = (d['adminWhatsapp'] ?? '').toString();
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _deviceIdCtrl.dispose();
    _deviceLabelCtrl.dispose();
    _minVersionCtrl.dispose();
    _whatsappAdminCtrl.dispose();
    super.dispose();
  }

  Future<void> _extendSubscription(DocumentSnapshot storeDoc, int days, {String? plan}) async {
    final d = storeDoc.data() as Map<String, dynamic>;
    final curExpiryTs = d['subscriptionExpiry'] as Timestamp?;
    final now = DateTime.now();
    final baseDate = (curExpiryTs != null && curExpiryTs.toDate().isAfter(now))
        ? curExpiryTs.toDate()
        : now;
    final newExpiry = baseDate.add(Duration(days: days));

    final updateData = <String, dynamic>{
      'subscriptionStatus': 'active',
      'subscriptionExpiry': Timestamp.fromDate(newExpiry),
    };
    if (plan != null) updateData['subscriptionPlan'] = plan;

    await storeDoc.reference.update(updateData);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Langganan "${d['storeName']}" diperpanjang +$days hari (s/d ${formatTanggalPendek(newExpiry)})!'),
          backgroundColor: const Color(0xFF10B981),
        ),
      );
    }
  }

  Future<void> _toggleSuspendStore(DocumentSnapshot storeDoc, bool suspend) async {
    final d = storeDoc.data() as Map<String, dynamic>;
    await storeDoc.reference.update({
      'subscriptionStatus': suspend ? 'suspended' : 'active',
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(suspend
              ? 'Toko "${d['storeName']}" dinonaktifkan (akses dikunci).'
              : 'Toko "${d['storeName']}" diaktifkan kembali!'),
          backgroundColor: suspend ? Colors.redAccent : const Color(0xFF10B981),
        ),
      );
    }
  }

  Future<void> _addLicensedDevice() async {
    final devId = _deviceIdCtrl.text.trim();
    final label = _deviceLabelCtrl.text.trim();
    if (devId.isEmpty) return;

    await FirebaseFirestore.instance.collection('licensed_devices').doc(devId).set({
      'deviceId': devId,
      'label': label.isEmpty ? 'Tablet Bundling RYU Studio' : label,
      'active': true,
      'createdAt': FieldValue.serverTimestamp(),
    });
    _deviceIdCtrl.clear();
    _deviceLabelCtrl.clear();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Perangkat $devId berhasil didaftarkan!'), backgroundColor: const Color(0xFF10B981)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.workspace_premium_rounded, color: Color(0xFFF59E0B)),
            SizedBox(width: 8),
            Text('Super Admin RYU Studio', style: TextStyle(fontWeight: FontWeight.w900)),
          ],
        ),
        bottom: TabBar(
          controller: _tabCtrl,
          tabs: const [
            Tab(icon: Icon(Icons.store_rounded), text: 'Toko & Langganan'),
            Tab(icon: Icon(Icons.tablet_android_rounded), text: 'Lisensi Tablet'),
            Tab(icon: Icon(Icons.security_rounded), text: 'Kontrol Versi'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabCtrl,
        children: [
          _buildStoresTab(),
          _buildDevicesTab(),
          _buildVersionControlTab(),
        ],
      ),
    );
  }

  Widget _buildStoresTab() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('stores').snapshots(),
      builder: (context, snap) {
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final docs = snap.data!.docs;
        if (docs.isEmpty) return const Center(child: Text('Belum ada toko terdaftar.'));

        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: docs.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (context, i) {
            final doc = docs[i];
            final d = doc.data() as Map<String, dynamic>;
            final name = (d['storeName'] ?? 'Tanpa Nama').toString();
            final email = (d['ownerEmail'] ?? '-').toString();
            final plan = (d['subscriptionPlan'] ?? 'Trial').toString();
            final status = (d['subscriptionStatus'] ?? 'active').toString();
            final expiryTs = d['subscriptionExpiry'] as Timestamp?;
            final now = DateTime.now();
            final isExpired = expiryTs != null && now.isAfter(expiryTs.toDate());
            final isSuspended = status == 'suspended' || isExpired;
            final expiryLabel = expiryTs != null ? formatTanggalPendek(expiryTs.toDate()) : 'Tanpa Batas (Free/Trial)';

            return Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800), overflow: TextOverflow.ellipsis),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: isSuspended ? Colors.red.withOpacity(0.12) : const Color(0xFF10B981).withOpacity(0.14),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      isSuspended ? 'NONAKTIF' : 'AKTIF • $plan',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                        color: isSuspended ? Colors.red : const Color(0xFF059669),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text('Owner: $email  •  Aktif s/d: $expiryLabel', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF10B981),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          ),
                          icon: const Icon(Icons.add_circle_outline_rounded, size: 16),
                          label: const Text('+30 Hari (Pro)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                          onPressed: () => _extendSubscription(doc, 30, plan: 'Pro'),
                        ),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF4F46E5),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          ),
                          icon: const Icon(Icons.workspace_premium_rounded, size: 16),
                          label: const Text('+1 Tahun (Enterprise)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                          onPressed: () => _extendSubscription(doc, 365, plan: 'Enterprise'),
                        ),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: isSuspended ? const Color(0xFF10B981) : Colors.redAccent,
                            side: BorderSide(color: isSuspended ? const Color(0xFF10B981) : Colors.redAccent),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          ),
                          icon: Icon(isSuspended ? Icons.lock_open_rounded : Icons.block_rounded, size: 16),
                          label: Text(isSuspended ? 'Aktifkan' : 'Suspend / Kunci', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                          onPressed: () => _toggleSuspendStore(doc, !isSuspended),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildDevicesTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: Column(
            children: [
              // Saklar Global Wajib Aktivasi Tablet Bundling
              StreamBuilder<DocumentSnapshot>(
                stream: FirebaseFirestore.instance.collection('app_config').doc('licensing').snapshots(),
                builder: (context, snap) {
                  final d = (snap.data?.data() as Map<String, dynamic>?) ?? {};
                  final requireActivation = d['requireDeviceActivation'] == true;
                  return Card(
                    child: SwitchListTile(
                      title: const Text('Wajibkan Aktivasi Tablet Bundling (Khusus Kasir & Admin)', style: TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: const Text(
                        'Jika AKTIF, mode Kasir/Admin hanya bisa login di tablet yang ID-nya sudah didaftarkan di bawah (melindungi margin jual bundling tablet RYU Studio).',
                        style: TextStyle(fontSize: 12),
                      ),
                      value: requireActivation,
                      activeColor: const Color(0xFF4F46E5),
                      onChanged: (v) async {
                        await FirebaseFirestore.instance.collection('app_config').doc('licensing').set({
                          'requireDeviceActivation': v,
                        }, SetOptions(merge: true));
                      },
                    ),
                  );
                },
              ),
              const SizedBox(height: 14),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Daftarkan Tablet Bundling Baru', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _deviceIdCtrl,
                        decoration: const InputDecoration(
                          labelText: 'ID Perangkat (Device ID)',
                          hintText: 'Contoh: dev_1733123456_8492',
                          prefixIcon: Icon(Icons.tablet_android_rounded),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _deviceLabelCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Nama / Label Pembeli Tablet',
                          hintText: 'Contoh: Tablet Bundling Toko Berkah #1',
                          prefixIcon: Icon(Icons.label_outline_rounded),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        height: 46,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF4F46E5),
                            foregroundColor: Colors.white,
                            elevation: 0,
                          ),
                          icon: const Icon(Icons.verified_rounded),
                          label: const Text('Aktifkan Lisensi Perangkat', style: TextStyle(fontWeight: FontWeight.bold)),
                          onPressed: _addLicensedDevice,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Daftar Perangkat Terlisensi', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                      const Divider(),
                      StreamBuilder<QuerySnapshot>(
                        stream: FirebaseFirestore.instance.collection('licensed_devices').snapshots(),
                        builder: (context, snap) {
                          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                          final docs = snap.data!.docs;
                          if (docs.isEmpty) {
                            return const Padding(
                              padding: EdgeInsets.all(16),
                              child: Center(child: Text('Belum ada perangkat terdaftar.')),
                            );
                          }
                          return ListView.separated(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: docs.length,
                            separatorBuilder: (_, __) => const Divider(height: 1),
                            itemBuilder: (context, i) {
                              final d = docs[i].data() as Map<String, dynamic>;
                              final active = d['active'] != false;
                              return ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  Icons.tablet_android_rounded,
                                  color: active ? const Color(0xFF10B981) : Colors.redAccent,
                                ),
                                title: Text(d['label'] ?? 'Tablet', style: const TextStyle(fontWeight: FontWeight.bold)),
                                subtitle: Text('ID: ${d['deviceId']} • Status: ${active ? 'AKTIF' : 'DICABUT'}'),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Switch(
                                      value: active,
                                      onChanged: (v) => docs[i].reference.update({'active': v}),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
                                      onPressed: () => docs[i].reference.delete(),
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
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVersionControlTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Kontrol Versi & Shutdown Versi Trial Lama', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Text(
                    'Versi aplikasi saat ini: v$kAppVersion. Jika Anda mengisi "Versi Minimal Wajib" (misal 2.0.0), semua aplikasi di bawah versi tersebut akan otomatis terblokir & diminta update/aktivasi resmi.',
                    style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600, height: 1.4),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _minVersionCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Versi Minimal Wajib (contoh: 1.0.0 atau 2.0.0)',
                      prefixIcon: Icon(Icons.system_security_update_warning_rounded),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _whatsappAdminCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Nomor WhatsApp Admin RYU Studio (untuk perpanjangan)',
                      hintText: 'Contoh: 081234567890',
                      prefixIcon: Icon(Icons.phone_rounded),
                    ),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0A1632),
                        foregroundColor: Colors.white,
                        elevation: 0,
                      ),
                      icon: const Icon(Icons.save_rounded),
                      label: const Text('Simpan Pengaturan Lisensi & Versi', style: TextStyle(fontWeight: FontWeight.bold)),
                      onPressed: () async {
                        await FirebaseFirestore.instance.collection('app_config').doc('licensing').set({
                          'minSupportedVersion': _minVersionCtrl.text.trim().isEmpty ? '1.0.0' : _minVersionCtrl.text.trim(),
                          'adminWhatsapp': _whatsappAdminCtrl.text.trim(),
                        }, SetOptions(merge: true));
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Pengaturan versi & kontak RYU Studio berhasil disimpan!'),
                              backgroundColor: Color(0xFF10B981),
                            ),
                          );
                        }
                      },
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
