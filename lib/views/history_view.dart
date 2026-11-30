import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils.dart';

class TransactionHistoryView extends StatefulWidget {
  final String ownerId;
  final String storeName;
  final String storeAddress;
  final String storePhone;
  final String logoBase64;
  final String logoUrl;

  const TransactionHistoryView({
    Key? key,
    required this.ownerId,
    required this.storeName,
    this.storeAddress = '',
    this.storePhone = '',
    this.logoBase64 = '',
    this.logoUrl = '',
  }) : super(key: key);

  @override
  State<TransactionHistoryView> createState() => _TransactionHistoryViewState();
}

enum _HistoryFilter { today, yesterday, threeDaysAgo, last7Days, customDate }

class _SoldItemSummary {
  final String name;
  final String unit;
  double totalQty = 0;
  double totalRevenue = 0;
  double totalProfit = 0;

  _SoldItemSummary({required this.name, required this.unit});
}

class _TransactionHistoryViewState extends State<TransactionHistoryView> {
  _HistoryFilter _filter = _HistoryFilter.today;
  DateTime _customDate = DateTime.now();

  bool _matchesFilter(DateTime dt) {
    final now = DateTime.now();
    switch (_filter) {
      case _HistoryFilter.today:
        return isSameDay(dt, now);
      case _HistoryFilter.yesterday:
        return isSameDay(dt, now.subtract(const Duration(days: 1)));
      case _HistoryFilter.threeDaysAgo:
        return isSameDay(dt, now.subtract(const Duration(days: 3)));
      case _HistoryFilter.last7Days:
        final cutoff = DateTime(now.year, now.month, now.day).subtract(const Duration(days: 6));
        return !dt.isBefore(cutoff);
      case _HistoryFilter.customDate:
        return isSameDay(dt, _customDate);
    }
  }

  String get _activePeriodLabel {
    final now = DateTime.now();
    switch (_filter) {
      case _HistoryFilter.today:
        return 'Hari Ini (${formatTanggalPendek(now)})';
      case _HistoryFilter.yesterday:
        return 'Kemarin (${formatTanggalPendek(now.subtract(const Duration(days: 1)))})';
      case _HistoryFilter.threeDaysAgo:
        return '3 Hari Lalu (${formatTanggalPendek(now.subtract(const Duration(days: 3)))})';
      case _HistoryFilter.last7Days:
        return '7 Hari Terakhir';
      case _HistoryFilter.customDate:
        return formatTanggalLengkap(_customDate);
    }
  }

