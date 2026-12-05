import '../models/product.dart';
import 'stock_cost_calculator.dart';

/// Slot satuan berat pada suatu produk agar berat grosir (Kodi/Dus/m³),
/// ikat (Reng), dan eceran (Keping/Pcs/Lembar/Batang) tidak pernah tertukar.
enum WeightUnitSlot {
  /// Satuan eceran / dasar: Pcs, Keping, Lembar, Sak, Batang, dll.
  unit,

  /// Satuan ikat (khusus produk RENG).
  pack,

  /// Satuan grosir: Kodi, Dus, Roll, atau m³ (untuk KAYU & RENG).
  grosir,
}

/// Informasi berat untuk satu satuan spesifik milik suatu produk.
class ProductWeightSlotInfo {
  final WeightUnitSlot slot;
  final String unitLabel;
  final double savedWeightKg;
  final double effectiveWeightKg;
  final bool isAutoConverted;
  final String? autoSourceHint;

  const ProductWeightSlotInfo({
    required this.slot,
    required this.unitLabel,
    required this.savedWeightKg,
    required this.effectiveWeightKg,
    required this.isAutoConverted,
    this.autoSourceHint,
  });

  bool get hasWeight => effectiveWeightKg > 0;
}

/// Helper murni untuk resolusi, konversi, dan format berat barang multi-satuan.
class ProductWeightHelper {
  /// Bersihkan nama produk untuk tampilan (menghapus label kelas kayu / suffix dimensi duplikat).
  static String cleanDisplayName(Product p) {
    String displayName = p.name;
    if (p.type == 'KAYU') {
      displayName = displayName
          .replaceAll(RegExp(r'Kelas \d+\s?'), '')
          .replaceAll('()', '')
          .trim();
      if (p.dimensions != null &&
          p.dimensions!.isNotEmpty &&
          p.dimensions != '-' &&
          !displayName.contains(p.dimensions!)) {
        displayName = '$displayName ${p.dimensions!}';
      }
    } else if (p.type == 'RENG') {
      if (p.dimensions != null &&
          p.dimensions!.isNotEmpty &&
          p.dimensions != '-' &&
          !displayName.contains(p.dimensions!)) {
        displayName = '$displayName ${p.dimensions!}';
      }
    } else if (p.type == 'BANGUNAN' &&
        p.dimensions != null &&
        p.dimensions!.isNotEmpty) {
      final String dimSuffix = '(${p.dimensions})';
      if (displayName.endsWith(dimSuffix)) {
        displayName =
            displayName.substring(0, displayName.length - dimSuffix.length).trim();
      }
    }
    return displayName;
  }

  /// Jumlah batang per 1 m³ untuk produk KAYU atau RENG (jika dimensi valid).
  static double? woodBatangPerCubic(Product p) {
    final String dim =
        (p.dimensions ?? '').toLowerCase().replaceAll(' ', '').replaceAll('*', 'x');
    if (p.type == 'KAYU') {
      final parts = dim.split('x');
      if (parts.length >= 3) {
        final double t = double.tryParse(parts[0].replaceAll(',', '.')) ?? 0;
        final double l = double.tryParse(parts[1].replaceAll(',', '.')) ?? 0;
        final double pj = double.tryParse(parts[2].replaceAll(',', '.')) ?? 0;
        final double vol = t * l * pj;
        if (vol > 0) {
          return (10000.0 / vol).ceilToDouble();
        }
      }
      if (p.packContent > 1) return p.packContent;
      return null;
    }
    if (p.type == 'RENG') {
      if (dim == '2x3') return (10000.0 / 24.0).ceilToDouble(); // 417
      if (dim == '3x4') return (10000.0 / 48.0).ceilToDouble(); // 209
      return null;
    }
    return null;
  }

  /// Jumlah batang per 1 ikat untuk produk RENG.
  static double rengPackContent(Product p) {
    if (p.packContent > 0) return p.packContent;
    final String dim = (p.dimensions ?? '').toLowerCase().replaceAll(' ', '');
    if (dim == '2x3') return 20.0;
    if (dim == '3x4') return 10.0;
    return 1.0;
  }

