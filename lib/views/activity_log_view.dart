import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils.dart';

/// Menu Log Aktivitas Toko (Rekap semua kegiatan penting KECUALI penjualan:
/// perubahan harga, penambahan stok, tambah/hapus produk, tambah/hapus/reset user staff,
/// catatan pengeluaran kas, serta perubahan setting & QRIS).
class ActivityLogView extends StatefulWidget {
  final String ownerId;
  const ActivityLogView({Key? key, required this.ownerId}) : super(key: key);

  @override
  State<ActivityLogView> createState() => _ActivityLogViewState();
}

class _ActivityLogViewState extends State<ActivityLogView> {
  String _selectedCategory = 'all'; // all, harga, stok, produk, user, kas, setting
  final _searchCtrl = TextEditingController();
  String _searchQuery = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _categoryOf(String type) {
    final t = type.toLowerCase();
    if (t.contains('price') || t.contains('harga')) return 'harga';
    if (t.contains('stock') || t.contains('stok')) return 'stok';
    if (t.startsWith('product')) return 'produk';
    if (t.startsWith('staff') || t.startsWith('user')) return 'user';
    if (t.startsWith('cashbook') || t.startsWith('expense')) return 'kas';
    if (t.startsWith('setting') || t.startsWith('data_reset')) return 'setting';
    return 'lainnya';
  }

  IconData _iconFor(String cat) {
    switch (cat) {
      case 'harga':
        return Icons.price_change_rounded;
      case 'stok':
        return Icons.add_box_rounded;
      case 'produk':
        return Icons.inventory_2_rounded;
      case 'user':
        return Icons.manage_accounts_rounded;
      case 'kas':
        return Icons.account_balance_wallet_rounded;
      case 'setting':
        return Icons.settings_rounded;
      default:
        return Icons.history_edu_rounded;
    }
  }

  Color _colorFor(String cat) {
    switch (cat) {
      case 'harga':
        return const Color(0xFFF59E0B);
      case 'stok':
        return const Color(0xFF10B981);
      case 'produk':
        return const Color(0xFF4F46E5);
      case 'user':
        return const Color(0xFF0EA5E9);
      case 'kas':
        return const Color(0xFFEF4444);
      case 'setting':
        return const Color(0xFF8B5CF6);
      default:
        return const Color(0xFF64748B);
    }
  }

  String _labelFor(String cat) {
    switch (cat) {
      case 'harga':
        return 'Harga';
      case 'stok':
        return 'Stok';
      case 'produk':
        return 'Produk';
      case 'user':
        return 'User / Staff';
      case 'kas':
        return 'Buku Kas';
      case 'setting':
        return 'Setting';
      default:
        return 'Aktivitas';
    }
  }

