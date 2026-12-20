import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../utils.dart';
import '../barcode_service.dart';
import '../voice_qris_service.dart';
import '../printer_service.dart';
import '../owner_notif_service.dart';

class CashierView extends StatefulWidget {
  final String ownerId;
  final String storeName;
  final String storeAddress;
  final String storePhone;
  final String logoBase64;
  final String logoUrl;
  final String qrisPayload;
  final String cashierName;

  const CashierView({
    Key? key,
    required this.ownerId,
    required this.storeName,
    this.storeAddress = '',
    this.storePhone = '',
    this.logoBase64 = '',
    this.logoUrl = '',
    this.qrisPayload = '',
    required this.cashierName,
  }) : super(key: key);

  @override
  State<CashierView> createState() => _CashierViewState();
}

class _CashierItem {
  final String cartKey; // productId + mode (unit/pack/level/repack)
  final String productId;
  final String name;
  final String unit;
  final double price;
  final double costPrice;
  double qty;
  final double stockPerQty; // 1 for unit, packQty for dus/level
  final double maxStock;
  final String? repackVariantName;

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
    this.repackVariantName,
  });

  double get subTotal => price * qty;
  double get totalCost => costPrice * qty;
  double get profit => subTotal - totalCost;
  double get stockToDeduct => qty * stockPerQty;
}

class _HeldOrder {
  final String label;
  final DateTime heldAt;
  final List<_CashierItem> items;

  _HeldOrder({
    required this.label,
    required this.heldAt,
    required this.items,
  });

  double get totalPrice => items.fold(0.0, (s, e) => s + e.subTotal);
}

class _CashierViewState extends State<CashierView> {
  final List<_CashierItem> _cart = [];
  final List<_HeldOrder> _heldOrders = [];
  final _searchCtrl = TextEditingController();
  String _searchFilter = '';

