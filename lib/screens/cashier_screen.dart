import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:barcode_scan2/barcode_scan2.dart';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/product.dart';
import '../controllers/cashier_controller.dart';
import 'review_transaction_screen.dart';
import '../theme/app_colors.dart';
import '../theme/glass_widgets.dart';
import '../helpers/session_manager.dart';
import '../helpers/search_helper.dart';
import '../helpers/app_notification.dart';

class CartItem {
  final Product product;
  double qty;
  bool isGrosir;
  int sellPrice;
  int agreedPriceTotal;
  int capitalPrice;
  String unitName;
  double stockDeduction;

  CartItem({
    required this.product,
    required this.qty,
    required this.isGrosir,
    required this.sellPrice,
    required this.agreedPriceTotal,
    required this.capitalPrice,
    required this.unitName,
    required this.stockDeduction,
  });

  Map<String, dynamic> toMap() => {
    'product': product.toMap(),
    'qty': qty,
    'is_grosir': isGrosir,
    'sell_price': sellPrice,
    'agreed_price_total': agreedPriceTotal,
    'capital_price': capitalPrice,
    'unit_name': unitName,
    'stock_deduction': stockDeduction,
  };

  factory CartItem.fromMap(Map<String, dynamic> map) => CartItem(
    product: Product.fromMap(map['product']),
    qty: map['qty'],
    isGrosir: map['is_grosir'],
    sellPrice: map['sell_price'],
    agreedPriceTotal: map['agreed_price_total'],
    capitalPrice: map['capital_price'],
    unitName: map['unit_name'],
    stockDeduction: map['stock_deduction'],
  );
}

class CashierScreen extends StatefulWidget {
  const CashierScreen({super.key});
  @override
  State<CashierScreen> createState() => _CashierScreenState();
}

