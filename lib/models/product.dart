import '../helpers/stock_cost_calculator.dart';

class Product {
  final int? id;
  final String name;
  final String type;        
  final String? dimensions; 
  final String source;      
  final String? woodClass;  
  final double stock;
  final double reservedStock;
  
  /// Apakah produk ini termasuk kelompok kayu (KAYU, RENG, BULAT)
  bool get isWood => StockCostCalculator.isWoodType(type);
  
  /// Stok fisik aktual di gudang (Siap Jual + Titipan/Belum Diantar)
  double get physicalStock => double.parse((stock + reservedStock).toStringAsFixed(2));

  /// Apakah stok bebas sedang defisit / diputar untuk memenuhi titipan
  bool get hasStockDeficit => stock < 0;

  /// Jumlah kekurangan stok terhadap total kewajiban titipan
  double get stockDeficit =>
      stock < 0 ? double.parse((-stock).toStringAsFixed(2)) : 0.0;

  /// Jumlah stok bebas positif yang aman dijual tanpa menyentuh titipan
  double get freeStock =>
      stock > 0 ? double.parse(stock.toStringAsFixed(2)) : 0.0;

  /// Hitung stok bebas (netto) dari target fisik aktual depot & titipan tercatat
  static double computeNetStockFromPhysical({
    required double targetPhysical,
    required double reservedStock,
  }) =>
      double.parse((targetPhysical - reservedStock).toStringAsFixed(2));

  /// Mengurangi jumlah titipan secara aman agar tidak pernah jatuh di bawah 0.
  static double clampReleasedReservedStock({
    required double currentReserved,
    required double releaseQty,
  }) {
    final double safeCurrent = currentReserved < 0 ? 0.0 : currentReserved;
    final double safeRelease = releaseQty < 0 ? 0.0 : releaseQty;
    final double next = safeCurrent - safeRelease;
    return next <= 0.001 ? 0.0 : double.parse(next.toStringAsFixed(2));
  }

  /// Menghitung nilai `reserved_stock` baru dari perubahan delta (bisa positif/negatif) tanpa pernah negatif.
  static double clampReservedStockDelta({
    required double currentReserved,
    required double delta,
  }) {
    final double safeCurrent = currentReserved < 0 ? 0.0 : currentReserved;
    final double next = safeCurrent + delta;
    return next <= 0.001 ? 0.0 : double.parse(next.toStringAsFixed(2));
  }

  static String _formatCleanDouble(double value) {
    final double normalized = value == 0 ? 0.0 : value;
    if (normalized == normalized.roundToDouble()) {
      return normalized.round().toString();
    }
    return normalized.toStringAsFixed(2);
  }

  /// Menampilkan stok siap jual dalam format bersih (35.75 bukan 35.749999999999)
  String get stockDisplay => _formatCleanDouble(stock);

  /// Menampilkan stok titipan (belum diantar) dalam format bersih
  String get reservedStockDisplay => _formatCleanDouble(reservedStock);

  /// Menampilkan stok fisik aktual di gudang dalam format bersih
  String get physicalStockDisplay => _formatCleanDouble(physicalStock);

  /// Menampilkan angka kekurangan stok dalam format bersih
  String get stockDeficitDisplay => _formatCleanDouble(stockDeficit);

  /// Menampilkan stok bebas positif dalam format bersih
  String get freeStockDisplay => _formatCleanDouble(freeStock);
  
  final int buyPriceUnit;   
  final int buyPriceCubic;  
  final int sellPriceUnit;  
  final int sellPriceCubic; 
  final int sellPricePack;  
  final double packContent;    

  /// Berat barang dalam kilogram (kg) per satuan masing-masing:
  /// - [weightUnit]: berat per satuan eceran/dasar (Pcs, Keping, Lembar, Sak, Batang)
  /// - [weightGrosir]: berat per satuan grosir (Kodi, Dus, Roll, atau m³ untuk Kayu/Reng)
  /// - [weightPack]: berat per Ikat (khusus Reng)
  final double weightUnit;
  final double weightGrosir;
  final double weightPack;

  /// Apakah produk ini sudah memiliki minimal satu data berat barang (> 0 kg).
  bool get hasAnyWeight =>
      weightUnit > 0 || weightGrosir > 0 || weightPack > 0;

  /// Harga jual per ikat efektif (khusus Reng).
  /// Jika harga custom per ikat diisi (> 0), pakai harga tersebut;
  /// jika belum diisi (0 / data lama), fallback ke sellPriceUnit * packContent.
  int get effectiveSellPricePack =>
      sellPricePack > 0 ? sellPricePack : (sellPriceUnit * packContent).round();
  
  int orderIndex; 
  final String? barcode; 
  final String? category; 
  
