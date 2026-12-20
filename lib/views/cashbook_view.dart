import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils.dart';
import '../owner_notif_service.dart';

class CashbookView extends StatefulWidget {
  final String ownerId;
  const CashbookView({Key? key, required this.ownerId}) : super(key: key);

  @override
  State<CashbookView> createState() => _CashbookViewState();
}

enum _CashbookPeriod { today, yesterday, last7Days, thisMonth, all }

class _CashbookViewState extends State<CashbookView> {
  _CashbookPeriod _period = _CashbookPeriod.today;

  bool _inPeriod(DateTime dt) {
    final now = DateTime.now();
    switch (_period) {
      case _CashbookPeriod.today:
        return isSameDay(dt, now);
      case _CashbookPeriod.yesterday:
        return isSameDay(dt, now.subtract(const Duration(days: 1)));
      case _CashbookPeriod.last7Days:
        final cutoff = DateTime(now.year, now.month, now.day).subtract(const Duration(days: 6));
        return !dt.isBefore(cutoff);
      case _CashbookPeriod.thisMonth:
        return dt.year == now.year && dt.month == now.month;
      case _CashbookPeriod.all:
        return true;
    }
  }

  void _showAddExpenseDialog() {
    final titleCtrl = TextEditingController();
    final amountCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (c) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('Catat Pengeluaran Toko'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: titleCtrl,
              decoration: const InputDecoration(
                labelText: 'Keterangan Pengeluaran',
                hintText: 'Misal: Beli plastik kresek / Token listrik',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: amountCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: [ThousandsSeparatorInputFormatter()],
              decoration: const InputDecoration(
                labelText: 'Nominal',
                prefixText: 'Rp ',
                hintText: 'Contoh: 25.000',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFEF4444), foregroundColor: Colors.white),
            onPressed: () async {
              final title = titleCtrl.text.trim();
              final amount = parseRupiahInput(amountCtrl.text);
              if (title.isEmpty || amount <= 0) return;

              await FirebaseFirestore.instance
                  .collection('stores')
                  .doc(widget.ownerId)
                  .collection('expenses')
                  .add({
                'title': title,
                'amount': amount,
                'createdAt': Timestamp.fromDate(DateTime.now()),
              });
              OwnerNotificationService.logStoreActivity(
                ownerId: widget.ownerId,
                type: 'cashbook_add',
                title: 'Catat Pengeluaran: $title',
                body: 'Owner mencatat pengeluaran sebesar ${formatRupiah(amount)}.',
                actorName: 'Owner',
                sendPush: false,
              );
              if (c.mounted) Navigator.pop(c);
            },
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final storeRef = FirebaseFirestore.instance.collection('stores').doc(widget.ownerId);

    return StreamBuilder<QuerySnapshot>(
      stream: storeRef.collection('transactions').orderBy('createdAt', descending: true).snapshots(),
      builder: (context, txSnap) {
        return StreamBuilder<QuerySnapshot>(
          stream: storeRef.collection('expenses').orderBy('createdAt', descending: true).snapshots(),
          builder: (context, expSnap) {
            final txDocs = (txSnap.data?.docs ?? []).where((doc) {
              final d = doc.data() as Map<String, dynamic>;
              final ts = d['createdAt'] as Timestamp?;
              if (ts == null) return false;
              return _inPeriod(ts.toDate());
            }).toList();

            final expDocs = (expSnap.data?.docs ?? []).where((doc) {
              final d = doc.data() as Map<String, dynamic>;
              final ts = d['createdAt'] as Timestamp?;
              if (ts == null) return false;
              return _inPeriod(ts.toDate());
            }).toList();

            double totalOmzet = 0;
            double totalModal = 0;
            double totalMargin = 0;

            for (final doc in txDocs) {
              final d = doc.data() as Map<String, dynamic>;
              final total = (d['total'] ?? 0).toDouble();
              final cost = (d['totalCost'] ?? 0).toDouble();
              final profit = d['totalProfit'] != null ? (d['totalProfit'] as num).toDouble() : (total - cost);
              totalOmzet += total;
              totalModal += cost;
              totalMargin += profit;
            }

            double totalPengeluaran = 0;
            for (final doc in expDocs) {
              final d = doc.data() as Map<String, dynamic>;
              totalPengeluaran += (d['amount'] ?? 0).toDouble();
            }

            final labaBersih = totalMargin - totalPengeluaran;
            final marginPercent = totalOmzet > 0 ? (totalMargin / totalOmzet * 100) : 0.0;

            return SingleChildScrollView(
              padding: const EdgeInsets.all(16.0),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1000),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Filter periode + Tombol Catat Pengeluaran
                      Row(
                        children: [
                          Expanded(
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  _chip('Hari Ini', _CashbookPeriod.today),
                                  const SizedBox(width: 8),
                                  _chip('Kemarin', _CashbookPeriod.yesterday),
                                  const SizedBox(width: 8),
                                  _chip('7 Hari', _CashbookPeriod.last7Days),
                                  const SizedBox(width: 8),
                                  _chip('Bulan Ini', _CashbookPeriod.thisMonth),
                                  const SizedBox(width: 8),
                                  _chip('Semua', _CashbookPeriod.all),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFFEF4444),
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            icon: const Icon(Icons.remove_circle_outline_rounded, size: 18),
                            label: const Text('Pengeluaran'),
                            onPressed: _showAddExpenseDialog,
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Kartu Laporan Laba Rugi Utama
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(22),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Row(
                                    children: [
                                      Icon(Icons.account_balance_wallet_rounded, color: Color(0xFF4F46E5)),
                                      SizedBox(width: 10),
                                      Text('Ringkasan Buku Kas & Laba Rugi', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                                    ],
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF10B981).withOpacity(0.12),
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Text(
                                      'Margin ${marginPercent.toStringAsFixed(1)}%',
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF059669)),
                                    ),
                                  ),
                                ],
                              ),
                              const Divider(height: 28),
                              _pnlRow('Total Omzet Penjualan (${txDocs.length} transaksi)', formatRupiah(totalOmzet), const Color(0xFF4F46E5), bold: true),
                              const SizedBox(height: 10),
                              _pnlRow('Total Modal Barang (HPP)', '- ${formatRupiah(totalModal)}', Colors.grey.shade600),
                              const Divider(height: 24),
                              _pnlRow('Laba Kotor (Margin Penjualan)', formatRupiah(totalMargin), const Color(0xFF059669), bold: true),
                              const SizedBox(height: 10),
                              _pnlRow('Pengeluaran Operasional (${expDocs.length} catatan)', '- ${formatRupiah(totalPengeluaran)}', const Color(0xFFEF4444)),
                              const Divider(height: 24, thickness: 1.5),
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: labaBersih >= 0
                                      ? const Color(0xFF10B981).withOpacity(0.1)
                                      : const Color(0xFFEF4444).withOpacity(0.1),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text('LABA BERSIH', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                                    Text(
                                      formatRupiah(labaBersih),
                                      style: TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.w900,
                                        color: labaBersih >= 0 ? const Color(0xFF059669) : const Color(0xFFEF4444),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Daftar Pengeluaran Operasional
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Catatan Pengeluaran Operasional', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                              const Divider(),
                              if (expDocs.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 22),
                                  child: Center(
                                    child: Text(
                                      'Belum ada pengeluaran dicatat pada periode ini.',
                                      style: TextStyle(color: Colors.grey.shade500),
                                    ),
                                  ),
                                )
                              else
                                ListView.separated(
                                  shrinkWrap: true,
                                  physics: const NeverScrollableScrollPhysics(),
                                  itemCount: expDocs.length,
                                  separatorBuilder: (_, __) => const Divider(height: 1),
                                  itemBuilder: (context, i) {
                                    final d = expDocs[i].data() as Map<String, dynamic>;
                                    final amount = (d['amount'] ?? 0) as num;
                                    final ts = d['createdAt'] as Timestamp?;
                                    return ListTile(
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                      leading: CircleAvatar(
                                        radius: 16,
                                        backgroundColor: const Color(0xFFEF4444).withOpacity(0.12),
                                        child: const Icon(Icons.money_off_rounded, color: Color(0xFFEF4444), size: 16),
                                      ),
                                      title: Text(d['title'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold)),
                                      subtitle: Text(formatWaktu(ts), style: TextStyle(fontSize: 12, color: Colors.grey.shade500)),
                                      trailing: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            '- ${formatRupiah(amount)}',
                                            style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFEF4444)),
                                          ),
                                          IconButton(
                                            icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.grey),
                                            onPressed: () async {
                                              final expTitle = (d['title'] ?? 'Pengeluaran').toString();
                                              await expDocs[i].reference.delete();
                                              OwnerNotificationService.logStoreActivity(
                                                ownerId: widget.ownerId,
                                                type: 'cashbook_delete',
                                                title: 'Hapus Pengeluaran: $expTitle',
                                                body: 'Owner menghapus catatan pengeluaran sebesar ${formatRupiah(amount)}.',
                                                actorName: 'Owner',
                                                sendPush: false,
                                              );
                                            },
                                          ),
                                        ],
                                      ),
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
          },
        );
      },
    );
  }

  Widget _chip(String label, _CashbookPeriod value) {
    return ChoiceChip(
      label: Text(label),
      selected: _period == value,
      onSelected: (_) => setState(() => _period = value),
    );
  }

  Widget _pnlRow(String label, String value, Color color, {bool bold = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            label,
            style: TextStyle(fontSize: 14, fontWeight: bold ? FontWeight.bold : FontWeight.w500),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: bold ? 16 : 14,
            fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }
}
