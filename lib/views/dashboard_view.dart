import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils.dart';
import '../app_flavor.dart';

class OwnerDashboardHomeView extends StatefulWidget {
  final String ownerId;
  final String storeName;
  final String storeAddress;
  final String storePhone;
  final String logoBase64;
  final String logoUrl;
  final ValueChanged<int> onNavigate;

  const OwnerDashboardHomeView({
    Key? key,
    required this.ownerId,
    required this.storeName,
    required this.storeAddress,
    required this.storePhone,
    this.logoBase64 = '',
    this.logoUrl = '',
    required this.onNavigate,
  }) : super(key: key);

  @override
  State<OwnerDashboardHomeView> createState() => _OwnerDashboardHomeViewState();
}

class _OwnerDashboardHomeViewState extends State<OwnerDashboardHomeView> {
  Timer? _presenceTimer;
  String _analyticsRange = '30d'; // today, 7d, 30d, all

  @override
  void initState() {
    super.initState();
    _presenceTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _presenceTimer?.cancel();
    super.dispose();
  }

  String get ownerId => widget.ownerId;
  String get storeName => widget.storeName;
  String get storeAddress => widget.storeAddress;
  String get storePhone => widget.storePhone;
  String get logoBase64 => widget.logoBase64;
  String get logoUrl => widget.logoUrl;
  ValueChanged<int> get onNavigate => widget.onNavigate;