  /// Label satuan eceran (dasar) suatu produk.
  static String unitLabel(Product p) {
    if (p.type == 'KAYU' || p.type == 'RENG' || p.type == 'BULAT') {
      return 'Batang';
    }
    final String dim = (p.dimensions ?? '').trim();
    if (dim.isNotEmpty && dim != '-') return dim;
    return 'Pcs';
  }

  /// Label satuan grosir suatu produk (null jika tidak punya satuan grosir).
  static String? grosirLabel(Product p) {
    if (p.type == 'KAYU' || p.type == 'RENG') return 'm³';
    if (p.type == 'BULAT') return null;
    final String g = (p.grosirUnit ?? '').trim();
    return g.isNotEmpty ? g : null;
  }

  /// Apakah produk BANGUNAN memiliki DUA satuan berbeda (grosir & eceran).
  static bool hasDualBangunanUnits(Product p) {
    if (p.type != 'BANGUNAN') return false;
    final String g = (p.grosirUnit ?? '').trim();
    final String u = (p.dimensions ?? '').trim();
    if (g.isEmpty || u.isEmpty || u == '-') return false;
    return g.toLowerCase() != u.toLowerCase();
  }

  /// Menentukan slot satuan berat yang tepat dari satu baris input stok masuk
  /// agar barang yang masuk per Kodi TIDAK PERNAH menarik berat per Keping secara mentah.
  static WeightUnitSlot detectSlotForStockEntry(
    Product p, {
    required String unitName,
    required bool isGrosir,
  }) {
    final String uLower = unitName.trim().toLowerCase();

    if (p.type == 'RENG') {
      if (uLower.contains('m³') ||
          uLower.contains('m3') ||
          uLower.contains('kubik')) {
        return WeightUnitSlot.grosir;
      }
      if (uLower.contains('ikat')) {
        return WeightUnitSlot.pack;
      }
      return WeightUnitSlot.unit;
    }

    if (p.type == 'KAYU') {
      if (uLower.contains('m³') ||
          uLower.contains('m3') ||
          uLower.contains('kubik') ||
          isGrosir) {
        return WeightUnitSlot.grosir;
      }
      return WeightUnitSlot.unit;
    }

    if (p.type == 'BULAT') {
      return WeightUnitSlot.unit;
    }

    // BANGUNAN
    final String g = (p.grosirUnit ?? '').trim().toLowerCase();
    final String u = (p.dimensions ?? '').trim().toLowerCase();
    if (g.isNotEmpty && uLower == g) {
      return WeightUnitSlot.grosir;
    }
    if (u.isNotEmpty && u != '-' && uLower == u) {
      return WeightUnitSlot.unit;
    }
    if (g.isNotEmpty && isGrosir) {
      return WeightUnitSlot.grosir;
    }
    return WeightUnitSlot.unit;
  }

  /// Mengambil berat langsung (tersimpan eksplisit) pada slot tertentu.
  static double savedWeightForSlot(Product p, WeightUnitSlot slot) {
    switch (slot) {
      case WeightUnitSlot.unit:
        return p.weightUnit > 0 ? p.weightUnit : 0.0;
      case WeightUnitSlot.pack:
        return p.weightPack > 0 ? p.weightPack : 0.0;
      case WeightUnitSlot.grosir:
        return p.weightGrosir > 0 ? p.weightGrosir : 0.0;
    }
  }