  Widget _filterChip(String id, String label, IconData icon) {
    final active = _selectedCategory == id;
    return ChoiceChip(
      selected: active,
      onSelected: (_) => setState(() => _selectedCategory = id),
      avatar: Icon(icon, size: 15, color: active ? Colors.white : const Color(0xFF4F46E5)),
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: active ? Colors.white : null,
        ),
      ),
      selectedColor: const Color(0xFF4F46E5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final logStream = FirebaseFirestore.instance
        .collection('stores')
        .doc(widget.ownerId)
        .collection('activity_logs')
        .orderBy('createdAt', descending: true)
        .limit(250)
        .snapshots();

    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF4F46E5).withOpacity(0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(Icons.history_edu_rounded, color: Color(0xFF4F46E5), size: 24),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Log Aktivitas Toko',
                          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900),
                        ),
                        Text(
                          'Rekap perubahan harga, stok, barang, user staff, kas & setting (di luar penjualan)',
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Search bar
              TextField(
                controller: _searchCtrl,
                decoration: InputDecoration(
                  hintText: 'Cari nama barang, nama staff, atau keterangan aktivitas...',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded, size: 18),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
                onChanged: (v) => setState(() => _searchQuery = v.trim().toLowerCase()),
              ),
              const SizedBox(height: 10),

              // Category filter chips
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _filterChip('all', 'Semua', Icons.list_alt_rounded),
                    const SizedBox(width: 8),
                    _filterChip('harga', 'Harga', Icons.price_change_rounded),
                    const SizedBox(width: 8),
                    _filterChip('stok', 'Stok', Icons.add_box_rounded),
                    const SizedBox(width: 8),
                    _filterChip('produk', 'Produk', Icons.inventory_2_rounded),
                    const SizedBox(width: 8),
                    _filterChip('user', 'User / Staff', Icons.manage_accounts_rounded),
                    const SizedBox(width: 8),
                    _filterChip('kas', 'Buku Kas', Icons.account_balance_wallet_rounded),
                    const SizedBox(width: 8),
                    _filterChip('setting', 'Setting', Icons.settings_rounded),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Log List
              Expanded(
                child: StreamBuilder<QuerySnapshot>(
                  stream: logStream,
                  builder: (context, snap) {
                    if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final allDocs = snap.data?.docs ?? [];

                    // Exclude sales ('sale') + filter by category & search query
                    final filtered = allDocs.where((doc) {
                      final d = doc.data() as Map<String, dynamic>;
                      final type = (d['type'] ?? '').toString().toLowerCase();
                      if (type == 'sale') return false;

                      final cat = _categoryOf(type);
                      if (_selectedCategory != 'all' && cat != _selectedCategory) return false;

                      if (_searchQuery.isNotEmpty) {
                        final title = (d['title'] ?? '').toString().toLowerCase();
                        final body = (d['body'] ?? '').toString().toLowerCase();
                        final actor = (d['actorName'] ?? '').toString().toLowerCase();
                        if (!title.contains(_searchQuery) &&
                            !body.contains(_searchQuery) &&
                            !actor.contains(_searchQuery)) {
                          return false;
                        }
                      }
                      return true;
                    }).toList();

                    if (filtered.isEmpty) {
                      return Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.history_toggle_off_rounded, size: 54, color: Colors.grey.shade400),
                            const SizedBox(height: 10),
                            Text(
                              _searchQuery.isNotEmpty || _selectedCategory != 'all'
                                  ? 'Tidak ada log yang cocok dengan filter ini.'
                                  : 'Belum ada catatan log aktivitas.\nPerubahan harga, stok, user & setting akan otomatis tercatat di sini.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.grey.shade500, fontSize: 13),
                            ),
                          ],
                        ),
                      );
                    }

                    return ListView.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, i) {
                        final d = filtered[i].data() as Map<String, dynamic>;
                        final type = (d['type'] ?? '').toString();
                        final title = (d['title'] ?? 'Aktivitas Toko').toString();
                        final body = (d['body'] ?? '').toString();
                        final actor = (d['actorName'] ?? '').toString().trim();
                        final ts = d['createdAt'] as Timestamp?;
                        final clientMs = (d['clientTimeMs'] as num?)?.toInt();
                        final dt = ts?.toDate() ??
                            (clientMs != null
                                ? DateTime.fromMillisecondsSinceEpoch(clientMs)
                                : DateTime.now());

                        final cat = _categoryOf(type);
                        final color = _colorFor(cat);
                        final isToday = isSameDay(dt, DateTime.now());
                        final timeLabel = isToday
                            ? 'Hari Ini • ${formatJam(dt)}'
                            : '${formatTanggalPendek(dt)} • ${formatJam(dt)}';

                        return Card(
                          margin: EdgeInsets.zero,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: color.withOpacity(0.13),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Icon(_iconFor(cat), color: color, size: 20),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: color.withOpacity(0.14),
                                              borderRadius: BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              _labelFor(cat).toUpperCase(),
                                              style: TextStyle(
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.w800,
                                                color: color,
                                                letterSpacing: 0.4,
                                              ),
                                            ),
                                          ),
                                          if (actor.isNotEmpty) ...[
                                            const SizedBox(width: 6),
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: isDark
                                                    ? Colors.white.withOpacity(0.08)
                                                    : Colors.grey.shade200,
                                                borderRadius: BorderRadius.circular(6),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  const Icon(Icons.person_rounded, size: 11),
                                                  const SizedBox(width: 3),
                                                  Text(
                                                    actor,
                                                    style: const TextStyle(
                                                      fontSize: 10,
                                                      fontWeight: FontWeight.w700,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                          const Spacer(),
                                          Text(
                                            timeLabel,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: Colors.grey.shade500,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        title,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      if (body.isNotEmpty) ...[
                                        const SizedBox(height: 3),
                                        Text(
                                          body,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            height: 1.35,
                                            color: isDark ? Colors.grey.shade300 : Colors.grey.shade700,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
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
    );
  }
}