  Future<void> _pickCustomDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _customDate,
      firstDate: DateTime(2023),
      lastDate: DateTime.now(),
    );
    if (picked != null) {
      setState(() {
        _customDate = picked;
        _filter = _HistoryFilter.customDate;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final txStream = FirebaseFirestore.instance
        .collection('stores')
        .doc(widget.ownerId)
        .collection('transactions')
        .orderBy('createdAt', descending: true)
        .snapshots();

    return DefaultTabController(
      length: 2,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Filter Chips
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _filterChip('Hari Ini', _HistoryFilter.today),
                  const SizedBox(width: 8),
                  _filterChip('Kemarin', _HistoryFilter.yesterday),
                  const SizedBox(width: 8),
                  _filterChip('3 Hari Lalu', _HistoryFilter.threeDaysAgo),
                  const SizedBox(width: 8),
                  _filterChip('7 Hari Terakhir', _HistoryFilter.last7Days),
                  const SizedBox(width: 8),
                  ActionChip(
                    avatar: const Icon(Icons.calendar_month_rounded, size: 16),
                    label: Text(
                      _filter == _HistoryFilter.customDate
                          ? formatTanggalPendek(_customDate)
                          : 'Pilih Tanggal',
                    ),
                    backgroundColor: _filter == _HistoryFilter.customDate
                        ? const Color(0xFF4F46E5).withOpacity(0.15)
                        : null,
                    onPressed: _pickCustomDate,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Periode: $_activePeriodLabel',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.grey.shade600),
            ),
            const SizedBox(height: 10),

            Expanded(
              child: StreamBuilder<QuerySnapshot>(
                stream: txStream,
                builder: (context, snap) {
                  if (!snap.hasData) return const Center(child: CircularProgressIndicator());

                  final filteredDocs = snap.data!.docs.where((doc) {
                    final d = doc.data() as Map<String, dynamic>;
                    final ts = d['createdAt'] as Timestamp?;
                    if (ts == null) return false;
                    return _matchesFilter(ts.toDate());
                  }).toList();

                  double totalOmzet = 0;
                  double totalProfit = 0;
                  final Map<String, _SoldItemSummary> soldItemsMap = {};

                  for (final doc in filteredDocs) {
                    final d = doc.data() as Map<String, dynamic>;
                    totalOmzet += (d['total'] ?? 0).toDouble();
                    totalProfit += (d['totalProfit'] ?? 0).toDouble();

                    final items = (d['items'] as List<dynamic>? ?? []);
                    for (final raw in items) {
                      final item = Map<String, dynamic>.from(raw as Map);
                      final name = (item['name'] ?? 'Produk').toString();
                      final unit = (item['unit'] ?? 'Pcs').toString();
                      final qty = (item['qty'] ?? 0).toDouble();
                      final subTotal = (item['subTotal'] ?? 0).toDouble();
                      final profit = (item['profit'] ?? 0).toDouble();

                      final key = '${name}_$unit';
                      final summary = soldItemsMap.putIfAbsent(
                        key,
                        () => _SoldItemSummary(name: name, unit: unit),
                      );
                      summary.totalQty += qty;
                      summary.totalRevenue += subTotal;
                      summary.totalProfit += profit;
                    }
                  }

                  final soldItemsList = soldItemsMap.values.toList()
                    ..sort((a, b) => b.totalRevenue.compareTo(a.totalRevenue));

                  return Column(
                    children: [
                      // Ringkasan 3 Metrik
                      Row(
                        children: [
                          Expanded(
                            child: _miniSummaryCard(
                              'Transaksi',
                              '${filteredDocs.length} Struk',
                              const Color(0xFF4F46E5),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _miniSummaryCard(
                              'Total Omzet',
                              formatRupiah(totalOmzet),
                              const Color(0xFF10B981),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _miniSummaryCard(
                              'Margin / Laba',
                              formatRupiah(totalProfit),
                              const Color(0xFFF59E0B),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Tab Per Transaksi & Rekap Barang Laku
                      const TabBar(
                        tabs: [
                          Tab(icon: Icon(Icons.receipt_long_rounded, size: 18), text: 'Per Transaksi (Struk)'),
                          Tab(icon: Icon(Icons.bar_chart_rounded, size: 18), text: 'Rekap Barang Laku'),
                        ],
                      ),
                      const SizedBox(height: 8),

                      Expanded(
                        child: TabBarView(
                          children: [
                            // TAB 1: Daftar Per Transaksi / Struk
                            Card(
                              child: filteredDocs.isEmpty
                                  ? Center(
                                      child: Text(
                                        'Belum ada transaksi pada periode ini.',
                                        style: TextStyle(color: Colors.grey.shade500),
                                      ),
                                    )
                                  : ListView.separated(
                                      padding: const EdgeInsets.all(8),
                                      itemCount: filteredDocs.length,
                                      separatorBuilder: (_, __) => const Divider(height: 1),
                                      itemBuilder: (context, i) {
                                        final doc = filteredDocs[i];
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
                                          leading: CircleAvatar(
                                            backgroundColor: const Color(0xFF4F46E5).withOpacity(0.12),
                                            child: const Icon(Icons.receipt_rounded, color: Color(0xFF4F46E5), size: 20),
                                          ),
                                          title: Text(
                                            'Struk #${doc.id.substring(0, doc.id.length > 6 ? 6 : doc.id.length).toUpperCase()} • ${rawItems.length} item',
                                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                          ),
                                          subtitle: Text(
                                            '${formatTanggalPendek(dt)} ${formatJam(dt)}  •  Kasir: $cashier',
                                            style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                                          ),
                                          trailing: Column(
                                            mainAxisAlignment: MainAxisAlignment.center,
                                            crossAxisAlignment: CrossAxisAlignment.end,
                                            children: [
                                              Text(
                                                formatRupiah(total),
                                                style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF059669), fontSize: 14),
                                              ),
                                              if (profit > 0)
                                                Text(
                                                  'Laba: ${formatRupiah(profit)}',
                                                  style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                                                ),
                                            ],
                                          ),
                                          onTap: () {
                                            showReceiptDialog(
                                              context: context,
                                              storeName: widget.storeName,
                                              storeAddress: widget.storeAddress,
                                              storePhone: widget.storePhone,
                                              logoBase64: widget.logoBase64,
                                              logoUrl: widget.logoUrl,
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
                            ),

                            // TAB 2: Rekap Barang yang Laku
                            Card(
                              child: soldItemsList.isEmpty
                                  ? Center(
                                      child: Text(
                                        'Belum ada barang terjual pada periode ini.',
                                        style: TextStyle(color: Colors.grey.shade500),
                                      ),
                                    )
                                  : ListView.separated(
                                      padding: const EdgeInsets.all(8),
                                      itemCount: soldItemsList.length,
                                      separatorBuilder: (_, __) => const Divider(height: 1),
                                      itemBuilder: (context, i) {
                                        final item = soldItemsList[i];
                                        return ListTile(
                                          dense: true,
                                          leading: CircleAvatar(
                                            radius: 16,
                                            backgroundColor: const Color(0xFF10B981).withOpacity(0.12),
                                            child: Text(
                                              '${i + 1}',
                                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF059669)),
                                            ),
                                          ),
                                          title: Text(item.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                                          subtitle: Text(
                                            'Terjual: ${formatQty(item.totalQty)} ${item.unit}',
                                            style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                                          ),
                                          trailing: Column(
                                            mainAxisAlignment: MainAxisAlignment.center,
                                            crossAxisAlignment: CrossAxisAlignment.end,
                                            children: [
                                              Text(
                                                formatRupiah(item.totalRevenue),
                                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF059669)),
                                              ),
                                              Text(
                                                'Margin: ${formatRupiah(item.totalProfit)}',
                                                style: const TextStyle(fontSize: 11, color: Color(0xFFD97706), fontWeight: FontWeight.w600),
                                              ),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filterChip(String label, _HistoryFilter value) {
    final selected = _filter == value;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => setState(() => _filter = value),
    );
  }

  Widget _miniSummaryCard(String label, String value, Color color) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 11, color: Colors.grey.shade500, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: color)),
            ),
          ],
        ),
      ),
    );
  }
}