  /// Konversi berat dari satu slot ke slot lain untuk produk [p].
  /// Mengembalikan null jika rasio konversi tidak diketahui (misal isi/grosir belum diset > 1).
  static double? convertWeightBetweenSlots(
    Product p, {
    required WeightUnitSlot fromSlot,
    required double fromWeightKg,
    required WeightUnitSlot toSlot,
    double? packContentOverride,
    double? woodBpkOverride,
  }) {
    if (fromWeightKg <= 0) return null;
    if (fromSlot == toSlot) return fromWeightKg;

    if (p.type == 'BANGUNAN') {
      final double pack = packContentOverride ?? p.packContent;
      if (pack <= 1.0) return null;
      if (fromSlot == WeightUnitSlot.grosir && toSlot == WeightUnitSlot.unit) {
        return _cleanKg(fromWeightKg / pack);
      }
      if (fromSlot == WeightUnitSlot.unit && toSlot == WeightUnitSlot.grosir) {
        return _cleanKg(fromWeightKg * pack);
      }
      return null;
    }

    if (p.type == 'KAYU') {
      final double? bpk = woodBpkOverride ?? woodBatangPerCubic(p);
      if (bpk == null || bpk <= 0) return null;
      if (fromSlot == WeightUnitSlot.grosir && toSlot == WeightUnitSlot.unit) {
        return _cleanKg(fromWeightKg / bpk);
      }
      if (fromSlot == WeightUnitSlot.unit && toSlot == WeightUnitSlot.grosir) {
        return _cleanKg(fromWeightKg * bpk);
      }
      return null;
    }

    if (p.type == 'RENG') {
      final double isi = packContentOverride ?? rengPackContent(p);
      final double? bpk = woodBpkOverride ?? woodBatangPerCubic(p);
      // Konversi dulu ke berat per Batang
      double? perBatang;
      switch (fromSlot) {
        case WeightUnitSlot.unit:
          perBatang = fromWeightKg;
          break;
        case WeightUnitSlot.pack:
          if (isi > 0) perBatang = fromWeightKg / isi;
          break;
        case WeightUnitSlot.grosir:
          if (bpk != null && bpk > 0) perBatang = fromWeightKg / bpk;
          break;
      }
      if (perBatang == null || perBatang <= 0) return null;

      switch (toSlot) {
        case WeightUnitSlot.unit:
          return _cleanKg(perBatang);
        case WeightUnitSlot.pack:
          return isi > 0 ? _cleanKg(perBatang * isi) : null;
        case WeightUnitSlot.grosir:
          return (bpk != null && bpk > 0) ? _cleanKg(perBatang * bpk) : null;
      }
    }

    return null;
  }

  /// Resolusi berat efektif pada slot tertentu dengan prioritas:
  /// 1. Berat yang tersimpan langsung untuk slot tersebut (`savedWeightKg > 0`)
  /// 2. Auto-konversi dari slot lain milik produk yang sama jika rasio konversi valid
  /// 3. Kosong (`0.0`) jika tidak tahu -> meminta user mengisi.
  static ProductWeightSlotInfo resolveSlot(
    Product p,
    WeightUnitSlot slot, {
    String? customUnitLabel,
  }) {
    final String label = (customUnitLabel != null && customUnitLabel.trim().isNotEmpty)
        ? customUnitLabel.trim()
        : _defaultLabelForSlot(p, slot);

    final double direct = savedWeightForSlot(p, slot);
    if (direct > 0) {
      return ProductWeightSlotInfo(
        slot: slot,
        unitLabel: label,
        savedWeightKg: direct,
        effectiveWeightKg: direct,
        isAutoConverted: false,
      );
    }

    // Coba auto-konversi dari slot lain yang sudah terisi
    final List<WeightUnitSlot> fallbackOrder;
    switch (slot) {
      case WeightUnitSlot.unit:
        fallbackOrder = const [WeightUnitSlot.pack, WeightUnitSlot.grosir];
        break;
      case WeightUnitSlot.pack:
        fallbackOrder = const [WeightUnitSlot.unit, WeightUnitSlot.grosir];
        break;
      case WeightUnitSlot.grosir:
        fallbackOrder = const [WeightUnitSlot.pack, WeightUnitSlot.unit];
        break;
    }

    for (final sourceSlot in fallbackOrder) {
      final double srcWeight = savedWeightForSlot(p, sourceSlot);
      if (srcWeight <= 0) continue;
      final double? converted = convertWeightBetweenSlots(
        p,
        fromSlot: sourceSlot,
        fromWeightKg: srcWeight,
        toSlot: slot,
      );
      if (converted != null && converted > 0) {
        final String srcLabel = _defaultLabelForSlot(p, sourceSlot);
        return ProductWeightSlotInfo(
          slot: slot,
          unitLabel: label,
          savedWeightKg: 0.0,
          effectiveWeightKg: converted,
          isAutoConverted: true,
          autoSourceHint: 'Auto dari ${formatKg(srcWeight)} kg/$srcLabel',
        );
      }
    }

    return ProductWeightSlotInfo(
      slot: slot,
      unitLabel: label,
      savedWeightKg: 0.0,
      effectiveWeightKg: 0.0,
      isAutoConverted: false,
    );
  }

