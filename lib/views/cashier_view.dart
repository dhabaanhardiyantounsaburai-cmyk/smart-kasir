import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils.dart';
import '../barcode_service.dart';

class CashierView extends StatefulWidget {
  final String ownerId;
  final String storeName;
  final String storeAddress;
  final String storePhone;
  final String logoBase64;
  final String logoUrl;
  final String cashierName;

  const CashierView({
    Key? key,
    required this.ownerId,
    required this.storeName,
    this.storeAddress = '',
    this.storePhone = '',
    this.logoBase64 = '',
    this.logoUrl = '',
    required this.cashierName,
  }) : super(key: key);

  @override
  State<CashierView> createState() => _CashierViewState();
}

class _CashierItem {
  final String cartKey; // productId + mode (unit/pack)
  final String productId;
  final String name;
  final String unit;
  final double price;
  final double costPrice;
  double qty;
  final double stockPerQty; // 1 for unit, packQty for dus
  final double maxStock;

  _CashierItem({
    required this.cartKey,
    required this.productId,
    required this.name,
    required this.unit,
    required this.price,
    required this.costPrice,
    required this.qty,
    required this.stockPerQty,
    required this.maxStock,
  });

  double get subTotal => price * qty;
  double get totalCost => costPrice * qty;
  double get profit => subTotal - totalCost;
  double get stockToDeduct => qty * stockPerQty;
}

class _CashierViewState extends State<CashierView> {
  final List<_CashierItem> _cart = [];
  final _searchCtrl = TextEditingController();
  String _searchFilter = '';

  double _usedStockForProduct(String productId) {
    return _cart
        .where((e) => e.productId == productId)
        .fold(0.0, (sum, e) => sum + e.stockToDeduct);
  }

