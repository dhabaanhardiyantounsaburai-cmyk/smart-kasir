import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils.dart';

class ProductManagementView extends StatefulWidget {
  final String ownerId;
  const ProductManagementView({Key? key, required this.ownerId}) : super(key: key);

  @override
  State<ProductManagementView> createState() => _ProductManagementViewState();
}

class _ProductManagementViewState extends State<ProductManagementView> {
  String _searchQuery = '';

  static const List<String> _units = [
    'Pcs',
    'Kg',
    'Liter',
    'Bungkus',
    'Botol',
    'Sachet',
    'Pak',
    'Dus',
  ];

  void _showAddOrEditDialog([DocumentSnapshot? doc]) {
    final d = doc?.data() as Map<String, dynamic>?;

    final nameCtrl = TextEditingController(text: d?['name'] ?? '');
    final costPriceCtrl = TextEditingController(
      text: d != null && (d['costPrice'] ?? 0) > 0 ? (d['costPrice'] as num).round().toString() : '',
    );
    final sellPriceCtrl = TextEditingController(
      text: d != null ? (d['price'] ?? 0).round().toString() : '',
    );
    final stockCtrl = TextEditingController(
      text: d != null ? formatQty((d['stock'] ?? 0) as num) : '',
    );

    // Pemecah satuan (Dus / Grosir)
    final packBuyPriceCtrl = TextEditingController(
      text: d != null && (d['packBuyPrice'] ?? 0) > 0 ? (d['packBuyPrice'] as num).round().toString() : '',
    );
    final packQtyCtrl = TextEditingController(
      text: d != null && (d['packQty'] ?? 0) > 0 ? (d['packQty'] as num).toInt().toString() : '',
    );
    final packSellPriceCtrl = TextEditingController(
      text: d != null && (d['packSellPrice'] ?? 0) > 0 ? (d['packSellPrice'] as num).round().toString() : '',
    );

    String selectedUnit = (d?['unit'] ?? 'Pcs').toString();
    if (!_units.contains(selectedUnit)) selectedUnit = 'Pcs';

    bool usePackCalculator = (d?['packQty'] ?? 0) > 0;

    showDialog(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (context, setDialogState) {
          final parsedCost = double.tryParse(costPriceCtrl.text.replaceAll('.', '').trim()) ?? 0;
          final parsedSell = double.tryParse(sellPriceCtrl.text.replaceAll('.', '').trim()) ?? 0;
          final margin = parsedSell - parsedCost;
          final isCurah = isFractionalUnit(selectedUnit);

          void recalcFromPack() {
            final pBuy = double.tryParse(packBuyPriceCtrl.text.replaceAll('.', '').trim()) ?? 0;
            final pQty = int.tryParse(packQtyCtrl.text.trim()) ?? 0;
            if (pBuy > 0 && pQty > 0) {
              final unitCost = (pBuy / pQty).round();
              costPriceCtrl.text = unitCost.toString();
              if (doc == null && stockCtrl.text.trim().isEmpty) {
                stockCtrl.text = pQty.toString();
              }
            }
            setDialogState(() {});
          }

          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Text(doc == null ? 'Input Barang Baru' : 'Ubah Barang / Harga / Stok'),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Nama Barang',
                        hintText: 'Contoh: Gula Pasir / Chiki Balls',
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: selectedUnit,
                      decoration: const InputDecoration(labelText: 'Satuan Jual Dasar'),
                      items: _units
                          .map((u) => DropdownMenuItem(
                                value: u,
                                child: Text(
                                  isFractionalUnit(u) ? '$u (Bisa diecer: 1 ons, 1/4, 1/2)' : u,
                                ),
                              ))
                          .toList(),
                      onChanged: (v) => setDialogState(() => selectedUnit = v!),
                    ),
                    if (isCurah) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.blue.withOpacity(0.08),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.scale_rounded, size: 18, color: Colors.blue),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Produk curah ($selectedUnit): Kasir otomatis bisa melayani pembelian eceran (1 ons, 1/4, 1/2, atau bebas).',
                                style: const TextStyle(fontSize: 11, color: Colors.blue),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),

