import 'package:flutter_test/flutter_test.dart';
import 'package:bos_panglong_app/controllers/review_transaction_controller.dart';
import 'package:bos_panglong_app/models/product.dart';

void main() {
  group('Reng custom sellPricePack & effectiveSellPricePack', () {
    test('Reng 3x4 preserves custom pack price (170.000) independently from unit price (18.000)', () {
      final reng3x4 = Product(
        id: 101,
        name: 'Reng 3x4',
        type: 'RENG',
        dimensions: '3x4',
        stock: 200,
        buyPriceUnit: 12000,
        buyPriceCubic: 2200000,
        sellPriceUnit: 18000,
        sellPricePack: 170000,
        sellPriceCubic: 2800000,
        packContent: 10,
      );

      expect(reng3x4.effectiveSellPricePack, 170000);

      final map = reng3x4.toMap();
      expect(map['sell_price_pack'], 170000);

      final restored = Product.fromMap(map);
      expect(restored.sellPricePack, 170000);
      expect(restored.sellPriceUnit, 18000);
      expect(restored.sellPriceCubic, 2800000);
      expect(restored.effectiveSellPricePack, 170000);
    });

    test('Reng 2x3 preserves custom pack price independently from unit price', () {
      final reng2x3 = Product(
        id: 102,
        name: 'Reng 2x3',
        type: 'RENG',
        dimensions: '2x3',
        stock: 400,
        buyPriceUnit: 7000,
        buyPriceCubic: 2400000,
        sellPriceUnit: 10000,
        sellPricePack: 185000,
        sellPriceCubic: 3000000,
        packContent: 20,
      );

      expect(reng2x3.effectiveSellPricePack, 185000);
      final restored = Product.fromMap(reng2x3.toMap());
      expect(restored.effectiveSellPricePack, 185000);
    });

    test('Legacy Reng Firestore map without sell_price_pack falls back to sellPriceUnit * packContent', () {
      final legacyMap = <String, dynamic>{
        'id': 103,
        'name': 'Reng 3x4',
        'type': 'RENG',
        'dimensions': '3x4',
        'stock': 100,
        'buy_price_unit': 12000,
        'buy_price_cubic': 2200000,
        'sell_price_unit': 18000,
        'sell_price_cubic': 2800000,
        'pack_content': 10,
      };

      final restored = Product.fromMap(legacyMap);
      expect(restored.sellPricePack, 0);
      expect(restored.effectiveSellPricePack, 180000);
    });
  });

  group('Paket Kubikasi editing, rounding & receipt sync', () {
    List<Map<String, dynamic>> buildKulimCart() {
      final kayu2m = Product(
        id: 201,
        name: 'Kayu (Kulim)',
        type: 'KAYU',
        dimensions: '6x12x2',
        stock: 100,
        buyPriceUnit: 95000,
        buyPriceCubic: 6500000,
        sellPriceUnit: 120000,
        sellPriceCubic: 7500000,
      );
      final kayu1m = Product(
        id: 202,
        name: 'Kayu (Kulim)',
        type: 'KAYU',
        dimensions: '6x12x1',
        stock: 100,
        buyPriceUnit: 48000,
        buyPriceCubic: 6500000,
        sellPriceUnit: 60000,
        sellPriceCubic: 7500000,
      );
      return [
        {
          'product_id': kayu2m.id,
          'product_name': kayu2m.name,
          'product_type': kayu2m.type,
          'product_obj': kayu2m,
          'dimensions': kayu2m.dimensions,
          'quantity': 22.0,
          'request_qty': 22.0,
          'unit_type': 'Batang',
          'sell_price': kayu2m.sellPriceUnit,
          'capital_price': kayu2m.buyPriceUnit,
        },
        {
          'product_id': kayu1m.id,
          'product_name': kayu1m.name,
          'product_type': kayu1m.type,
          'product_obj': kayu1m,
          'dimensions': kayu1m.dimensions,
          'quantity': 5.0,
          'request_qty': 5.0,
          'unit_type': 'Batang',
          'sell_price': kayu1m.sellPriceUnit,
          'capital_price': kayu1m.buyPriceUnit,
        },
      ];
    }

    int sumAgreedTotals(List<Map<String, dynamic>> cart) => cart.fold<int>(
          0,
          (sum, item) => sum + ((item['agreed_total'] as num?)?.toInt() ?? 0),
        );

    test('Creates Paket Kubik with exact volume (3.528 cm) and total (Rp 2.646.000)', () {
      final cart = ReviewTransactionController.createNewPackagesFromSelectionStatic(
        buildKulimCart(),
        [0, 1],
      );

      final pkgId = ReviewTransactionController.extractPackageUniqueId(
        cart.first['unit_type'] as String,
      );
      expect(pkgId, isNotNull);
      expect(cart[0]['unit_type'], contains('[PAKET_7500000_2646000_$pkgId]'));
      expect(cart[1]['unit_type'], contains('[PAKET_7500000_2646000_$pkgId]'));
      expect(sumAgreedTotals(cart), 2646000);
    });

    test('Editing Harga/m³ from 7.500.000 to 7.400.000 recalculates package & items cleanly', () {
      var cart = ReviewTransactionController.createNewPackagesFromSelectionStatic(
        buildKulimCart(),
        [0, 1],
      );
      final pkgId = ReviewTransactionController.extractPackageUniqueId(
        cart.first['unit_type'] as String,
      )!;

      cart = ReviewTransactionController.updatePackageCubicPriceStatic(
        cart,
        pkgId,
        7400000,
      );

      // 3528 / 10000 * 7.400.000 = 2.610.720 -> auto floored to 2.610.000
      expect(cart[0]['package_pure_cubic_total'], 2610720);
      expect(cart[0]['unit_type'], contains('[PAKET_7400000_2610000_$pkgId]'));
      expect(cart[1]['unit_type'], contains('[PAKET_7400000_2610000_$pkgId]'));
      expect(sumAgreedTotals(cart), 2610000);
    });

    test('Rounding Harga Akhir directly from 2.646.000 to 2.650.000 syncs tag and item subtotals', () {
      var cart = ReviewTransactionController.createNewPackagesFromSelectionStatic(
        buildKulimCart(),
        [0, 1],
      );
      final pkgId = ReviewTransactionController.extractPackageUniqueId(
        cart.first['unit_type'] as String,
      )!;

      cart = ReviewTransactionController.updatePackageFinalPriceStatic(
        cart,
        pkgId,
        2650000,
      );

      expect(cart[0]['unit_type'], contains('[PAKET_7500000_2650000_$pkgId]'));
      expect(cart[1]['unit_type'], contains('[PAKET_7500000_2650000_$pkgId]'));
      expect(sumAgreedTotals(cart), 2650000);
    });

    test('Negotiated Harga/m³ persists when rounding Harga Akhir and when item qty changes', () {
      var cart = ReviewTransactionController.createNewPackagesFromSelectionStatic(
        buildKulimCart(),
        [0, 1],
      );
      final pkgId = ReviewTransactionController.extractPackageUniqueId(
        cart.first['unit_type'] as String,
      )!;

      // Step 1: Nego harga/m³ ke 7.400.000
      cart = ReviewTransactionController.updatePackageCubicPriceStatic(cart, pkgId, 7400000);
      // Step 2: Bulatkan harga akhir ke 2.615.000
      cart = ReviewTransactionController.updatePackageFinalPriceStatic(cart, pkgId, 2615000);
      expect(cart[0]['unit_type'], contains('[PAKET_7400000_2615000_$pkgId]'));
      expect(sumAgreedTotals(cart), 2615000);

      // Step 3: Ubah qty item kedua -> custom final cleared, negotiated 7.400.000/m³ preserved
      cart[1]['request_qty'] = 10.0;
      cart[1]['quantity'] = 10.0;
      cart = ReviewTransactionController.clearPackageCustomFinalPriceStatic(cart, pkgId);
      // New vol = 22*144 + 10*72 = 3168 + 720 = 3888 cm -> 0.3888 * 7.400.000 = 2.877.120 -> 2.877.000
      expect(cart[0]['unit_type'], contains('[PAKET_7400000_2877000_$pkgId]'));
      expect(sumAgreedTotals(cart), 2877000);
    });

    test('Manual upward edit in TOTAL BAYAR (2.646.000 -> 2.650.000) syncs Paket Kubik tag so receipt never mismatches', () {
      var cart = ReviewTransactionController.createNewPackagesFromSelectionStatic(
        buildKulimCart(),
        [0, 1],
      );
      final pkgId = ReviewTransactionController.extractPackageUniqueId(
        cart.first['unit_type'] as String,
      )!;

      cart = ReviewTransactionController.syncPackagesForManualGrandTotalStatic(
        cartItems: cart,
        grandTotal: 2650000,
        operationalCost: 0,
      );

      expect(cart[0]['unit_type'], contains('[PAKET_7500000_2650000_$pkgId]'));
      expect(cart[1]['unit_type'], contains('[PAKET_7500000_2650000_$pkgId]'));
      expect(sumAgreedTotals(cart), 2650000);
    });

    test('Manual upward edit in TOTAL BAYAR accounts for operationalCost (bensin)', () {
      var cart = ReviewTransactionController.createNewPackagesFromSelectionStatic(
        buildKulimCart(),
        [0, 1],
      );
      final pkgId = ReviewTransactionController.extractPackageUniqueId(
        cart.first['unit_type'] as String,
      )!;

      // Paket 2.646.000 + bensin 50.000 = 2.696.000 -> user edits TOTAL BAYAR to 2.700.000
      cart = ReviewTransactionController.syncPackagesForManualGrandTotalStatic(
        cartItems: cart,
        grandTotal: 2700000,
        operationalCost: 50000,
      );

      expect(cart[0]['unit_type'], contains('[PAKET_7500000_2650000_$pkgId]'));
      expect(sumAgreedTotals(cart), 2650000);
    });

    test('Manual downward edit in TOTAL BAYAR preserves Paket Kubik price because Discount line explains difference', () {
      var cart = ReviewTransactionController.createNewPackagesFromSelectionStatic(
        buildKulimCart(),
        [0, 1],
      );
      final pkgId = ReviewTransactionController.extractPackageUniqueId(
        cart.first['unit_type'] as String,
      )!;

      cart = ReviewTransactionController.syncPackagesForManualGrandTotalStatic(
        cartItems: cart,
        grandTotal: 2600000,
        operationalCost: 0,
      );

      expect(cart[0]['unit_type'], contains('[PAKET_7500000_2646000_$pkgId]'));
      expect(sumAgreedTotals(cart), 2646000);
    });

    test('Smart rounding suggestions for 2.646.000 include 2.640.000, 2.645.000, and 2.650.000', () {
      final suggestions =
          ReviewTransactionController.buildSmartRoundingSuggestions(2646000);
      expect(suggestions, [2640000, 2645000, 2650000]);
    });

    test('Reng Ikat inside Paket Kubik uses effectiveSellPricePack for normal_eceran_total', () {
      final reng3x4 = Product(
        id: 301,
        name: 'Reng 3x4',
        type: 'RENG',
        dimensions: '3x4',
        stock: 200,
        buyPriceUnit: 12000,
        buyPriceCubic: 2200000,
        sellPriceUnit: 18000,
        sellPricePack: 170000,
        sellPriceCubic: 2800000,
        packContent: 10,
      );

      final cart = ReviewTransactionController.createNewPackagesFromSelectionStatic(
        [
          {
            'product_id': reng3x4.id,
            'product_name': reng3x4.name,
            'product_type': reng3x4.type,
            'product_obj': reng3x4,
            'dimensions': reng3x4.dimensions,
            'quantity': 20.0,
            'request_qty': 2.0,
            'unit_type': 'Ikat',
            'sell_price': reng3x4.effectiveSellPricePack,
            'capital_price': 120000,
          },
        ],
        [0],
      );

      // 2 Ikat * 170.000 = 340.000 (bukan 20 * 18.000 = 360.000)
      expect(cart.first['normal_eceran_total'], 340000);
    });
  });
}