  /// Resolusi berat efektif langsung untuk satu baris input stok masuk.
  static ProductWeightSlotInfo resolveForStockEntry(
    Product p, {
    required String unitName,
    required bool isGrosir,
  }) {
    final WeightUnitSlot slot = detectSlotForStockEntry(
      p,
      unitName: unitName,
      isGrosir: isGrosir,
    );
    return resolveSlot(p, slot, customUnitLabel: unitName);
  }

  /// Daftar lengkap slot satuan berat yang relevan untuk ditampilkan di pengaturan produk.
  static List<ProductWeightSlotInfo> getSlotsForProduct(Product p) {
    if (p.type == 'RENG') {
      return [
        resolveSlot(p, WeightUnitSlot.pack),
        resolveSlot(p, WeightUnitSlot.unit),
        resolveSlot(p, WeightUnitSlot.grosir),
      ];
    }
    if (p.type == 'KAYU') {
      return [
        resolveSlot(p, WeightUnitSlot.grosir),
        resolveSlot(p, WeightUnitSlot.unit),
      ];
    }
    if (p.type == 'BULAT') {
      return [resolveSlot(p, WeightUnitSlot.unit)];
    }

    // BANGUNAN
    if (hasDualBangunanUnits(p)) {
      return [
        resolveSlot(p, WeightUnitSlot.grosir),
        resolveSlot(p, WeightUnitSlot.unit),
      ];
    }
    if (grosirLabel(p) != null) {
      // Hanya punya satuan grosir (eceran kosong atau sama dengan grosir)
      final info = resolveSlot(p, WeightUnitSlot.grosir);
      if (!info.hasWeight && p.weightUnit > 0) {
        return [
          ProductWeightSlotInfo(
            slot: WeightUnitSlot.grosir,
            unitLabel: info.unitLabel,
            savedWeightKg: p.weightUnit,
            effectiveWeightKg: p.weightUnit,
            isAutoConverted: false,
          ),
        ];
      }
      return [info];
    }
    return [resolveSlot(p, WeightUnitSlot.unit)];
  }

  /// Ringkasan konversi isi produk untuk tampil di UI (misal "1 Kodi = 20 Keping").
  static String? conversionSubtitle(Product p) {
    if (p.type == 'BANGUNAN' && hasDualBangunanUnits(p) && p.packContent > 1) {
      return '1 ${grosirLabel(p)} = ${formatQty(p.packContent)} ${unitLabel(p)}';
    }
    if (p.type == 'RENG') {
      final double isi = rengPackContent(p);
      final double? bpk = woodBatangPerCubic(p);
      if (bpk != null) {
        return '1 Ikat = ${formatQty(isi)} Btg • 1 m³ ≈ ${formatQty(bpk)} Btg';
      }
      return '1 Ikat = ${formatQty(isi)} Btg';
    }
    if (p.type == 'KAYU') {
      final double? bpk = woodBatangPerCubic(p);
      if (bpk != null) {
        return '1 m³ ≈ ${formatQty(bpk)} Batang';
      }
    }
    return null;
  }

  /// Menghitung estimasi stok dasar (`finalStockAdd`) saat mengedit qty di Review Stok
  /// secara akurat untuk Bangunan, Reng (Btg/Ikat/m³), Kayu (Btg/m³), dan Bulat.
  static double calculateFinalStockAddForEntry(
    Product p, {
    required double inputQty,
    required String unitName,
    required bool isGrosir,
  }) {
    if (inputQty <= 0) return 0.0;
    final WeightUnitSlot slot = detectSlotForStockEntry(
      p,
      unitName: unitName,
      isGrosir: isGrosir,
    );

    if (p.type == 'KAYU') {
      if (slot == WeightUnitSlot.grosir) {
        final double? bpk = woodBatangPerCubic(p);
        return bpk != null && bpk > 0 ? inputQty * bpk : inputQty;
      }
      return inputQty;
    }

    if (p.type == 'RENG') {
      if (slot == WeightUnitSlot.grosir) {
        final double? bpk = woodBatangPerCubic(p);
        return bpk != null && bpk > 0 ? inputQty * bpk : inputQty;
      }
      if (slot == WeightUnitSlot.pack) {
        return inputQty * rengPackContent(p);
      }
      return inputQty;
    }

    if (p.type == 'BANGUNAN') {
      if (slot == WeightUnitSlot.grosir && p.packContent > 0) {
        return inputQty * p.packContent;
      }
      return inputQty;
    }

    return inputQty;
  }

