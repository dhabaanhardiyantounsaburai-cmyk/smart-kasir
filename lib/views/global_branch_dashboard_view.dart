import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils.dart';

class GlobalBranchDashboardView extends StatelessWidget {
  final String ownerUid;
  final List<QueryDocumentSnapshot> branches;
  final ValueChanged<String> onSelectBranch;
  final VoidCallback onAddBranch;

  const GlobalBranchDashboardView({
    Key? key,
    required this.ownerUid,
    required this.branches,
    required this.onSelectBranch,
    required this.onAddBranch,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<_BranchMetrics>>(
      future: _loadAllBranchMetrics(),
      builder: (context, snap) {
        final metrics = snap.data ?? [];
        final isLoading = snap.connectionState == ConnectionState.waiting && metrics.isEmpty;

        double totalOmzetToday = 0;
        double totalProfitToday = 0;
        int totalTxToday = 0;
        int totalProducts = 0;
        int totalStaff = 0;
        int totalOnlineStaff = 0;

        for (final m in metrics) {
          totalOmzetToday += m.omzetToday;
          totalProfitToday += m.profitToday;
          totalTxToday += m.txToday;
          totalProducts += m.productCount;
          totalStaff += m.staffCount;
          totalOnlineStaff += m.onlineStaffCount;
        }

        final marginPct = totalOmzetToday > 0 ? (totalProfitToday / totalOmzetToday * 100) : 0.0;

        return SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1200),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // HERO BANNER GLOBAL
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF0A1632), Color(0xFF1E3A8A), Color(0xFF0891B2)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 16,
                      runSpacing: 12,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                              decoration: BoxDecoration(
                                color: Colors.white.withOpacity(0.18),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                '🌐 MODE PANTAUAN GLOBAL • ${branches.length} CABANG',
                                style: const TextStyle(color: Color(0xFF67E8F9), fontSize: 11, fontWeight: FontWeight.w800),
                              ),
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'Ringkasan Seluruh Toko & Cabang',
                              style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Pantau omzet gabungan, laba harian, stok, dan status staff di semua cabang Anda.',
                              style: TextStyle(color: Colors.white.withOpacity(0.85), fontSize: 13),
                            ),
                          ],
                        ),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF22D3EE),
                            foregroundColor: const Color(0xFF0A1632),
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          icon: const Icon(Icons.add_business_rounded),
                          label: const Text('Tambah Cabang Baru', style: TextStyle(fontWeight: FontWeight.w800)),
                          onPressed: onAddBranch,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  if (isLoading)
                    const Padding(
                      padding: EdgeInsets.all(40),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else ...[
                    // 4 KPI GLOBAL
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final cols = constraints.maxWidth >= 900 ? 4 : 2;
                        return GridView.count(
                          crossAxisCount: cols,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 14,
                          childAspectRatio: constraints.maxWidth >= 900 ? 1.7 : 1.35,
                          children: [
                            _globalKpiCard(
                              title: 'Total Omzet Hari Ini',
                              value: formatRupiah(totalOmzetToday),
                              sub: '$totalTxToday transaksi (${branches.length} cabang)',
                              icon: Icons.payments_rounded,
                              color: const Color(0xFF10B981),
                            ),
                            _globalKpiCard(
                              title: 'Total Laba Hari Ini',
                              value: formatRupiah(totalProfitToday),
                              sub: 'Margin rata-rata ${marginPct.toStringAsFixed(1)}%',
                              icon: Icons.trending_up_rounded,
                              color: const Color(0xFF4F46E5),
                            ),
                            _globalKpiCard(
                              title: 'Total Produk Semua Cabang',
                              value: '$totalProducts Item',
                              sub: 'Tersebar di ${branches.length} toko',
                              icon: Icons.inventory_2_rounded,
                              color: const Color(0xFF0EA5E9),
                            ),
                            _globalKpiCard(
                              title: 'Staff Online Global',
                              value: '$totalOnlineStaff / $totalStaff Online',
                              sub: 'Kasir & Admin semua cabang',
                              icon: Icons.groups_rounded,
                              color: totalOnlineStaff > 0 ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 24),

                    const Text(
                      'Performa Masing-Masing Cabang (Ketuk untuk Masuk ke Cabang)',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 12),

                    // LIST KARTU PER CABANG
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final isTwoCol = constraints.maxWidth >= 780;
                        return Wrap(
                          spacing: 14,
                          runSpacing: 14,
                          children: metrics.map((m) {
                            final cardW = isTwoCol ? (constraints.maxWidth - 14) / 2 : constraints.maxWidth;
                            return SizedBox(
                              width: cardW,
                              child: Card(
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(18),
                                  onTap: () => onSelectBranch(m.storeId),
                                  child: Padding(
                                    padding: const EdgeInsets.all(18),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            StoreLogoWidget(
                                              logoBase64: m.logoBase64,
                                              logoUrl: m.logoUrl,
                                              size: 46,
                                              borderRadius: 12,
                                            ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    m.storeName,
                                                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                  Text(
                                                    m.address.isNotEmpty ? m.address : 'Ketuk untuk kelola toko ini',
                                                    style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const Icon(Icons.arrow_forward_ios_rounded, size: 16, color: Color(0xFF4F46E5)),
                                          ],
                                        ),
                                        const Divider(height: 22),
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            _miniStat('Omzet Hari Ini', formatRupiah(m.omzetToday), const Color(0xFF059669)),
                                            _miniStat('Laba Hari Ini', formatRupiah(m.profitToday), const Color(0xFF4F46E5)),
                                            _miniStat('Produk', '${m.productCount} item', const Color(0xFF0EA5E9)),
                                            _miniStat('Staff Online', '${m.onlineStaffCount}/${m.staffCount}', m.onlineStaffCount > 0 ? const Color(0xFF10B981) : Colors.grey),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<List<_BranchMetrics>> _loadAllBranchMetrics() async {
    final now = DateTime.now();
    final List<_BranchMetrics> results = [];

    for (final doc in branches) {
      final d = doc.data() as Map<String, dynamic>;
      final storeId = doc.id;
      final storeRef = FirebaseFirestore.instance.collection('stores').doc(storeId);

      final futures = await Future.wait([
        storeRef.collection('transactions').orderBy('createdAt', descending: true).limit(100).get(),
        storeRef.collection('products').get(),
        storeRef.collection('staffs').get(),
      ]);

      final txDocs = futures[0].docs;
      final prodDocs = futures[1].docs;
      final staffDocs = futures[2].docs;

      double omzet = 0;
      double profit = 0;
      int txCount = 0;
      for (final tx in txDocs) {
        final td = tx.data();
        final ts = td['createdAt'] as Timestamp?;
        if (ts != null && isSameDay(ts.toDate(), now)) {
          final tot = (td['total'] ?? 0).toDouble();
          final cost = (td['totalCost'] ?? 0).toDouble();
          final prof = td['totalProfit'] != null ? (td['totalProfit'] as num).toDouble() : (tot - cost);
          omzet += tot;
          profit += prof;
          txCount++;
        }
      }

      int onlineStaff = 0;
      for (final st in staffDocs) {
        if (isStaffCurrentlyOnline(st.data())) onlineStaff++;
      }

      results.add(_BranchMetrics(
        storeId: storeId,
        storeName: (d['storeName'] ?? 'Toko').toString(),
        address: (d['address'] ?? '').toString(),
        logoBase64: (d['logoBase64'] ?? '').toString(),
        logoUrl: (d['logoUrl'] ?? '').toString(),
        omzetToday: omzet,
        profitToday: profit,
        txToday: txCount,
        productCount: prodDocs.length,
        staffCount: staffDocs.length,
        onlineStaffCount: onlineStaff,
      ));
    }

    return results;
  }

  Widget _globalKpiCard({
    required String title,
    required String value,
    required String sub,
    required IconData icon,
    required Color color,
  }) {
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
                Expanded(child: Text(title, style: TextStyle(fontSize: 12, color: Colors.grey.shade500, fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis)),
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(8)),
                  child: Icon(icon, size: 18, color: color),
                ),
              ],
            ),
            Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900), overflow: TextOverflow.ellipsis),
            Text(sub, style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500), overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }

  Widget _miniStat(String label, String val, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 10.5, color: Colors.grey.shade500)),
        const SizedBox(height: 2),
        Text(val, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: color)),
      ],
    );
  }
}

class _BranchMetrics {
  final String storeId;
  final String storeName;
  final String address;
  final String logoBase64;
  final String logoUrl;
  final double omzetToday;
  final double profitToday;
  final int txToday;
  final int productCount;
  final int staffCount;
  final int onlineStaffCount;

  _BranchMetrics({
    required this.storeId,
    required this.storeName,
    required this.address,
    required this.logoBase64,
    required this.logoUrl,
    required this.omzetToday,
    required this.profitToday,
    required this.txToday,
    required this.productCount,
    required this.staffCount,
    required this.onlineStaffCount,
  });
}