class _CashierScreenState extends State<CashierScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _searchController = TextEditingController();

  final ScrollController _scrollControllerKayu = ScrollController();
  final ScrollController _scrollControllerBangunan = ScrollController();

  final CashierController _controller = CashierController();
  StreamSubscription<List<Product>>? _productsSub;

  List<Product> _allProducts = [];
  List<Product> _kayuList = [];
  List<Product> _bangunanList = [];
  String _searchQuery = "";
  bool _isSearching = false;

  List<CartItem> _cart = [];

  String _selectedKayuCategory = "Semua";
  String _selectedBangunanCategory = "Semua";
  String _sortByKayu = "A-Z";
  String _sortByBangunan = "A-Z";

  List<String> _listKategoriKayu = [
    "Semua",
    "Kayu Mal / Papan Cor",
    "Kayu Dam / Dam-daman",
    "Kayu Kusen",
    "Kayu Kaso / Usuk",
    "Kayu Balok",
    "Reng",
    "Kayu Tunjang / Dolken",
    "Lain-lain",
  ];
  List<String> _listKategoriBangunan = [
    "Semua",
    "Semen & Pasir",
    "Triplek & GRC",
    "Besi & Baja",
    "Paku & Baut",
    "Cat & Thinner",
    "Pipa & PVC",
    "Atap & Seng",
    "Alat Tukang",
    "Kelistrikan",
    "Lain-lain",
    "Aksesoris",
  ];

  final List<String> _listSortOptions = [
    "A-Z",
    "Baru Ditambahkan",
    "Sering Dibeli",
    "Ada Titipan",
    "Stok Kosong",
  ];

  bool get _isOwner => SessionManager().isOwner;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging) setState(() {});
    });
    _startRealtimeProducts();
    _syncCart(); // MUAT KERANJANG PERMANEN
    _loadCustomCategories();
  }

  void _startRealtimeProducts() {
    _productsSub?.cancel();
    _productsSub = _controller.watchAllProducts().listen(
      (data) {
        if (!mounted) return;
        _applyFreshProducts(data);
      },
      onError: (_) {
        _loadProducts();
      },
    );
  }

  void _applyFreshProducts(List<Product> data) {
    final Map<int, Product> byId = {
      for (final p in data)
        if (p.id != null) p.id!: p,
    };
    bool cartChanged = false;
    final List<CartItem> reconciledCart = [];
    for (final item in _cart) {
      final int? pid = item.product.id;
      if (pid == null) {
        reconciledCart.add(item);
        continue;
      }
      final Product? latest = byId[pid];
      if (latest == null) {
        // Produk sudah diarsipkan/dihapus dari Gudang -> keluarkan dari keranjang
        cartChanged = true;
        continue;
      }
      reconciledCart.add(
        CartItem(
          product: latest,
          qty: item.qty,
          isGrosir: item.isGrosir,
          sellPrice: item.sellPrice,
          agreedPriceTotal: item.agreedPriceTotal,
          capitalPrice: item.capitalPrice,
          unitName: item.unitName,
          stockDeduction: item.stockDeduction,
        ),
      );
    }

    setState(() {
      _allProducts = data;
      if (_cart.isNotEmpty) {
        _cart = reconciledCart;
      }
      _applyFilters();
    });
    if (cartChanged) {
      _saveCart();
    }
  }

  // 🔥 LOAD KATEGORI CUSTOM DARI SHARED PREFERENCES 🔥
  Future<void> _loadCustomCategories() async {
    final prefs = await SharedPreferences.getInstance();
    final customKayu = prefs.getStringList('custom_cat_kayu') ?? [];
    final customBgn = prefs.getStringList('custom_cat_bgn') ?? [];
    if (mounted) {
      setState(() {
        for (var cat in customKayu) {
          if (!_listKategoriKayu.contains(cat)) _listKategoriKayu.add(cat);
        }
        for (var cat in customBgn) {
          if (!_listKategoriBangunan.contains(cat)) _listKategoriBangunan.add(cat);
        }
      });
    }
  }

  @override
  void dispose() {
    _productsSub?.cancel();
    _scrollControllerKayu.dispose();
    _scrollControllerBangunan.dispose();
    _searchController.dispose();
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _saveCart() async {
    final prefs = await SharedPreferences.getInstance();
    final String encodedData = jsonEncode(
      _cart.map((item) => item.toMap()).toList(),
    );
    await prefs.setString('cashier_cart', encodedData);
  }

  // 🔥 BOM PEMBERSIH & SINKRONISASI MUTLAK 🔥
  Future<void> _syncCart() async {
    final prefs = await SharedPreferences.getInstance();
    final String? encodedData = prefs.getString('cashier_cart');
    setState(() {
      if (encodedData != null) {
        try {
          final List<dynamic> decodedData = jsonDecode(encodedData);
          _cart = decodedData.map((item) => CartItem.fromMap(item)).toList();
        } catch (e) {
          _cart.clear();
        }
      } else {
        _cart.clear(); // JIKA BRANKAS KOSONG, BERSIHKAN LAYAR!
      }
    });
  }

  Future<void> _scanBarcode() async {
    try {
      var result = await BarcodeScanner.scan();
      String code = result.rawContent;
      if (code.isNotEmpty) {
        Product? foundProduct;
        for (var p in _allProducts) {
          if (p.barcode == code) {
            foundProduct = p;
            break;
          }
        }

        if (foundProduct != null) {
          double stockInCart = _cart
              .where((c) => c.product.id == foundProduct!.id)
              .fold(0.0, (sum, item) => sum + item.stockDeduction);
          double physicalNow = double.parse(
            (foundProduct.physicalStock - stockInCart).toStringAsFixed(2),
          );

          if (physicalNow <= 0) {
            AppNotification.show(context, message: "Fisik di depot habis! (Sudah masuk keranjang)", type: AppNotificationType.error);
          } else {
            _showQuickAddDialog(foundProduct, foundProduct.name, physicalNow);
          }
        } else {
          AppNotification.show(context, message: "Produk dengan Barcode tersebut tidak ditemukan!", type: AppNotificationType.error);
        }
      }
    } catch (e) {
      AppNotification.show(context, message: "Error Kamera/Barcode: $e", type: AppNotificationType.error);
    }
  }

  Future<void> _loadProducts() async {
    final data = await _controller.getAllProducts();
    if (!mounted) return;
    _applyFreshProducts(data);
  }

  // 🔥 NATURAL COMPARE: SUPPORT PECAHAN (1/2, 3/4, 1 1/2) 🔥
  int _naturalCompare(String a, String b) {
    List<Object> parseTokens(String s) {
      List<Object> tokens = [];
      final regExp = RegExp(r'(\d+\s+\d+/\d+)|(\d+/\d+)|(\d+)|(\D+)');
      for (var m in regExp.allMatches(s.toLowerCase())) {
        String part = m.group(0)!;
        if (m.group(1) != null) {
          var parts = part.split(RegExp(r'\s+'));
          int whole = int.parse(parts[0]);
          var frac = parts[1].split('/');
          tokens.add(whole + int.parse(frac[0]) / int.parse(frac[1]));
        } else if (m.group(2) != null) {
          var frac = part.split('/');
          tokens.add(int.parse(frac[0]) / int.parse(frac[1]));
        } else if (m.group(3) != null) {
          tokens.add(double.parse(part));
        } else {
          tokens.add(part);
        }
      }
      return tokens;
    }

    var tokensA = parseTokens(a);
    var tokensB = parseTokens(b);

    for (int i = 0; i < tokensA.length && i < tokensB.length; i++) {
      var tA = tokensA[i];
      var tB = tokensB[i];
      if (tA is double && tB is double) {
        int cmp = tA.compareTo(tB);
        if (cmp != 0) return cmp;
      } else if (tA is String && tB is String) {
        int cmp = tA.compareTo(tB);
        if (cmp != 0) return cmp;
      } else {
        return tA is double ? -1 : 1;
      }
    }
    return tokensA.length.compareTo(tokensB.length);
  }

  void _sortList(List<Product> list, String sortBy) {
    if (_searchQuery.isNotEmpty) {
      list.sort((a, b) {
        int scoreA1 = SearchHelper.calculateRelevance(_searchQuery, a.name);
        int scoreA2 = a.barcode != null ? SearchHelper.calculateRelevance(_searchQuery, a.barcode!) : 0;
        int scoreA = scoreA1 > scoreA2 ? scoreA1 : scoreA2;

        int scoreB1 = SearchHelper.calculateRelevance(_searchQuery, b.name);
        int scoreB2 = b.barcode != null ? SearchHelper.calculateRelevance(_searchQuery, b.barcode!) : 0;
        int scoreB = scoreB1 > scoreB2 ? scoreB1 : scoreB2;

        if (scoreA != scoreB) return scoreB.compareTo(scoreA);
        return _naturalCompare(a.name, b.name);
      });
      return;
    }

    if (sortBy == "Baru Ditambahkan") {
      list.sort((a, b) => (b.id ?? 0).compareTo(a.id ?? 0));
    } else if (sortBy == "Sering Dibeli") {
      list.sort((a, b) {
        int cmp = a.orderIndex.compareTo(b.orderIndex);
        if (cmp == 0) return _naturalCompare(a.name, b.name);
        return cmp;
      });
    } else if (sortBy == "Ada Titipan") {
      list.sort((a, b) {
        if (a.reservedStock > 0 && b.reservedStock <= 0) return -1;
        if (a.reservedStock <= 0 && b.reservedStock > 0) return 1;
        int cmp = b.reservedStock.compareTo(a.reservedStock);
        if (cmp != 0) return cmp;
        return _naturalCompare(a.name, b.name);
      });
    } else if (sortBy == "Stok Kosong") {
      list.sort((a, b) {
        if (a.physicalStock <= 0 && b.physicalStock > 0) return -1;
        if (a.physicalStock > 0 && b.physicalStock <= 0) return 1;
        return _naturalCompare(a.name, b.name);
      });
    } else {
      list.sort((a, b) => _naturalCompare(a.name, b.name));
    }
  }

  void _applyFilters() {
    List<Product> temp = _allProducts.where((p) {
      return SearchHelper.smartSearch(_searchQuery, p.name) ||
          (p.barcode != null &&
              SearchHelper.smartSearch(_searchQuery, p.barcode!));
    }).toList();

    _kayuList = temp.where((p) {
      bool isKayuType =
          p.type == 'KAYU' || p.type == 'RENG' || p.type == 'BULAT';
      if (!isKayuType) return false;
      if (_selectedKayuCategory == "Semua") return true;
      return p.category == _selectedKayuCategory;
    }).toList();

    _bangunanList = temp.where((p) {
      bool isBangunanType = p.type == 'BANGUNAN';
      if (!isBangunanType) return false;
      if (_selectedBangunanCategory == "Semua") return true;
      return p.category == _selectedBangunanCategory;
    }).toList();

    _sortList(_kayuList, _sortByKayu);
    _sortList(_bangunanList, _sortByBangunan);
    setState(() {});
  }

  String _fmtQtyClean(double value) {
    final double normalized = value == 0 ? 0.0 : value;
    if (normalized == normalized.roundToDouble()) {
      return normalized.round().toString();
    }
    return normalized.toStringAsFixed(2);
  }

  void _showQuickAddDialog(Product p, String displayName, double maxPhysical) {
    final double netFreeNow = double.parse(
      (maxPhysical - p.reservedStock).toStringAsFixed(2),
    );
    final TextEditingController qtyCtrl = TextEditingController(text: "1");

    int unitMode = 0;

    if (p.type == 'RENG' && p.packContent > 0)
      unitMode = 1;
    else if (p.type == 'KAYU')
      unitMode = 0;

    String profitInfo = "";
    Color profitColor = AppColors.textGrey;

    // 🔥 FITUR HARGA CUSTOM PER SATUAN 🔥
    bool _userEditedPrice = false;
    int _customUnitPrice = 0;

    String getUnitLabel(int mode) {
      if (p.type == 'RENG') {
        if (mode == 0) return "Batang";
        if (mode == 1) return "Ikat";
        return "m³";
      }
      if (p.type == 'KAYU') return mode == 0 ? "Batang" : "m³";
      if (p.type == 'BANGUNAN')
        return mode == 0 ? (p.dimensions ?? "Pcs") : (p.grosirUnit ?? "Dus");
      return "Batang";
    }

    int getSellPrice(int mode) {
      if (p.type == 'RENG') {
        if (mode == 0) return p.sellPriceUnit;
        if (mode == 1) return (p.sellPriceUnit * p.packContent).round();
        return p.sellPriceCubic;
      }
      if (p.type == 'KAYU')
        return mode == 0 ? p.sellPriceUnit : p.sellPriceCubic;
      if (p.type == 'BANGUNAN')
        return mode == 0
            ? p.sellPriceUnit
            : (p.sellPriceCubic > 0
                  ? p.sellPriceCubic
                  : (p.sellPriceUnit * p.packContent).round());
      return p.sellPriceUnit;
    }

    int getCapitalPrice(int mode) {
      if (p.type == 'RENG') {
        if (mode == 0) return p.buyPriceUnit;
        if (mode == 1) return (p.buyPriceUnit * p.packContent).round();
        return p.buyPriceCubic;
      }
      if (p.type == 'KAYU') return mode == 0 ? p.buyPriceUnit : p.buyPriceCubic;
      if (p.type == 'BANGUNAN')
        return mode == 0
            ? p.buyPriceUnit
            : (p.buyPriceCubic > 0
                  ? p.buyPriceCubic
                  : (p.buyPriceUnit * p.packContent).round());
      return p.buyPriceUnit;
    }

    double getStockDeduction(double q, int mode) {
      if (p.type == 'RENG') {
        if (mode == 0) return q;
        if (mode == 1) return (q * p.packContent);
        if (mode == 2) {
          double vol = 0;
          if (p.dimensions == '2x3')
            vol = 24.0;
          else if (p.dimensions == '3x4')
            vol = 48.0;
          if (vol > 0) {
            int bpk = (10000 / vol).ceil();
            return (q * bpk);
          }
        }
        return q;
      } else if (p.type == 'KAYU') {
        if (mode == 0) return q;
        if (mode == 1) {
          double vol = 0;
          if (p.dimensions != null && p.dimensions!.contains('x')) {
            var d = p.dimensions!.split('x');
            if (d.length >= 3) {
              double t = double.tryParse(d[0]) ?? 0;
              double l = double.tryParse(d[1]) ?? 0;
              double pjg = double.tryParse(d[2]) ?? 0;
              vol = (t * l * pjg);
            }
          }
          if (vol > 0) {
            int bpk = (10000 / vol).ceil();
            return (q * bpk);
          }
        }
        return q;
      } else {
        if (mode == 1) return (q * p.packContent);
        return q; 
      }
    }

    // 🔥 HARGA EFEKTIF: Gunakan harga custom jika user sudah edit, atau harga asli gudang 🔥
    int getEffectiveUnitPrice(int mode) {
      if (_userEditedPrice) return _customUnitPrice;
      return getSellPrice(mode);
    }

    final TextEditingController totalPriceCtrl = TextEditingController(
      text: NumberFormat('#,###', 'id_ID').format(getSellPrice(unitMode)),
    );

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          void calculateTotalFromQty() {
            double q = double.tryParse(qtyCtrl.text.replaceAll(',', '.')) ?? 0;
            int total = (q * getEffectiveUnitPrice(unitMode)).round();
            totalPriceCtrl.text = NumberFormat('#,###', 'id_ID').format(total);
          }

          void calculateMarginOnly() {
            double q = double.tryParse(qtyCtrl.text.replaceAll(',', '.')) ?? 0;
            int inputTotal =
                int.tryParse(totalPriceCtrl.text.replaceAll('.', '')) ?? 0;
            int totalModal = (q * getCapitalPrice(unitMode))
                .round(); // HARGA MODAL PECAHAN
            int margin = inputTotal - totalModal;

            if (margin < 0) {
              profitInfo = "AWAS RUGI: ${_formatRp(margin)}";
              profitColor = AppColors.statusRed;
            } else {
              profitInfo = "Estimasi Untung: ${_formatRp(margin)}";
              profitColor = AppColors.statusGreen;
            }
          }

          // 🔥 Ketika user edit harga total manual, tangkap harga custom per unit 🔥
          void onTotalPriceManuallyEdited() {
            double q = double.tryParse(qtyCtrl.text.replaceAll(',', '.')) ?? 0;
            int inputTotal = int.tryParse(totalPriceCtrl.text.replaceAll('.', '')) ?? 0;
            if (q > 0) {
              _customUnitPrice = (inputTotal / q).round();
              _userEditedPrice = true;
            }
            calculateMarginOnly();
          }

          // 🔥 Reset ke harga asli gudang 🔥
          void resetToOriginalPrice() {
            _userEditedPrice = false;
            _customUnitPrice = 0;
            calculateTotalFromQty();
            calculateMarginOnly();
          }

          if (profitInfo.isEmpty) calculateMarginOnly();

          Widget buildChip(String label, int modeValue) {
            bool isSelected = modeValue == unitMode;
            return ChoiceChip(
              label: Text(label),
              selected: isSelected,
              selectedColor: AppColors.menuTealBg,
              labelStyle: TextStyle(
                color: isSelected ? AppColors.menuTealIcon : AppColors.textGrey,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
              onSelected: (v) {
                setDialogState(() {
                  unitMode = modeValue;
                  // Reset harga custom saat ganti satuan
                  _userEditedPrice = false;
                  _customUnitPrice = 0;
                  calculateTotalFromQty();
                  calculateMarginOnly();
                });
              },
            );
          }

          return Dialog(
            backgroundColor: AppColors.pureWhite,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            child: Container(
              padding: const EdgeInsets.all(20),
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.85,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      "Tambah ke Keranjang",
                      style: TextStyle(color: AppColors.textGrey, fontSize: 12),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      displayName,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                        color: AppColors.primaryNavy,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      "Fisik di Depot: ${_fmtQtyClean(maxPhysical)}",
                      style: TextStyle(
                        fontSize: 13,
                        color: maxPhysical <= 0
                            ? AppColors.statusRed
                            : AppColors.textDark,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (p.reservedStock > 0) ...[
                      const SizedBox(height: 6),
                      if (netFreeNow < 0)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.menuRoseBg,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.menuRoseBorder),
                          ),
                          child: Text(
                            "Titipan: ${p.reservedStockDisplay} • Stok diputar (kurang ${_fmtQtyClean(-netFreeNow)} utk titipan). Tetap bisa dijual selama fisik tersedia.",
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppColors.menuRoseIcon,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        )
                      else
                        Text(
                          "Titipan: ${p.reservedStockDisplay}  •  Bebas Jual: ${_fmtQtyClean(netFreeNow)}",
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppColors.menuAmberIcon,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                    ],
                    const SizedBox(height: 20),

                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (p.type == 'RENG') ...[
                            buildChip("Batang", 0),
                            const SizedBox(width: 8),
                            buildChip("Ikat", 1),
                            const SizedBox(width: 8),
                            buildChip("m³", 2),
                          ] else if (p.type == 'KAYU') ...[
                            buildChip("Batang", 0),
                            const SizedBox(width: 10),
                            buildChip("m³", 1),
                          ] else if (p.type == 'BANGUNAN') ...[
                            buildChip(p.dimensions ?? "Eceran", 0),
                            if (p.packContent > 1) ...[
                              const SizedBox(width: 10),
                              buildChip(p.grosirUnit ?? "Grosir", 1),
                            ],
                          ] else ...[
                            buildChip("Batang", 0),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),

                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          icon: const Icon(
                            Icons.remove_circle,
                            color: AppColors.statusRed,
                            size: 36,
                          ),
                          onPressed: () {
                            double c =
                                double.tryParse(
                                  qtyCtrl.text.replaceAll(',', '.'),
                                ) ??
                                0;
                            if (c > 1)
                              qtyCtrl.text = (c - 1).toStringAsFixed(0);
                            else if (c > 0.1)
                              qtyCtrl.text = (c - 0.1).toStringAsFixed(2);
                            calculateTotalFromQty();
                            calculateMarginOnly();
                            setDialogState(() {});
                          },
                        ),
                        SizedBox(
                          width: 80,
                          child: TextField(
                            controller: qtyCtrl,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: AppColors.primaryNavy,
                            ),
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            onChanged: (v) {
                              calculateTotalFromQty();
                              calculateMarginOnly();
                              setDialogState(() {});
                            },
                            decoration: InputDecoration(
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              contentPadding: const EdgeInsets.all(5),
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.add_circle,
                            color: AppColors.statusGreen,
                            size: 36,
                          ),
                          onPressed: () {
                            double c =
                                double.tryParse(
                                  qtyCtrl.text.replaceAll(',', '.'),
                                ) ??
                                0;
                            qtyCtrl.text = (c + 1).toStringAsFixed(0);
                            calculateTotalFromQty();
                            calculateMarginOnly();
                            setDialogState(() {});
                          },
                        ),
                      ],
                    ),
                    Text(
                      getUnitLabel(unitMode),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: AppColors.textGrey,
                      ),
                    ),
                    const SizedBox(height: 20),

                    const Text(
                      "Harga Total",
                      style: TextStyle(
                        color: AppColors.menuTealIcon,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 5),
                    TextField(
                      controller: totalPriceCtrl,
                      textAlign: TextAlign.center,
                      keyboardType: TextInputType.number,
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primaryNavy,
                      ),
                      decoration: InputDecoration(
                        prefixText: "Rp ",
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        filled: true,
                        fillColor: AppColors.backgroundWhite,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        CurrencyInputFormatter(),
                      ],
                      onChanged: (v) =>
                          setDialogState(() => onTotalPriceManuallyEdited()),
                    ),

                    // 🔥 INFO HARGA CUSTOM + TOMBOL RESET 🔥
                    if (_userEditedPrice) ...[
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.edit, size: 14, color: AppColors.secondaryNavy),
                          const SizedBox(width: 4),
                          Text(
                            "Harga custom: ${_formatRp(_customUnitPrice)}/${getUnitLabel(unitMode)}",
                            style: const TextStyle(
                              color: AppColors.secondaryNavy,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(width: 6),
                          GestureDetector(
                            onTap: () => setDialogState(() => resetToOriginalPrice()),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppColors.statusRed.withOpacity(0.1),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text(
                                "Reset",
                                style: TextStyle(
                                  color: AppColors.statusRed,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],

                    if (_isOwner) ...[
                      const SizedBox(height: 8),
                      Text(
                        profitInfo,
                        style: TextStyle(
                          color: profitColor,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                    ],

                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onPressed: () => Navigator.pop(ctx),
                            child: Text(
                              "Batal",
                              style: TextStyle(color: AppColors.textGrey),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primaryNavy,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onPressed: () {
                              double finalQty =
                                  double.tryParse(
                                    qtyCtrl.text.replaceAll(',', '.'),
                                  ) ??
                                  1;
                              int finalTotal =
                                  int.tryParse(
                                    totalPriceCtrl.text.replaceAll('.', ''),
                                  ) ??
                                  0;
                              double requiredStock = getStockDeduction(
                                finalQty,
                                unitMode,
                              );

                              if (requiredStock > maxPhysical) {
                                if (mounted) {
                                  showDialog(
                                    context: context,
                                    builder: (c) => AlertDialog(
                                      backgroundColor: AppColors.pureWhite,
                                      title: const Text(
                                        "Stok Fisik Kurang!",
                                        style: TextStyle(
                                          color: AppColors.statusRed,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      content: Text(
                                        "Butuh dimasukkan: $requiredStock\nSisa Fisik di Depot: ${_fmtQtyClean(maxPhysical)}",
                                        style: TextStyle(
                                          color: AppColors.textDark,
                                        ),
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () => Navigator.pop(c),
                                          child: const Text(
                                            "OK",
                                            style: TextStyle(
                                              color: AppColors.primaryNavy,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }
                                return;
                              }

                              int finalSellPrice = finalQty > 0
                                  ? (finalTotal / finalQty).round()
                                  : 0;

                              setState(() {
                                _cart.add(
                                  CartItem(
                                    product: p,
                                    qty: finalQty,
                                    isGrosir: unitMode > 0,
                                    sellPrice: finalSellPrice,
                                    agreedPriceTotal: finalTotal,
                                    capitalPrice: getCapitalPrice(unitMode),
                                    unitName: getUnitLabel(unitMode),
                                    stockDeduction: requiredStock,
                                  ),
                                );
                                _saveCart();
                              });
                              Navigator.pop(ctx);
                            },
                            child: const Text(
                              "MASUKKAN",
                              style: TextStyle(
                                color: AppColors.accentGold,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  int get _cartTotal {
    return _cart.fold(0, (sum, item) => sum + item.agreedPriceTotal);
  }

  Future<void> _goToReviewTransaction() async {
    List<Map<String, dynamic>> structuredCart = _cart.map((item) {
      return {
        'product_id': item.product.id,
        'product_name': item.product.name,
        'product_type': item.product.type,
        'dimensions': item.product.dimensions, // 🔥 FIX: Sertakan dimensi
        'quantity': item.stockDeduction,
        'request_qty': item.qty,
        'unit_type': item.unitName,
        'sell_price': item.sellPrice,
        'agreed_total': item.agreedPriceTotal,
        'capital_price': item.capitalPrice,
        // 🔥 FIX BUG PROFIT: MODAL DIKALI QUANTITY PECAHAN! BUKAN DIKALI PEMBULATAN FISIK! 🔥
        'capital_total': (item.capitalPrice * item.qty).round(),
        'product_obj': item.product,
        'is_grosir': item.isGrosir,
      };
    }).toList();

    final returnedCart = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ReviewTransactionScreen(
          cartItems: structuredCart,
          totalPrice: _cartTotal,
          discount: 0,
        ),
      ),
    );

    if (returnedCart != null && returnedCart is List<Map<String, dynamic>>) {
      setState(() {
        _cart = returnedCart.map((mapItem) {
          return CartItem(
            product: mapItem['product_obj'] as Product,
            qty: (mapItem['request_qty'] as num).toDouble(),
            isGrosir: mapItem['is_grosir'] ?? false,
            sellPrice: mapItem['sell_price'] as int,
            agreedPriceTotal: mapItem['agreed_total'] as int,
            capitalPrice: mapItem['capital_price'] as int,
            stockDeduction: (mapItem['quantity'] as num).toDouble(),
            unitName: mapItem['unit_type'] as String,
          );
        }).toList();
      });
      _saveCart();
    } else {
      // 🔥 PAKSA SINKRONISASI JIKA TRANSAKSI SUKSES ATAU KELUAR 🔥
      _syncCart();
      _loadProducts();
    }
  }

  void _showCartPreviewSheet() {
    if (_cart.isEmpty) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          return DraggableScrollableSheet(
            initialChildSize: 0.65,
            minChildSize: 0.4,
            maxChildSize: 0.9,
            builder: (_, scrollCtrl) => Container(
              decoration: const BoxDecoration(
                color: AppColors.pureWhite,
                borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
              ),
              child: Column(
                children: [
                  Container(
                    margin: const EdgeInsets.only(top: 10, bottom: 8),
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(2)),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          "Keranjang Belanja (${_cart.length})",
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: AppColors.primaryNavy),
                        ),
                        TextButton.icon(
                          onPressed: () {
                            setState(() => _cart.clear());
                            _saveCart();
                            Navigator.pop(ctx);
                          },
                          icon: const Icon(Icons.delete_sweep, color: AppColors.statusRed, size: 18),
                          label: const Text("Kosongkan", style: TextStyle(color: AppColors.statusRed, fontWeight: FontWeight.bold, fontSize: 12)),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: _cart.isEmpty
                        ? Center(child: Text("Keranjang kosong.", style: TextStyle(color: AppColors.textGrey)))
                        : ListView.separated(
                            controller: scrollCtrl,
                            padding: const EdgeInsets.all(16),
                            itemCount: _cart.length,
                            separatorBuilder: (_, __) => const Divider(height: 12),
                            itemBuilder: (_, idx) {
                              final c = _cart[idx];
                              String qtyStr = c.qty == c.qty.toInt() ? c.qty.toInt().toString() : c.qty.toString();
                              String pName = c.product.name.replaceAll(RegExp(r'Kelas \d+\s?'), '').replaceAll('()', '').trim();

                              return Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(pName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.primaryNavy)),
                                        const SizedBox(height: 2),
                                        Text("$qtyStr ${c.unitName}  •  ${_formatRp(c.sellPrice)}/${c.unitName}", style: TextStyle(fontSize: 12, color: AppColors.textGrey)),
                                      ],
                                    ),
                                  ),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(_formatRp(c.agreedPriceTotal), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: AppColors.primaryNavy)),
                                      const SizedBox(height: 4),
                                      InkWell(
                                        onTap: () {
                                          setState(() => _cart.removeAt(idx));
                                          _saveCart();
                                          if (_cart.isEmpty) {
                                            Navigator.pop(ctx);
                                          } else {
                                            setSheetState(() {});
                                          }
                                        },
                                        child: const Padding(
                                          padding: EdgeInsets.all(4),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(Icons.delete_outline, color: AppColors.statusRed, size: 16),
                                              SizedBox(width: 2),
                                              Text("Hapus", style: TextStyle(fontSize: 11, color: AppColors.statusRed, fontWeight: FontWeight.bold)),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              );
                            },
                          ),
                  ),
                  GlassDock(
                    child: Row(
                      children: [
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text("Total Tagihan:", style: TextStyle(fontSize: 11, color: AppColors.textGrey, fontWeight: FontWeight.bold)),
                            Text(_formatRp(_cartTotal), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.primaryNavy)),
                          ],
                        ),
                        const Spacer(),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primaryNavy,
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          onPressed: () {
                            Navigator.pop(ctx);
                            _goToReviewTransaction();
                          },
                          icon: const Icon(Icons.shopping_cart_checkout, color: AppColors.accentGold),
                          label: Text("LANJUT BAYAR (${_cart.length})", style: const TextStyle(color: AppColors.accentGold, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    bool isTabKayu = _tabController.index == 0;

    return Scaffold(
      backgroundColor: AppColors.liquidBackground,
      appBar: AppBar(
        systemOverlayStyle: SystemUiOverlayStyle.dark,
        title: _isSearching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                cursorColor: AppColors.secondaryNavy,
                style: TextStyle(
                  color: AppColors.textDark,
                  fontWeight: FontWeight.bold,
                ),
                decoration: InputDecoration(
                  hintText: "Cari Produk / Scan...",
                  hintStyle: TextStyle(color: AppColors.textGrey),
                  border: InputBorder.none,
                  filled: false,
                ),
                onChanged: (v) => setState(() {
                  _searchQuery = v;
                  _applyFilters();
                }),
              )
            : Text(
                "Kasir Toko",
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: AppColors.textDark,
                ),
              ),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        foregroundColor: AppColors.textDark,
        elevation: 0,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Tooltip(
              message: "Scan Barcode",
              child: InkWell(
                onTap: _scanBarcode,
                borderRadius: BorderRadius.circular(11),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.menuBlueBg,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: AppColors.menuBlueBorder),
                  ),
                  child: const Icon(
                    LucideIcons.scanBarcode,
                    color: AppColors.menuBlueIcon,
                    size: 19,
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Tooltip(
              message: "Cari Produk",
              child: InkWell(
                onTap: () {
                  setState(() {
                    _isSearching = !_isSearching;
                    if (!_isSearching) {
                      _searchController.clear();
                      _searchQuery = "";
                      _applyFilters();
                    }
                  });
                },
                borderRadius: BorderRadius.circular(11),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.menuAmberBg,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: AppColors.menuVioletBorder),
                  ),
                  child: Icon(
                    _isSearching ? LucideIcons.x : LucideIcons.search,
                    color: AppColors.menuAmberIcon,
                    size: 19,
                  ),
                ),
              ),
            ),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(54),
          child: Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(
                bottom: BorderSide(color: Color(0xFFECEEF5), width: 1.0),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
            child: Container(
              height: 42,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: AppColors.surfaceGrey,
                borderRadius: BorderRadius.circular(14),
              ),
              child: TabBar(
                controller: _tabController,
                indicator: BoxDecoration(
                  color: AppColors.secondaryNavy,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x262563EB),
                      blurRadius: 8,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                indicatorSize: TabBarIndicatorSize.tab,
                dividerColor: Colors.transparent,
                labelColor: Colors.white,
                unselectedLabelColor: AppColors.textGrey,
                tabs: const [
                  Tab(
                    child: Text(
                      "Kayu & Reng",
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                  ),
                  Tab(
                    child: Text(
                      "Bangunan",
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: LiquidAmbientBackground(
        child: Column(
          children: [
            LiquidEntrance(
              delayMs: 30,
              durationMs: 380,
              offsetY: 16,
              child: ResponsiveLayout.constrained(
                context: context,
                maxWidth: 1120,
                child: GlassContainer(
                borderRadius: 20,
                margin: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      borderRadius: BorderRadius.circular(18),
                      dropdownColor: Theme.of(context).cardColor,
                      icon: const Icon(
                        LucideIcons.chevronDown,
                        size: 16,
                        color: AppColors.primaryNavy,
                      ),
                      style: const TextStyle(
                        color: AppColors.primaryNavy,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                      decoration: InputDecoration(
                        labelText: "Kategori",
                        labelStyle: TextStyle(
                          color: AppColors.textGrey,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                        prefixIcon: const Icon(
                          LucideIcons.listFilter,
                          size: 15,
                          color: AppColors.secondaryNavy,
                        ),
                        prefixIconConstraints: const BoxConstraints(
                          minWidth: 34,
                          minHeight: 0,
                        ),
                        filled: true,
                        fillColor: AppColors.menuBlueBg,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(
                            color: AppColors.menuBlueBorder,
                            width: 1.2,
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(
                            color: AppColors.menuBlueBorder,
                            width: 1.2,
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(
                            color: AppColors.secondaryNavy,
                            width: 1.4,
                          ),
                        ),
                        isDense: true,
                      ),
                      value: isTabKayu
                          ? _selectedKayuCategory
                          : _selectedBangunanCategory,
                      items:
                          (isTabKayu ? _listKategoriKayu : _listKategoriBangunan)
                              .map(
                                (e) => DropdownMenuItem(
                                  value: e,
                                  child: Text(
                                    e,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                ),
                              )
                              .toList(),
                      onChanged: (val) {
                        setState(() {
                          if (isTabKayu)
                            _selectedKayuCategory = val!;
                          else
                            _selectedBangunanCategory = val!;
                          _applyFilters();
                        });
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      borderRadius: BorderRadius.circular(18),
                      dropdownColor: Theme.of(context).cardColor,
                      icon: const Icon(
                        LucideIcons.chevronDown,
                        size: 16,
                        color: AppColors.primaryNavy,
                      ),
                      style: const TextStyle(
                        color: AppColors.primaryNavy,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                      decoration: InputDecoration(
                        labelText: "Urutkan",
                        labelStyle: TextStyle(
                          color: AppColors.textGrey,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                        prefixIcon: const Icon(
                          LucideIcons.arrowUpDown,
                          size: 15,
                          color: AppColors.secondaryNavy,
                        ),
                        prefixIconConstraints: const BoxConstraints(
                          minWidth: 34,
                          minHeight: 0,
                        ),
                        filled: true,
                        fillColor: AppColors.menuBlueBg,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(
                            color: AppColors.menuBlueBorder,
                            width: 1.2,
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(
                            color: AppColors.menuBlueBorder,
                            width: 1.2,
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(
                            color: AppColors.secondaryNavy,
                            width: 1.4,
                          ),
                        ),
                        isDense: true,
                      ),
                      value: isTabKayu ? _sortByKayu : _sortByBangunan,
                      items: _listSortOptions
                          .map(
                            (e) => DropdownMenuItem(
                              value: e,
                              child: Text(
                                e,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (val) {
                        setState(() {
                          if (isTabKayu)
                            _sortByKayu = val!;
                          else
                            _sortByBangunan = val!;
                          _applyFilters();
                        });
                      },
                    ),
                  ),
                ],
              ),
              ),
            ),
            ),

            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildList(_kayuList, _scrollControllerKayu, true),
                  _buildList(_bangunanList, _scrollControllerBangunan, false),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _cart.isEmpty
          ? null
          : GlassDock(
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: _showCartPreviewSheet,
                      borderRadius: BorderRadius.circular(10),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                "Total Tagihan",
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textGrey,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppColors.menuBlueBg.withValues(alpha: 0.9),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: AppColors.menuBlueIcon.withValues(alpha: 0.25),
                                  ),
                                ),
                                child: Text(
                                  "${_cart.length} Item ▴",
                                  style: const TextStyle(
                                    fontSize: 10,
                                    color: AppColors.menuBlueIcon,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Text(
                            _formatRp(_cartTotal),
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: AppColors.primaryNavy,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primaryNavy,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 15,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: _goToReviewTransaction,
                    icon: const Icon(
                      LucideIcons.shoppingBag,
                      color: AppColors.accentGold,
                      size: 20,
                    ),
                    label: Text(
                      "BAYAR (${_cart.length})",
                      style: const TextStyle(
                        color: AppColors.accentGold,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildList(
    List<Product> products,
    ScrollController scrollController,
    bool isTabKayu,
  ) {
    if (products.isEmpty)
      return Center(
        child: Text(
          "Tidak ada produk di kategori ini.",
          style: TextStyle(color: AppColors.textGrey),
        ),
      );

    List<Product> available = [];
    List<Product> empty = [];

    for (var p in products) {
      double stockInCart = _cart
          .where((c) => c.product.id == p.id)
          .fold(0.0, (sum, item) => sum + item.stockDeduction);
      if (p.physicalStock - stockInCart > 0)
        available.add(p);
      else
        empty.add(p);
    }

    int totalItems =
        available.length + (empty.isNotEmpty ? 1 : 0) + empty.length;

    Widget getItemWidget(int index) {
      if (index < available.length) {
        return StaggeredItemEntrance(
          key: ValueKey("avail_${available[index].id}"),
          index: index,
          child: _buildProductCard(available[index]),
        );
      } else if (index == available.length) {
        return Container(
          key: const ValueKey("empty_header_key"),
          padding: const EdgeInsets.only(top: 20, bottom: 15),
          child: const Row(
            children: [
              Icon(Icons.remove_shopping_cart, color: AppColors.statusRed),
              SizedBox(width: 8),
              Text(
                "PRODUK HABIS (Atau Semua di Keranjang)",
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  color: AppColors.statusRed,
                  fontSize: 16,
                ),
              ),
            ],
          ),
        );
      } else {
        int emptyIndex = index - available.length - 1;
        return StaggeredItemEntrance(
          key: ValueKey("empty_${empty[emptyIndex].id}"),
          index: index,
          child: _buildProductCard(
            empty[emptyIndex],
            isHabis: true,
          ),
        );
      }
    }

    final bool isTablet = ResponsiveLayout.isTablet(context);
    bool canDrag =
        !isTablet &&
        !_isSearching &&
        (isTabKayu
            ? _selectedKayuCategory == "Semua"
            : _selectedBangunanCategory == "Semua") &&
        (isTabKayu ? _sortByKayu == "A-Z" : _sortByBangunan == "A-Z");

    Widget listContent;
    if (canDrag) {
      listContent = ReorderableListView.builder(
        scrollController: scrollController,
        padding: EdgeInsets.fromLTRB(16, 10, 16, _cart.isNotEmpty ? 100 : 20),
        itemCount: totalItems,
        itemBuilder: (context, index) => getItemWidget(index),
        onReorder: (oldIndex, newIndex) async {
          if (oldIndex >= available.length || newIndex > available.length)
            return;

          setState(() {
            if (newIndex > oldIndex) newIndex -= 1;
            final item = available.removeAt(oldIndex);
            available.insert(newIndex, item);

            for (int i = 0; i < available.length; i++) {
              available[i].orderIndex = i;
            }
          });

          await _controller.updateProductOrder(available);
          _loadProducts();
        },
      );
    } else if (isTablet) {
      final int availRows = (available.length / 2).ceil();
      final int emptyRows = (empty.length / 2).ceil();
      final int rowCount = availRows + (empty.isNotEmpty ? 1 : 0) + emptyRows;

      listContent = ListView.builder(
        controller: scrollController,
        padding: EdgeInsets.fromLTRB(16, 10, 16, _cart.isNotEmpty ? 100 : 20),
        itemCount: rowCount,
        itemBuilder: (context, rowIndex) {
          if (rowIndex < availRows) {
            final int i1 = rowIndex * 2;
            final int i2 = i1 + 1;
            return StaggeredItemEntrance(
              index: rowIndex,
              maxAnimatedIndex: 5,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _buildProductCard(
                      available[i1],
                      key: ValueKey("avail_${available[i1].id}"),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: i2 < available.length
                        ? _buildProductCard(
                            available[i2],
                            key: ValueKey("avail_${available[i2].id}"),
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            );
          } else if (rowIndex == availRows) {
            return Container(
              key: const ValueKey("empty_header_key"),
              padding: const EdgeInsets.only(top: 14, bottom: 14),
              child: const Row(
                children: [
                  Icon(Icons.remove_shopping_cart, color: AppColors.statusRed),
                  SizedBox(width: 8),
                  Text(
                    "PRODUK HABIS (Atau Semua di Keranjang)",
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      color: AppColors.statusRed,
                      fontSize: 16,
                    ),
                  ),
                ],
              ),
            );
          } else {
            final int emptyRow = rowIndex - availRows - 1;
            final int i1 = emptyRow * 2;
            final int i2 = i1 + 1;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _buildProductCard(
                    empty[i1],
                    key: ValueKey("empty_${empty[i1].id}"),
                    isHabis: true,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: i2 < empty.length
                      ? _buildProductCard(
                          empty[i2],
                          key: ValueKey("empty_${empty[i2].id}"),
                          isHabis: true,
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            );
          }
        },
      );
    } else {
      listContent = ListView.builder(
        controller: scrollController,
        padding: EdgeInsets.fromLTRB(16, 10, 16, _cart.isNotEmpty ? 100 : 20),
        itemCount: totalItems,
        itemBuilder: (context, index) => getItemWidget(index),
      );
    }

    return ResponsiveLayout.constrained(
      context: context,
      maxWidth: 1120,
      child: RefreshIndicator(
        onRefresh: _loadProducts,
        color: AppColors.primaryNavy,
        child: Scrollbar(
          controller: scrollController,
          thumbVisibility: true,
          thickness: 8,
          radius: const Radius.circular(10),
          interactive: true,
          child: listContent,
        ),
      ),
    );
  }

  Widget _buildProductCard(Product p, {Key? key, bool isHabis = false}) {
    bool isKayu = p.type == 'KAYU';
    bool isReng = p.type == 'RENG';
    bool isBulat = p.type == 'BULAT';
    bool isBangunan = p.type == 'BANGUNAN';

    String labelModalGrosir = "Modal Grosir";
    String labelJualGrosir = "Jual Grosir";

    if (isKayu) {
      labelModalGrosir = "Modal Kubik";
      labelJualGrosir = "Jual Kubik";
    } else if (isReng) {
      labelModalGrosir = "Modal per Ikat";
      labelJualGrosir = "Jual per Ikat";
    } else if (p.type == 'BANGUNAN') {
      labelModalGrosir = "Modal ${p.grosirUnit ?? 'Grosir'}";
      labelJualGrosir = "Jual ${p.grosirUnit ?? 'Grosir'}";
    }

    String displayName = p.name;
    String kelas = p.woodClass ?? "";

    if (isKayu) {
      String jenis = "";
      if (p.name.contains('(') && p.name.contains(')')) {
        int start = p.name.indexOf('(') + 1;
        int end = p.name.indexOf(')');
        if (end > start) jenis = p.name.substring(start, end).trim();
      }
      String dim = p.dimensions ?? "";
      displayName = "Kayu $dim $jenis".trim();
    } else if (isReng) {
      String dim = p.dimensions ?? "";
      if (!p.name.toLowerCase().contains(dim.toLowerCase())) {
        displayName = "Reng $dim".trim();
      } else {
        displayName = p.name;
      }
    } else if (isBangunan && p.dimensions != null) {
      String dimSuffix = "(${p.dimensions})";
      if (displayName.endsWith(dimSuffix)) {
        displayName = displayName
            .substring(0, displayName.length - dimSuffix.length)
            .trim();
      }
    }

    double stockInCartDeduction = _cart
        .where((c) => c.product.id == p.id)
        .fold(0.0, (sum, item) => sum + item.stockDeduction);
    double physicalNow = double.parse(
      (p.physicalStock - stockInCartDeduction).toStringAsFixed(2),
    );
    double netFreeNow = double.parse(
      (p.stock - stockInCartDeduction).toStringAsFixed(2),
    );
    int inCartCount = _cart.where((c) => c.product.id == p.id).length;

    String unitShort = isBangunan ? (p.dimensions ?? "Pcs") : "Btg";
    String physicalNowStr = _fmtQtyClean(physicalNow);
    final bool hasNetDeficit = netFreeNow < 0;
    final String netFreeStr = _fmtQtyClean(netFreeNow > 0 ? netFreeNow : 0.0);
    final String deficitStr = _fmtQtyClean(hasNetDeficit ? -netFreeNow : 0.0);

    final bool isLowStock = physicalNow <= 5;
    final Color stockTextColor =
        isLowStock ? AppColors.statusRed : const Color(0xFF065F46);
    final Color stockSubTextColor =
        isLowStock ? const Color(0xFFB91C1C) : const Color(0xFF047857);

    Widget stockWidget;
    if (isBangunan &&
        p.grosirUnit != null &&
        p.grosirUnit!.isNotEmpty &&
        p.packContent > 1) {
      int g = physicalNow ~/ p.packContent;
      int s = (physicalNow % p.packContent).toInt();
      String dim = p.dimensions ?? "Pcs";
      if (g > 0) {
        String subText = "($g ${p.grosirUnit}";
        if (s > 0) subText += ", $s $dim";
        subText += ")";

        stockWidget = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "Fisik Depot: $physicalNowStr $dim",
              style: TextStyle(
                color: stockTextColor,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              subText,
              style: TextStyle(
                color: stockSubTextColor,
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        );
      } else {
        stockWidget = Text(
          "Fisik Depot: $physicalNowStr $dim",
          style: TextStyle(
            color: stockTextColor,
            fontSize: 12,
            fontWeight: FontWeight.w800,
          ),
        );
      }
    } else {
      stockWidget = Text(
        "Fisik Depot: $physicalNowStr $unitShort",
        style: TextStyle(
          color: stockTextColor,
          fontSize: 12,
          fontWeight: FontWeight.w800,
        ),
      );
    }

    return Container(
      key: key,
      margin: const EdgeInsets.only(bottom: 12),
      decoration: isHabis
          ? BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFE2E8F0), width: 1.2),
            )
          : AppColors.liquidGlassCard(
              radius: 18,
              tint: inCartCount > 0 ? AppColors.menuTealIcon : null,
              borderColor: inCartCount > 0
                  ? AppColors.menuTealIcon
                  : const Color(0xFFDCE7FA),
              borderWidth: inCartCount > 0 ? 1.8 : 1.3,
            ),
      child: ExpansionTile(
          backgroundColor: Colors.transparent,
          collapsedBackgroundColor: Colors.transparent,
          shape: const Border(),
          collapsedShape: const Border(),
          iconColor: AppColors.primaryNavy,
          collapsedIconColor: AppColors.textGrey,
          tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          trailing: SizedBox(
            width: 68,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                GestureDetector(
                  onTap: isHabis
                      ? null
                      : () => _showQuickAddDialog(p, displayName, physicalNow),
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      gradient: isHabis
                          ? null
                          : const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                AppColors.secondaryNavy,
                                AppColors.primaryNavy,
                              ],
                            ),
                      color: isHabis ? const Color(0xFFCBD5E1) : null,
                      borderRadius: BorderRadius.circular(11),
                      boxShadow: isHabis
                          ? null
                          : [
                              BoxShadow(
                                color: AppColors.primaryNavy.withValues(alpha: 0.22),
                                blurRadius: 8,
                                offset: const Offset(0, 3),
                              ),
                            ],
                    ),
                    child: const Icon(
                      LucideIcons.shoppingCart,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  LucideIcons.chevronDown,
                  size: 18,
                  color: AppColors.textGrey,
                ),
              ],
            ),
          ),
          leading: Stack(
            clipBehavior: Clip.none,
            children: [
              GlassIconBadge(
                icon: (isKayu || isReng || isBulat)
                    ? LucideIcons.trees
                    : LucideIcons.package,
                iconColor: isHabis
                    ? AppColors.textGrey
                    : ((isKayu || isReng || isBulat)
                        ? AppColors.menuTealIcon
                        : AppColors.menuBlueIcon),
                bgColor: isHabis
                    ? AppColors.surfaceGrey
                    : ((isKayu || isReng || isBulat)
                        ? AppColors.menuTealBg
                        : AppColors.menuBlueBg),
                size: 44,
                iconSize: 20,
                radius: 13,
              ),
              if (inCartCount > 0)
                Positioned(
                  right: -5,
                  top: -5,
                  child: Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: AppColors.statusRed,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                    child: Text(
                      inCartCount.toString(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          title: Text(
            displayName,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: isHabis ? AppColors.textGrey : AppColors.primaryNavy,
              fontSize: 15.5,
            ),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: isLowStock
                          ? const Color(0xFFFEF2F2)
                          : const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isLowStock
                            ? const Color(0xFFFECACA)
                            : const Color(0xFFA7F3D0),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 1.5),
                          child: Icon(
                            isLowStock
                                ? LucideIcons.triangleAlert
                                : LucideIcons.packageCheck,
                            size: 13.5,
                            color: isLowStock
                                ? AppColors.statusRed
                                : const Color(0xFF059669),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(child: stockWidget),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: AppColors.menuBlueBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFBFDBFE)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          LucideIcons.tag,
                          size: 12.5,
                          color: AppColors.primaryNavy,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            "${_formatRp(p.sellPriceUnit)} / $unitShort",
                            style: const TextStyle(
                              color: AppColors.primaryNavy,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (p.reservedStock > 0) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                      decoration: BoxDecoration(
                        color: AppColors.menuAmberBg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFC4B5FD)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            LucideIcons.warehouse,
                            size: 13,
                            color: AppColors.menuAmberIcon,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              "Titipan: ${p.reservedStockDisplay} $unitShort",
                              style: const TextStyle(
                                color: AppColors.menuAmberIcon,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                      decoration: BoxDecoration(
                        color: hasNetDeficit
                            ? AppColors.menuRoseBg
                            : AppColors.menuBlueBg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: hasNetDeficit
                              ? AppColors.menuRoseBorder
                              : AppColors.menuBlueBorder,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            hasNetDeficit
                                ? LucideIcons.triangleAlert
                                : LucideIcons.check,
                            size: 13,
                            color: hasNetDeficit
                                ? AppColors.menuRoseIcon
                                : AppColors.menuBlueIcon,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              hasNetDeficit
                                  ? "Kurang $deficitStr $unitShort utk titipan"
                                  : "Bebas: $netFreeStr $unitShort",
                              style: TextStyle(
                                color: hasNetDeficit
                                    ? AppColors.menuRoseIcon
                                    : AppColors.primaryNavy,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              if ((isKayu && kelas.isNotEmpty) || p.source.isNotEmpty) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    if (isKayu && kelas.isNotEmpty) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.menuIndigoBg,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFC7D2FE)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              LucideIcons.tag,
                              size: 11,
                              color: AppColors.menuIndigoIcon,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              kelas,
                              style: const TextStyle(
                                color: AppColors.menuIndigoIcon,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    if (p.source.isNotEmpty) ...[
                      Icon(
                        LucideIcons.truck,
                        size: 12,
                        color: AppColors.textGrey,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          p.source,
                          style: TextStyle(
                            color: AppColors.textGrey,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ],
          ),
          children: [
            Container(
              width: double.infinity,
              decoration: const BoxDecoration(
                color: Color(0xFFF8FAFF),
                border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(18)),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
            child: Column(
              children: [
                if (isReng) ...[
                  Row(
                    children: [
                      _priceInfo(
                        "Jual Satuan",
                        _formatRp(p.sellPriceUnit),
                        AppColors.menuBlueIcon,
                        AppColors.menuBlueBg,
                      ),
                      const SizedBox(width: 8),
                      _priceInfo(
                        "Jual Ikat",
                        _formatRp((p.sellPriceUnit * p.packContent).round()),
                        AppColors.menuBlueIcon,
                        AppColors.menuBlueBg,
                      ),
                      const SizedBox(width: 8),
                      _priceInfo(
                        "Jual Kubik",
                        _formatRp(p.sellPriceCubic),
                        AppColors.menuBlueIcon,
                        AppColors.menuBlueBg,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_isOwner) ...[
                    Row(
                      children: [
                        _priceInfo(
                          "Modal Satuan",
                          _formatRp(p.buyPriceUnit),
                          AppColors.statusRed,
                          AppColors.statusRed.withOpacity(0.1),
                        ),
                        const SizedBox(width: 8),
                        _priceInfo(
                          "Modal Ikat",
                          _formatRp((p.buyPriceUnit * p.packContent).round()),
                          AppColors.statusRed,
                          AppColors.statusRed.withOpacity(0.1),
                        ),
                        const SizedBox(width: 8),
                        _priceInfo(
                          "Modal Kubik",
                          _formatRp(p.buyPriceCubic),
                          AppColors.statusRed,
                          AppColors.statusRed.withOpacity(0.1),
                        ),
                      ],
                    ),
                  ],
                ] else ...[
                  Row(
                    children: [
                      _priceInfo(
                        "Jual Satuan",
                        _formatRp(p.sellPriceUnit),
                        AppColors.menuBlueIcon,
                        AppColors.menuBlueBg,
                      ),
                      const SizedBox(width: 8),
                      if (!isBulat)
                        _priceInfo(
                          labelJualGrosir,
                          _formatRp(p.sellPriceCubic),
                          AppColors.menuBlueIcon,
                          AppColors.menuBlueBg,
                        )
                      else
                        const Expanded(child: SizedBox()),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_isOwner) ...[
                    Row(
                      children: [
                        _priceInfo(
                          "Modal Satuan",
                          _formatRp(p.buyPriceUnit),
                          AppColors.statusRed,
                          AppColors.statusRed.withOpacity(0.1),
                        ),
                        const SizedBox(width: 8),
                        if (!isBulat)
                          _priceInfo(
                            labelModalGrosir,
                            _formatRp(p.buyPriceCubic),
                            AppColors.statusRed,
                            AppColors.statusRed.withOpacity(0.1),
                          )
                        else
                          const Expanded(child: SizedBox()),
                      ],
                    ),
                  ],
                ],

                if (inCartCount > 0) ...[
                  const Divider(height: 25),
                  Text(
                    "DI KERANJANG:",
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      color: AppColors.textGrey,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ..._cart
                      .asMap()
                      .entries
                      .where((e) => e.value.product.id == p.id)
                      .map((e) {
                        int index = e.key;
                        var cartItem = e.value;
                        String qtyStr = cartItem.qty == cartItem.qty.toInt()
                            ? cartItem.qty.toInt().toString()
                            : cartItem.qty.toString();
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.menuTealBg,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: AppColors.menuTealIcon.withOpacity(0.3),
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                "$qtyStr ${cartItem.unitName}",
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.menuTealIcon,
                                ),
                              ),
                              Row(
                                children: [
                                  Text(
                                    _formatRp(cartItem.agreedPriceTotal),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.primaryNavy,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  InkWell(
                                    onTap: () {
                                      setState(() {
                                        _cart.removeAt(index);
                                      });
                                      _saveCart();
                                    },
                                    child: const Icon(
                                      Icons.delete,
                                      color: AppColors.statusRed,
                                      size: 18,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      })
                      .toList(),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _priceInfo(
    String label,
    String value,
    Color textColor,
    Color bgColor,
  ) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: textColor.withOpacity(0.2)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                color: textColor,
                fontWeight: FontWeight.bold,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textDark,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatRp(dynamic number) => NumberFormat.currency(
    locale: 'id',
    symbol: 'Rp ',
    decimalDigits: 0,
  ).format(number);
}

class CurrencyInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue o, TextEditingValue n) {
    if (n.selection.baseOffset == 0) return n;
    String c = n.text.replaceAll(RegExp(r'[^0-9]'), '');
    int v = int.tryParse(c) ?? 0;
    String t = NumberFormat('#,###', 'id_ID').format(v);
    return n.copyWith(
      text: t,
      selection: TextSelection.collapsed(offset: t.length),
    );
  }
}