  static String _defaultLabelForSlot(Product p, WeightUnitSlot slot) {
    switch (slot) {
      case WeightUnitSlot.unit:
        return unitLabel(p);
      case WeightUnitSlot.pack:
        return 'Ikat';
      case WeightUnitSlot.grosir:
        return grosirLabel(p) ?? 'Grosir';
    }
  }

  static double _cleanKg(double value) {
    if (value <= 0 || value.isNaN || value.isInfinite) return 0.0;
    return double.parse(value.toStringAsFixed(4));
  }

  /// Parse teks input berat kg (mendukung koma maupun titik desimal).
  static double? parseKg(String raw) {
    final String cleaned = raw.trim().replaceAll(',', '.');
    if (cleaned.isEmpty) return null;
    final double? val = double.tryParse(cleaned);
    if (val == null || val <= 0 || val.isNaN || val.isInfinite) return null;
    return _cleanKg(val);
  }

  /// Format berat kg yang rapi untuk display & input (tanpa trailing zero jelek).
  static String formatKg(double kg, {bool useComma = true}) {
    if (kg <= 0) return '';
    String str;
    if ((kg - kg.roundToDouble()).abs() < 0.0005) {
      str = kg.round().toString();
    } else if (kg < 1) {
      str = kg.toStringAsFixed(3).replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
    } else {
      str = kg.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
    }
    return useComma ? str.replaceAll('.', ',') : str;
  }

  static String formatQty(double qty) {
    if ((qty - qty.roundToDouble()).abs() < 0.001) {
      return qty.round().toString();
    }
    return qty.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
  }
}

/// Pilihan pembulatan HPP saat mendistribusikan ongkos kirim.
enum HppRoundingMode {
  /// Total biaya baru 100% persis = Harga Beli Asli + Total Ongkir (tanpa selisih).
  exact,

  /// HPP per satuan dibulatkan ke kelipatan Rp 5 terdekat (standar Bos Panglong).
  nearest5,

  /// HPP per satuan dibulatkan ke kelipatan Rp 10 terdekat.
  nearest10,

  /// HPP per satuan dibulatkan ke atas ke kelipatan Rp 100 (margin aman).
  up100,
}

extension HppRoundingModeLabel on HppRoundingMode {
  String get shortLabel {
    switch (this) {
      case HppRoundingMode.exact:
        return 'Pas (Exact)';
      case HppRoundingMode.nearest5:
        return 'Rp 5';
      case HppRoundingMode.nearest10:
        return 'Rp 10';
      case HppRoundingMode.up100:
        return 'Rp 100 ↑';
    }
  }

  String get description {
    switch (this) {
      case HppRoundingMode.exact:
        return 'Total uang keluar pas 100% dengan Harga Barang + Ongkir';
      case HppRoundingMode.nearest5:
        return 'HPP per satuan dibulatkan ke kelipatan Rp 5 terdekat';
      case HppRoundingMode.nearest10:
        return 'HPP per satuan dibulatkan ke kelipatan Rp 10 terdekat';
      case HppRoundingMode.up100:
        return 'HPP per satuan dibulatkan ke atas ke kelipatan Rp 100';
    }
  }
}

class ShippingItemInput {
  final double addedQty;
  final double finalStockAdd;
  final int originalExpense;
  final double weightPerEntryUnitKg;
  final String entryUnitLabel;
  final String baseUnitLabel;
  final WeightUnitSlot slot;

  const ShippingItemInput({
    required this.addedQty,
    required this.finalStockAdd,
    required this.originalExpense,
    required this.weightPerEntryUnitKg,
    required this.entryUnitLabel,
    required this.baseUnitLabel,
    required this.slot,
  });
}