                    // Pemecah Satuan / Beli Dus
                    if (!isCurah) ...[
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: const Text('Beli per Dus / Pak? (Pemecah Satuan)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        subtitle: const Text('Otomatis hitung modal per pcs dari harga 1 dus', style: TextStyle(fontSize: 11)),
                        value: usePackCalculator,
                        onChanged: (v) => setDialogState(() => usePackCalculator = v),
                      ),
                      if (usePackCalculator) ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF4F46E5).withOpacity(0.06),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFF4F46E5).withOpacity(0.2)),
                          ),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: packBuyPriceCtrl,
                                      keyboardType: TextInputType.number,
                                      decoration: const InputDecoration(
                                        labelText: 'Harga Beli 1 Dus',
                                        hintText: '100000',
                                        isDense: true,
                                      ),
                                      onChanged: (_) => recalcFromPack(),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  SizedBox(
                                    width: 100,
                                    child: TextField(
                                      controller: packQtyCtrl,
                                      keyboardType: TextInputType.number,
                                      decoration: InputDecoration(
                                        labelText: 'Isi ($selectedUnit)',
                                        hintText: '24',
                                        isDense: true,
                                      ),
                                      onChanged: (_) => recalcFromPack(),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              TextField(
                                controller: packSellPriceCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Harga Jual 1 Dus (Opsional - Grosir)',
                                  hintText: 'Kosongkan jika hanya jual eceran',
                                  isDense: true,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],

                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: costPriceCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: 'Harga Beli / $selectedUnit',
                              hintText: 'Modal',
                            ),
                            onChanged: (_) => setDialogState(() {}),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: sellPriceCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: 'Harga Jual / $selectedUnit',
                              hintText: 'Jual',
                            ),
                            onChanged: (_) => setDialogState(() {}),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (parsedSell > 0)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: margin >= 0
                              ? const Color(0xFF10B981).withOpacity(0.1)
                              : Colors.red.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          margin >= 0
                              ? 'Estimasi Margin / Laba: +${formatRupiah(margin)} per $selectedUnit'
                              : 'Peringatan Rugi: ${formatRupiah(margin)} per $selectedUnit',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: margin >= 0 ? const Color(0xFF059669) : Colors.red,
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: stockCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Stok Tersedia ($selectedUnit)',
                        hintText: isCurah ? 'Contoh: 10 atau 12.5' : 'Contoh: 24',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () async {
                  final name = nameCtrl.text.trim();
                  final costPrice = double.tryParse(costPriceCtrl.text.replaceAll('.', '').trim()) ?? 0;
                  final price = double.tryParse(sellPriceCtrl.text.replaceAll('.', '').trim()) ?? 0;
                  final stock = double.tryParse(stockCtrl.text.replaceAll(',', '.').trim()) ?? 0;
                  final packBuyPrice = usePackCalculator
                      ? (double.tryParse(packBuyPriceCtrl.text.replaceAll('.', '').trim()) ?? 0)
                      : 0;
                  final packQty = usePackCalculator
                      ? (int.tryParse(packQtyCtrl.text.trim()) ?? 0)
                      : 0;
                  final packSellPrice = usePackCalculator
                      ? (double.tryParse(packSellPriceCtrl.text.replaceAll('.', '').trim()) ?? 0)
                      : 0;

                  if (name.isEmpty) return;

                  final payload = {
                    'name': name,
                    'unit': selectedUnit,
                    'costPrice': costPrice,
                    'price': price,
                    'stock': stock,
                    'packBuyPrice': packBuyPrice,
                    'packQty': packQty,
                    'packSellPrice': packSellPrice,
                    'updatedAt': FieldValue.serverTimestamp(),
                  };

                  if (doc == null) {
                    await FirebaseFirestore.instance
                        .collection('stores')
                        .doc(widget.ownerId)
                        .collection('products')
                        .add(payload);
                  } else {
                    await doc.reference.update(payload);
                  }
                  if (c.mounted) Navigator.pop(c);
                },
                child: const Text('Simpan Barang'),
              ),
            ],
          );
        },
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
      padding: const EdgeInsets.all(16.0),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      decoration: const InputDecoration(
                        hintText: 'Cari nama barang...',
                        prefixIcon: Icon(Icons.search_rounded),
                        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      ),
                      onChanged: (v) => setState(() => _searchQuery = v.toLowerCase()),
                    ),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF4F46E5),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Tambah', style: TextStyle(fontWeight: FontWeight.bold)),
                    onPressed: () => _showAddOrEditDialog(),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Expanded(
                child: StreamBuilder<QuerySnapshot>(
                  stream: prodRef,
                  builder: (context, snap) {
                    if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                    var docs = snap.data!.docs;
                    if (_searchQuery.isNotEmpty) {
                      docs = docs
                          .where((d) => (d['name'] ?? '').toString().toLowerCase().contains(_searchQuery))
                          .toList();
                    }

                    if (docs.isEmpty) {
                      return const Center(child: Text('Belum ada barang / barang tidak ditemukan.'));
                    }

                    return ListView.separated(
                      itemCount: docs.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, i) {
                        final d = docs[i].data() as Map<String, dynamic>;
                        final stock = (d['stock'] ?? 0) as num;
                        final price = (d['price'] ?? 0) as num;
                        final costPrice = (d['costPrice'] ?? 0) as num;
                        final unit = (d['unit'] ?? 'Pcs').toString();
                        final packSellPrice = (d['packSellPrice'] ?? 0) as num;
                        final packQty = (d['packQty'] ?? 0) as num;
                        final margin = price - costPrice;

                        return ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                          title: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  d['name'] ?? '',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                decoration: BoxDecoration(
                                  color: Colors.indigo.withOpacity(0.1),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(unit, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF4F46E5))),
                              ),
                            ],
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 2),
                              Text(
                                'Jual: ${formatRupiah(price)}/$unit  •  Modal: ${formatRupiah(costPrice)}  •  Laba: ${formatRupiah(margin)}',
                                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                              ),
                              Text(
                                'Stok: ${formatQty(stock)} $unit${packSellPrice > 0 && packQty > 0 ? '  •  1 Dus ($packQty $unit): ${formatRupiah(packSellPrice)}' : ''}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: stock <= 5 ? Colors.red : const Color(0xFF059669),
                                ),
                              ),
                            ],
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.edit_rounded, size: 20, color: Color(0xFF4F46E5)),
                                tooltip: 'Ubah Barang',
                                onPressed: () => _showAddOrEditDialog(docs[i]),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline_rounded, size: 20, color: Colors.redAccent),
                                tooltip: 'Hapus',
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
        ),
      ),
    );
  }
}
