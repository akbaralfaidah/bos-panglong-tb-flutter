import 'package:flutter_test/flutter_test.dart';
import 'package:bos_panglong_app/helpers/product_weight_helper.dart';
import 'package:bos_panglong_app/models/product.dart';

void main() {
  group('Product multi-unit weight serialization & backward compatibility', () {
    test('toMap and fromMap round-trip weight_unit, weight_grosir, weight_pack cleanly', () {
      final p = Product(
        id: 1,
        name: 'Seng Gelombang',
        type: 'BANGUNAN',
        dimensions: 'Keping',
        grosirUnit: 'Kodi',
        stock: 40,
        buyPriceUnit: 50000,
        buyPriceCubic: 1000000,
        sellPriceUnit: 60000,
        sellPriceCubic: 1150000,
        packContent: 20,
        weightUnit: 2.0,
        weightGrosir: 40.0,
        weightPack: 0.0,
      );

      expect(p.hasAnyWeight, isTrue);
      final map = p.toMap();
      expect(map['weight_unit'], 2.0);
      expect(map['weight_grosir'], 40.0);
      expect(map['weight_pack'], 0.0);

      final restored = Product.fromMap(map);
      expect(restored.weightUnit, 2.0);
      expect(restored.weightGrosir, 40.0);
      expect(restored.weightPack, 0.0);
      expect(restored.hasAnyWeight, isTrue);
    });

    test('Legacy Firestore product without weight fields defaults safely to 0', () {
      final legacy = Product.fromMap({
        'id': 2,
        'name': 'Semen Padang',
        'type': 'BANGUNAN',
        'dimensions': 'Sak',
        'stock': 10,
        'buy_price_unit': 60000,
        'sell_price_unit': 68000,
        'pack_content': 1,
      });

      expect(legacy.weightUnit, 0.0);
      expect(legacy.weightGrosir, 0.0);
      expect(legacy.weightPack, 0.0);
      expect(legacy.hasAnyWeight, isFalse);
    });
  });

  group('ProductWeightHelper - Anti-bentrok Kodi vs Keping & Auto-Konversi', () {
    Product buildSeng({
      double weightUnit = 0.0,
      double weightGrosir = 0.0,
      double packContent = 20.0,
    }) =>
        Product(
          id: 10,
          name: 'Seng (Keping)',
          type: 'BANGUNAN',
          dimensions: 'Keping',
          grosirUnit: 'Kodi',
          stock: 60,
          buyPriceUnit: 50000,
          buyPriceCubic: 1000000,
          sellPriceUnit: 60000,
          sellPriceCubic: 1150000,
          packContent: packContent,
          weightUnit: weightUnit,
          weightGrosir: weightGrosir,
        );

    test('Seng with weight per Kodi = 40 kg resolves Kodi=40 kg and auto-converts Keping=2 kg (never 40 kg!)', () {
      final seng = buildSeng(weightGrosir: 40.0, weightUnit: 0.0);

      final kodiInfo = ProductWeightHelper.resolveForStockEntry(
        seng,
        unitName: 'Kodi',
        isGrosir: true,
      );
      expect(kodiInfo.slot, WeightUnitSlot.grosir);
      expect(kodiInfo.effectiveWeightKg, 40.0);
      expect(kodiInfo.isAutoConverted, isFalse);

      final kepingInfo = ProductWeightHelper.resolveForStockEntry(
        seng,
        unitName: 'Keping',
        isGrosir: false,
      );
      expect(kepingInfo.slot, WeightUnitSlot.unit);
      expect(kepingInfo.effectiveWeightKg, 2.0);
      expect(kepingInfo.isAutoConverted, isTrue);
      expect(kepingInfo.autoSourceHint, contains('40 kg/Kodi'));
    });

    test('Seng with weight per Keping = 2 kg auto-converts Kodi=40 kg (never 2 kg!)', () {
      final seng = buildSeng(weightUnit: 2.0, weightGrosir: 0.0);

      final kodiInfo = ProductWeightHelper.resolveForStockEntry(
        seng,
        unitName: 'Kodi',
        isGrosir: true,
      );
      expect(kodiInfo.slot, WeightUnitSlot.grosir);
      expect(kodiInfo.effectiveWeightKg, 40.0);
      expect(kodiInfo.isAutoConverted, isTrue);
    });

    test('Seng with both explicit weights respects each unit independently', () {
      final seng = buildSeng(weightGrosir: 42.0, weightUnit: 2.2);

      final kodiInfo = ProductWeightHelper.resolveForStockEntry(
        seng,
        unitName: 'Kodi',
        isGrosir: true,
      );
      final kepingInfo = ProductWeightHelper.resolveForStockEntry(
        seng,
        unitName: 'Keping',
        isGrosir: false,
      );

      expect(kodiInfo.effectiveWeightKg, 42.0);
      expect(kodiInfo.isAutoConverted, isFalse);
      expect(kepingInfo.effectiveWeightKg, 2.2);
      expect(kepingInfo.isAutoConverted, isFalse);
    });

    test('Seng without any weights returns empty (0.0) so UI prompts user to fill', () {
      final seng = buildSeng();
      final kodiInfo = ProductWeightHelper.resolveForStockEntry(
        seng,
        unitName: 'Kodi',
        isGrosir: true,
      );
      final kepingInfo = ProductWeightHelper.resolveForStockEntry(
        seng,
        unitName: 'Keping',
        isGrosir: false,
      );

      expect(kodiInfo.hasWeight, isFalse);
      expect(kepingInfo.hasWeight, isFalse);
    });

    test('Dual-unit Bangunan with unset packContent (<= 1) does NOT blindly copy Kodi weight to Keping', () {
      final sengBadPack = buildSeng(weightGrosir: 40.0, packContent: 1.0);
      final kepingInfo = ProductWeightHelper.resolveForStockEntry(
        sengBadPack,
        unitName: 'Keping',
        isGrosir: false,
      );
      expect(kepingInfo.hasWeight, isFalse);
      expect(kepingInfo.effectiveWeightKg, 0.0);
    });

    test('Kayu converts weight between m³ and Batang using dimension volume', () {
      // 5x7x4 -> vol = 140 -> bpk = ceil(10000/140) = 72 batang/m³
      final kayu = Product(
        id: 20,
        name: 'Kayu Kelas 1 (Kulim)',
        type: 'KAYU',
        dimensions: '5x7x4',
        stock: 50,
        buyPriceUnit: 50000,
        buyPriceCubic: 3600000,
        sellPriceUnit: 65000,
        sellPriceCubic: 4500000,
        weightGrosir: 720.0,
      );

      final btgInfo = ProductWeightHelper.resolveForStockEntry(
        kayu,
        unitName: 'Batang',
        isGrosir: false,
      );
      expect(btgInfo.effectiveWeightKg, 10.0);
      expect(btgInfo.isAutoConverted, isTrue);
    });

    test('Reng 3x4 converts cleanly across Ikat, Batang, and m³', () {
      // 3x4 -> isi 10 Btg/Ikat, vol 48 -> bpk = ceil(10000/48) = 209 Btg/m³
      final reng = Product(
        id: 30,
        name: 'Reng',
        type: 'RENG',
        dimensions: '3x4',
        stock: 100,
        buyPriceUnit: 12000,
        buyPriceCubic: 2200000,
        sellPriceUnit: 18000,
        sellPricePack: 170000,
        sellPriceCubic: 2800000,
        packContent: 10,
        weightPack: 15.0,
      );

      final ikatInfo = ProductWeightHelper.resolveForStockEntry(
        reng,
        unitName: 'Ikat',
        isGrosir: true,
      );
      final btgInfo = ProductWeightHelper.resolveForStockEntry(
        reng,
        unitName: 'Batang',
        isGrosir: false,
      );
      final m3Info = ProductWeightHelper.resolveForStockEntry(
        reng,
        unitName: 'm³',
        isGrosir: true,
      );

      expect(ikatInfo.slot, WeightUnitSlot.pack);
      expect(ikatInfo.effectiveWeightKg, 15.0);
      expect(ikatInfo.isAutoConverted, isFalse);

      expect(btgInfo.slot, WeightUnitSlot.unit);
      expect(btgInfo.effectiveWeightKg, 1.5);
      expect(btgInfo.isAutoConverted, isTrue);

      expect(m3Info.slot, WeightUnitSlot.grosir);
      expect(m3Info.effectiveWeightKg, 313.5);
      expect(m3Info.isAutoConverted, isTrue);
    });

    test('calculateFinalStockAddForEntry computes exact base stock for Kayu m³, Reng Ikat, and Seng Kodi', () {
      final kayu = Product(
        name: 'Kayu',
        type: 'KAYU',
        dimensions: '5x7x4',
        stock: 0,
        buyPriceUnit: 0,
        sellPriceUnit: 0,
      );
      expect(
        ProductWeightHelper.calculateFinalStockAddForEntry(
          kayu,
          inputQty: 1.5,
          unitName: 'm³',
          isGrosir: true,
        ),
        108.0,
      );

      final reng = Product(
        name: 'Reng',
        type: 'RENG',
        dimensions: '3x4',
        stock: 0,
        buyPriceUnit: 0,
        sellPriceUnit: 0,
        packContent: 10,
      );
      expect(
        ProductWeightHelper.calculateFinalStockAddForEntry(
          reng,
          inputQty: 3,
          unitName: 'Ikat',
          isGrosir: true,
        ),
        30.0,
      );

      final seng = buildSeng();
      expect(
        ProductWeightHelper.calculateFinalStockAddForEntry(
          seng,
          inputQty: 2,
          unitName: 'Kodi',
          isGrosir: true,
        ),
        40.0,
      );
    });
  });

  group('ShippingAllocationCalculator - Exact & Flexible Rounding Modes', () {
    test('Exact mode allocates shipping proportionally by weight with ZERO rupiah drift and shows base-unit HPP', () {
      final result = ShippingAllocationCalculator.calculate(
        totalShipping: 120000,
        roundingMode: HppRoundingMode.exact,
        items: const [
          ShippingItemInput(
            addedQty: 1,
            finalStockAdd: 20,
            originalExpense: 1000000,
            weightPerEntryUnitKg: 40.0,
            entryUnitLabel: 'Kodi',
            baseUnitLabel: 'Keping',
            slot: WeightUnitSlot.grosir,
          ),
          ShippingItemInput(
            addedQty: 2,
            finalStockAdd: 20,
            originalExpense: 200000,
            weightPerEntryUnitKg: 10.0,
            entryUnitLabel: 'Kotak',
            baseUnitLabel: 'Kg',
            slot: WeightUnitSlot.grosir,
          ),
        ],
      );

      expect(result, isNotNull);
      expect(result!.totalWeightKg, 60.0);
      expect(result.shippingPerKg, 2000.0);
      expect(result.roundingDifference, 0);
      expect(result.totalNewExpense, 1320000);

      // Item 0: Seng 1 Kodi (40 kg -> 80.000 ongkir -> 1.080.000/Kodi -> 54.000/Keping)
      expect(result.items[0].allocatedShippingTotal, 80000);
      expect(result.items[0].newTotalExpense, 1080000);
      expect(result.items[0].hppPerEntryUnit, 1080000);
      expect(result.items[0].hppPerBaseUnit, 54000);
      expect(result.items[0].hasDistinctBaseUnit, isTrue);

      // Item 1: Paku 2 Kotak (20 kg -> 40.000 ongkir -> 240.000 total -> 120.000/Kotak)
      expect(result.items[1].allocatedShippingTotal, 40000);
      expect(result.items[1].newTotalExpense, 240000);
      expect(result.items[1].hppPerEntryUnit, 120000);
    });

    test('Exact mode handles non-divisible shipping (Rp 100.000 / 3 equal items) with 0 rupiah difference', () {
      final result = ShippingAllocationCalculator.calculate(
        totalShipping: 100000,
        roundingMode: HppRoundingMode.exact,
        items: const [
          ShippingItemInput(
            addedQty: 1,
            finalStockAdd: 1,
            originalExpense: 50000,
            weightPerEntryUnitKg: 10,
            entryUnitLabel: 'Sak',
            baseUnitLabel: 'Sak',
            slot: WeightUnitSlot.unit,
          ),
          ShippingItemInput(
            addedQty: 1,
            finalStockAdd: 1,
            originalExpense: 50000,
            weightPerEntryUnitKg: 10,
            entryUnitLabel: 'Sak',
            baseUnitLabel: 'Sak',
            slot: WeightUnitSlot.unit,
          ),
          ShippingItemInput(
            addedQty: 1,
            finalStockAdd: 1,
            originalExpense: 50000,
            weightPerEntryUnitKg: 10,
            entryUnitLabel: 'Sak',
            baseUnitLabel: 'Sak',
            slot: WeightUnitSlot.unit,
          ),
        ],
      );

      expect(result, isNotNull);
      expect(result!.totalAllocatedShipping, 100000);
      expect(result.roundingDifference, 0);
      expect(result.totalNewExpense, 250000);
    });

    test('Rounding modes nearest5, nearest10, and up100 compute expected HPP', () {
      // 1 item: original 50.000, ongkir 1.234 -> raw 51.234
      const item = ShippingItemInput(
        addedQty: 1,
        finalStockAdd: 1,
        originalExpense: 50000,
        weightPerEntryUnitKg: 10,
        entryUnitLabel: 'Sak',
        baseUnitLabel: 'Sak',
        slot: WeightUnitSlot.unit,
      );

      final r5 = ShippingAllocationCalculator.calculate(
        items: const [item],
        totalShipping: 1234,
        roundingMode: HppRoundingMode.nearest5,
      )!;
      final r10 = ShippingAllocationCalculator.calculate(
        items: const [item],
        totalShipping: 1234,
        roundingMode: HppRoundingMode.nearest10,
      )!;
      final r100 = ShippingAllocationCalculator.calculate(
        items: const [item],
        totalShipping: 1234,
        roundingMode: HppRoundingMode.up100,
      )!;

      expect(r5.items.first.hppPerEntryUnit, 51235);
      expect(r10.items.first.hppPerEntryUnit, 51230);
      expect(r100.items.first.hppPerEntryUnit, 51300);
    });

    test('Returns null if any item weight is 0 or missing', () {
      final result = ShippingAllocationCalculator.calculate(
        totalShipping: 50000,
        items: const [
          ShippingItemInput(
            addedQty: 1,
            finalStockAdd: 20,
            originalExpense: 1000000,
            weightPerEntryUnitKg: 0,
            entryUnitLabel: 'Kodi',
            baseUnitLabel: 'Keping',
            slot: WeightUnitSlot.grosir,
          ),
        ],
      );
      expect(result, isNull);
    });
  });
}