class ShippingItemAllocation {
  final int index;
  final double weightPerEntryUnitKg;
  final double totalWeightKg;
  final double weightSharePercent;
  final int originalExpense;
  final double originalPricePerEntryUnit;
  final int allocatedShippingTotal;
  final double shippingPerEntryUnit;
  final int newTotalExpense;
  final int hppPerEntryUnit;
  final int hppPerBaseUnit;
  final String entryUnitLabel;
  final String baseUnitLabel;
  final bool hasDistinctBaseUnit;

  const ShippingItemAllocation({
    required this.index,
    required this.weightPerEntryUnitKg,
    required this.totalWeightKg,
    required this.weightSharePercent,
    required this.originalExpense,
    required this.originalPricePerEntryUnit,
    required this.allocatedShippingTotal,
    required this.shippingPerEntryUnit,
    required this.newTotalExpense,
    required this.hppPerEntryUnit,
    required this.hppPerBaseUnit,
    required this.entryUnitLabel,
    required this.baseUnitLabel,
    required this.hasDistinctBaseUnit,
  });
}

class ShippingAllocationResult {
  final double totalWeightKg;
  final double shippingPerKg;
  final int totalOriginalExpense;
  final int totalShippingInput;
  final int totalAllocatedShipping;
  final int totalNewExpense;
  final int roundingDifference;
  final HppRoundingMode roundingMode;
  final List<ShippingItemAllocation> items;

  const ShippingAllocationResult({
    required this.totalWeightKg,
    required this.shippingPerKg,
    required this.totalOriginalExpense,
    required this.totalShippingInput,
    required this.totalAllocatedShipping,
    required this.totalNewExpense,
    required this.roundingDifference,
    required this.roundingMode,
    required this.items,
  });
}