  void _addToCart({
    required String productId,
    required String name,
    required String unit,
    required double price,
    required double costPrice,
    required double qtyToAdd,
    required double stockPerQty,
    required double maxStock,
    String suffixKey = 'unit',
    bool allowNegativeStock = false,
  }) {
    final neededStock = qtyToAdd * stockPerQty;
    final alreadyUsed = _usedStockForProduct(productId);
    if (!allowNegativeStock && alreadyUsed + neededStock > maxStock + 0.0001) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Stok tidak mencukupi! Sisa stok: ${formatQty(maxStock)}')),
      );
      return;
    }

    final key = '${productId}_$suffixKey';
    final index = _cart.indexWhere((e) => e.cartKey == key);
    if (index >= 0) {
      setState(() => _cart[index].qty += qtyToAdd);
    } else {
      setState(() {
        _cart.add(_CashierItem(
          cartKey: key,
          productId: productId,
          name: name,
          unit: unit,
          price: price,
          costPrice: costPrice,
          qty: qtyToAdd,
          stockPerQty: stockPerQty,
          maxStock: allowNegativeStock ? 999999 : maxStock,
        ));
      });
    }
  }

  /// Tangani hasil scan barcode (dari Kamera HP maupun alat Scanner USB/Bluetooth)
  Future<void> _handleBarcodeScanned(String rawCode) async {
    final code = rawCode.trim();
    if (code.isEmpty) return;

    final snap = await FirebaseFirestore.instance
        .collection('stores')
        .doc(widget.ownerId)
        .collection('products')
        .where('barcode', isEqualTo: code)
        .limit(1)
        .get();

    if (snap.docs.isNotEmpty) {
      final doc = snap.docs.first;
      final d = doc.data();
      final name = (d['name'] ?? '').toString();
      final unit = (d['unit'] ?? 'Pcs').toString();
      final price = (d['price'] ?? 0).toDouble();
      final costPrice = (d['costPrice'] ?? 0).toDouble();
      final stock = (d['stock'] ?? 0).toDouble();
      final isPending = d['pendingReview'] == true;

      _searchCtrl.clear();
      setState(() => _searchFilter = '');

      if (isFractionalUnit(unit) && !isPending) {
        if (mounted) {
          _showFractionalPicker(
            productId: doc.id,
            name: name,
            unit: unit,
            price: price,
            costPrice: costPrice,
            maxStock: stock,
          );
        }
      } else {
        _addToCart(
          productId: doc.id,
          name: name,
          unit: unit,
          price: price,
          costPrice: costPrice,
          qtyToAdd: 1,
          stockPerQty: 1,
          maxStock: stock,
          allowNegativeStock: isPending,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('+1 $name (${formatRupiah(price)})'),
              duration: const Duration(seconds: 1),
              backgroundColor: const Color(0xFF10B981),
            ),
          );
        }
      }
      return;
    }

    // Jika barcode BELUM terdaftar di toko -> Mode Barang Menggantung (Quick-Sell)!
    if (mounted) {
      _searchCtrl.clear();
      setState(() => _searchFilter = '');
      _showPendingProductQuickSellDialog(code);
    }
  }

  /// Dialog Barang Menggantung: Kasir cukup isi Harga Jual, Modal & Stok dilengkapi Owner/Admin nanti
  void _showPendingProductQuickSellDialog(String barcode) {
    final nameCtrl = TextEditingController();
    final priceCtrl = TextEditingController();
    bool isSearchingCatalog = true;
    String statusNote = 'Mencari nama produk dari database barcode...';
    bool startedLookup = false;

    showDialog(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (context, setDialogState) {
          if (!startedLookup) {
            startedLookup = true;
            lookupProductByBarcode(barcode).then((found) {
              if (c.mounted) {
                setDialogState(() {
                  isSearchingCatalog = false;
                  if (found != null && found.isNotEmpty) {
                    nameCtrl.text = found;
                    statusNote = '✅ Nama produk ketemu otomatis dari database!';
                  } else {
                    statusNote = 'Produk belum ada di database, ketik nama singkat + harga jual.';
                  }
                });
              }
            });
          }

          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: const Row(
              children: [
                Icon(Icons.bolt_rounded, color: Color(0xFFF59E0B)),
                SizedBox(width: 8),
                Expanded(
                  child: Text('Barang Baru (Mode Menggantung)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                ),
              ],
            ),
            content: SizedBox(
              width: 390,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.amber.withOpacity(0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Barcode: $barcode', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                        const SizedBox(height: 2),
                        Text(
                          isSearchingCatalog ? statusNote : statusNote,
                          style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: nameCtrl,
                    decoration: InputDecoration(
                      labelText: 'Nama Produk',
                      hintText: 'Misal: Snack Baru',
                      suffixIcon: isSearchingCatalog
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: priceCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [ThousandsSeparatorInputFormatter()],
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Harga Jual (Rp)',
                      prefixText: 'Rp ',
                      hintText: 'Contoh: 5.000',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'ℹ️ Harga beli & stok akan menggantung dan otomatis memberi notifikasi ke Owner & Admin untuk dilengkapi.',
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.add_shopping_cart_rounded, size: 18),
                label: const Text('Jual Sekarang'),
                onPressed: () async {
                  final name = nameCtrl.text.trim().isNotEmpty ? nameCtrl.text.trim() : 'Produk #$barcode';
                  final price = parseRupiahInput(priceCtrl.text);
                  if (price <= 0) return;

                  // Simpan offline-first dengan status pendingReview: true
                  final docRef = FirebaseFirestore.instance
                      .collection('stores')
                      .doc(widget.ownerId)
                      .collection('products')
                      .doc();
                  docRef.set({
                    'name': name,
                    'barcode': barcode,
                    'pendingReview': true,
                    'unit': 'Pcs',
                    'packUnit': '',
                    'packQty': 0,
                    'packBuyPrice': 0,
                    'packSellPrice': 0,
                    'costPrice': 0,
                    'price': price,
                    'stock': 0,
                    'updatedAt': Timestamp.fromDate(DateTime.now()),
                  });

                  saveToGlobalCatalog(barcode, name);

                  if (c.mounted) Navigator.pop(c);
                  _addToCart(
                    productId: docRef.id,
                    name: name,
                    unit: 'Pcs',
                    price: price,
                    costPrice: 0,
                    qtyToAdd: 1,
                    stockPerQty: 1,
                    maxStock: 999999,
                    allowNegativeStock: true,
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }

  void _showFractionalPicker({
    required String productId,
    required String name,
    required String unit,
    required double price,
    required double costPrice,
    required double maxStock,
  }) {
    final customCtrl = TextEditingController();
    final isKg = unit.toLowerCase() == 'kg';

    final presets = isKg
        ? [
            {'label': '1 Ons (0.1 Kg)', 'qty': 0.1},
            {'label': '1/4 Kg (0.25)', 'qty': 0.25},
            {'label': '1/2 Kg (0.5)', 'qty': 0.5},
            {'label': '1 Kg', 'qty': 1.0},
            {'label': '2 Kg', 'qty': 2.0},
          ]
        : [
            {'label': '1/4 $unit (0.25)', 'qty': 0.25},
            {'label': '1/2 $unit (0.5)', 'qty': 0.5},
            {'label': '1 $unit', 'qty': 1.0},
            {'label': '2 $unit', 'qty': 2.0},
          ];

    showDialog(
      context: context,
      builder: (c) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Pilih Takaran $name'),
        content: SizedBox(
          width: 340,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Harga: ${formatRupiah(price)} / $unit • Stok: ${formatQty(maxStock)} $unit',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: presets.map((p) {
                  final q = p['qty'] as double;
                  return ActionChip(
                    label: Text('${p['label']} • ${formatRupiah(price * q)}'),
                    onPressed: () {
                      Navigator.pop(c);
                      _addToCart(
                        productId: productId,
                        name: name,
                        unit: unit,
                        price: price,
                        costPrice: costPrice,
                        qtyToAdd: q,
                        stockPerQty: 1,
                        maxStock: maxStock,
                      );
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: customCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Atau ketik jumlah ($unit)',
                  hintText: 'Contoh: 0.75 atau 1.5',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF4F46E5), foregroundColor: Colors.white),
            onPressed: () {
              final q = double.tryParse(customCtrl.text.replaceAll(',', '.').trim()) ?? 0;
              if (q > 0) {
                Navigator.pop(c);
                _addToCart(
                  productId: productId,
                  name: name,
                  unit: unit,
                  price: price,
                  costPrice: costPrice,
                  qtyToAdd: q,
                  stockPerQty: 1,
                  maxStock: maxStock,
                );
              }
            },
            child: const Text('Masukkan'),
          ),
        ],
      ),
    );
  }

  double get _totalPrice => _cart.fold(0, (sum, item) => sum + item.subTotal);
  double get _totalCost => _cart.fold(0, (sum, item) => sum + item.totalCost);
  double get _totalProfit => _totalPrice - _totalCost;
  int get _totalLineItems => _cart.length;

  List<int> _buildDynamicNominals(double total) {
    final totalInt = total.ceil();
    final Set<int> candidates = {};

    // Pecahan uang standar Indonesia
    const standardBills = [5000, 10000, 20000, 50000, 100000];
    for (final bill in standardBills) {
      if (bill > totalInt) candidates.add(bill);
    }

    // Pembulatan pintar ke kelipatan 5.000 dan 10.000 terdekat di atas total
    // Misal total 32.000 -> otomatis muncul 35.000 & 40.000
    final next5k = ((totalInt / 5000).ceil()) * 5000;
    if (next5k > totalInt) candidates.add(next5k);

    final next10k = ((totalInt / 10000).ceil()) * 10000;
    if (next10k > totalInt) candidates.add(next10k);

    // Jika belanja di atas 100rb, tambah kelipatan 50rb & 100rb di atasnya
    if (totalInt >= 100000) {
      final next50k = ((totalInt / 50000).ceil()) * 50000;
      if (next50k > totalInt) candidates.add(next50k);
      final next100k = ((totalInt / 100000).ceil()) * 100000;
      if (next100k > totalInt) candidates.add(next100k);
    }

    final sorted = candidates.toList()..sort();
    return sorted;
  }

  void _openPaymentDialog() {
    if (_cart.isEmpty) return;

    final cashCtrl = TextEditingController(text: formatRibuan(_totalPrice));
    final total = _totalPrice;
    final dynamicNominals = _buildDynamicNominals(total);

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final cash = parseRupiahInput(cashCtrl.text);
          final change = cash - total;

          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: const Text('Konfirmasi Pembayaran'),
            content: SizedBox(
              width: 390,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withOpacity(0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      children: [
                        const Text('Total Tagihan', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        Text(
                          formatRupiah(total),
                          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: Color(0xFF059669)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: cashCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [ThousandsSeparatorInputFormatter()],
                    decoration: InputDecoration(
                      labelText: 'Uang Diterima (Input Manual)',
                      prefixText: 'Rp ',
                      prefixIcon: const Icon(Icons.payments_rounded),
                      suffixIcon: cashCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded, size: 18),
                              tooltip: 'Hapus',
                              onPressed: () {
                                cashCtrl.clear();
                                setDialogState(() {});
                              },
                            )
                          : null,
                    ),
                    onChanged: (_) => setDialogState(() {}),
                  ),
                  const SizedBox(height: 12),
                  const Text('Pilihan Cepat:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.grey)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ActionChip(
                        avatar: const Icon(Icons.check_circle_outline_rounded, size: 16, color: Color(0xFF059669)),
                        label: const Text('Uang Pas', style: TextStyle(fontWeight: FontWeight.bold)),
                        onPressed: () {
                          cashCtrl.text = formatRibuan(total);
                          setDialogState(() {});
                        },
                      ),
                      for (final nominal in dynamicNominals)
                        ActionChip(
                          label: Text(formatRupiah(nominal)),
                          onPressed: () {
                            cashCtrl.text = formatRibuan(nominal);
                            setDialogState(() {});
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Kembalian:', style: TextStyle(fontWeight: FontWeight.bold)),
                      Text(
                        change >= 0 ? formatRupiah(change) : 'Kurang ${formatRupiah(change.abs())}',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: change >= 0 ? const Color(0xFF4F46E5) : Colors.red,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(Icons.receipt_long_rounded, size: 18),
                label: const Text('Bayar & Cetak Struk'),
                onPressed: cash >= total
                    ? () {
                        Navigator.pop(ctx);
                        _finalizeTransaction(cashReceived: cash, changeAmount: change);
                      }
                    : null,
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _finalizeTransaction({
    required double cashReceived,
    required double changeAmount,
  }) async {
    if (_cart.isEmpty) return;

    final now = DateTime.now();
    final paidTotal = _totalPrice;
    final paidCost = _totalCost;
    final paidProfit = _totalProfit;
    final receiptItems = _cart
        .map((e) => {
              'id': e.productId,
              'name': e.name,
              'unit': e.unit,
              'price': e.price,
              'costPrice': e.costPrice,
              'qty': e.qty,
              'subTotal': e.subTotal,
              'profit': e.profit,
              'stockDeduct': e.stockToDeduct,
            })
        .toList();

    final batch = FirebaseFirestore.instance.batch();
    final transRef = FirebaseFirestore.instance
        .collection('stores')
        .doc(widget.ownerId)
        .collection('transactions')
        .doc();

    batch.set(transRef, {
      'total': paidTotal,
      'totalCost': paidCost,
      'totalProfit': paidProfit,
      'cashReceived': cashReceived,
      'changeAmount': changeAmount,
      'cashierName': widget.cashierName,
      'itemCount': _cart.length,
      'items': receiptItems,
      'createdAt': Timestamp.fromDate(now),
    });

    // Gabungkan pengurangan stok per productId
    final Map<String, double> deductByProduct = {};
    for (final item in _cart) {
      deductByProduct[item.productId] = (deductByProduct[item.productId] ?? 0) + item.stockToDeduct;
    }

    for (final entry in deductByProduct.entries) {
      final pRef = FirebaseFirestore.instance
          .collection('stores')
          .doc(widget.ownerId)
          .collection('products')
          .doc(entry.key);
      batch.update(pRef, {'stock': FieldValue.increment(-entry.value)});
    }

    // Commit offline-first: langsung tersimpan di cache lokal & otomatis sinkron ke server saat online
    bool savedOffline = false;
    try {
      await batch.commit().timeout(const Duration(seconds: 2));
    } catch (_) {
      savedOffline = true;
    }

    if (!mounted) return;
    if (savedOffline) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('⚡ Mode Offline: Transaksi tersimpan lokal & otomatis sinkron saat online.'),
          backgroundColor: Color(0xFFD97706),
          duration: Duration(seconds: 3),
        ),
      );
    }
    showReceiptDialog(
      context: context,
      storeName: widget.storeName,
      storeAddress: widget.storeAddress,
      storePhone: widget.storePhone,
      logoBase64: widget.logoBase64,
      logoUrl: widget.logoUrl,
      cashierName: widget.cashierName,
      timestamp: now,
      items: receiptItems,
      total: paidTotal,
      cashReceived: cashReceived,
      changeAmount: changeAmount,
      transactionId: transRef.id,
      onClose: () {
        if (mounted) setState(() => _cart.clear());
      },
    );
  }

  /// Dialog input jumlah beli manual (bisa ketik angka langsung, misal 10, 25, 1.5)
  void _showEditQtyDialog(int index) {
    final item = _cart[index];
    final fractional = isFractionalUnit(item.unit);
    final qtyCtrl = TextEditingController(text: formatQty(item.qty));

    showDialog(
      context: context,
      builder: (c) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          'Jumlah Beli • ${item.name}',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: qtyCtrl,
              autofocus: true,
              keyboardType: fractional
                  ? const TextInputType.numberWithOptions(decimal: true)
                  : TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Masukkan Jumlah (${item.unit})',
                hintText: fractional ? 'Contoh: 0.5 atau 2.5' : 'Contoh: 5 atau 12',
                suffixText: item.unit,
              ),
              onSubmitted: (_) => _applyManualQty(c, index, qtyCtrl.text),
            ),
            const SizedBox(height: 8),
            Text(
              'Stok tersedia: ${formatQty(item.maxStock / item.stockPerQty)} ${item.unit}',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF4F46E5),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => _applyManualQty(c, index, qtyCtrl.text),
            child: const Text('Simpan Jumlah'),
          ),
        ],
      ),
    );
  }

  void _applyManualQty(BuildContext dialogCtx, int index, String raw) {
    final item = _cart[index];
    final parsed = double.tryParse(raw.replaceAll(',', '.').trim()) ?? 0;
    if (parsed <= 0) {
      Navigator.pop(dialogCtx);
      setState(() => _cart.removeAt(index));
      return;
    }
    final usedOther = _usedStockForProduct(item.productId) - item.stockToDeduct;
    if (usedOther + (parsed * item.stockPerQty) > item.maxStock + 0.0001) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Jumlah melebihi stok yang tersedia!'), backgroundColor: Colors.orange),
      );
      return;
    }
    Navigator.pop(dialogCtx);
    setState(() => item.qty = parsed);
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
      padding: const EdgeInsets.all(14.0),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: StreamBuilder<QuerySnapshot>(
                stream: prodRef,
                builder: (context, snap) {
                  final allDocs = snap.data?.docs ?? [];
                  final filteredDocs = _searchFilter.isEmpty
                      ? <QueryDocumentSnapshot>[]
                      : allDocs.where((doc) {
                          final d = doc.data() as Map<String, dynamic>;
                          final n = (d['name'] ?? '').toString().toLowerCase();
                          final b = (d['barcode'] ?? '').toString().toLowerCase();
                          return n.contains(_searchFilter) || b.contains(_searchFilter);
                        }).toList();

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 1. BAR PENCARIAN & SCAN BARCODE
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _searchCtrl,
                              decoration: InputDecoration(
                                hintText: 'Cari nama barang / tembak barcode...',
                                prefixIcon: const Icon(Icons.search_rounded),
                                suffixIcon: _searchFilter.isNotEmpty
                                    ? IconButton(
                                        icon: const Icon(Icons.clear_rounded, size: 18),
                                        onPressed: () {
                                          _searchCtrl.clear();
                                          setState(() => _searchFilter = '');
                                        },
                                      )
                                    : null,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                              ),
                              onChanged: (v) => setState(() => _searchFilter = v.toLowerCase()),
                              onSubmitted: (val) {
                                if (val.trim().isNotEmpty) {
                                  _handleBarcodeScanned(val.trim());
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0EA5E9),
                              foregroundColor: Colors.white,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            icon: const Icon(Icons.qr_code_scanner_rounded, size: 20),
                            label: const Text('Scan', style: TextStyle(fontWeight: FontWeight.bold)),
                            onPressed: () async {
                              final scanned = await showCameraBarcodeScanner(context);
                              if (scanned != null && scanned.isNotEmpty) {
                                await _handleBarcodeScanned(scanned);
                              }
                            },
                          ),
                        ],
                      ),

                      // 2. HASIL PENCARIAN INSTAN (HANYA MUNCUL SAAT USER MENGETIK)
                      if (_searchFilter.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Container(
                          constraints: const BoxConstraints(maxHeight: 240),
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFF06B6D4).withOpacity(0.45)),
                          ),
                          child: filteredDocs.isEmpty
                              ? const Padding(
                                  padding: EdgeInsets.all(16),
                                  child: Center(
                                    child: Text(
                                      'Barang tidak ditemukan. Tekan Enter jika ini barcode barang baru.',
                                      style: TextStyle(fontSize: 13),
                                    ),
                                  ),
                                )
                              : ListView.separated(
                                  shrinkWrap: true,
                                  itemCount: filteredDocs.length,
                                  separatorBuilder: (_, __) => const Divider(height: 1),
                                  itemBuilder: (context, i) {
                                    final doc = filteredDocs[i];
                                    final d = doc.data() as Map<String, dynamic>;
                                    final stock = (d['stock'] ?? 0).toDouble();
                                    final price = (d['price'] ?? 0).toDouble();
                                    final costPrice = (d['costPrice'] ?? 0).toDouble();
                                    final unit = (d['unit'] ?? 'Pcs').toString();
                                    final packUnit = (d['packUnit'] ?? 'Pak').toString();
                                    final packQty = (d['packQty'] ?? 0).toDouble();
                                    final packSellPrice = (d['packSellPrice'] ?? 0).toDouble();
                                    final packBuyPrice = (d['packBuyPrice'] ?? 0).toDouble();
                                    final fractional = isFractionalUnit(unit);
                                    final effectivePackUnit = packUnit.isNotEmpty ? packUnit : 'Dus';
                                    final stockLabel = formatStockDisplay(
                                      stock: stock,
                                      unit: unit,
                                      packUnit: packQty > 1 ? effectivePackUnit : '',
                                      packQty: packQty,
                                    );

                                    void addRetail() {
                                      if (stock <= 0) return;
                                      _searchCtrl.clear();
                                      setState(() => _searchFilter = '');
                                      if (fractional) {
                                        _showFractionalPicker(
                                          productId: doc.id,
                                          name: d['name'] ?? '',
                                          unit: unit,
                                          price: price,
                                          costPrice: costPrice,
                                          maxStock: stock,
                                        );
                                      } else {
                                        _addToCart(
                                          productId: doc.id,
                                          name: d['name'] ?? '',
                                          unit: unit,
                                          price: price,
                                          costPrice: costPrice,
                                          qtyToAdd: 1,
                                          stockPerQty: 1,
                                          maxStock: stock,
                                        );
                                      }
                                    }

                                    return ListTile(
                                      dense: true,
                                      onTap: addRetail,
                                      title: Text(d['name'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                                      subtitle: Text(
                                        '${formatRupiah(price)}/$unit${packSellPrice > 0 && packQty > 1 ? ' • ${formatRupiah(packSellPrice)}/$effectivePackUnit' : ''} • Stok: $stockLabel',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: stock <= 0 ? Colors.red : const Color(0xFF10B981),
                                        ),
                                      ),
                                      trailing: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (packSellPrice > 0 && packQty > 1 && stock >= packQty) ...[
                                            OutlinedButton(
                                              style: OutlinedButton.styleFrom(
                                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                                minimumSize: Size.zero,
                                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                              ),
                                              onPressed: () {
                                                _searchCtrl.clear();
                                                setState(() => _searchFilter = '');
                                                _addToCart(
                                                  productId: doc.id,
                                                  name: '${d['name']} (1 $effectivePackUnit)',
                                                  unit: effectivePackUnit,
                                                  price: packSellPrice,
                                                  costPrice: packBuyPrice > 0 ? packBuyPrice : (costPrice * packQty),
                                                  qtyToAdd: 1,
                                                  stockPerQty: packQty,
                                                  maxStock: stock,
                                                  suffixKey: 'pack',
                                                );
                                              },
                                              child: Text('+ $effectivePackUnit', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                                            ),
                                            const SizedBox(width: 6),
                                          ],
                                          ElevatedButton(
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: const Color(0xFF4F46E5),
                                              foregroundColor: Colors.white,
                                              elevation: 0,
                                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                              minimumSize: Size.zero,
                                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                            ),
                                            onPressed: stock > 0 ? addRetail : null,
                                            child: Text(
                                              fractional ? '+ Takar' : '+ $unit',
                                              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                        ),
                      ],

                      const SizedBox(height: 12),

                      // 3. HEADER DAFTAR BELANJA
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.shopping_cart_rounded, color: Color(0xFF4F46E5), size: 20),
                              const SizedBox(width: 8),
                              Text(
                                'Daftar Belanja ($_totalLineItems item)',
                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                              ),
                            ],
                          ),
                          if (_cart.isNotEmpty)
                            TextButton.icon(
                              icon: const Icon(Icons.delete_sweep_rounded, color: Colors.redAccent, size: 18),
                              label: const Text('Kosongkan', style: TextStyle(color: Colors.redAccent)),
                              onPressed: () => setState(() => _cart.clear()),
                            ),
                        ],
                      ),
                      const Divider(),

                      // 4. ISI DAFTAR BELANJA (BISA +/- ATAU KETIK ANGKA LANGSUNG)
                      Expanded(
                        child: _cart.isEmpty
                            ? Center(
                                child: SingleChildScrollView(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(20),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF06B6D4).withOpacity(0.1),
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(Icons.qr_code_scanner_rounded, size: 48, color: Color(0xFF0891B2)),
                                      ),
                                      const SizedBox(height: 14),
                                      const Text(
                                        'Siap Melayani Transaksi',
                                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        'Ketik nama barang di atas atau scan barcode.\nProduk yang dipilih langsung masuk ke daftar ini.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(fontSize: 13, color: Colors.grey.shade500, height: 1.4),
                                      ),
                                      const SizedBox(height: 16),
                                      ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: const Color(0xFF0A1632),
                                          foregroundColor: Colors.white,
                                          elevation: 0,
                                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                        ),
                                        icon: const Icon(Icons.qr_code_scanner_rounded, color: Color(0xFF22D3EE)),
                                        label: const Text('Scan Barcode Sekarang', style: TextStyle(fontWeight: FontWeight.bold)),
                                        onPressed: () async {
                                          final scanned = await showCameraBarcodeScanner(context);
                                          if (scanned != null && scanned.isNotEmpty) {
                                            await _handleBarcodeScanned(scanned);
                                          }
                                        },
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        '${allDocs.length} produk terdaftar • Support Scanner USB / Bluetooth',
                                        style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500, fontWeight: FontWeight.w600),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : ListView.separated(
                                itemCount: _cart.length,
                                separatorBuilder: (_, __) => const Divider(height: 1),
                                itemBuilder: (context, i) {
                                  final item = _cart[i];
                                  final fractional = isFractionalUnit(item.unit);
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 10.0),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(item.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                                              const SizedBox(height: 2),
                                              Text(
                                                '${formatRupiah(item.price)} / ${item.unit}  •  Subtotal: ${formatRupiah(item.subTotal)}',
                                                style: const TextStyle(fontSize: 12.5, color: Color(0xFF059669), fontWeight: FontWeight.w600),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IconButton(
                                              icon: const Icon(Icons.remove_circle_outline_rounded, size: 22),
                                              onPressed: () {
                                                setState(() {
                                                  final step = fractional ? 0.25 : 1.0;
                                                  if (item.qty > step + 0.001) {
                                                    item.qty -= step;
                                                  } else {
                                                    _cart.removeAt(i);
                                                  }
                                                });
                                              },
                                            ),
                                            InkWell(
                                              borderRadius: BorderRadius.circular(8),
                                              onTap: () => _showEditQtyDialog(i),
                                              child: Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFF4F46E5).withOpacity(0.1),
                                                  borderRadius: BorderRadius.circular(8),
                                                  border: Border.all(color: const Color(0xFF4F46E5).withOpacity(0.35)),
                                                ),
                                                child: Text(
                                                  '${formatQty(item.qty)} ${item.unit}',
                                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: Color(0xFF4F46E5)),
                                                ),
                                              ),
                                            ),
                                            IconButton(
                                              icon: const Icon(Icons.add_circle_outline_rounded, size: 22),
                                              onPressed: () {
                                                final step = fractional ? 0.25 : 1.0;
                                                final used = _usedStockForProduct(item.productId);
                                                if (used + (step * item.stockPerQty) <= item.maxStock + 0.0001) {
                                                  setState(() => item.qty += step);
                                                } else {
                                                  ScaffoldMessenger.of(context).showSnackBar(
                                                    const SnackBar(content: Text('Stok maksimal tercapai!'), backgroundColor: Colors.orange),
                                                  );
                                                }
                                              },
                                            ),
                                            IconButton(
                                              icon: const Icon(Icons.close_rounded, size: 18, color: Colors.redAccent),
                                              tooltip: 'Hapus dari keranjang',
                                              onPressed: () => setState(() => _cart.removeAt(i)),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                      ),

                      // 5. TOTAL HARGA & TOMBOL BAYAR
                      const Divider(thickness: 1.5),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Total Harga', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                          Text(
                            formatRupiah(_totalPrice),
                            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: Color(0xFF10B981)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF10B981),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          icon: const Icon(Icons.payments_rounded),
                          onPressed: _cart.isEmpty ? null : _openPaymentDialog,
                          label: const Text('BAYAR SEKARANG', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
