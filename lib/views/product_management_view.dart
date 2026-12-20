import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils.dart';
import '../barcode_service.dart';
import '../owner_notif_service.dart';

class ProductManagementView extends StatefulWidget {
  final String ownerId;
  final String actorName;
  const ProductManagementView({Key? key, required this.ownerId, this.actorName = 'Owner'}) : super(key: key);

  @override
  State<ProductManagementView> createState() => _ProductManagementViewState();
}

enum _ProductMode { regular, packAndRetail, bulk, multiLevel, repack }

class _ProductManagementViewState extends State<ProductManagementView> {
  final _searchCtrl = TextEditingController();
  String _searchQuery = '';
  int _sortColumnIndex = 0;
  bool _sortAscending = true;

  static const List<String> _regularUnits = ['Pcs', 'Bungkus', 'Botol', 'Sachet', 'Kaleng', 'Cup'];
  static const List<String> _packUnits = ['Pak', 'Dus', 'Karton', 'Renceng', 'Bal', 'Slop', 'Lusin'];
  static const List<String> _bulkUnits = ['Kg', 'Liter'];

  void _showAddOrEditDialog([DocumentSnapshot? doc, String? initialBarcode]) {
    final d = doc?.data() as Map<String, dynamic>?;

    final existingUnit = (d?['unit'] ?? 'Pcs').toString();
    final existingPackUnit = (d?['packUnit'] ?? '').toString();
    final existingPackQty = ((d?['packQty'] ?? 0) as num).toInt();
    final existingProductMode = (d?['productMode'] ?? '').toString();

    // Tentukan mode awal saat edit
    _ProductMode mode = _ProductMode.regular;
    if (existingProductMode == 'multilevel') {
      mode = _ProductMode.multiLevel;
    } else if (existingProductMode == 'repack') {
      mode = _ProductMode.repack;
    } else if (isFractionalUnit(existingUnit)) {
      mode = _ProductMode.bulk;
    } else if (existingPackQty > 1) {
      mode = _ProductMode.packAndRetail;
    }

    String retailUnit = _regularUnits.contains(existingUnit) ? existingUnit : 'Pcs';
    String packUnit = _packUnits.contains(existingPackUnit) ? existingPackUnit : 'Pak';
    String bulkUnit = _bulkUnits.contains(existingUnit) ? existingUnit : 'Kg';

    final barcodeCtrl = TextEditingController(text: initialBarcode ?? (d?['barcode'] ?? '').toString());
    final nameCtrl = TextEditingController(text: d?['name'] ?? '');
    bool isLookingUp = false;
    String lookupStatus = '';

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

    // Mode Multi-Level Bertingkat (contoh: Batang -> Bungkus -> Pres -> Bal)
    final rawMulti = (d?['multiLevels'] as List<dynamic>? ?? []);
    final List<Map<String, TextEditingController>> multiRows = rawMulti.isNotEmpty
        ? rawMulti.map((e) {
            final m = Map<String, dynamic>.from(e as Map);
            return {
              'name': TextEditingController(text: (m['name'] ?? '').toString()),
              'qty': TextEditingController(text: ((m['qtyPerUnit'] ?? 1) as num).toInt().toString()),
              'cost': TextEditingController(text: (m['costPrice'] ?? 0) > 0 ? formatRibuan(m['costPrice'] as num) : ''),
              'price': TextEditingController(text: (m['price'] ?? 0) > 0 ? formatRibuan(m['price'] as num) : ''),
            };
          }).toList()
        : [
            {
              'name': TextEditingController(text: 'Batang'),
              'qty': TextEditingController(text: '1'),
              'cost': TextEditingController(),
              'price': TextEditingController(),
            },
            {
              'name': TextEditingController(text: 'Bungkus'),
              'qty': TextEditingController(text: '24'),
              'cost': TextEditingController(),
              'price': TextEditingController(),
            },
            {
              'name': TextEditingController(text: 'Pres'),
              'qty': TextEditingController(text: '240'),
              'cost': TextEditingController(),
              'price': TextEditingController(),
            },
            {
              'name': TextEditingController(text: 'Bal'),
              'qty': TextEditingController(text: '5760'),
              'cost': TextEditingController(),
              'price': TextEditingController(),
            },
          ];

    // Mode Pecahan Kemasan Manual / SMART Repack (contoh: Gula 10 Kg @ Rp 100.000 -> 1/2 Kg, 1/4 Kg, dst.)
    final rawRepack = (d?['repackVariants'] as List<dynamic>? ?? []);
    String repackBaseUnit = (d?['repackBaseUnit'] ?? 'Kg').toString();
    if (!['Kg', 'Liter', 'Pcs'].contains(repackBaseUnit)) repackBaseUnit = 'Kg';
    bool repackPriceIsTotal = true;
    final repackTotalQtyCtrl = TextEditingController(
      text: d != null && (d['repackTotalBuyQty'] ?? 0) > 0
          ? formatQty((d['repackTotalBuyQty'] as num))
          : '10',
    );
    final repackBuyPriceCtrl = TextEditingController(
      text: d != null && (d['repackTotalBuyPrice'] ?? 0) > 0
          ? formatRibuan(d['repackTotalBuyPrice'] as num)
          : '',
    );

    final List<Map<String, TextEditingController>> repackRows = rawRepack.isNotEmpty
        ? rawRepack.map((e) {
            final m = Map<String, dynamic>.from(e as Map);
            return {
              'size': TextEditingController(text: (m['name'] ?? '').toString()),
              'stock': TextEditingController(text: formatQty((m['stock'] ?? 0) as num)),
              'price': TextEditingController(text: (m['price'] ?? 0) > 0 ? formatRibuan(m['price'] as num) : ''),
            };
          }).toList()
        : [
            {
              'size': TextEditingController(text: '1/2 Kg'),
              'stock': TextEditingController(text: '4'),
              'price': TextEditingController(),
            },
          ];

    double parseRepackSize(String raw) {
      final s = raw.toLowerCase().trim().replaceAll(',', '.');
      if (s.isEmpty) return 0;
      // Cek pecahan seperti "1/2", "1/4", "3/4"
      final fracMatch = RegExp(r'(\d+(?:\.\d+)?)\s*/\s*(\d+(?:\.\d+)?)').firstMatch(s);
      if (fracMatch != null) {
        final numVal = double.tryParse(fracMatch.group(1)!) ?? 0;
        final denVal = double.tryParse(fracMatch.group(2)!) ?? 1;
        if (denVal > 0) return numVal / denVal;
      }
      final numMatch = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(s);
      if (numMatch == null) return 0;
      final val = double.tryParse(numMatch.group(1)!) ?? 0;
      if (s.contains('ons')) return val * 0.1;
      if (s.contains('gr') || s.contains('ml') || RegExp(r'\dg\b').hasMatch(s)) return val / 1000.0;
      return val;
    }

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

          Future<void> triggerBarcodeLookup(String code) async {
            final clean = code.trim();
            if (clean.isEmpty) return;
            setDialogState(() {
              isLookingUp = true;
              lookupStatus = 'Mencari nama produk di database...';
            });
            final foundName = await lookupProductByBarcode(clean);
            setDialogState(() {
              isLookingUp = false;
              if (foundName != null && foundName.isNotEmpty) {
                if (nameCtrl.text.trim().isEmpty) {
                  nameCtrl.text = foundName;
                }
                lookupStatus = '✅ Ketemu: $foundName';
              } else {
                lookupStatus = 'Belum ada di database — silakan ketik nama produk manual.';
              }
            });
          }

          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Text(
              doc == null ? 'Input Barang Baru' : 'Ubah / Lengkapi Data Barang',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Kolom Barcode + Tombol Scan Kamera
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: barcodeCtrl,
                            decoration: InputDecoration(
                              labelText: 'Kode Barcode (Opsional)',
                              hintText: 'Scan kamera / tembak scanner',
                              prefixIcon: const Icon(Icons.qr_code_scanner_rounded),
                              suffixIcon: isLookingUp
                                  ? const Padding(
                                      padding: EdgeInsets.all(12),
                                      child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                                    )
                                  : IconButton(
                                      icon: const Icon(Icons.search_rounded),
                                      tooltip: 'Cari Nama dari Barcode',
                                      onPressed: () => triggerBarcodeLookup(barcodeCtrl.text),
                                    ),
                            ),
                            onSubmitted: (val) => triggerBarcodeLookup(val),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0EA5E9),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          icon: const Icon(Icons.camera_alt_rounded, size: 18),
                          label: const Text('Scan', style: TextStyle(fontWeight: FontWeight.bold)),
                          onPressed: () async {
                            final scanned = await showCameraBarcodeScanner(context);
                            if (scanned != null && scanned.isNotEmpty) {
                              barcodeCtrl.text = scanned;
                              await triggerBarcodeLookup(scanned);
                            }
                          },
                        ),
                      ],
                    ),
                    if (lookupStatus.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        lookupStatus,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: lookupStatus.startsWith('✅') ? const Color(0xFF059669) : Colors.orange,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),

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
                          label: const Text('Grosir + Ecer'),
                          selected: mode == _ProductMode.packAndRetail,
                          onSelected: (_) => setDialogState(() => mode = _ProductMode.packAndRetail),
                        ),
                        ChoiceChip(
                          label: const Text('Curah (Kg / Liter)'),
                          selected: mode == _ProductMode.bulk,
                          onSelected: (_) => setDialogState(() => mode = _ProductMode.bulk),
                        ),
                        ChoiceChip(
                          label: const Text('Bertingkat (Bal/Pres/Bks/Btg)'),
                          selected: mode == _ProductMode.multiLevel,
                          onSelected: (_) => setDialogState(() => mode = _ProductMode.multiLevel),
                        ),
                        ChoiceChip(
                          label: const Text('Pecahan Manual (Repack)'),
                          selected: mode == _ProductMode.repack,
                          onSelected: (_) => setDialogState(() => mode = _ProductMode.repack),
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
                    // MODE C: BERTINGKAT (BAL -> PRES -> BUNGKUS -> BATANG)
                    // ================================
                    else if (mode == _ProductMode.multiLevel) ...[
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.indigo.withOpacity(0.08),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text(
                          'Contoh Rokok: Batang (Isi 1) → Bungkus (Isi 24) → Pres (Isi 240) → Bal (Isi 5.760). Di Kasir langsung muncul tombol pilihan tiap tingkatannya!',
                          style: TextStyle(fontSize: 11.5, color: Color(0xFF4F46E5), fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: stockCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: rupiahFormatter,
                        decoration: InputDecoration(
                          labelText: 'Total Stok (${multiRows.isNotEmpty && multiRows.first['name']!.text.trim().isNotEmpty ? multiRows.first['name']!.text.trim() : 'Satuan Terkecil'})',
                          hintText: 'Contoh: 5.760 (untuk 1 Bal)',
                        ),
                      ),
                      const SizedBox(height: 12),
                      for (int idx = 0; idx < multiRows.length; idx++) ...[
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            border: Border.all(color: Colors.grey.shade300),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    flex: 3,
                                    child: TextField(
                                      controller: multiRows[idx]['name'],
                                      decoration: InputDecoration(
                                        labelText: 'Tingkat ${idx + 1}',
                                        isDense: true,
                                      ),
                                      onChanged: (_) => setDialogState(() {}),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    flex: 2,
                                    child: TextField(
                                      controller: multiRows[idx]['qty'],
                                      keyboardType: TextInputType.number,
                                      decoration: const InputDecoration(
                                        labelText: 'Isi Dasar',
                                        isDense: true,
                                      ),
                                    ),
                                  ),
                                  if (multiRows.length > 2)
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.redAccent),
                                      onPressed: () => setDialogState(() => multiRows.removeAt(idx)),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: multiRows[idx]['cost'],
                                      keyboardType: TextInputType.number,
                                      inputFormatters: rupiahFormatter,
                                      decoration: const InputDecoration(
                                        labelText: 'Modal Rp',
                                        prefixText: 'Rp ',
                                        isDense: true,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: TextField(
                                      controller: multiRows[idx]['price'],
                                      keyboardType: TextInputType.number,
                                      inputFormatters: rupiahFormatter,
                                      decoration: const InputDecoration(
                                        labelText: 'Harga Jual Rp',
                                        prefixText: 'Rp ',
                                        isDense: true,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
                          label: const Text('Tambah Tingkatan Satuan'),
                          onPressed: () => setDialogState(() {
                            multiRows.add({
                              'name': TextEditingController(),
                              'qty': TextEditingController(text: '10'),
                              'cost': TextEditingController(),
                              'price': TextEditingController(),
                            });
                          }),
                        ),
                      ),
                    ]

                    // ================================
                    // MODE D: SMART PECAHAN KEMASAN / REPACK (CONTOH: GULA 10 KG -> 1/2 KG, 1/4 KG)
                    // ================================
                    else if (mode == _ProductMode.repack) ...[
                      Builder(
                        builder: (context) {
                          final buyQty = double.tryParse(repackTotalQtyCtrl.text.replaceAll(',', '.').trim()) ?? 0;
                          final buyPriceInput = parseRupiahInput(repackBuyPriceCtrl.text);
                          final costPerBaseUnit = repackPriceIsTotal
                              ? (buyQty > 0 ? buyPriceInput / buyQty : 0.0)
                              : buyPriceInput;
                          final totalBuyPrice = repackPriceIsTotal ? buyPriceInput : (buyPriceInput * buyQty);

                          double usedQty = 0;
                          for (final r in repackRows) {
                            final sz = parseRepackSize(r['size']!.text);
                            final st = parseRupiahInput(r['stock']!.text);
                            usedQty += sz * st;
                          }
                          final remainingQty = buyQty - usedQty;
                          final isExceeded = buyQty > 0 && usedQty > buyQty + 0.0001;

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // 1. Jumlah Beli + Satuan Dasar
                              Row(
                                children: [
                                  Expanded(
                                    flex: 3,
                                    child: TextField(
                                      controller: repackTotalQtyCtrl,
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      decoration: const InputDecoration(
                                        labelText: 'Jumlah Beli (Kulakan)',
                                        hintText: 'Contoh: 10',
                                      ),
                                      onChanged: (_) => setDialogState(() {}),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    flex: 2,
                                    child: DropdownButtonFormField<String>(
                                      value: repackBaseUnit,
                                      decoration: const InputDecoration(labelText: 'Satuan'),
                                      items: const [
                                        DropdownMenuItem(value: 'Kg', child: Text('Kg')),
                                        DropdownMenuItem(value: 'Liter', child: Text('Liter')),
                                        DropdownMenuItem(value: 'Pcs', child: Text('Pcs')),
                                      ],
                                      onChanged: (v) => setDialogState(() => repackBaseUnit = v!),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),

                              // 2. Pilihan Harga Beli: Harga Total vs Harga per Kg/Liter
                              Row(
                                children: [
                                  Expanded(
                                    child: ChoiceChip(
                                      label: const Center(child: Text('Harga Total', style: TextStyle(fontSize: 12))),
                                      selected: repackPriceIsTotal,
                                      onSelected: (_) => setDialogState(() => repackPriceIsTotal = true),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: ChoiceChip(
                                      label: Center(child: Text('Harga per $repackBaseUnit', style: const TextStyle(fontSize: 12))),
                                      selected: !repackPriceIsTotal,
                                      onSelected: (_) => setDialogState(() => repackPriceIsTotal = false),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: repackBuyPriceCtrl,
                                keyboardType: TextInputType.number,
                                inputFormatters: rupiahFormatter,
                                decoration: InputDecoration(
                                  labelText: repackPriceIsTotal
                                      ? 'Harga Beli Total (untuk ${formatQty(buyQty)} $repackBaseUnit)'
                                      : 'Harga Beli per $repackBaseUnit',
                                  prefixText: 'Rp ',
                                ),
                                onChanged: (_) => setDialogState(() {}),
                              ),
                              if (costPerBaseUnit > 0) ...[
                                const SizedBox(height: 6),
                                Text(
                                  'Modal otomatis: ${formatRupiah(costPerBaseUnit)} / $repackBaseUnit (Total modal: ${formatRupiah(totalBuyPrice)})',
                                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF0891B2)),
                                ),
                              ],
                              const SizedBox(height: 12),

                              // 3. Daftar Pecahan Kemasan (Smart Auto-Modal)
                              const Text('Daftar Pecahan Kemasan:', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
                              const SizedBox(height: 8),
                              for (int idx = 0; idx < repackRows.length; idx++) ...[
                                Builder(
                                  builder: (_) {
                                    final sz = parseRepackSize(repackRows[idx]['size']!.text);
                                    final st = parseRupiahInput(repackRows[idx]['stock']!.text);
                                    final sell = parseRupiahInput(repackRows[idx]['price']!.text);
                                    final autoCost = sz * costPerBaseUnit;
                                    final margin = sell - autoCost;
                                    return Container(
                                      margin: const EdgeInsets.only(bottom: 8),
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        border: Border.all(color: Colors.grey.shade300),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                flex: 3,
                                                child: TextField(
                                                  controller: repackRows[idx]['size'],
                                                  decoration: InputDecoration(
                                                    labelText: 'Pecahan ${idx + 1}',
                                                    hintText: '1/2 Kg / 1/4 Kg',
                                                    isDense: true,
                                                  ),
                                                  onChanged: (_) => setDialogState(() {}),
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              Expanded(
                                                flex: 2,
                                                child: TextField(
                                                  controller: repackRows[idx]['stock'],
                                                  keyboardType: TextInputType.number,
                                                  inputFormatters: rupiahFormatter,
                                                  decoration: const InputDecoration(
                                                    labelText: 'Stok',
                                                    isDense: true,
                                                  ),
                                                  onChanged: (_) => setDialogState(() {}),
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              Expanded(
                                                flex: 3,
                                                child: TextField(
                                                  controller: repackRows[idx]['price'],
                                                  keyboardType: TextInputType.number,
                                                  inputFormatters: rupiahFormatter,
                                                  decoration: const InputDecoration(
                                                    labelText: 'Harga Jual',
                                                    prefixText: 'Rp ',
                                                    isDense: true,
                                                  ),
                                                  onChanged: (_) => setDialogState(() {}),
                                                ),
                                              ),
                                              if (repackRows.length > 1)
                                                IconButton(
                                                  icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.redAccent),
                                                  padding: EdgeInsets.zero,
                                                  constraints: const BoxConstraints(),
                                                  onPressed: () => setDialogState(() => repackRows.removeAt(idx)),
                                                ),
                                            ],
                                          ),
                                          if (sz > 0) ...[
                                            const SizedBox(height: 5),
                                            Text(
                                              'Terpakai: ${formatQty(sz * st)} $repackBaseUnit • Modal: ${formatRupiah(autoCost)}${sell > 0 ? ' • Laba: ${formatRupiah(margin)}' : ''}',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: (sell > 0 && margin < 0) ? Colors.red : Colors.grey.shade600,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    );
                                  },
                                ),
                              ],

                              Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton.icon(
                                  icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
                                  label: const Text('Tambah Pecahan (+)'),
                                  onPressed: () => setDialogState(() {
                                    repackRows.add({
                                      'size': TextEditingController(),
                                      'stock': TextEditingController(text: '1'),
                                      'price': TextEditingController(),
                                    });
                                  }),
                                ),
                              ),

                              // 4. SMART VALIDATION BANNER (MELEBIHI JUMLAH BELI!)
                              const SizedBox(height: 6),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: isExceeded
                                      ? Colors.red.withOpacity(0.12)
                                      : const Color(0xFF10B981).withOpacity(0.1),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: isExceeded
                                        ? Colors.red.withOpacity(0.5)
                                        : const Color(0xFF10B981).withOpacity(0.35),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      isExceeded ? Icons.warning_amber_rounded : Icons.check_circle_outline_rounded,
                                      size: 18,
                                      color: isExceeded ? Colors.red : const Color(0xFF059669),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        isExceeded
                                            ? '⚠️ Melebihi jumlah beli! Total pecahan ${formatQty(usedQty)} $repackBaseUnit > Jumlah beli ${formatQty(buyQty)} $repackBaseUnit.'
                                            : 'Total pecahan: ${formatQty(usedQty)} / ${formatQty(buyQty)} $repackBaseUnit (Sisa belum dipecah: ${formatQty(remainingQty.clamp(0, 999999))} $repackBaseUnit)',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.bold,
                                          color: isExceeded ? Colors.red : const Color(0xFF059669),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          );
                        },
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
                        keyboardType: mode == _ProductMode.bulk
                            ? const TextInputType.numberWithOptions(decimal: true)
                            : TextInputType.number,
                        inputFormatters: mode == _ProductMode.bulk ? null : rupiahFormatter,
                        decoration: InputDecoration(
                          labelText: 'Stok Tersedia (${mode == _ProductMode.bulk ? bulkUnit : retailUnit})',
                          hintText: mode == _ProductMode.bulk ? 'Contoh: 50 atau 12.5' : 'Contoh: 1.000',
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
                  final barcode = barcodeCtrl.text.trim();
                  if (name.isEmpty) return;

                  late Map<String, dynamic> payload;

                  if (mode == _ProductMode.multiLevel) {
                    final levels = multiRows
                        .map((r) => {
                              'name': r['name']!.text.trim(),
                              'qtyPerUnit': (int.tryParse(r['qty']!.text.trim()) ?? 1).clamp(1, 999999),
                              'costPrice': parseRupiahInput(r['cost']!.text),
                              'price': parseRupiahInput(r['price']!.text),
                            })
                        .where((m) => (m['name'] as String).isNotEmpty)
                        .toList();
                    if (levels.isEmpty) return;
                    levels.sort((a, b) => (a['qtyPerUnit'] as int).compareTo(b['qtyPerUnit'] as int));
                    final base = levels.first;
                    final totalStock = parseRupiahInput(stockCtrl.text);

                    payload = {
                      'name': name,
                      'barcode': barcode,
                      'pendingReview': false,
                      'productMode': 'multilevel',
                      'multiLevels': levels,
                      'repackVariants': [],
                      'unit': base['name'],
                      'packUnit': levels.length > 1 ? levels[1]['name'] : '',
                      'packQty': levels.length > 1 ? levels[1]['qtyPerUnit'] : 0,
                      'packBuyPrice': levels.length > 1 ? levels[1]['costPrice'] : 0,
                      'packSellPrice': levels.length > 1 ? levels[1]['price'] : 0,
                      'costPrice': base['costPrice'],
                      'price': base['price'],
                      'stock': totalStock,
                      'updatedAt': FieldValue.serverTimestamp(),
                    };
                  } else if (mode == _ProductMode.repack) {
                    final buyQty = double.tryParse(repackTotalQtyCtrl.text.replaceAll(',', '.').trim()) ?? 0;
                    final buyPriceInput = parseRupiahInput(repackBuyPriceCtrl.text);
                    final costPerBaseUnit = repackPriceIsTotal
                        ? (buyQty > 0 ? buyPriceInput / buyQty : 0.0)
                        : buyPriceInput;
                    final totalBuyPrice = repackPriceIsTotal ? buyPriceInput : (buyPriceInput * buyQty);

                    double usedQty = 0;
                    final List<Map<String, dynamic>> variants = [];
                    for (final r in repackRows) {
                      final rawSize = r['size']!.text.trim();
                      if (rawSize.isEmpty) continue;
                      final sz = parseRepackSize(rawSize);
                      final st = parseRupiahInput(r['stock']!.text);
                      final sell = parseRupiahInput(r['price']!.text);
                      usedQty += sz * st;
                      variants.add({
                        'name': rawSize,
                        'sizeValue': sz,
                        'stock': st,
                        'costPrice': sz * costPerBaseUnit,
                        'price': sell,
                      });
                    }
                    if (variants.isEmpty) return;

                    if (buyQty > 0 && usedQty > buyQty + 0.0001) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            '⚠️ Total pecahan (${formatQty(usedQty)} $repackBaseUnit) melebihi jumlah beli (${formatQty(buyQty)} $repackBaseUnit)!',
                          ),
                          backgroundColor: Colors.redAccent,
                        ),
                      );
                      return;
                    }

                    double totalPacks = 0;
                    for (final v in variants) {
                      totalPacks += (v['stock'] as double);
                    }

                    payload = {
                      'name': name,
                      'barcode': barcode,
                      'pendingReview': false,
                      'productMode': 'repack',
                      'repackBaseUnit': repackBaseUnit,
                      'repackTotalBuyQty': buyQty,
                      'repackTotalBuyPrice': totalBuyPrice,
                      'repackVariants': variants,
                      'multiLevels': [],
                      'unit': 'Kemasan',
                      'packUnit': '',
                      'packQty': 0,
                      'packBuyPrice': 0,
                      'packSellPrice': 0,
                      'costPrice': variants.first['costPrice'],
                      'price': variants.first['price'],
                      'stock': totalPacks,
                      'updatedAt': FieldValue.serverTimestamp(),
                    };
                  } else if (mode == _ProductMode.packAndRetail) {
                    final qtyPerPack = int.tryParse(packQtyCtrl.text.trim()) ?? 1;
                    final buyPerPack = parseRupiahInput(packBuyCtrl.text);
                    final sellPerPack = parseRupiahInput(packSellCtrl.text);
                    final sellPerUnit = parseRupiahInput(sellPriceCtrl.text);
                    final costPerUnit = qtyPerPack > 0 ? (buyPerPack / qtyPerPack) : 0.0;
                    final packs = parseRupiahInput(stockPackCtrl.text).toInt();
                    final remPcs = parseRupiahInput(stockRemPcsCtrl.text).toInt();
                    final totalBaseStock = (packs * qtyPerPack) + remPcs;

                    payload = {
                      'name': name,
                      'barcode': barcode,
                      'pendingReview': false,
                      'productMode': 'pack',
                      'multiLevels': [],
                      'repackVariants': [],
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
                    final stock = mode == _ProductMode.bulk
                        ? (double.tryParse(stockCtrl.text.replaceAll(',', '.').trim()) ?? 0)
                        : parseRupiahInput(stockCtrl.text);

                    payload = {
                      'name': name,
                      'barcode': barcode,
                      'pendingReview': false,
                      'productMode': mode == _ProductMode.bulk ? 'bulk' : 'regular',
                      'multiLevels': [],
                      'repackVariants': [],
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

                  // Offline-first: langsung simpan ke cache lokal & auto-sync saat online
                  final writeFuture = (doc == null)
                      ? FirebaseFirestore.instance
                          .collection('stores')
                          .doc(widget.ownerId)
                          .collection('products')
                          .doc()
                          .set(payload)
                      : doc.reference.update(payload);

                  try {
                    await writeFuture.timeout(const Duration(seconds: 2));
                  } catch (_) {}

                  if (barcode.isNotEmpty) {
                    saveToGlobalCatalog(barcode, name);
                  }
                  OwnerNotificationService.logStoreActivity(
                    ownerId: widget.ownerId,
                    type: doc == null ? 'product_add' : 'product_edit',
                    title: doc == null ? '📦 Barang Baru • $name' : '✏️ Perubahan Produk • $name',
                    body: doc == null
                        ? '${widget.actorName} menambahkan produk $name • Harga ${formatRupiah((payload['price'] ?? 0) as num)} • Stok ${formatQty((payload['stock'] ?? 0) as num)}'
                        : '${widget.actorName} mengubah data $name • Harga ${formatRupiah((payload['price'] ?? 0) as num)} • Stok ${formatQty((payload['stock'] ?? 0) as num)}',
                    actorName: widget.actorName,
                  );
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

  /// Dialog Tambah Stok (Restok / Kulakan) + pilihan harga sama atau berubah
  void _showRestockDialog(DocumentSnapshot doc) {
    final d = doc.data() as Map<String, dynamic>;
    final name = (d['name'] ?? '').toString();
    final unit = (d['unit'] ?? 'Pcs').toString();
    final packUnit = (d['packUnit'] ?? '').toString();
    final packQty = ((d['packQty'] ?? 0) as num).toInt();
    final hasPack = packUnit.isNotEmpty && packQty > 1;
    final currentStock = (d['stock'] ?? 0).toDouble();
    final curCost = (d['costPrice'] ?? 0).toDouble();
    final curSell = (d['price'] ?? 0).toDouble();
    final curPackBuy = (d['packBuyPrice'] ?? 0).toDouble();
    final curPackSell = (d['packSellPrice'] ?? 0).toDouble();
    final isCurah = isFractionalUnit(unit);

    final addPackCtrl = TextEditingController(text: hasPack ? '1' : '');
    final addUnitCtrl = TextEditingController(text: hasPack ? '0' : '1');

    bool priceChanged = false;
    final packBuyCtrl = TextEditingController(text: curPackBuy > 0 ? formatRibuan(curPackBuy) : '');
    final packSellCtrl = TextEditingController(text: curPackSell > 0 ? formatRibuan(curPackSell) : '');
    final costCtrl = TextEditingController(text: curCost > 0 ? formatRibuan(curCost) : '');
    final sellCtrl = TextEditingController(text: curSell > 0 ? formatRibuan(curSell) : '');
    final rupiahFormatter = [ThousandsSeparatorInputFormatter()];

    showDialog(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (context, setDialogState) {
          final addPacks = hasPack ? parseRupiahInput(addPackCtrl.text).toInt() : 0;
          final addUnits = isCurah
              ? (double.tryParse(addUnitCtrl.text.replaceAll(',', '.').trim()) ?? 0)
              : parseRupiahInput(addUnitCtrl.text);
          final addedBase = hasPack ? (addPacks * packQty + addUnits) : addUnits;
          final newTotalStock = currentStock + addedBase;

          final newPackBuy = parseRupiahInput(packBuyCtrl.text);
          final newPackSell = parseRupiahInput(packSellCtrl.text);
          final newSell = parseRupiahInput(sellCtrl.text);
          final newCost = hasPack
              ? (packQty > 0 ? newPackBuy / packQty : 0.0)
              : parseRupiahInput(costCtrl.text);

          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Row(
              children: [
                const Icon(Icons.add_box_rounded, color: Color(0xFF10B981)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Tambah Stok • $name',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 450,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.indigo.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Stok Saat Ini:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                          Text(
                            formatStockDisplay(
                              stock: currentStock,
                              unit: unit,
                              packUnit: packUnit,
                              packQty: packQty,
                            ),
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Color(0xFF4F46E5)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    const Text('Jumlah Tambahan Stok (Kulakan):', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    const SizedBox(height: 8),
                    if (hasPack)
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: addPackCtrl,
                              keyboardType: TextInputType.number,
                              inputFormatters: rupiahFormatter,
                              decoration: InputDecoration(
                                labelText: 'Tambah $packUnit',
                                hintText: 'Contoh: 5',
                              ),
                              onChanged: (_) => setDialogState(() {}),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: addUnitCtrl,
                              keyboardType: TextInputType.number,
                              inputFormatters: rupiahFormatter,
                              decoration: InputDecoration(
                                labelText: '+ Tambah $unit',
                                hintText: '0',
                              ),
                              onChanged: (_) => setDialogState(() {}),
                            ),
                          ),
                        ],
                      )
                    else
                      TextField(
                        controller: addUnitCtrl,
                        keyboardType: isCurah
                            ? const TextInputType.numberWithOptions(decimal: true)
                            : TextInputType.number,
                        inputFormatters: isCurah ? null : rupiahFormatter,
                        decoration: InputDecoration(
                          labelText: 'Tambah Stok ($unit)',
                          hintText: isCurah ? 'Contoh: 10 atau 25.5' : 'Contoh: 1.000',
                        ),
                        onChanged: (_) => setDialogState(() {}),
                      ),

                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withOpacity(0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Stok Baru Menjadi:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF059669))),
                          Text(
                            formatStockDisplay(
                              stock: newTotalStock,
                              unit: unit,
                              packUnit: packUnit,
                              packQty: packQty,
                            ),
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: Color(0xFF059669)),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 18),
                    const Text('Apakah Harga Berubah?', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: ChoiceChip(
                            label: const Center(child: Text('Harga Sama')),
                            selected: !priceChanged,
                            onSelected: (_) => setDialogState(() => priceChanged = false),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ChoiceChip(
                            label: const Center(child: Text('Ada Perubahan Harga')),
                            selected: priceChanged,
                            onSelected: (_) => setDialogState(() => priceChanged = true),
                          ),
                        ),
                      ],
                    ),

                    if (priceChanged) ...[
                      const SizedBox(height: 14),
                      if (hasPack) ...[
                        TextField(
                          controller: packBuyCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: rupiahFormatter,
                          decoration: InputDecoration(
                            labelText: 'Harga Beli Baru / $packUnit',
                            prefixText: 'Rp ',
                          ),
                          onChanged: (_) => setDialogState(() {}),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: sellCtrl,
                                keyboardType: TextInputType.number,
                                inputFormatters: rupiahFormatter,
                                decoration: InputDecoration(
                                  labelText: 'Jual Ecer / $unit',
                                  prefixText: 'Rp ',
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
                                  labelText: 'Jual / $packUnit',
                                  prefixText: 'Rp ',
                                ),
                                onChanged: (_) => setDialogState(() {}),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Modal ecer baru: ${formatRupiah(newCost)}/$unit • Laba ecer: ${formatRupiah(newSell - newCost)}/$unit',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF059669)),
                        ),
                      ] else ...[
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: costCtrl,
                                keyboardType: TextInputType.number,
                                inputFormatters: rupiahFormatter,
                                decoration: InputDecoration(
                                  labelText: 'Harga Beli Baru / $unit',
                                  prefixText: 'Rp ',
                                ),
                                onChanged: (_) => setDialogState(() {}),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextField(
                                controller: sellCtrl,
                                keyboardType: TextInputType.number,
                                inputFormatters: rupiahFormatter,
                                decoration: InputDecoration(
                                  labelText: 'Harga Jual Baru / $unit',
                                  prefixText: 'Rp ',
                                ),
                                onChanged: (_) => setDialogState(() {}),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Laba baru: ${formatRupiah(newSell - newCost)} / $unit',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF059669)),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.check_rounded, size: 18),
                label: const Text('Simpan Restok'),
                onPressed: addedBase > 0
                    ? () async {
                        final updateData = <String, dynamic>{
                          'stock': newTotalStock,
                          'updatedAt': FieldValue.serverTimestamp(),
                        };

                        if (priceChanged) {
                          if (hasPack) {
                            updateData['packBuyPrice'] = newPackBuy;
                            updateData['packSellPrice'] = newPackSell;
                            updateData['costPrice'] = newCost;
                            updateData['price'] = newSell;
                          } else {
                            updateData['costPrice'] = newCost;
                            updateData['price'] = newSell;
                          }
                        }

                        try {
                          await doc.reference.update(updateData).timeout(const Duration(seconds: 2));
                        } catch (_) {}
                        OwnerNotificationService.logStoreActivity(
                          ownerId: widget.ownerId,
                          type: priceChanged ? 'product_price_stock' : 'product_stock',
                          title: priceChanged ? '📥 Tambah Stok & Harga • $name' : '📥 Tambah Stok • $name',
                          body: '${widget.actorName} menambahkan stok $name +${formatQty(addedBase)} $unit (Total: ${formatQty(newTotalStock)} $unit)${priceChanged ? ' • Harga baru: ${formatRupiah(newSell)}' : ''}',
                          actorName: widget.actorName,
                        );
                        if (c.mounted) Navigator.pop(c);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Stok $name berhasil ditambah!'),
                              backgroundColor: const Color(0xFF10B981),
                            ),
                          );
                        }
                      }
                    : null,
              ),
            ],
          );
        },
      ),
    );
  }

  /// Dialog Ubah Harga Cepat (tanpa mengubah stok)
  void _showChangePriceDialog(DocumentSnapshot doc) {
    final d = doc.data() as Map<String, dynamic>;
    final name = (d['name'] ?? '').toString();
    final unit = (d['unit'] ?? 'Pcs').toString();
    final packUnit = (d['packUnit'] ?? '').toString();
    final packQty = ((d['packQty'] ?? 0) as num).toInt();
    final hasPack = packUnit.isNotEmpty && packQty > 1;

    final packBuyCtrl = TextEditingController(
      text: (d['packBuyPrice'] ?? 0) > 0 ? formatRibuan(d['packBuyPrice'] as num) : '',
    );
    final packSellCtrl = TextEditingController(
      text: (d['packSellPrice'] ?? 0) > 0 ? formatRibuan(d['packSellPrice'] as num) : '',
    );
    final costCtrl = TextEditingController(
      text: (d['costPrice'] ?? 0) > 0 ? formatRibuan(d['costPrice'] as num) : '',
    );
    final sellCtrl = TextEditingController(
      text: (d['price'] ?? 0) > 0 ? formatRibuan(d['price'] as num) : '',
    );
    final rupiahFormatter = [ThousandsSeparatorInputFormatter()];

    showDialog(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (context, setDialogState) {
          final pBuy = parseRupiahInput(packBuyCtrl.text);
          final pSell = parseRupiahInput(packSellCtrl.text);
          final sell = parseRupiahInput(sellCtrl.text);
          final cost = hasPack ? (packQty > 0 ? pBuy / packQty : 0.0) : parseRupiahInput(costCtrl.text);
          final margin = sell - cost;

          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Row(
              children: [
                const Icon(Icons.sell_rounded, color: Color(0xFFF59E0B)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Ubah Harga • $name',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (hasPack) ...[
                    TextField(
                      controller: packBuyCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: rupiahFormatter,
                      decoration: InputDecoration(
                        labelText: 'Harga Beli / $packUnit (Isi $packQty $unit)',
                        prefixText: 'Rp ',
                      ),
                      onChanged: (_) => setDialogState(() {}),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: sellCtrl,
                            keyboardType: TextInputType.number,
                            inputFormatters: rupiahFormatter,
                            decoration: InputDecoration(
                              labelText: 'Harga Jual Ecer / $unit',
                              prefixText: 'Rp ',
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
                            ),
                            onChanged: (_) => setDialogState(() {}),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withOpacity(0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'Modal Ecer: ${formatRupiah(cost)}/$unit • Laba Ecer: ${formatRupiah(margin)}/$unit${pSell > 0 ? '\nLaba Grosir: ${formatRupiah(pSell - pBuy)}/$packUnit' : ''}',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF059669)),
                      ),
                    ),
                  ] else ...[
                    TextField(
                      controller: costCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: rupiahFormatter,
                      decoration: InputDecoration(
                        labelText: 'Harga Beli (Modal) / $unit',
                        prefixText: 'Rp ',
                      ),
                      onChanged: (_) => setDialogState(() {}),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: sellCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: rupiahFormatter,
                      decoration: InputDecoration(
                        labelText: 'Harga Jual / $unit',
                        prefixText: 'Rp ',
                      ),
                      onChanged: (_) => setDialogState(() {}),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: margin >= 0
                            ? const Color(0xFF10B981).withOpacity(0.1)
                            : Colors.red.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'Margin / Laba: ${formatRupiah(margin)} / $unit',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: margin >= 0 ? const Color(0xFF059669) : Colors.red,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFF59E0B),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () async {
                  final updateData = <String, dynamic>{
                    'costPrice': cost,
                    'price': sell,
                    'updatedAt': FieldValue.serverTimestamp(),
                  };
                  if (hasPack) {
                    updateData['packBuyPrice'] = pBuy;
                    updateData['packSellPrice'] = pSell;
                  }
                  try {
                    await doc.reference.update(updateData).timeout(const Duration(seconds: 2));
                  } catch (_) {}
                  OwnerNotificationService.logStoreActivity(
                    ownerId: widget.ownerId,
                    type: 'product_price',
                    title: '🏷️ Perubahan Harga • $name',
                    body: '${widget.actorName} mengubah harga $name menjadi ${formatRupiah(sell)}/$unit (Modal: ${formatRupiah(cost)})',
                    actorName: widget.actorName,
                  );
                  if (c.mounted) Navigator.pop(c);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Harga $name berhasil diperbarui!'),
                        backgroundColor: const Color(0xFF10B981),
                      ),
                    );
                  }
                },
                child: const Text('Simpan Harga', style: TextStyle(fontWeight: FontWeight.bold)),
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
                      controller: _searchCtrl,
                      decoration: InputDecoration(
                        hintText: 'Cari nama barang atau scan barcode...',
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
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      ),
                      onChanged: (v) => setState(() => _searchQuery = v.toLowerCase()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    padding: const EdgeInsets.all(14),
                    icon: const Icon(Icons.qr_code_scanner_rounded, color: Color(0xFF0EA5E9)),
                    tooltip: 'Scan Barcode Kamera',
                    onPressed: () async {
                      final scanned = await showCameraBarcodeScanner(context);
                      if (scanned != null && scanned.isNotEmpty) {
                        // Cek apakah barcode sudah ada di toko
                        final snap = await FirebaseFirestore.instance
                            .collection('stores')
                            .doc(widget.ownerId)
                            .collection('products')
                            .where('barcode', isEqualTo: scanned)
                            .limit(1)
                            .get();
                        if (snap.docs.isNotEmpty) {
                          _searchCtrl.text = scanned;
                          setState(() => _searchQuery = scanned.toLowerCase());
                        } else if (mounted) {
                          _showAddOrEditDialog(null, scanned);
                        }
                      }
                    },
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF4F46E5),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Tambah', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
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
                    final allDocs = snap.data!.docs;
                    final pendingDocs = allDocs.where((doc) {
                      final d = doc.data() as Map<String, dynamic>;
                      return d['pendingReview'] == true;
                    }).toList();

                    var docs = List<QueryDocumentSnapshot>.from(allDocs);
                    if (_searchQuery.isNotEmpty) {
                      docs = docs.where((doc) {
                        final d = doc.data() as Map<String, dynamic>;
                        final n = (d['name'] ?? '').toString().toLowerCase();
                        final b = (d['barcode'] ?? '').toString().toLowerCase();
                        return n.contains(_searchQuery) || b.contains(_searchQuery);
                      }).toList();
                    }

                    // Sortir berdasarkan kolom yang dipilih
                    docs.sort((a, b) {
                      final da = a.data() as Map<String, dynamic>;
                      final db = b.data() as Map<String, dynamic>;
                      int cmp = 0;
                      switch (_sortColumnIndex) {
                        case 0: // Nama Barang
                          cmp = (da['name'] ?? '').toString().toLowerCase().compareTo(
                                (db['name'] ?? '').toString().toLowerCase(),
                              );
                          break;
                        case 1: // Stok Tersedia
                          cmp = ((da['stock'] ?? 0) as num).compareTo((db['stock'] ?? 0) as num);
                          break;
                        case 2: // Harga Beli (Modal)
                          cmp = ((da['costPrice'] ?? 0) as num).compareTo((db['costPrice'] ?? 0) as num);
                          break;
                        case 3: // Harga Jual
                          cmp = ((da['price'] ?? 0) as num).compareTo((db['price'] ?? 0) as num);
                          break;
                        case 4: // Margin / Laba
                          final ma = ((da['price'] ?? 0) as num) - ((da['costPrice'] ?? 0) as num);
                          final mb = ((db['price'] ?? 0) as num) - ((db['costPrice'] ?? 0) as num);
                          cmp = ma.compareTo(mb);
                          break;
                        case 5: // Terakhir Update
                          final ta = (da['updatedAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0;
                          final tb = (db['updatedAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0;
                          cmp = ta.compareTo(tb);
                          break;
                      }
                      return _sortAscending ? cmp : -cmp;
                    });

                    Widget buildSortHeader(String title, int colIdx) {
                      final active = _sortColumnIndex == colIdx;
                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                              color: active ? const Color(0xFF4F46E5) : null,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            active
                                ? (_sortAscending ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded)
                                : Icons.unfold_more_rounded,
                            size: 16,
                            color: active ? const Color(0xFF4F46E5) : Colors.grey.shade500,
                          ),
                        ],
                      );
                    }

                    void handleSort(int colIdx, bool asc) {
                      setState(() {
                        if (_sortColumnIndex == colIdx) {
                          _sortAscending = !_sortAscending;
                        } else {
                          _sortColumnIndex = colIdx;
                          // Untuk angka (Stok, Harga, Laba, Update) defaultnya tertinggi/terbaru dulu
                          _sortAscending = colIdx == 0;
                        }
                      });
                    }

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Banner Peringatan Barang Menggantung dari Kasir
                        if (pendingDocs.isNotEmpty) ...[
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            margin: const EdgeInsets.only(bottom: 14),
                            decoration: BoxDecoration(
                              color: Colors.amber.withOpacity(0.14),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: Colors.amber.withOpacity(0.5)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Icon(Icons.warning_amber_rounded, color: Color(0xFFD97706), size: 22),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Ada ${pendingDocs.length} Barang Menggantung dari Kasir (Modal & Stok Belum Diisi)',
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFFD97706)),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: pendingDocs.map((pDoc) {
                                    final pd = pDoc.data() as Map<String, dynamic>;
                                    return ActionChip(
                                      avatar: const Icon(Icons.edit_note_rounded, size: 16, color: Color(0xFFD97706)),
                                      label: Text('Lengkapi: ${pd['name']}'),
                                      onPressed: () => _showAddOrEditDialog(pDoc),
                                    );
                                  }).toList(),
                                ),
                              ],
                            ),
                          ),
                        ],
                        Expanded(
                          child: docs.isEmpty
                              ? const Center(
                                  child: Text('Belum ada barang / barang tidak ditemukan.', style: TextStyle(fontSize: 15)),
                                )
                              : SingleChildScrollView(
                                  scrollDirection: Axis.vertical,
                                  child: SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: ConstrainedBox(
                                      constraints: BoxConstraints(
                                        minWidth: MediaQuery.of(context).size.width > 1000
                                            ? MediaQuery.of(context).size.width - 170
                                            : 960,
                                      ),
                                      child: DataTable(
                                        headingRowColor: WidgetStateProperty.all(
                                          isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                                        ),
                                        dataRowMinHeight: 68,
                                        dataRowMaxHeight: 80,
                                        columnSpacing: 20,
                                        columns: [
                                          DataColumn(label: buildSortHeader('NAMA BARANG', 0), onSort: handleSort),
                                          DataColumn(label: buildSortHeader('STOK TERSEDIA', 1), numeric: false, onSort: handleSort),
                                          DataColumn(label: buildSortHeader('HARGA BELI (MODAL)', 2), onSort: handleSort),
                                          DataColumn(label: buildSortHeader('HARGA JUAL', 3), onSort: handleSort),
                                          DataColumn(label: buildSortHeader('MARGIN / LABA', 4), onSort: handleSort),
                                          DataColumn(label: buildSortHeader('TERAKHIR UPDATE', 5), onSort: handleSort),
                                          const DataColumn(label: Text('AKSI', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13))),
                                        ],
                                        rows: docs.map((doc) {
                                          final d = doc.data() as Map<String, dynamic>;
                                          final stock = (d['stock'] ?? 0) as num;
                                          final price = (d['price'] ?? 0) as num;
                                          final costPrice = (d['costPrice'] ?? 0) as num;
                                          final unit = (d['unit'] ?? 'Pcs').toString();
                                          final barcode = (d['barcode'] ?? '').toString();
                                          final isPending = d['pendingReview'] == true;
                                          final packUnit = (d['packUnit'] ?? '').toString();
                                          final packQty = (d['packQty'] ?? 0) as num;
                                          final packBuyPrice = (d['packBuyPrice'] ?? 0) as num;
                                          final packSellPrice = (d['packSellPrice'] ?? 0) as num;
                                          final updatedAt = d['updatedAt'] as Timestamp?;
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
                                                    Row(
                                                      mainAxisSize: MainAxisSize.min,
                                                      children: [
                                                        Text(
                                                          d['name'] ?? '',
                                                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                                        ),
                                                        if (isPending) ...[
                                                          const SizedBox(width: 6),
                                                          Container(
                                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                            decoration: BoxDecoration(
                                                              color: Colors.amber.withOpacity(0.2),
                                                              borderRadius: BorderRadius.circular(6),
                                                            ),
                                                            child: const Text(
                                                              'MENGGANTUNG',
                                                              style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900, color: Color(0xFFD97706)),
                                                            ),
                                                          ),
                                                        ],
                                                      ],
                                                    ),
                                                    if (hasPack)
                                                      Text(
                                                        '1 $packUnit = ${packQty.toInt()} $unit${barcode.isNotEmpty ? ' • #$barcode' : ''}',
                                                        style: TextStyle(fontSize: 11, color: Colors.indigo.shade300, fontWeight: FontWeight.w600),
                                                      )
                                                    else if (isFractionalUnit(unit))
                                                      Text(
                                                        'Produk Curah ($unit)${barcode.isNotEmpty ? ' • #$barcode' : ''}',
                                                        style: const TextStyle(fontSize: 11, color: Colors.blue, fontWeight: FontWeight.w600),
                                                      )
                                                    else
                                                      Text(
                                                        'Satuan: $unit${barcode.isNotEmpty ? ' • #$barcode' : ''}',
                                                        style: TextStyle(fontSize: 11, color: Colors.grey.shade500, fontWeight: FontWeight.w500),
                                                      ),
                                                  ],
                                                ),
                                              ),

                                  // 2. Stok Tersedia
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

                                  // 6. Terakhir Update
                                  DataCell(
                                    updatedAt != null
                                        ? Column(
                                            mainAxisAlignment: MainAxisAlignment.center,
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                formatTanggalPendek(updatedAt.toDate()),
                                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                                              ),
                                              Text(
                                                formatJam(updatedAt.toDate()),
                                                style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                                              ),
                                            ],
                                          )
                                        : Text('-', style: TextStyle(color: Colors.grey.shade500)),
                                  ),

                                  // 7. Aksi (+ Stok, Ubah Harga, Edit, Hapus)
                                  DataCell(
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        ElevatedButton.icon(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: const Color(0xFF10B981),
                                            foregroundColor: Colors.white,
                                            elevation: 0,
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                            minimumSize: Size.zero,
                                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                          ),
                                          icon: const Icon(Icons.add_rounded, size: 16),
                                          label: const Text('Stok', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                          onPressed: () => _showRestockDialog(doc),
                                        ),
                                        const SizedBox(width: 6),
                                        IconButton.filledTonal(
                                          icon: const Icon(Icons.sell_rounded, size: 18, color: Color(0xFFF59E0B)),
                                          tooltip: 'Ubah Harga',
                                          onPressed: () => _showChangePriceDialog(doc),
                                        ),
                                        const SizedBox(width: 4),
                                        IconButton.filledTonal(
                                          icon: const Icon(Icons.edit_rounded, size: 18, color: Color(0xFF4F46E5)),
                                          tooltip: 'Edit Lengkap',
                                          onPressed: () => _showAddOrEditDialog(doc),
                                        ),
                                        const SizedBox(width: 4),
                                        IconButton.filledTonal(
                                          icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.redAccent),
                                          tooltip: 'Hapus Barang',
                                          onPressed: () async {
                                            final prodName = (d['name'] ?? 'Produk').toString();
                                            await doc.reference.delete();
                                            OwnerNotificationService.logStoreActivity(
                                              ownerId: widget.ownerId,
                                              type: 'product_delete',
                                              title: 'Hapus Barang: $prodName',
                                              body: '${widget.actorName} menghapus barang "$prodName" dari daftar produk.',
                                              actorName: widget.actorName,
                                              sendPush: widget.actorName.toLowerCase() != 'owner',
                                            );
                                          },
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
      ),
    );
  }
}