/// Kalkulator proporsi ongkos kirim berbasis berat total (kg) yang murni & akurat.
class ShippingAllocationCalculator {
  static ShippingAllocationResult? calculate({
    required List<ShippingItemInput> items,
    required int totalShipping,
    HppRoundingMode roundingMode = HppRoundingMode.exact,
  }) {
    if (items.isEmpty || totalShipping <= 0) return null;

    double totalWeight = 0.0;
    int totalOriginal = 0;
    final List<double> lineWeights = [];

    for (final item in items) {
      if (item.addedQty <= 0 || item.weightPerEntryUnitKg <= 0) {
        return null;
      }
      final double lw = item.weightPerEntryUnitKg * item.addedQty;
      lineWeights.add(lw);
      totalWeight += lw;
      totalOriginal += item.originalExpense;
    }

    if (totalWeight <= 0) return null;

    final double shippingPerKg = totalShipping / totalWeight;
    final List<ShippingItemAllocation> results = [];

    if (roundingMode == HppRoundingMode.exact) {
      // Alokasi ongkir exact berbasis rasio berat, sisa pembulatan rupiah
      // diberikan ke item dengan berat terbesar agar total 100% pas!
      final List<int> rawShipTotals = [];
      int allocatedSum = 0;
      int heaviestIndex = 0;
      double maxWeight = -1;

      for (int i = 0; i < items.length; i++) {
        final double lw = lineWeights[i];
        if (lw > maxWeight) {
          maxWeight = lw;
          heaviestIndex = i;
        }
        final int lineShip = (lw * shippingPerKg).round();
        rawShipTotals.add(lineShip);
        allocatedSum += lineShip;
      }

      final int diff = totalShipping - allocatedSum;
      if (diff != 0) {
        rawShipTotals[heaviestIndex] += diff;
      }

      int totalNew = 0;
      for (int i = 0; i < items.length; i++) {
        final item = items[i];
        final double lw = lineWeights[i];
        final int lineShip = rawShipTotals[i];
        final int newTotal = item.originalExpense + lineShip;
        totalNew += newTotal;

        final double origPerEntry = item.originalExpense / item.addedQty;
        final double shipPerEntry = lineShip / item.addedQty;
        final int hppEntry = (newTotal / item.addedQty).round();
        final int hppBase = item.finalStockAdd > 0
            ? (newTotal / item.finalStockAdd).round()
            : hppEntry;

        results.add(
          ShippingItemAllocation(
            index: i,
            weightPerEntryUnitKg: item.weightPerEntryUnitKg,
            totalWeightKg: lw,
            weightSharePercent: (lw / totalWeight) * 100.0,
            originalExpense: item.originalExpense,
            originalPricePerEntryUnit: origPerEntry,
            allocatedShippingTotal: lineShip,
            shippingPerEntryUnit: shipPerEntry,
            newTotalExpense: newTotal,
            hppPerEntryUnit: hppEntry,
            hppPerBaseUnit: hppBase,
            entryUnitLabel: item.entryUnitLabel,
            baseUnitLabel: item.baseUnitLabel,
            hasDistinctBaseUnit:
                (item.finalStockAdd - item.addedQty).abs() > 0.001 &&
                    item.entryUnitLabel.toLowerCase() !=
                        item.baseUnitLabel.toLowerCase(),
          ),
        );
      }

      return ShippingAllocationResult(
        totalWeightKg: totalWeight,
        shippingPerKg: shippingPerKg,
        totalOriginalExpense: totalOriginal,
        totalShippingInput: totalShipping,
        totalAllocatedShipping: totalNew - totalOriginal,
        totalNewExpense: totalNew,
        roundingDifference: (totalNew - totalOriginal) - totalShipping,
        roundingMode: roundingMode,
        items: results,
      );
    }

    // Mode pembulatan HPP per satuan (Rp 5, Rp 10, atau Rp 100 ke atas)
    int totalNew = 0;
    for (int i = 0; i < items.length; i++) {
      final item = items[i];
      final double lw = lineWeights[i];
      final double origPerEntry = item.originalExpense / item.addedQty;
      final double rawShipPerEntry = item.weightPerEntryUnitKg * shippingPerKg;
      final double rawHppEntry = origPerEntry + rawShipPerEntry;

      int roundedHppEntry;
      switch (roundingMode) {
        case HppRoundingMode.nearest5:
          roundedHppEntry = StockCostCalculator.roundToNearest5(rawHppEntry);
          break;
        case HppRoundingMode.nearest10:
          roundedHppEntry = ((rawHppEntry.round() + 5) ~/ 10) * 10;
          break;
        case HppRoundingMode.up100:
          roundedHppEntry = ((rawHppEntry.ceil() + 99) ~/ 100) * 100;
          break;
        case HppRoundingMode.exact:
          roundedHppEntry = rawHppEntry.round();
          break;
      }

      final int newTotal = (roundedHppEntry * item.addedQty).round();
      final int lineShip = newTotal - item.originalExpense;
      totalNew += newTotal;

      final int hppBase = item.finalStockAdd > 0
          ? (newTotal / item.finalStockAdd).round()
          : roundedHppEntry;

      results.add(
        ShippingItemAllocation(
          index: i,
          weightPerEntryUnitKg: item.weightPerEntryUnitKg,
          totalWeightKg: lw,
          weightSharePercent: (lw / totalWeight) * 100.0,
          originalExpense: item.originalExpense,
          originalPricePerEntryUnit: origPerEntry,
          allocatedShippingTotal: lineShip,
          shippingPerEntryUnit: lineShip / item.addedQty,
          newTotalExpense: newTotal,
          hppPerEntryUnit: roundedHppEntry,
          hppPerBaseUnit: hppBase,
          entryUnitLabel: item.entryUnitLabel,
          baseUnitLabel: item.baseUnitLabel,
          hasDistinctBaseUnit:
              (item.finalStockAdd - item.addedQty).abs() > 0.001 &&
                  item.entryUnitLabel.toLowerCase() !=
                      item.baseUnitLabel.toLowerCase(),
        ),
      );
    }

    return ShippingAllocationResult(
      totalWeightKg: totalWeight,
      shippingPerKg: shippingPerKg,
      totalOriginalExpense: totalOriginal,
      totalShippingInput: totalShipping,
      totalAllocatedShipping: totalNew - totalOriginal,
      totalNewExpense: totalNew,
      roundingDifference: (totalNew - totalOriginal) - totalShipping,
      roundingMode: roundingMode,
      items: results,
    );
  }
}
