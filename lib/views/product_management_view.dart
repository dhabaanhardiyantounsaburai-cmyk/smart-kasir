import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils.dart';

class ProductManagementView extends StatefulWidget {
  final String ownerId;
  const ProductManagementView({Key? key, required this.ownerId}) : super(key: key);

  @override
  State<ProductManagementView> createState() => _ProductManagementViewState();
}

enum _ProductMode { regular, packAndRetail, bulk }

class _ProductManagementViewState extends State<ProductManagementView> {
  String _searchQuery = '';

  static const List<String> _regularUnits = ['Pcs', 'Bungkus', 'Botol', 'Sachet', 'Kaleng', 'Cup'];
  static const List<String> _packUnits = ['Pak', 'Dus', 'Karton', 'Renceng', 'Bal', 'Slop', 'Lusin'];
  static const List<String> _bulkUnits = ['Kg', 'Liter'];

  void _showAddOrEditDialog([DocumentSnapshot? doc]) {
    final d = doc?.data() as Map<String, dynamic>?;

    final existingUnit = (d?['unit'] ?? 'Pcs').toString();
    final existingPackUnit = (d?['packUnit'] ?? '').toString();
    final existingPackQty = ((d?['packQty'] ?? 0) as num).toInt();

    // Tentukan mode awal saat edit
    _ProductMode mode = _ProductMode.regular;
    if (isFractionalUnit(existingUnit)) {
      mode = _ProductMode.bulk;
    } else if (existingPackQty > 1) {
      mode = _ProductMode.packAndRetail;
    }

    String retailUnit = _regularUnits.contains(existingUnit) ? existingUnit : 'Pcs';
    String packUnit = _packUnits.contains(existingPackUnit) ? existingPackUnit : 'Pak';
    String bulkUnit = _bulkUnits.contains(existingUnit) ? existingUnit : 'Kg';

    final nameCtrl = TextEditingController(text: d?['name'] ?? '');

    // Mode regular & bulk controllers
    final costPriceCtrl = TextEditingController(
      text: d != null && (d['costPrice'] ?? 0) > 0 ? formatRibuan(d['costPrice'] as num) : '',
    );
    final sellPriceCtrl = TextEditingController(
      text: d != null && (d['price'] ?? 0) > 0 ? formatRibuan(d['price'] as num) : '',
    );
    final stockCtrl = TextEditingController(
      text: d != null ? formatQty((d['stock'] ?? 0) as num) : '',
    );

    // Mode Grosir + Ecer controllers
    final packQtyCtrl = TextEditingController(
      text: existingPackQty > 1 ? existingPackQty.toString() : '10',
    );
    final packBuyCtrl = TextEditingController(
      text: d != null && (d['packBuyPrice'] ?? 0) > 0 ? formatRibuan(d['packBuyPrice'] as num) : '',
    );
    final packSellCtrl = TextEditingController(
      text: d != null && (d['packSellPrice'] ?? 0) > 0 ? formatRibuan(d['packSellPrice'] as num) : '',
    );

    final totalStockInt = d != null ? ((d['stock'] ?? 0) as num).round() : 0;
    final initialPacks = (existingPackQty > 1) ? (totalStockInt ~/ existingPackQty) : 0;
    final initialRemPcs = (existingPackQty > 1) ? (totalStockInt % existingPackQty) : 0;

    final stockPackCtrl = TextEditingController(
      text: d != null && existingPackQty > 1 ? initialPacks.toString() : '',
    );
    final stockRemPcsCtrl = TextEditingController(
      text: d != null && existingPackQty > 1 ? initialRemPcs.toString() : '0',
    );

    final rupiahFormatter = [ThousandsSeparatorInputFormatter()];

    showDialog(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (context, setDialogState) {
          final pQty = int.tryParse(packQtyCtrl.text.trim()) ?? 0;
          final pBuy = parseRupiahInput(packBuyCtrl.text);
          final pSell = parseRupiahInput(packSellCtrl.text);
          final retailSell = parseRupiahInput(sellPriceCtrl.text);
          final retailCost = mode == _ProductMode.packAndRetail
              ? (pQty > 0 ? (pBuy / pQty) : 0.0)
              : parseRupiahInput(costPriceCtrl.text);

          final retailMargin = retailSell - retailCost;
          final packMargin = pSell - pBuy;

          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Text(
              doc == null ? 'Input Barang Baru' : 'Ubah Data Barang',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Nama Produk',
                        hintText: 'Contoh: Chokolatos / Gula Pasir',
                      ),
                    ),
                    const SizedBox(height: 16),

                    const Text('Pilih Jenis Penjualan:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('Satuan Biasa'),
                          selected: mode == _ProductMode.regular,
                          onSelected: (_) => setDialogState(() => mode = _ProductMode.regular),
                        ),
                        ChoiceChip(
                          label: const Text('Grosir + Ecer (Pak/Dus)'),
                          selected: mode == _ProductMode.packAndRetail,
                          onSelected: (_) => setDialogState(() => mode = _ProductMode.packAndRetail),
                        ),
                        ChoiceChip(
                          label: const Text('Curah (Kg / Liter)'),
                          selected: mode == _ProductMode.bulk,
                          onSelected: (_) => setDialogState(() => mode = _ProductMode.bulk),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // ================================
                    // MODE A: GROSIR + ECER (PAK/DUS)
                    // ================================
                    if (mode == _ProductMode.packAndRetail) ...[
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              value: packUnit,
                              decoration: const InputDecoration(labelText: 'Satuan Grosir'),
                              items: _packUnits.map((u) => DropdownMenuItem(value: u, child: Text(u))).toList(),
                              onChanged: (v) => setDialogState(() => packUnit = v!),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              value: retailUnit,
                              decoration: const InputDecoration(labelText: 'Satuan Ecer'),
                              items: _regularUnits.map((u) => DropdownMenuItem(value: u, child: Text(u))).toList(),
                              onChanged: (v) => setDialogState(() => retailUnit = v!),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: packBuyCtrl,
                              keyboardType: TextInputType.number,
                              inputFormatters: rupiahFormatter,
                              decoration: InputDecoration(
                                labelText: 'Harga Beli per $packUnit',
                                prefixText: 'Rp ',
                                hintText: '8.000',
                              ),
                              onChanged: (_) => setDialogState(() {}),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: packQtyCtrl,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: 'Isi ($retailUnit)',
                                hintText: '10',
                              ),
                              onChanged: (_) => setDialogState(() {}),
                            ),
                          ),
                        ],
                      ),
                      if (pBuy > 0 && pQty > 0) ...[
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.indigo.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            'Otomatis: 1 $packUnit = $pQty $retailUnit  •  Modal Ecer = ${formatRupiah(retailCost)} / $retailUnit',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF4F46E5)),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: sellPriceCtrl,
                              keyboardType: TextInputType.number,
                              inputFormatters: rupiahFormatter,
                              decoration: InputDecoration(
                                labelText: 'Harga Jual Ecer / $retailUnit',
                                prefixText: 'Rp ',
                                hintText: '1.000',
                              ),
                              onChanged: (_) => setDialogState(() {}),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: packSellCtrl,
                              keyboardType: TextInputType.number,
                              inputFormatters: rupiahFormatter,
                              decoration: InputDecoration(
                                labelText: 'Harga Jual / $packUnit',
                                prefixText: 'Rp ',
                                hintText: '9.000',
                              ),
                              onChanged: (_) => setDialogState(() {}),
                            ),
                          ),
                        ],
                      ),
                      if (retailSell > 0 || pSell > 0) ...[
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981).withOpacity(0.1),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            'Laba Ecer: ${formatRupiah(retailMargin)}/$retailUnit${pSell > 0 ? '  •  Laba Grosir: ${formatRupiah(packMargin)}/$packUnit' : ''}',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF059669)),
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      const Text('Stok Tersedia Saat Ini:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: stockPackCtrl,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: 'Jumlah $packUnit',
                                hintText: '10',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: stockRemPcsCtrl,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: '+ Eceran ($retailUnit)',
                                hintText: '0',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ]

                    // ================================
                    // MODE B: SATUAN BIASA / CURAH
                    // ================================
                    else ...[
                      DropdownButtonFormField<String>(
                        value: mode == _ProductMode.bulk ? bulkUnit : retailUnit,
                        decoration: const InputDecoration(labelText: 'Satuan'),
                        items: (mode == _ProductMode.bulk ? _bulkUnits : _regularUnits)
                            .map((u) => DropdownMenuItem(value: u, child: Text(u)))
                            .toList(),
                        onChanged: (v) => setDialogState(() {
                          if (mode == _ProductMode.bulk) {
                            bulkUnit = v!;
                          } else {
                            retailUnit = v!;
                          }
                        }),
                      ),
                      if (mode == _ProductMode.bulk) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.blue.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.scale_rounded, size: 18, color: Colors.blue),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Produk curah ($bulkUnit): di Kasir bisa langsung dibeli eceran 1 ons, 1/4, 1/2, atau bebas.',
                                  style: const TextStyle(fontSize: 12, color: Colors.blue),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: costPriceCtrl,
                              keyboardType: TextInputType.number,
                              inputFormatters: rupiahFormatter,
                              decoration: InputDecoration(
                                labelText: 'Harga Beli / ${mode == _ProductMode.bulk ? bulkUnit : retailUnit}',
                                prefixText: 'Rp ',
                              ),
                              onChanged: (_) => setDialogState(() {}),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: sellPriceCtrl,
                              keyboardType: TextInputType.number,
                              inputFormatters: rupiahFormatter,
                              decoration: InputDecoration(
                                labelText: 'Harga Jual / ${mode == _ProductMode.bulk ? bulkUnit : retailUnit}',
                                prefixText: 'Rp ',
                              ),
                              onChanged: (_) => setDialogState(() {}),
                            ),
                          ),
                        ],
                      ),
                      if (retailSell > 0) ...[
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: retailMargin >= 0
                                ? const Color(0xFF10B981).withOpacity(0.1)
                                : Colors.red.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            'Margin / Laba: ${formatRupiah(retailMargin)} per ${mode == _ProductMode.bulk ? bulkUnit : retailUnit}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: retailMargin >= 0 ? const Color(0xFF059669) : Colors.red,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      TextField(
                        controller: stockCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(
                          labelText: 'Stok Tersedia (${mode == _ProductMode.bulk ? bulkUnit : retailUnit})',
                          hintText: mode == _ProductMode.bulk ? 'Contoh: 50 atau 12.5' : 'Contoh: 20',
                        ),
                      ),
                    ],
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
                  if (name.isEmpty) return;

                  late Map<String, dynamic> payload;

                  if (mode == _ProductMode.packAndRetail) {
                    final qtyPerPack = int.tryParse(packQtyCtrl.text.trim()) ?? 1;
                    final buyPerPack = parseRupiahInput(packBuyCtrl.text);
                    final sellPerPack = parseRupiahInput(packSellCtrl.text);
                    final sellPerUnit = parseRupiahInput(sellPriceCtrl.text);
                    final costPerUnit = qtyPerPack > 0 ? (buyPerPack / qtyPerPack) : 0.0;
                    final packs = int.tryParse(stockPackCtrl.text.trim()) ?? 0;
                    final remPcs = int.tryParse(stockRemPcsCtrl.text.trim()) ?? 0;
                    final totalBaseStock = (packs * qtyPerPack) + remPcs;

                    payload = {
                      'name': name,
                      'unit': retailUnit,
                      'packUnit': packUnit,
                      'packQty': qtyPerPack,
                      'packBuyPrice': buyPerPack,
                      'packSellPrice': sellPerPack,
                      'costPrice': costPerUnit,
                      'price': sellPerUnit,
                      'stock': totalBaseStock.toDouble(),
                      'updatedAt': FieldValue.serverTimestamp(),
                    };
                  } else {
                    final activeUnit = mode == _ProductMode.bulk ? bulkUnit : retailUnit;
                    final costPrice = parseRupiahInput(costPriceCtrl.text);
                    final price = parseRupiahInput(sellPriceCtrl.text);
                    final stock = double.tryParse(stockCtrl.text.replaceAll(',', '.').trim()) ?? 0;

                    payload = {
                      'name': name,
                      'unit': activeUnit,
                      'packUnit': '',
                      'packQty': 0,
                      'packBuyPrice': 0,
                      'packSellPrice': 0,
                      'costPrice': costPrice,
                      'price': price,
                      'stock': stock,
                      'updatedAt': FieldValue.serverTimestamp(),
                    };
                  }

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
    final isDark = Theme.of(context).brightness == Brightness.dark;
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
          padding: const EdgeInsets.all(18.0),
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
                        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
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
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Tambah Barang', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                    onPressed: () => _showAddOrEditDialog(),
                  ),
                ],
              ),
              const SizedBox(height: 16),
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
                      return const Center(
                        child: Text('Belum ada barang / barang tidak ditemukan.', style: TextStyle(fontSize: 15)),
                      );
                    }

                    return SingleChildScrollView(
                      scrollDirection: Axis.vertical,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minWidth: MediaQuery.of(context).size.width > 900
                                ? MediaQuery.of(context).size.width - 170
                                : 760,
                          ),
                          child: DataTable(
                            headingRowColor: WidgetStateProperty.all(
                              isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                            ),
                            dataRowMinHeight: 62,
                            dataRowMaxHeight: 74,
                            columnSpacing: 22,
                            columns: const [
                              DataColumn(label: Text('NAMA BARANG', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13))),
                              DataColumn(label: Text('STOK TERSEDIA', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13))),
                              DataColumn(label: Text('HARGA BELI (MODAL)', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13))),
                              DataColumn(label: Text('HARGA JUAL', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13))),
                              DataColumn(label: Text('MARGIN / LABA', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13))),
                              DataColumn(label: Text('AKSI', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13))),
                            ],
                            rows: docs.map((doc) {
                              final d = doc.data() as Map<String, dynamic>;
                              final stock = (d['stock'] ?? 0) as num;
                              final price = (d['price'] ?? 0) as num;
                              final costPrice = (d['costPrice'] ?? 0) as num;
                              final unit = (d['unit'] ?? 'Pcs').toString();
                              final packUnit = (d['packUnit'] ?? '').toString();
                              final packQty = (d['packQty'] ?? 0) as num;
                              final packBuyPrice = (d['packBuyPrice'] ?? 0) as num;
                              final packSellPrice = (d['packSellPrice'] ?? 0) as num;
                              final hasPack = packUnit.isNotEmpty && packQty > 1;
                              final margin = price - costPrice;
                              final stockText = formatStockDisplay(
                                stock: stock,
                                unit: unit,
                                packUnit: packUnit,
                                packQty: packQty,
                              );
                              final isLow = stock <= 5;

                              return DataRow(
                                cells: [
                                  // 1. Nama Barang
                                  DataCell(
                                    Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          d['name'] ?? '',
                                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                        ),
                                        if (hasPack)
                                          Text(
                                            '1 $packUnit = ${packQty.toInt()} $unit',
                                            style: TextStyle(fontSize: 12, color: Colors.indigo.shade300, fontWeight: FontWeight.w600),
                                          )
                                        else if (isFractionalUnit(unit))
                                          Text(
                                            'Produk Curah ($unit)',
                                            style: const TextStyle(fontSize: 12, color: Colors.blue, fontWeight: FontWeight.w600),
                                          ),
                                      ],
                                    ),
                                  ),

                                  // 2. Stok Tersedia (Besar & Jelas)
                                  DataCell(
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: isLow
                                            ? const Color(0xFFEF4444).withOpacity(0.15)
                                            : const Color(0xFF10B981).withOpacity(0.15),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        stockText,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 14,
                                          color: isLow ? const Color(0xFFEF4444) : const Color(0xFF10B981),
                                        ),
                                      ),
                                    ),
                                  ),

                                  // 3. Harga Beli (Modal)
                                  DataCell(
                                    Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${formatRupiah(costPrice)} / $unit',
                                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                                        ),
                                        if (hasPack && packBuyPrice > 0)
                                          Text(
                                            '${formatRupiah(packBuyPrice)} / $packUnit',
                                            style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                                          ),
                                      ],
                                    ),
                                  ),

                                  // 4. Harga Jual
                                  DataCell(
                                    Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${formatRupiah(price)} / $unit',
                                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                                        ),
                                        if (hasPack && packSellPrice > 0)
                                          Text(
                                            '${formatRupiah(packSellPrice)} / $packUnit',
                                            style: const TextStyle(fontSize: 12, color: Color(0xFF0EA5E9), fontWeight: FontWeight.w600),
                                          ),
                                      ],
                                    ),
                                  ),

                                  // 5. Margin / Laba
                                  DataCell(
                                    Text(
                                      '+${formatRupiah(margin)} / $unit',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                        color: margin >= 0 ? const Color(0xFF10B981) : Colors.red,
                                      ),
                                    ),
                                  ),

                                  // 6. Aksi
                                  DataCell(
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton.filledTonal(
                                          icon: const Icon(Icons.edit_rounded, size: 18, color: Color(0xFF4F46E5)),
                                          tooltip: 'Edit Barang',
                                          onPressed: () => _showAddOrEditDialog(doc),
                                        ),
                                        const SizedBox(width: 6),
                                        IconButton.filledTonal(
                                          icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.redAccent),
                                          tooltip: 'Hapus Barang',
                                          onPressed: () => doc.reference.delete(),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              );
                            }).toList(),
                          ),
                        ),
                      ),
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