  // 🔥 TAMBAHAN KHUSUS BANGUNAN: Nyimpen nama satuan grosir (Cth: Kodi, Dus, Roll)
  final String? grosirUnit; 

  Product({
    this.id,
    required this.name,
    required this.type,
    this.dimensions,
    this.source = '',
    this.woodClass, 
    required this.stock,
    this.reservedStock = 0.0,
    required this.buyPriceUnit,
    this.buyPriceCubic = 0,
    required this.sellPriceUnit,
    this.sellPriceCubic = 0,
    this.sellPricePack = 0,
    this.packContent = 1.0, 
    this.weightUnit = 0.0,
    this.weightGrosir = 0.0,
    this.weightPack = 0.0,
    this.orderIndex = 0,
    this.barcode, 
    this.category, 
    this.grosirUnit, // 🔥
  });

  Product copyWithWeights({
    double? weightUnit,
    double? weightGrosir,
    double? weightPack,
  }) =>
      Product(
        id: id,
        name: name,
        type: type,
        dimensions: dimensions,
        source: source,
        woodClass: woodClass,
        stock: stock,
        reservedStock: reservedStock,
        buyPriceUnit: buyPriceUnit,
        buyPriceCubic: buyPriceCubic,
        sellPriceUnit: sellPriceUnit,
        sellPriceCubic: sellPriceCubic,
        sellPricePack: sellPricePack,
        packContent: packContent,
        weightUnit: weightUnit ?? this.weightUnit,
        weightGrosir: weightGrosir ?? this.weightGrosir,
        weightPack: weightPack ?? this.weightPack,
        orderIndex: orderIndex,
        barcode: barcode,
        category: category,
        grosirUnit: grosirUnit,
      );

  static double _parseWeight(dynamic raw) {
    if (raw == null) return 0.0;
    final double val = (raw as num).toDouble();
    if (val <= 0 || val.isNaN || val.isInfinite) return 0.0;
    return double.parse(val.toStringAsFixed(4));
  }

  factory Product.fromMap(Map<String, dynamic> json) => Product(
    id: json['id'],
    name: json['name'],
    type: json['type'],
    dimensions: json['dimensions'],
    source: json['source'] ?? '',
    woodClass: json['wood_class'], 
    stock: double.parse(((json['stock'] as num).toDouble()).toStringAsFixed(2)),
    reservedStock: json['reserved_stock'] != null
        ? double.parse(((json['reserved_stock'] as num).toDouble()).toStringAsFixed(2))
        : 0.0,
    buyPriceUnit: json['buy_price_unit'],
    buyPriceCubic: json['buy_price_cubic'] ?? 0,
    sellPriceUnit: json['sell_price_unit'],
    sellPriceCubic: json['sell_price_cubic'] ?? 0,
    sellPricePack: (json['sell_price_pack'] as num?)?.toInt() ?? 0,
    packContent: (json['pack_content'] ?? 1).toDouble(), 
    weightUnit: _parseWeight(json['weight_unit']),
    weightGrosir: _parseWeight(json['weight_grosir']),
    weightPack: _parseWeight(json['weight_pack']),
    orderIndex: json['order_index'] ?? 0,
    barcode: json['barcode'], 
    category: json['category'], 
    grosirUnit: json['grosir_unit'], // 🔥 TARIK DARI FIREBASE
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'type': type,
    'dimensions': dimensions,
    'source': source,
    'wood_class': woodClass, 
    'stock': double.parse(stock.toStringAsFixed(2)),
    'reserved_stock': double.parse(reservedStock.toStringAsFixed(2)),
    'buy_price_unit': buyPriceUnit,
    'buy_price_cubic': buyPriceCubic,
    'sell_price_unit': sellPriceUnit,
    'sell_price_cubic': sellPriceCubic,
    'sell_price_pack': sellPricePack,
    'pack_content': packContent,
    'weight_unit': weightUnit > 0 ? double.parse(weightUnit.toStringAsFixed(4)) : 0.0,
    'weight_grosir': weightGrosir > 0 ? double.parse(weightGrosir.toStringAsFixed(4)) : 0.0,
    'weight_pack': weightPack > 0 ? double.parse(weightPack.toStringAsFixed(4)) : 0.0,
    'order_index': orderIndex,
    'barcode': barcode, 
    'category': category, 
    'grosir_unit': grosirUnit, // 🔥 SIMPAN KE FIREBASE
  };
}

class CartItemModel {
  final int productId;
  final String productName;
  final String productType; 
  final double quantity;       
  final double requestQty;  
  final String unitType;    
  final int capitalPrice;   
  final int sellPrice;      
  
  CartItemModel({
    required this.productId, 
    required this.productName, 
    required this.productType,
    required this.quantity, 
    required this.requestQty, 
    required this.unitType, 
    required this.capitalPrice, 
    required this.sellPrice
  });
}