  @override
  Widget build(BuildContext context) {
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
                final staffDocs = staffSnap.data?.docs ?? [];
                final staffCount = staffDocs.length;
                final onlineStaffCount = staffDocs.where((doc) {
                  final d = doc.data() as Map<String, dynamic>;
                  return isStaffCurrentlyOnline(d);
                }).length;

                double omzetHariIni = 0;
                double marginHariIni = 0;
                int transaksiHariIni = 0;

                for (final doc in txDocs) {
                  final d = doc.data() as Map<String, dynamic>;
                  final total = (d['total'] ?? 0).toDouble();
                  final cost = (d['totalCost'] ?? 0).toDouble();
                  final profit = d['totalProfit'] != null
                      ? (d['totalProfit'] as num).toDouble()
                      : (total - cost);
                  final ts = d['createdAt'] as Timestamp?;
                  if (ts != null && isSameDay(ts.toDate(), now)) {
                    omzetHariIni += total;
                    marginHariIni += profit;
                    transaksiHariIni++;
                  }
                }

                final marginPct = omzetHariIni > 0 ? (marginHariIni / omzetHariIni * 100) : 0.0;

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
                                colors: [Color(0xFF0A1632), Color(0xFF0F3460), Color(0xFF0891B2)],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(color: const Color(0xFF22D3EE).withOpacity(0.25)),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF0891B2).withOpacity(0.25),
                                  blurRadius: 22,
                                  offset: const Offset(0, 10),
                                ),
                              ],
                            ),
                            child: Row(
                              children: [
                                StoreLogoWidget(
                                  logoBase64: logoBase64,
                                  logoUrl: logoUrl,
                                  size: 62,
                                  borderRadius: 16,
                                  fallbackBgColor: Colors.white.withOpacity(0.18),
                                  fallbackIconColor: Colors.white,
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
                                            : 'Pantau omzet, margin laba, dan stok toko Anda hari ini.',
                                        style: TextStyle(color: Colors.white.withOpacity(0.88), fontSize: 13),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),

                          // 2. 4 KPI CARDS (OMZET HARI INI & MARGIN HARI INI DI DEPAN)
                          LayoutBuilder(
                            builder: (context, constraints) {
                              int crossAxisCount = 2;
                              double aspect = 1.6;
                              if (constraints.maxWidth >= 900) {
                                crossAxisCount = 4;
                                aspect = 1.65;
                              } else if (constraints.maxWidth < 500) {
                                crossAxisCount = 2;
                                aspect = 1.3;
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
                                    title: 'Margin Hari Ini',
                                    value: formatRupiah(marginHariIni),
                                    subtitle: 'Laba kotor ${marginPct.toStringAsFixed(1)}%',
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
                                    title: 'Status Staff',
                                    value: '$onlineStaffCount / $staffCount Online',
                                    subtitle: staffCount == 0
                                        ? 'Belum ada staff'
                                        : '${staffCount - onlineStaffCount} staff sedang offline',
                                    icon: Icons.groups_rounded,
                                    color: onlineStaffCount > 0 ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
                                  ),
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: 18),

                          // 2B. PANTAUAN LIVE STATUS STAFF (ONLINE / OFFLINE)
                          if (staffDocs.isNotEmpty) ...[
                            _buildStaffStatusCard(staffDocs),
                            const SizedBox(height: 20),
                          ],

                          // 3. AKSI CEPAT
                          const Text('Aksi Cepat', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              if (!isOwnerMobileApp)
                                _QuickActionButton(
                                  icon: Icons.point_of_sale_rounded,
                                  label: 'Buka Kasir',
                                  color: const Color(0xFF10B981),
                                  onTap: () => onNavigate(1),
                                ),
                              _QuickActionButton(
                                icon: Icons.receipt_long_rounded,
                                label: 'Histori Transaksi',
                                color: const Color(0xFF0EA5E9),
                                onTap: () => onNavigate(2),
                              ),
                              _QuickActionButton(
                                icon: Icons.account_balance_wallet_rounded,
                                label: 'Buku Kas & Laba',
                                color: const Color(0xFF8B5CF6),
                                onTap: () => onNavigate(3),
                              ),
                              _QuickActionButton(
                                icon: Icons.inventory_2_rounded,
                                label: 'Kelola Barang',
                                color: const Color(0xFF4F46E5),
                                onTap: () => onNavigate(4),
                              ),
                              _QuickActionButton(
                                icon: Icons.badge_rounded,
                                label: 'Kelola Staff',
                                color: const Color(0xFFF59E0B),
                                onTap: () => onNavigate(5),
                              ),
                              _QuickActionButton(
                                icon: Icons.history_edu_rounded,
                                label: 'Log Aktivitas',
                                color: const Color(0xFF0891B2),
                                onTap: () => onNavigate(7),
                              ),
                              _QuickActionButton(
                                icon: Icons.settings_rounded,
                                label: 'Setting',
                                color: const Color(0xFF64748B),
                                onTap: () => onNavigate(6),
                              ),
                            ],
                          ),
                          const SizedBox(height: 24),

                          // 3B. LAPORAN PRODUK TERLARIS & PRODUK PALING TIDAK LAKU
                          _buildProductPerformanceSection(txDocs, prodDocs, isWide),
                          const SizedBox(height: 24),

                          // 4. TRANSAKSI TERAKHIR & STOK MENIPIS
                          if (isWide)
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(flex: 3, child: _buildRecentTransactionsCard(context, txDocs)),
                                const SizedBox(width: 16),
                                Expanded(flex: 2, child: _buildLowStockCard(lowStockProducts)),
                              ],
                            )
                          else ...[
                            _buildRecentTransactionsCard(context, txDocs),
                            const SizedBox(height: 16),
                            _buildLowStockCard(lowStockProducts),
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

  Widget _buildProductPerformanceSection(
    List<QueryDocumentSnapshot> txDocs,
    List<QueryDocumentSnapshot> prodDocs,
    bool isWide,
  ) {
    final now = DateTime.now();
    DateTime? cutoff;
    if (_analyticsRange == 'today') {
      cutoff = DateTime(now.year, now.month, now.day);
    } else if (_analyticsRange == '7d') {
      cutoff = now.subtract(const Duration(days: 7));
    } else if (_analyticsRange == '30d') {
      cutoff = now.subtract(const Duration(days: 30));
    }

    // Hitung total terjual & omzet per produk dari transaksi dalam periode terpilih
    final Map<String, double> soldQtyById = {};
    final Map<String, double> soldRevById = {};
    final Map<String, double> soldQtyByName = {};
    final Map<String, double> soldRevByName = {};
    final Map<String, String> nameById = {};

    for (final tx in txDocs) {
      final d = tx.data() as Map<String, dynamic>;
      final ts = d['createdAt'] as Timestamp?;
      final dt = ts?.toDate();
      if (cutoff != null && dt != null && dt.isBefore(cutoff)) continue;

      final items = d['items'] as List<dynamic>? ?? [];
      for (final raw in items) {
        if (raw is! Map) continue;
        final id = (raw['id'] ?? '').toString();
        final name = (raw['name'] ?? '').toString();
        final qty = ((raw['qty'] ?? 0) as num).toDouble();
        final sub = ((raw['subTotal'] ?? ((raw['price'] ?? 0) * qty)) as num).toDouble();
        if (id.isNotEmpty) {
          soldQtyById[id] = (soldQtyById[id] ?? 0) + qty;
          soldRevById[id] = (soldRevById[id] ?? 0) + sub;
          if (name.isNotEmpty) nameById[id] = name;
        }
        final normName = name.toLowerCase().trim();
        if (normName.isNotEmpty) {
          soldQtyByName[normName] = (soldQtyByName[normName] ?? 0) + qty;
          soldRevByName[normName] = (soldRevByName[normName] ?? 0) + sub;
        }
      }
    }

    // Gabungkan dengan seluruh katalog produk toko agar produk yang 0 terjual ikut terdeteksi!
    final List<Map<String, dynamic>> allStats = [];
    final Set<String> accountedIds = {};

    for (final pDoc in prodDocs) {
      final d = pDoc.data() as Map<String, dynamic>;
      final name = (d['name'] ?? 'Produk').toString();
      final unit = (d['unit'] ?? 'Pcs').toString();
      final stock = ((d['stock'] ?? 0) as num).toDouble();
      final costPrice = ((d['costPrice'] ?? 0) as num).toDouble();
      final qty = soldQtyById[pDoc.id] ?? soldQtyByName[name.toLowerCase().trim()] ?? 0.0;
      final rev = soldRevById[pDoc.id] ?? soldRevByName[name.toLowerCase().trim()] ?? 0.0;
      accountedIds.add(pDoc.id);
      allStats.add({
        'name': name,
        'unit': unit,
        'stock': stock,
        'deadCapital': stock * costPrice,
        'soldQty': qty,
        'revenue': rev,
      });
    }

    // Sertakan produk dari histori transaksi yang mungkin sudah dihapus dari katalog untuk daftar Terlaris
    for (final entry in soldQtyById.entries) {
      if (!accountedIds.contains(entry.key) && entry.value > 0) {
        allStats.add({
          'name': nameById[entry.key] ?? 'Produk',
          'unit': 'Pcs',
          'stock': 0.0,
          'deadCapital': 0.0,
          'soldQty': entry.value,
          'revenue': soldRevById[entry.key] ?? 0.0,
        });
      }
    }

    final bestSellers = allStats.where((e) => (e['soldQty'] as double) > 0).toList()
      ..sort((a, b) {
        final cmp = (b['soldQty'] as double).compareTo(a['soldQty'] as double);
        if (cmp != 0) return cmp;
        return (b['revenue'] as double).compareTo(a['revenue'] as double);
      });

    final slowMovers = allStats.where((e) => (e['stock'] as double) > 0 || (e['soldQty'] as double) == 0).toList()
      ..sort((a, b) {
        final cmp = (a['soldQty'] as double).compareTo(b['soldQty'] as double);
        if (cmp != 0) return cmp;
        // Prioritaskan barang dengan modal/stok mengendap paling besar
        return (b['deadCapital'] as double).compareTo(a['deadCapital'] as double);
      });

    final topBest = bestSellers.take(8).toList();
    final topSlow = slowMovers.take(8).toList();

    Widget buildRangeChip(String key, String label) {
      final selected = _analyticsRange == key;
      return ChoiceChip(
        label: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : null,
          ),
        ),
        selected: selected,
        selectedColor: const Color(0xFF4F46E5),
        onSelected: (_) => setState(() => _analyticsRange = key),
        visualDensity: VisualDensity.compact,
      );
    }

    final bestCard = Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.local_fire_department_rounded, color: Color(0xFF10B981), size: 22),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Produk Terlaris',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              'Barang paling cepat laku — pastikan stok selalu aman',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
            ),
            const Divider(height: 20),
            if (topBest.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: Text(
                    'Belum ada penjualan pada periode ini.',
                    style: TextStyle(fontSize: 13, color: Colors.grey.shade500),
                  ),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: topBest.length,
                separatorBuilder: (_, __) => const Divider(height: 12),
                itemBuilder: (_, idx) {
                  final item = topBest[idx];
                  final rank = idx + 1;
                  final rankColor = rank == 1
                      ? const Color(0xFFF59E0B)
                      : rank == 2
                          ? const Color(0xFF64748B)
                          : rank == 3
                              ? const Color(0xFFB45309)
                              : const Color(0xFF4F46E5);
                  return Row(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: rankColor.withOpacity(0.14),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '#$rank',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: rankColor),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item['name'].toString(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                            ),
                            Text(
                              'Omzet ${formatRupiah(item['revenue'] as num)} • Sisa stok: ${formatQty(item['stock'] as num)} ${item['unit']}',
                              style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981).withOpacity(0.14),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '${formatQty(item['soldQty'] as num)} terjual',
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFF059669)),
                        ),
                      ),
                    ],
                  );
                },
              ),
          ],
        ),
      ),
    );

    final slowCard = Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.trending_down_rounded, color: Color(0xFFEF4444), size: 22),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Produk Paling Tidak Laku',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              'Barang jarang/belum laku — pertimbangkan promo atau kurangi restok',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
            ),
            const Divider(height: 20),
            if (topSlow.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: Text(
                    'Belum ada data produk terdaftar.',
                    style: TextStyle(fontSize: 13, color: Colors.grey.shade500),
                  ),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: topSlow.length,
                separatorBuilder: (_, __) => const Divider(height: 12),
                itemBuilder: (_, idx) {
                  final item = topSlow[idx];
                  final sold = item['soldQty'] as double;
                  final deadCap = item['deadCapital'] as double;
                  final isZero = sold <= 0;
                  return Row(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: (isZero ? Colors.redAccent : const Color(0xFFF59E0B)).withOpacity(0.14),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(
                          isZero ? Icons.hourglass_empty_rounded : Icons.arrow_downward_rounded,
                          size: 16,
                          color: isZero ? Colors.redAccent : const Color(0xFFD97706),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item['name'].toString(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                            ),
                            Text(
                              'Stok: ${formatQty(item['stock'] as num)} ${item['unit']}${deadCap > 0 ? ' • Modal mengendap ${formatRupiah(deadCap)}' : ''}',
                              style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: (isZero ? Colors.redAccent : const Color(0xFFF59E0B)).withOpacity(0.14),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          isZero ? '0 terjual' : '${formatQty(sold)} terjual',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: isZero ? Colors.redAccent : const Color(0xFFB45309),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
          ],
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            const Text(
              'Analisis Performa Produk',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                buildRangeChip('today', 'Hari Ini'),
                buildRangeChip('7d', '7 Hari'),
                buildRangeChip('30d', '30 Hari'),
                buildRangeChip('all', 'Semua'),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (isWide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: bestCard),
              const SizedBox(width: 16),
              Expanded(child: slowCard),
            ],
          )
        else ...[
          bestCard,
          const SizedBox(height: 14),
          slowCard,
        ],
      ],
    );
  }

  Widget _buildStaffStatusCard(List<QueryDocumentSnapshot> staffDocs) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Row(
                  children: [
                    Icon(Icons.sensors_rounded, color: Color(0xFF0891B2), size: 20),
                    SizedBox(width: 8),
                    Text('Pantauan Staff Live (Kasir & Admin)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                  ],
                ),
                TextButton(
                  onPressed: () => onNavigate(5),
                  child: const Text('Kelola →'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: staffDocs.map((doc) {
                final d = doc.data() as Map<String, dynamic>;
                final name = (d['name'] ?? 'Staff').toString();
                final role = (d['role'] ?? 'kasir').toString().toUpperCase();
                final isOnline = isStaffCurrentlyOnline(d);
                final lastSeenTs = d['lastSeen'] as Timestamp?;
                final lastSeenStr = lastSeenTs != null ? formatJam(lastSeenTs.toDate()) : '-';

                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: isOnline
                        ? const Color(0xFF10B981).withOpacity(0.1)
                        : Colors.redAccent.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isOnline
                          ? const Color(0xFF10B981).withOpacity(0.35)
                          : Colors.redAccent.withOpacity(0.3),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.circle,
                        size: 10,
                        color: isOnline ? const Color(0xFF10B981) : Colors.redAccent,
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '$name ($role)',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                          ),
                          Text(
                            isOnline ? 'ONLINE • Aktif' : 'OFFLINE • Terakhir $lastSeenStr',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: isOnline ? const Color(0xFF059669) : Colors.redAccent,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecentTransactionsCard(BuildContext context, List<QueryDocumentSnapshot> txDocs) {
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
                  onPressed: () => onNavigate(2),
                  child: const Text('Lihat Semua →'),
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
                  final doc = recent[i];
                  final d = doc.data() as Map<String, dynamic>;
                  final total = (d['total'] ?? 0).toDouble();
                  final profit = (d['totalProfit'] ?? 0).toDouble();
                  final cashier = (d['cashierName'] ?? 'Owner').toString();
                  final ts = d['createdAt'] as Timestamp?;
                  final dt = ts?.toDate() ?? DateTime.now();
                  final rawItems = (d['items'] as List<dynamic>? ?? [])
                      .map((e) => Map<String, dynamic>.from(e as Map))
                      .toList();

                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      radius: 18,
                      backgroundColor: const Color(0xFF10B981).withOpacity(0.14),
                      child: const Icon(Icons.receipt_rounded, color: Color(0xFF10B981), size: 18),
                    ),
                    title: Text('Kasir: $cashier (${rawItems.length} item)', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                    subtitle: Text('${formatTanggalPendek(dt)} ${formatJam(dt)}', style: TextStyle(fontSize: 12, color: Colors.grey.shade500)),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(formatRupiah(total), style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF059669), fontSize: 14)),
                        if (profit > 0)
                          Text('Laba ${formatRupiah(profit)}', style: TextStyle(fontSize: 11, color: Colors.grey.shade500)),
                      ],
                    ),
                    onTap: () {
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
                      );
                    },
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildLowStockCard(List<QueryDocumentSnapshot> lowStockProducts) {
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
                  onPressed: () => onNavigate(4),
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
                  final stock = (d['stock'] ?? 0) as num;
                  final price = (d['price'] ?? 0) as num;
                  final unit = (d['unit'] ?? 'Pcs').toString();
                  final packUnit = (d['packUnit'] ?? '').toString();
                  final packQty = (d['packQty'] ?? 0) as num;
                  final stockStr = formatStockDisplay(
                    stock: stock,
                    unit: unit,
                    packUnit: packUnit,
                    packQty: packQty,
                  );
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(d['name'] ?? '', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                    subtitle: Text('${formatRupiah(price)} / $unit', style: TextStyle(fontSize: 12, color: Colors.grey.shade500)),
                    trailing: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEF4444).withOpacity(0.12),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        'Sisa $stockStr',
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
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Colors.grey.shade500),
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
                style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w900, letterSpacing: -0.5),
              ),
            ),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: Colors.grey.shade500),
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
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: color.withOpacity(0.1),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withOpacity(0.25)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 18),
            const SizedBox(width: 8),
            Text(label, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 13)),
          ],
        ),
      ),
    );
  }
}