  // Global Auto-Scan Listener untuk Barcode Scanner Bluetooth (HID) / USB / 2.4GHz
  final StringBuffer _scanBuffer = StringBuffer();
  DateTime _lastScanKeyTime = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _scanBurstTimer;
  Timer? _statusRefreshTimer;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleHardwareKey);
    _statusRefreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _scanBurstTimer?.cancel();
    _statusRefreshTimer?.cancel();
    HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
    _searchCtrl.dispose();
    super.dispose();
  }

  String _extractScannerChar(KeyEvent event) {
    final ch = event.character;
    if (ch != null && ch.length == 1 && RegExp(r'[a-zA-Z0-9\-_.]').hasMatch(ch)) {
      return ch;
    }
    final label = event.logicalKey.keyLabel;
    if (label.length == 1 && RegExp(r'[a-zA-Z0-9\-_.]').hasMatch(label)) {
      return label;
    }
    if (label.startsWith('Numpad ') && label.length == 8) {
      final d = label.substring(7);
      if (RegExp(r'[0-9]').hasMatch(d)) return d;
    }
    return '';
  }

  void _flushScanBuffer() {
    _scanBurstTimer?.cancel();
    final code = _scanBuffer.toString().trim();
    _scanBuffer.clear();
    if (code.length >= 4 && mounted) {
      SystemSound.play(SystemSoundType.click);
      _handleBarcodeScanned(code);
    }
  }

  bool _handleHardwareKey(KeyEvent event) {
    if (!mounted || event is! KeyDownEvent) return false;
    // Jangan ganggu jika sedang ada popup dialog terbuka (Bayar / Edit Qty / Printer)
    if (ModalRoute.of(context)?.isCurrent != true) return false;
    // Jika user sedang fokus mengetik di TextField (misal kotak pencarian), biarkan TextField yang menangani
    final focusedWidget = FocusManager.instance.primaryFocus?.context?.widget;
    if (focusedWidget is EditableText) return false;

    final now = DateTime.now();
    if (now.difference(_lastScanKeyTime).inMilliseconds > 350) {
      _scanBuffer.clear();
    }
    _lastScanKeyTime = now;

    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter ||
        event.logicalKey == LogicalKeyboardKey.tab) {
      if (_scanBuffer.length >= 4) {
        _flushScanBuffer();
        return true;
      }
      _scanBuffer.clear();
      return false;
    }

    final ch = _extractScannerChar(event);
    if (ch.isNotEmpty) {
      _scanBuffer.write(ch);
      // Jika scanner Bluetooth tidak mengirim tombol Enter di akhir, auto-submit setelah burst >= 6 karakter berhenti 180ms
      _scanBurstTimer?.cancel();
      if (_scanBuffer.length >= 6) {
        _scanBurstTimer = Timer(const Duration(milliseconds: 180), _flushScanBuffer);
      }
    }
    return false;
  }

  double _usedStockForProduct(String productId, {String? repackVariantName}) {
    if (repackVariantName != null) {
      return _cart
          .where((e) => e.productId == productId && e.repackVariantName == repackVariantName)
          .fold(0.0, (sum, e) => sum + e.qty);
    }
    return _cart
        .where((e) => e.productId == productId && e.repackVariantName == null)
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
    String? repackVariantName,
    bool allowNegativeStock = false,
  }) {
    final neededStock = repackVariantName != null ? qtyToAdd : (qtyToAdd * stockPerQty);
    final alreadyUsed = _usedStockForProduct(productId, repackVariantName: repackVariantName);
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
          repackVariantName: repackVariantName,
        ));
      });
    }
  }

  /// Tahan transaksi saat ini langsung 1-klik otomatis (tanpa ketik nama)
  void _holdCurrentOrder() {
    if (_cart.isEmpty) return;
    final nextNum = _heldOrders.length + 1;
    final label = 'Pelanggan Sebelumnya $nextNum';
    setState(() {
      _heldOrders.add(_HeldOrder(
        label: label,
        heldAt: DateTime.now(),
        items: List<_CashierItem>.from(_cart),
      ));
      _cart.clear();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label ditahan. Silakan layani pelanggan berikutnya!'),
        backgroundColor: const Color(0xFFF59E0B),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _resumeHeldOrder(int index) {
    final target = _heldOrders[index];
    setState(() {
      if (_cart.isNotEmpty) {
        final nextNum = _heldOrders.length + 1;
        _heldOrders.add(_HeldOrder(
          label: 'Pelanggan Sebelumnya $nextNum',
          heldAt: DateTime.now(),
          items: List<_CashierItem>.from(_cart),
        ));
      }
      _cart
        ..clear()
        ..addAll(target.items);
      _heldOrders.removeAt(index);
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Melanjutkan transaksi "${target.label}"'),
        backgroundColor: const Color(0xFF4F46E5),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  /// Picker untuk produk Multi-Level (Batang / Bungkus / Pres / Bal)
  void _showMultiLevelPicker({
    required String productId,
    required String productName,
    required double totalBaseStock,
    required List<Map<String, dynamic>> levels,
  }) {
    showDialog(
      context: context,
      builder: (c) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text('Pilih Satuan • $productName', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: levels.map((lvl) {
              final lvlName = (lvl['name'] ?? 'Pcs').toString();
              final qtyPerUnit = ((lvl['qtyPerUnit'] ?? 1) as num).toDouble();
              final price = ((lvl['price'] ?? 0) as num).toDouble();
              final costPrice = ((lvl['costPrice'] ?? 0) as num).toDouble();
              final avail = qtyPerUnit > 0 ? (totalBaseStock / qtyPerUnit).floor() : 0;

              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Text(lvlName, style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text('${formatRupiah(price)} / $lvlName • Tersedia: $avail $lvlName'),
                  trailing: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF4F46E5),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    onPressed: avail > 0
                        ? () {
                            Navigator.pop(c);
                            _addToCart(
                              productId: productId,
                              name: '$productName ($lvlName)',
                              unit: lvlName,
                              price: price,
                              costPrice: costPrice,
                              qtyToAdd: 1,
                              stockPerQty: qtyPerUnit,
                              maxStock: totalBaseStock,
                              suffixKey: 'lvl_$lvlName',
                            );
                          }
                        : null,
                    child: const Text('+ Pilih'),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Tutup')),
        ],
      ),
    );
  }

  /// Picker untuk produk Pecahan Kemasan / Repack (Gula 1 Kg, 1/2 Kg, 1/4 Kg)
  void _showRepackPicker({
    required String productId,
    required String productName,
    required List<Map<String, dynamic>> variants,
  }) {
    showDialog(
      context: context,
      builder: (c) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text('Pilih Kemasan • $productName', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: variants.map((v) {
              final vName = (v['name'] ?? 'Kemasan').toString();
              final vStock = ((v['stock'] ?? 0) as num).toDouble();
              final vPrice = ((v['price'] ?? 0) as num).toDouble();
              final vCost = ((v['costPrice'] ?? 0) as num).toDouble();

              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Text(vName, style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text('${formatRupiah(vPrice)} • Stok: ${formatQty(vStock)} bks'),
                  trailing: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    onPressed: vStock > 0
                        ? () {
                            Navigator.pop(c);
                            _addToCart(
                              productId: productId,
                              name: '$productName ($vName)',
                              unit: 'Bks',
                              price: vPrice,
                              costPrice: vCost,
                              qtyToAdd: 1,
                              stockPerQty: 1,
                              maxStock: vStock,
                              suffixKey: 'repack_$vName',
                              repackVariantName: vName,
                            );
                          }
                        : null,
                    child: const Text('+ Pilih'),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Tutup')),
        ],
      ),
    );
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
      final prodMode = (d['productMode'] ?? '').toString();
      final multiLevels = (d['multiLevels'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      final repackVariants = (d['repackVariants'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

      _searchCtrl.clear();
      setState(() => _searchFilter = '');

      if (prodMode == 'multilevel' && multiLevels.isNotEmpty && !isPending) {
        if (mounted) {
          _showMultiLevelPicker(
            productId: doc.id,
            productName: name,
            totalBaseStock: stock,
            levels: multiLevels,
          );
        }
      } else if (prodMode == 'repack' && repackVariants.isNotEmpty && !isPending) {
        if (mounted) {
          _showRepackPicker(
            productId: doc.id,
            productName: name,
            variants: repackVariants,
          );
        }
      } else if (isFractionalUnit(unit) && !isPending) {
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
                  OwnerNotificationService.logStoreActivity(
                    ownerId: widget.ownerId,
                    type: 'product_pending',
                    title: '⚡ Barang Baru dari Kasir (Pending)',
                    body: '$name • Harga jual ${formatRupiah(price)} oleh ${widget.cashierName} (perlu lengkapi modal & stok)',
                    actorName: widget.cashierName,
                  );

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
    bool isQrisMode = false;
    bool qrisAutoPrint = true;
    String? pendingQrisDocId;
    StreamSubscription<DocumentSnapshot>? qrisSub;
    bool qrisCompleted = false;

    final dynamicQrisString = widget.qrisPayload.isNotEmpty
        ? generateDynamicQris(widget.qrisPayload, total)
        : null;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final cash = parseRupiahInput(cashCtrl.text);
          final change = cash - total;

          Future<void> startQrisListener() async {
            if (pendingQrisDocId != null) return;
            final docRef = FirebaseFirestore.instance
                .collection('stores')
                .doc(widget.ownerId)
                .collection('qris_pending')
                .doc();
            pendingQrisDocId = docRef.id;

            try {
              await docRef.set({
                'amount': total,
                'status': 'pending',
                'cashierName': widget.cashierName,
                'createdAt': FieldValue.serverTimestamp(),
              }).timeout(const Duration(seconds: 3));
            } catch (_) {}

            qrisSub = docRef.snapshots().listen((snap) {
              if (qrisCompleted || !snap.exists) return;
              final d = snap.data();
              if (d != null && d['status'] == 'paid') {
                qrisCompleted = true;
                qrisSub?.cancel();
                if (ctx.mounted) Navigator.pop(ctx);
                _finalizeTransaction(
                  cashReceived: total,
                  changeAmount: 0,
                  paymentMethod: 'QRIS',
                  showReceipt: qrisAutoPrint,
                );
              }
            });
          }

          void cleanupQris() {
            qrisSub?.cancel();
            if (pendingQrisDocId != null && !qrisCompleted) {
              FirebaseFirestore.instance
                  .collection('stores')
                  .doc(widget.ownerId)
                  .collection('qris_pending')
                  .doc(pendingQrisDocId)
                  .update({'status': 'cancelled'})
                  .catchError((_) {});
            }
          }

          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: const Text('Konfirmasi Pembayaran', style: TextStyle(fontWeight: FontWeight.bold)),
            content: SizedBox(
              width: 410,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // PILIH METODE PEMBAYARAN: TUNAI VS QRIS
                    Row(
                      children: [
                        Expanded(
                          child: ChoiceChip(
                            label: const Center(child: Text('💵 Tunai', style: TextStyle(fontWeight: FontWeight.bold))),
                            selected: !isQrisMode,
                            onSelected: (_) => setDialogState(() => isQrisMode = false),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ChoiceChip(
                            label: const Center(child: Text('📱 QRIS', style: TextStyle(fontWeight: FontWeight.bold))),
                            selected: isQrisMode,
                            onSelected: (_) {
                              setDialogState(() => isQrisMode = true);
                              startQrisListener();
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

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
                    const SizedBox(height: 14),

                    if (!isQrisMode) ...[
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
                    ] else ...[
                      // MODE QRIS DINAMIS (NOMINAL TERKUNCI + AUTO-VERIFIKASI HP OWNER)
                      Center(
                        child: Column(
                          children: [
                            if (dynamicQrisString != null) ...[
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: const Color(0xFF06B6D4), width: 2),
                                ),
                                child: QrImageView(
                                  data: dynamicQrisString,
                                  version: QrVersions.auto,
                                  size: 200,
                                  backgroundColor: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                '✅ Nominal otomatis terkunci di QRIS (0% biaya gateway)',
                                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF0891B2)),
                                textAlign: TextAlign.center,
                              ),
                            ] else ...[
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: Colors.amber.withOpacity(0.12),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: Colors.amber.withOpacity(0.4)),
                                ),
                                child: const Text(
                                  'QRIS Toko belum di-scan di menu Setting.\nSilakan scan QRIS toko di menu Setting agar kode QR otomatis tampil di sini, atau pembeli bisa scan stiker QRIS meja.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 12, color: Color(0xFFB45309)),
                                ),
                              ),
                            ],
                            const SizedBox(height: 10),
                            StreamBuilder<DocumentSnapshot>(
                              stream: FirebaseFirestore.instance.collection('stores').doc(widget.ownerId).snapshots(),
                              builder: (context, sSnap) {
                                final sData = sSnap.hasData && sSnap.data!.exists
                                    ? (sSnap.data!.data() as Map<String, dynamic>)
                                    : <String, dynamic>{};
                                final qrisBridgeActive = sData['qrisBridgeEnabled'] == true;
                                final ownerOnlineFlag = sData['ownerOnline'] == true;
                                final ownerLastSeenTs = sData['ownerLastSeen'] as Timestamp?;
                                final ownerIsOnline = ownerOnlineFlag &&
                                    ownerLastSeenTs != null &&
                                    DateTime.now().difference(ownerLastSeenTs.toDate()).inSeconds <= 180;

                                if (qrisBridgeActive) {
                                  return Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF10B981).withOpacity(0.1),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: const Color(0xFF10B981).withOpacity(0.4)),
                                    ),
                                    child: Column(
                                      children: [
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            const SizedBox(
                                              width: 14,
                                              height: 14,
                                              child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF059669)),
                                            ),
                                            const SizedBox(width: 8),
                                            Flexible(
                                              child: Text(
                                                'QRIS Otomatis Aktif • Owner: ${ownerIsOnline ? 'Online' : 'Offline'}',
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w800,
                                                  color: Color(0xFF059669),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          ownerIsOnline
                                              ? 'Menunggu uang masuk otomatis dari HP Owner...'
                                              : 'HP Owner sedang offline/layar mati — tetap menunggu auto-verifikasi, atau langsung klik Bayar & Cetak manual jika bukti bayar sudah dicek.',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(fontSize: 11, color: Colors.grey.shade700, height: 1.3),
                                        ),
                                      ],
                                    ),
                                  );
                                }

                                return Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF59E0B).withOpacity(0.12),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: const Color(0xFFF59E0B).withOpacity(0.5)),
                                  ),
                                  child: Column(
                                    children: [
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          const Icon(Icons.info_outline_rounded, size: 16, color: Color(0xFFD97706)),
                                          const SizedBox(width: 6),
                                          Flexible(
                                            child: Text(
                                              'QRIS Manual • Owner: ${ownerIsOnline ? 'Online' : 'Offline'}',
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w800,
                                                color: Color(0xFFB45309),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      const Text(
                                        'Auto-verifikasi sedang tidak aktif. Setelah cek bukti bayar dari pembeli, langsung klik "Bayar & Cetak" manual tanpa perlu menunggu!',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(fontSize: 11, color: Color(0xFF92400E), height: 1.3),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                            CheckboxListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Cetak struk otomatis saat QRIS terverifikasi', style: TextStyle(fontSize: 12)),
                              value: qrisAutoPrint,
                              onChanged: (v) => setDialogState(() => qrisAutoPrint = v ?? true),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actionsAlignment: MainAxisAlignment.spaceBetween,
            actions: [
              TextButton(
                onPressed: () {
                  cleanupQris();
                  Navigator.pop(ctx);
                },
                child: const Text('Batal'),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF059669),
                      side: const BorderSide(color: Color(0xFF10B981)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: (isQrisMode || cash >= total)
                        ? () {
                            qrisCompleted = true;
                            cleanupQris();
                            Navigator.pop(ctx);
                            _finalizeTransaction(
                              cashReceived: isQrisMode ? total : cash,
                              changeAmount: isQrisMode ? 0 : change,
                              paymentMethod: isQrisMode ? 'QRIS' : 'Tunai',
                              showReceipt: false,
                            );
                          }
                        : null,
                    child: Text(
                      isQrisMode ? 'Lunas (Tanpa Cetak)' : 'Bayar (Tanpa Cetak)',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                    ),
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(Icons.receipt_long_rounded, size: 17),
                    label: Text(
                      isQrisMode ? 'Lunas & Cetak' : 'Bayar & Cetak',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                    ),
                    onPressed: (isQrisMode || cash >= total)
                        ? () {
                            qrisCompleted = true;
                            cleanupQris();
                            Navigator.pop(ctx);
                            _finalizeTransaction(
                              cashReceived: isQrisMode ? total : cash,
                              changeAmount: isQrisMode ? 0 : change,
                              paymentMethod: isQrisMode ? 'QRIS' : 'Tunai',
                              showReceipt: true,
                            );
                          }
                        : null,
                  ),
                ],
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
    String paymentMethod = 'Tunai',
    bool showReceipt = true,
  }) async {
    if (_cart.isEmpty) return;

    final now = DateTime.now();
    final paidTotal = _totalPrice;
    final paidCost = _totalCost;
    final paidProfit = _totalProfit;
    final currentCartSnapshot = List<_CashierItem>.from(_cart);
    final receiptItems = currentCartSnapshot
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
      'paymentMethod': paymentMethod,
      'cashierName': widget.cashierName,
      'itemCount': currentCartSnapshot.length,
      'items': receiptItems,
      'createdAt': Timestamp.fromDate(now),
    });

    // Gabungkan pengurangan stok per productId (normal/multi-level) & per varian repack
    final Map<String, double> deductByProduct = {};
    final Map<String, Map<String, double>> deductRepack = {};

    for (final item in currentCartSnapshot) {
      if (item.repackVariantName != null) {
        deductRepack.putIfAbsent(item.productId, () => {});
        deductRepack[item.productId]![item.repackVariantName!] =
            (deductRepack[item.productId]![item.repackVariantName!] ?? 0) + item.qty;
      } else {
        deductByProduct[item.productId] = (deductByProduct[item.productId] ?? 0) + item.stockToDeduct;
      }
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

    // Potong stok khusus produk Pecahan Kemasan (Repack)
    for (final entry in deductRepack.entries) {
      try {
        final pRef = FirebaseFirestore.instance
            .collection('stores')
            .doc(widget.ownerId)
            .collection('products')
            .doc(entry.key);
        final snap = await pRef.get().timeout(const Duration(seconds: 2));
        if (snap.exists) {
          final data = snap.data()!;
          final variants = (data['repackVariants'] as List<dynamic>? ?? [])
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
          double newTotalPacks = 0;
          for (final v in variants) {
            final vName = (v['name'] ?? '').toString();
            final deduct = entry.value[vName] ?? 0;
            final newSt = (((v['stock'] ?? 0) as num).toDouble() - deduct).clamp(0.0, 999999.0);
            v['stock'] = newSt;
            newTotalPacks += newSt;
          }
          await pRef.update({
            'repackVariants': variants,
            'stock': newTotalPacks,
          }).timeout(const Duration(seconds: 2));
        }
      } catch (_) {}
    }

    // Putar suara otomatis: "Diterima pembayaran sebesar Rp..., Terima kasih."
    speakPaymentReceived(paidTotal);

    // Kirim notifikasi real-time ke HP Owner (tampil di Lock Screen)
    final previewNames = currentCartSnapshot.take(2).map((e) => e.name).join(', ');
    final moreCount = currentCartSnapshot.length > 2 ? ' +${currentCartSnapshot.length - 2} lainnya' : '';
    OwnerNotificationService.logStoreActivity(
      ownerId: widget.ownerId,
      type: 'sale',
      title: '💰 Transaksi ${formatRupiah(paidTotal)} ($paymentMethod)',
      body: '${widget.cashierName} menyelesaikan transaksi ${formatRupiah(paidTotal)} via $paymentMethod (${currentCartSnapshot.length} item: $previewNames$moreCount)',
      actorName: widget.cashierName,
      refId: transRef.id,
    );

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

    if (!showReceipt) {
      setState(() => _cart.clear());
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('✅ Transaksi $paymentMethod ${formatRupiah(paidTotal)} Lunas! (Struk digital tersimpan di Histori)'),
          backgroundColor: const Color(0xFF10B981),
          duration: const Duration(seconds: 3),
        ),
      );
      return;
    }

    // Auto-cetak langsung ke Printer Thermal jika sudah terhubung (atau printer Android tersimpan) & auto-print aktif
    if (await ThermalPrinterService.canAutoPrint()) {
      final printRes = await ThermalPrinterService.printReceipt(
        storeName: widget.storeName,
        storeAddress: widget.storeAddress,
        storePhone: widget.storePhone,
        cashierName: widget.cashierName,
        timestamp: now,
        items: receiptItems,
        total: paidTotal,
        cashReceived: cashReceived,
        changeAmount: changeAmount,
        transactionId: transRef.id,
        paymentMethod: paymentMethod,
        allowBrowserFallback: false,
      );
      if (mounted && printRes['ok'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('🖨️ Struk otomatis tercetak ke ${ThermalPrinterService.connectedPrinterName}!'),
            backgroundColor: const Color(0xFF10B981),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    }

    if (!mounted) return;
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
      paymentMethod: paymentMethod,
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

    final isWide = MediaQuery.of(context).size.width >= 1020;

    final heldOrdersPanel = _heldOrders.isEmpty
        ? const SizedBox.shrink()
        : Container(
            width: isWide ? 240 : double.infinity,
            margin: isWide ? const EdgeInsets.only(right: 12) : const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.amber.withOpacity(0.12),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.amber.withOpacity(0.45)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.pause_circle_filled_rounded, size: 18, color: Color(0xFFD97706)),
                    const SizedBox(width: 6),
                    Text(
                      'Antrian Tertahan (${_heldOrders.length})',
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Color(0xFFB45309)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (isWide)
                  Column(
                    children: List.generate(_heldOrders.length, (idx) {
                      final h = _heldOrders[idx];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 6),
                        child: ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                          title: Text(h.label, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                          subtitle: Text('${h.items.length} item • ${formatRupiah(h.totalPrice)}', style: const TextStyle(fontSize: 11)),
                          onTap: () => _resumeHeldOrder(idx),
                          trailing: IconButton(
                            icon: const Icon(Icons.close_rounded, size: 16, color: Colors.redAccent),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            onPressed: () => setState(() => _heldOrders.removeAt(idx)),
                          ),
                        ),
                      );
                    }),
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: List.generate(_heldOrders.length, (idx) {
                      final h = _heldOrders[idx];
                      return InputChip(
                        avatar: const Icon(Icons.play_arrow_rounded, size: 16, color: Color(0xFFB45309)),
                        label: Text(
                          '${h.label} (${formatRupiah(h.totalPrice)})',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                        onPressed: () => _resumeHeldOrder(idx),
                        onDeleted: () => setState(() => _heldOrders.removeAt(idx)),
                      );
                    }),
                  ),
              ],
            ),
          );

    final mainKasirCard = Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: StreamBuilder<QuerySnapshot>(
          stream: prodRef,
          builder: (context, snap) {
            final allDocs = snap.data?.docs ?? [];

            // Bangun daftar hasil pencarian datar (produk Repack & Multi-Level langsung dipecah per item di dropdown!)
            final List<Map<String, dynamic>> searchEntries = [];
            if (_searchFilter.isNotEmpty) {
              for (final doc in allDocs) {
                final d = doc.data() as Map<String, dynamic>;
                final prodName = (d['name'] ?? '').toString();
                final barcode = (d['barcode'] ?? '').toString().toLowerCase();
                final prodMode = (d['productMode'] ?? '').toString();
                final multiLevels = (d['multiLevels'] as List<dynamic>? ?? [])
                    .map((e) => Map<String, dynamic>.from(e as Map))
                    .toList();
                final repackVariants = (d['repackVariants'] as List<dynamic>? ?? [])
                    .map((e) => Map<String, dynamic>.from(e as Map))
                    .toList();

                if (prodMode == 'repack' && repackVariants.isNotEmpty) {
                  for (final v in repackVariants) {
                    final vName = (v['name'] ?? '').toString();
                    final displayName = '$prodName $vName'.trim();
                    if (displayName.toLowerCase().contains(_searchFilter) || barcode.contains(_searchFilter)) {
                      searchEntries.add({
                        'type': 'repack',
                        'doc': doc,
                        'displayName': displayName,
                        'variantName': vName,
                        'stock': ((v['stock'] ?? 0) as num).toDouble(),
                        'price': ((v['price'] ?? 0) as num).toDouble(),
                        'costPrice': ((v['costPrice'] ?? 0) as num).toDouble(),
                        'unit': 'Bks',
                      });
                    }
                  }
                } else if (prodMode == 'multilevel' && multiLevels.isNotEmpty) {
                  final totalBaseStock = (d['stock'] ?? 0).toDouble();
                  for (final lvl in multiLevels) {
                    final lvlName = (lvl['name'] ?? 'Pcs').toString();
                    final qtyPerUnit = ((lvl['qtyPerUnit'] ?? 1) as num).toDouble();
                    final displayName = '$prodName ($lvlName)';
                    if (displayName.toLowerCase().contains(_searchFilter) || barcode.contains(_searchFilter)) {
                      final avail = qtyPerUnit > 0 ? (totalBaseStock / qtyPerUnit).floorToDouble() : 0.0;
                      searchEntries.add({
                        'type': 'multilevel',
                        'doc': doc,
                        'displayName': displayName,
                        'unit': lvlName,
                        'qtyPerUnit': qtyPerUnit,
                        'availUnits': avail,
                        'totalBaseStock': totalBaseStock,
                        'price': ((lvl['price'] ?? 0) as num).toDouble(),
                        'costPrice': ((lvl['costPrice'] ?? 0) as num).toDouble(),
                      });
                    }
                  }
                } else {
                  if (prodName.toLowerCase().contains(_searchFilter) || barcode.contains(_searchFilter)) {
                    searchEntries.add({
                      'type': 'standard',
                      'doc': doc,
                    });
                  }
                }
              }
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 0. INDIKATOR LIVE: STATUS QRIS OTOMATIS & STATUS OWNER (ONLINE / OFFLINE)
                StreamBuilder<DocumentSnapshot>(
                  stream: FirebaseFirestore.instance.collection('stores').doc(widget.ownerId).snapshots(),
                  builder: (context, storeSnap) {
                    final sData = storeSnap.hasData && storeSnap.data!.exists
                        ? (storeSnap.data!.data() as Map<String, dynamic>)
                        : <String, dynamic>{};
                    final liveQris = (sData['qrisPayload'] ?? widget.qrisPayload).toString().trim();
                    final qrisBridgeActive = sData['qrisBridgeEnabled'] == true;
                    final hasQris = liveQris.isNotEmpty;
                    final qrisAutoReady = hasQris && qrisBridgeActive;

                    final ownerOnlineFlag = sData['ownerOnline'] == true;
                    final ownerLastSeenTs = sData['ownerLastSeen'] as Timestamp?;
                    final ownerIsOnline = ownerOnlineFlag &&
                        ownerLastSeenTs != null &&
                        DateTime.now().difference(ownerLastSeenTs.toDate()).inSeconds <= 180;

                    final Color qrisColor = qrisAutoReady
                        ? const Color(0xFF10B981)
                        : hasQris
                            ? const Color(0xFFF59E0B)
                            : const Color(0xFF64748B);
                    final String qrisLabel = qrisAutoReady
                        ? 'QRIS Otomatis: Siap'
                        : hasQris
                            ? 'QRIS: Verifikasi Manual'
                            : 'QRIS: Belum Diatur';

                    final Color ownerColor = ownerIsOnline ? const Color(0xFF10B981) : const Color(0xFFEF4444);
                    final String ownerLabel = ownerIsOnline ? 'Owner: Online' : 'Owner: Offline';

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: qrisColor.withOpacity(0.12),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: qrisColor.withOpacity(0.4)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  qrisAutoReady ? Icons.qr_code_2_rounded : Icons.qr_code_rounded,
                                  size: 14,
                                  color: qrisColor,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  qrisLabel,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: qrisColor,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: ownerColor.withOpacity(0.12),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: ownerColor.withOpacity(0.4)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: ownerColor,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  ownerLabel,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: ownerColor,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),

                // 1. BAR PENCARIAN & AUTO-SCAN BARCODE (BLUETOOTH / USB)
                TextField(
                  controller: _searchCtrl,
                  decoration: InputDecoration(
                    hintText: 'Cari nama barang atau langsung tembak barcode...',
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

                // 2. HASIL PENCARIAN INSTAN (HANYA MUNCUL SAAT USER MENGETIK)
                if (_searchFilter.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    constraints: const BoxConstraints(maxHeight: 260),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFF06B6D4).withOpacity(0.45)),
                    ),
                    child: searchEntries.isEmpty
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
                            itemCount: searchEntries.length,
                            separatorBuilder: (_, __) => const Divider(height: 1),
                            itemBuilder: (context, i) {
                              final entry = searchEntries[i];
                              final entryType = entry['type'] as String;
                              final doc = entry['doc'] as QueryDocumentSnapshot;

                              // A. ITEM PECAHAN REPACK (LANGSUNG PER ITEM: Gula Pasir 1/2 Kg, 1/4 Kg, dst.)
                              if (entryType == 'repack') {
                                final displayName = entry['displayName'] as String;
                                final variantName = entry['variantName'] as String;
                                final vStock = entry['stock'] as double;
                                final vPrice = entry['price'] as double;
                                final vCost = entry['costPrice'] as double;

                                void addRepackItem() {
                                  if (vStock <= 0) return;
                                  _searchCtrl.clear();
                                  setState(() => _searchFilter = '');
                                  _addToCart(
                                    productId: doc.id,
                                    name: displayName,
                                    unit: 'Bks',
                                    price: vPrice,
                                    costPrice: vCost,
                                    qtyToAdd: 1,
                                    stockPerQty: 1,
                                    maxStock: vStock,
                                    suffixKey: 'repack_$variantName',
                                    repackVariantName: variantName,
                                  );
                                }

                                return ListTile(
                                  dense: true,
                                  onTap: addRepackItem,
                                  title: Text(displayName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                                  subtitle: Text(
                                    '${formatRupiah(vPrice)}/Bks • Stok: ${formatQty(vStock)} Bks',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: vStock <= 0 ? Colors.red : const Color(0xFF10B981),
                                    ),
                                  ),
                                  trailing: ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF4F46E5),
                                      foregroundColor: Colors.white,
                                      elevation: 0,
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                      minimumSize: Size.zero,
                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                    ),
                                    onPressed: vStock > 0 ? addRepackItem : null,
                                    child: const Text('+ Bks', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                                  ),
                                );
                              }

                              // B. ITEM BERTINGKAT / MULTI-LEVEL (LANGSUNG PER TINGKATAN: Batang, Bungkus, Pres, Bal)
                              if (entryType == 'multilevel') {
                                final displayName = entry['displayName'] as String;
                                final lvlUnit = entry['unit'] as String;
                                final qtyPerUnit = entry['qtyPerUnit'] as double;
                                final availUnits = entry['availUnits'] as double;
                                final totalBaseStock = entry['totalBaseStock'] as double;
                                final lvlPrice = entry['price'] as double;
                                final lvlCost = entry['costPrice'] as double;

                                void addMultiItem() {
                                  if (availUnits <= 0) return;
                                  _searchCtrl.clear();
                                  setState(() => _searchFilter = '');
                                  _addToCart(
                                    productId: doc.id,
                                    name: displayName,
                                    unit: lvlUnit,
                                    price: lvlPrice,
                                    costPrice: lvlCost,
                                    qtyToAdd: 1,
                                    stockPerQty: qtyPerUnit,
                                    maxStock: totalBaseStock,
                                    suffixKey: 'lvl_$lvlUnit',
                                  );
                                }

                                return ListTile(
                                  dense: true,
                                  onTap: addMultiItem,
                                  title: Text(displayName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                                  subtitle: Text(
                                    '${formatRupiah(lvlPrice)}/$lvlUnit • Stok: ${formatQty(availUnits)} $lvlUnit',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: availUnits <= 0 ? Colors.red : const Color(0xFF10B981),
                                    ),
                                  ),
                                  trailing: ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF4F46E5),
                                      foregroundColor: Colors.white,
                                      elevation: 0,
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                      minimumSize: Size.zero,
                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                    ),
                                    onPressed: availUnits > 0 ? addMultiItem : null,
                                    child: Text('+ $lvlUnit', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                                  ),
                                );
                              }

                              // C. ITEM STANDAR / GROSIR+ECER / CURAH
                              final d = doc.data() as Map<String, dynamic>;
                              final prodName = (d['name'] ?? '').toString();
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
                                    name: prodName,
                                    unit: unit,
                                    price: price,
                                    costPrice: costPrice,
                                    maxStock: stock,
                                  );
                                } else {
                                  _addToCart(
                                    productId: doc.id,
                                    name: prodName,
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
                                title: Text(prodName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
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
                                            name: '$prodName (1 $effectivePackUnit)',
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

                // 3. HEADER DAFTAR BELANJA + TOMBOL PRINTER + NEXT PELANGGAN 1-KLIK
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.shopping_cart_rounded, color: Color(0xFF4F46E5), size: 20),
                        const SizedBox(width: 8),
                        Text(
                          'Daftar Belanja ($_totalLineItems item)',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: () => showQuickPrinterSetupDialog(
                            context: context,
                            storeName: widget.storeName,
                            onStateChanged: () {
                              if (mounted) setState(() {});
                            },
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: ThermalPrinterService.isConnected
                                  ? const Color(0xFF10B981).withOpacity(0.14)
                                  : const Color(0xFF4F46E5).withOpacity(0.08),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: ThermalPrinterService.isConnected
                                    ? const Color(0xFF10B981)
                                    : const Color(0xFF4F46E5).withOpacity(0.35),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  ThermalPrinterService.isConnected
                                      ? Icons.print_rounded
                                      : Icons.bluetooth_searching_rounded,
                                  size: 15,
                                  color: ThermalPrinterService.isConnected
                                      ? const Color(0xFF059669)
                                      : const Color(0xFF4F46E5),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  ThermalPrinterService.isConnected
                                      ? ThermalPrinterService.connectedPrinterName
                                      : 'Printer',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: ThermalPrinterService.isConnected
                                        ? const Color(0xFF059669)
                                        : const Color(0xFF4F46E5),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (_cart.isNotEmpty) ...[
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFFD97706),
                              side: const BorderSide(color: Color(0xFFF59E0B)),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                            icon: const Icon(Icons.pause_circle_outline_rounded, size: 16),
                            label: const Text('Next Pelanggan', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                            onPressed: _holdCurrentOrder,
                          ),
                          TextButton.icon(
                            icon: const Icon(Icons.delete_sweep_rounded, color: Colors.redAccent, size: 18),
                            label: const Text('Hapus', style: TextStyle(color: Colors.redAccent, fontSize: 12)),
                            onPressed: () => setState(() => _cart.clear()),
                          ),
                        ],
                      ],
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
                                      Icon(
                                        Icons.shopping_cart_outlined,
                                        size: 38,
                                        color: isDark ? Colors.grey.shade600 : Colors.grey.shade400,
                                      ),
                                      const SizedBox(height: 10),
                                      const Text(
                                        'Siap Melayani Transaksi',
                                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Ketik nama barang di atas atau langsung tembak barcode dengan scanner.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(fontSize: 12.5, color: Colors.grey.shade500, height: 1.4),
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        '${allDocs.length} produk terdaftar • Siap Scanner Bluetooth / USB',
                                        style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500, fontWeight: FontWeight.w600),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : LayoutBuilder(
                                builder: (context, constraints) {
                                  final borderColor = isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
                                  final headerBg = isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9);
                                  final zebraBg = isDark
                                      ? Colors.white.withOpacity(0.03)
                                      : const Color(0xFFF8FAFC);
                                  final tableWidth = constraints.maxWidth < 600 ? 600.0 : constraints.maxWidth;

                                  const colWidths = <int, TableColumnWidth>{
                                    0: FixedColumnWidth(42),
                                    1: FlexColumnWidth(3.0),
                                    2: FixedColumnWidth(164),
                                    3: FlexColumnWidth(1.45),
                                    4: FlexColumnWidth(1.55),
                                    5: FixedColumnWidth(42),
                                  };

                                  Widget headerCell(String text, {TextAlign align = TextAlign.left}) {
                                    return Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                      child: Text(
                                        text,
                                        textAlign: align,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 0.3,
                                          color: isDark ? Colors.white : const Color(0xFF0F172A),
                                        ),
                                      ),
                                    );
                                  }

                                  final tableContent = SizedBox(
                                    width: tableWidth,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        border: Border.all(color: borderColor, width: 1),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      clipBehavior: Clip.antiAlias,
                                      child: Column(
                                        children: [
                                          // Header kolom tetap (sticky)
                                          Table(
                                            columnWidths: colWidths,
                                            border: TableBorder(
                                              verticalInside: BorderSide(color: borderColor, width: 1),
                                              bottom: BorderSide(color: borderColor, width: 1.2),
                                            ),
                                            children: [
                                              TableRow(
                                                decoration: BoxDecoration(color: headerBg),
                                                children: [
                                                  headerCell('No', align: TextAlign.center),
                                                  headerCell('Nama Barang'),
                                                  headerCell('Qty', align: TextAlign.center),
                                                  headerCell('Harga Satuan', align: TextAlign.right),
                                                  headerCell('Total', align: TextAlign.right),
                                                  headerCell('', align: TextAlign.center),
                                                ],
                                              ),
                                            ],
                                          ),
                                          // Baris item yang bisa di-scroll
                                          Expanded(
                                            child: SingleChildScrollView(
                                              child: Table(
                                                columnWidths: colWidths,
                                                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                                                border: TableBorder(
                                                  horizontalInside: BorderSide(color: borderColor, width: 1),
                                                  verticalInside: BorderSide(color: borderColor, width: 1),
                                                  bottom: BorderSide(color: borderColor, width: 1),
                                                ),
                                                children: List.generate(_cart.length, (i) {
                                                  final item = _cart[i];
                                                  final fractional = isFractionalUnit(item.unit);
                                                  return TableRow(
                                                    decoration: BoxDecoration(
                                                      color: i.isOdd ? zebraBg : Colors.transparent,
                                                    ),
                                                    children: [
                                                      // 1. No
                                                      Padding(
                                                        padding: const EdgeInsets.symmetric(vertical: 10),
                                                        child: Text(
                                                          '${i + 1}',
                                                          textAlign: TextAlign.center,
                                                          style: TextStyle(
                                                            fontSize: 13,
                                                            fontWeight: FontWeight.w700,
                                                            color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                                                          ),
                                                        ),
                                                      ),
                                                      // 2. Nama Barang
                                                      Padding(
                                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                                        child: Text(
                                                          item.name,
                                                          style: const TextStyle(
                                                            fontWeight: FontWeight.bold,
                                                            fontSize: 14,
                                                          ),
                                                        ),
                                                      ),
                                                      // 3. Qty (- [angka] +)
                                                      Padding(
                                                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                                                        child: Row(
                                                          mainAxisAlignment: MainAxisAlignment.center,
                                                          mainAxisSize: MainAxisSize.min,
                                                          children: [
                                                            IconButton(
                                                              icon: const Icon(Icons.remove_circle_outline_rounded, size: 20),
                                                              padding: EdgeInsets.zero,
                                                              constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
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
                                                            Flexible(
                                                              child: InkWell(
                                                                borderRadius: BorderRadius.circular(8),
                                                                onTap: () => _showEditQtyDialog(i),
                                                                child: Container(
                                                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                                                  decoration: BoxDecoration(
                                                                    color: const Color(0xFF4F46E5).withOpacity(0.1),
                                                                    borderRadius: BorderRadius.circular(8),
                                                                    border: Border.all(color: const Color(0xFF4F46E5).withOpacity(0.35)),
                                                                  ),
                                                                  child: Text(
                                                                    '${formatQty(item.qty)} ${item.unit}',
                                                                    overflow: TextOverflow.ellipsis,
                                                                    style: const TextStyle(
                                                                      fontWeight: FontWeight.w800,
                                                                      fontSize: 12.5,
                                                                      color: Color(0xFF4F46E5),
                                                                    ),
                                                                  ),
                                                                ),
                                                              ),
                                                            ),
                                                            IconButton(
                                                              icon: const Icon(Icons.add_circle_outline_rounded, size: 20),
                                                              padding: EdgeInsets.zero,
                                                              constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                                                              onPressed: () {
                                                                final step = fractional ? 0.25 : 1.0;
                                                                final used = _usedStockForProduct(
                                                                  item.productId,
                                                                  repackVariantName: item.repackVariantName,
                                                                );
                                                                final needed = item.repackVariantName != null
                                                                    ? step
                                                                    : (step * item.stockPerQty);
                                                                if (used + needed <= item.maxStock + 0.0001) {
                                                                  setState(() => item.qty += step);
                                                                } else {
                                                                  ScaffoldMessenger.of(context).showSnackBar(
                                                                    const SnackBar(
                                                                      content: Text('Stok maksimal tercapai!'),
                                                                      backgroundColor: Colors.orange,
                                                                    ),
                                                                  );
                                                                }
                                                              },
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                      // 4. Harga Satuan
                                                      Padding(
                                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                                        child: Text(
                                                          formatRupiah(item.price),
                                                          textAlign: TextAlign.right,
                                                          style: TextStyle(
                                                            fontSize: 13.5,
                                                            fontWeight: FontWeight.w600,
                                                            color: isDark ? Colors.grey.shade300 : const Color(0xFF334155),
                                                          ),
                                                        ),
                                                      ),
                                                      // 5. Total per item
                                                      Padding(
                                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                                        child: Text(
                                                          formatRupiah(item.subTotal),
                                                          textAlign: TextAlign.right,
                                                          style: const TextStyle(
                                                            fontSize: 14,
                                                            fontWeight: FontWeight.w800,
                                                            color: Color(0xFF059669),
                                                          ),
                                                        ),
                                                      ),
                                                      // 6. Hapus
                                                      Center(
                                                        child: IconButton(
                                                          icon: const Icon(Icons.close_rounded, size: 18, color: Colors.redAccent),
                                                          tooltip: 'Hapus dari keranjang',
                                                          padding: EdgeInsets.zero,
                                                          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                                          onPressed: () => setState(() => _cart.removeAt(i)),
                                                        ),
                                                      ),
                                                    ],
                                                  );
                                                }),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );

                                  if (constraints.maxWidth < 600) {
                                    return SingleChildScrollView(
                                      scrollDirection: Axis.horizontal,
                                      child: SizedBox(
                                        width: tableWidth,
                                        height: constraints.maxHeight,
                                        child: tableContent,
                                      ),
                                    );
                                  }
                                  return tableContent;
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
          );

    return Padding(
      padding: const EdgeInsets.all(14.0),
      child: isWide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_heldOrders.isNotEmpty) heldOrdersPanel,
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1060),
                      child: mainKasirCard,
                    ),
                  ),
                ),
              ],
            )
          : Column(
              children: [
                if (_heldOrders.isNotEmpty) heldOrdersPanel,
                Expanded(child: mainKasirCard),
              ],
            ),
    );
  }
}
