import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils.dart';

class OwnerDashboardHomeView extends StatelessWidget {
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
                final staffCount = staffSnap.data?.docs.length ?? 0;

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

                          // 3. AKSI CEPAT
                          const Text('Aksi Cepat', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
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
                                icon: Icons.storefront_rounded,
                                label: 'Profil Toko',
                                color: const Color(0xFF64748B),
                                onTap: () => onNavigate(6),
                              ),
                            ],
                          ),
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
