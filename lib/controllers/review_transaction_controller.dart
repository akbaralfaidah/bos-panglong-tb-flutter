import 'package:intl/intl.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/product.dart'; 
import '../data/datasources/firebase/review_transaction_firebase_datasource.dart'; 
import '../helpers/session_manager.dart';

class ReviewTransactionController {
  late final ReviewTransactionFirebaseDataSource _reviewDS =
      ReviewTransactionFirebaseDataSource();
  
  // 🔥 PERBAIKAN BUKU PELANGGAN: Tembak langsung ke DB 🔥
  Future<List<Map<String, dynamic>>> getCustomers() async {
    try {
      String storeId = SessionManager().uid ?? 'UNKNOWN_STORE';
      var snap = await FirebaseFirestore.instance.collection('stores').doc(storeId).collection('customers').get();
      return snap.docs.map((e) => e.data()).toList();
    } catch (e) {
      return await _reviewDS.getCustomersData();
    }
  }

  /// Mengekstrak uniqueId paket dari tag `unit_type` berformat
  /// `[PAKET_<cubicPrice>_<roundedTotal>_<uniqueId>]`.
  static String? extractPackageUniqueId(String? unitType) {
    if (unitType == null || !unitType.contains('[PAKET_')) return null;
    final int startIdx = unitType.indexOf('[PAKET_');
    final int endIdx = unitType.indexOf(']', startIdx);
    final String tag = endIdx > startIdx
        ? unitType.substring(startIdx, endIdx + 1)
        : unitType.substring(startIdx);
    final List<String> parts =
        tag.replaceAll('[PAKET_', '').replaceAll(']', '').split('_');
    return parts.length >= 3 ? parts[2] : tag;
  }

  /// Menghasilkan pilihan cepat pembulatan harga akhir paket (kelipatan 5.000 & 10.000)
  /// yang unik, positif, dan berbeda dari nominal saat ini.
  static List<int> buildSmartRoundingSuggestions(int basePrice) {
    if (basePrice <= 0) return const [];
    final Set<int> candidates = {};
    final int down5k = (basePrice ~/ 5000) * 5000;
    final int up5k = ((basePrice + 4999) ~/ 5000) * 5000;
    final int down10k = (basePrice ~/ 10000) * 10000;
    final int up10k = ((basePrice + 9999) ~/ 10000) * 10000;

    for (final v in [down10k, down5k, up5k, up10k]) {
      if (v > 0 && v != basePrice) {
        candidates.add(v);
      }
    }
    if (candidates.isEmpty && basePrice >= 5000) {
      if (basePrice - 5000 > 0) candidates.add(basePrice - 5000);
      candidates.add(basePrice + 5000);
    }
    final List<int> sorted = candidates.toList()..sort();
    return sorted;
  }

  List<Map<String, dynamic>> createNewPackagesFromSelection(List<Map<String, dynamic>> cartItems, List<int> selectedIndices) {
    return createNewPackagesFromSelectionStatic(cartItems, selectedIndices);
  }

  static List<Map<String, dynamic>> createNewPackagesFromSelectionStatic(
    List<Map<String, dynamic>> cartItems,
    List<int> selectedIndices,
  ) {
    Map<int, List<int>> groupsByPrice = {};
    for (int idx in selectedIndices) {
        Product p = cartItems[idx]['product_obj'] as Product;
        int cPrice = p.sellPriceCubic;
        if (!groupsByPrice.containsKey(cPrice)) groupsByPrice[cPrice] = [];
        groupsByPrice[cPrice]!.add(idx);
    }

    int baseUniqueId = DateTime.now().millisecondsSinceEpoch;
    
    for (var entry in groupsByPrice.entries) {
        int cPrice = entry.key;
        List<int> indices = entry.value;
        String newUniqueId = baseUniqueId.toString();
        baseUniqueId++; 

        for (int idx in indices) {
            String currentUnit = cartItems[idx]['unit_type'] ?? 'Batang';
            if (currentUnit.contains('[PAKET_')) {
                currentUnit = currentUnit.substring(0, currentUnit.indexOf('[PAKET_')).trim();
            }
            if (currentUnit.contains('(')) {
                currentUnit = currentUnit.substring(0, currentUnit.indexOf('(')).trim();
            }
            cartItems[idx].remove('package_custom_cubic_price');
            cartItems[idx].remove('package_custom_final_price');
            cartItems[idx]['unit_type'] = '$currentUnit [PAKET_${cPrice}_0_$newUniqueId]';
        }
    }
    return recalculateAllPackagesStatic(cartItems);
  }

  List<Map<String, dynamic>> updatePackageCubicPrice(
    List<Map<String, dynamic>> cartItems,
    String uniqueId,
    int newCubicPrice,
  ) {
    return updatePackageCubicPriceStatic(cartItems, uniqueId, newCubicPrice);
  }

  static List<Map<String, dynamic>> updatePackageCubicPriceStatic(
    List<Map<String, dynamic>> cartItems,
    String uniqueId,
    int newCubicPrice,
  ) {
    for (final item in cartItems) {
      if (extractPackageUniqueId(item['unit_type']?.toString()) == uniqueId) {
        if (newCubicPrice > 0) {
          item['package_custom_cubic_price'] = newCubicPrice;
        } else {
          item.remove('package_custom_cubic_price');
        }
        // Reset override harga akhir agar otomatis menghitung ulang dari harga/m³ baru
        item.remove('package_custom_final_price');
      }
    }
    return recalculateAllPackagesStatic(cartItems);
  }

  List<Map<String, dynamic>> updatePackageFinalPrice(
    List<Map<String, dynamic>> cartItems,
    String uniqueId,
    int? newFinalPrice,
  ) {
    return updatePackageFinalPriceStatic(cartItems, uniqueId, newFinalPrice);
  }

  static List<Map<String, dynamic>> updatePackageFinalPriceStatic(
    List<Map<String, dynamic>> cartItems,
    String uniqueId,
    int? newFinalPrice,
  ) {
    for (final item in cartItems) {
      if (extractPackageUniqueId(item['unit_type']?.toString()) == uniqueId) {
        if (newFinalPrice != null && newFinalPrice > 0) {
          item['package_custom_final_price'] = newFinalPrice;
        } else {
          item.remove('package_custom_final_price');
        }
      }
    }
    return recalculateAllPackagesStatic(cartItems);
  }

  List<Map<String, dynamic>> clearPackageCustomFinalPrice(
    List<Map<String, dynamic>> cartItems,
    String uniqueId,
  ) {
    return clearPackageCustomFinalPriceStatic(cartItems, uniqueId);
  }

  static List<Map<String, dynamic>> clearPackageCustomFinalPriceStatic(
    List<Map<String, dynamic>> cartItems,
    String uniqueId,
  ) {
    for (final item in cartItems) {
      if (extractPackageUniqueId(item['unit_type']?.toString()) == uniqueId) {
        item.remove('package_custom_final_price');
      }
    }
    return recalculateAllPackagesStatic(cartItems);
  }

  /// Jika user membulatkan NAIK total bayar langsung dari kotak `TOTAL BAYAR`
  /// (misal 2.646.000 -> 2.650.000 saat diskon = 0), sinkronkan otomatis harga akhir
  /// Paket Kubik agar rincian Paket Kubik, Subtotal, dan Total Bayar di struk 100% sama.
  List<Map<String, dynamic>> syncPackagesForManualGrandTotal({
    required List<Map<String, dynamic>> cartItems,
    required int grandTotal,
    required int operationalCost,
  }) {
    return syncPackagesForManualGrandTotalStatic(
      cartItems: cartItems,
      grandTotal: grandTotal,
      operationalCost: operationalCost,
    );
  }

  static List<Map<String, dynamic>> syncPackagesForManualGrandTotalStatic({
    required List<Map<String, dynamic>> cartItems,
    required int grandTotal,
    required int operationalCost,
  }) {
    final int targetGoodsSubtotal = grandTotal - operationalCost;
    if (targetGoodsSubtotal <= 0) return cartItems;

    int currentSubtotal = 0;
    final List<String> packageOrder = [];
    final Map<String, int> packageTotals = {};

    for (final item in cartItems) {
      final double reqQty = (item['request_qty'] as num?)?.toDouble() ?? 1.0;
      final int lineTotal =
          item.containsKey('agreed_total') && item['agreed_total'] != null
              ? (item['agreed_total'] as num).toInt()
              : (reqQty * ((item['sell_price'] as num?)?.toInt() ?? 0)).round();
      currentSubtotal += lineTotal;

      final String? pkgId = extractPackageUniqueId(item['unit_type']?.toString());
      if (pkgId != null) {
        if (!packageTotals.containsKey(pkgId)) {
          packageOrder.add(pkgId);
          packageTotals[pkgId] = 0;
        }
        packageTotals[pkgId] = packageTotals[pkgId]! + lineTotal;
      }
    }

    if (packageOrder.isEmpty) return cartItems;
    final int delta = targetGoodsSubtotal - currentSubtotal;
    if (delta <= 0) return cartItems;

    final String targetPkgId = packageOrder.last;
    final int newPkgFinal = (packageTotals[targetPkgId] ?? 0) + delta;
    if (newPkgFinal <= 0) return cartItems;

    return updatePackageFinalPriceStatic(cartItems, targetPkgId, newPkgFinal);
  }

  List<Map<String, dynamic>> recalculateAllPackages(List<Map<String, dynamic>> cartItems) {
    return recalculateAllPackagesStatic(cartItems);
  }

  static List<Map<String, dynamic>> recalculateAllPackagesStatic(List<Map<String, dynamic>> cartItems) {
    Map<String, List<Map<String, dynamic>>> packages = {};
    
    for (var item in cartItems) {
      String uType = item['unit_type'] ?? '';
      if (uType.contains('[PAKET_')) {
        String uniqueId = extractPackageUniqueId(uType) ?? uType;
        if (!packages.containsKey(uniqueId)) packages[uniqueId] = [];
        packages[uniqueId]!.add(item);
      }
    }

    for (var entry in packages.entries) {
      String uniqueId = entry.key;
      List<Map<String, dynamic>> pItems = entry.value;
      if (pItems.isEmpty) continue;

      int? customCubicPrice;
      int? customFinalPrice;
      for (final item in pItems) {
        final int? ccp = (item['package_custom_cubic_price'] as num?)?.toInt();
        if (ccp != null && ccp > 0) customCubicPrice = ccp;
        final int? cfp = (item['package_custom_final_price'] as num?)?.toInt();
        if (cfp != null && cfp > 0) customFinalPrice = cfp;
      }

      final bool hasCustomCubicPrice = customCubicPrice != null && customCubicPrice > 0;
      final bool hasCustomFinalPrice = customFinalPrice != null && customFinalPrice > 0;
      int cubicPrice = hasCustomCubicPrice
          ? customCubicPrice
          : (pItems.first['product_obj'] as Product).sellPriceCubic;
      double totalCm = 0.0;
      int totalEceranAsli = 0;

      for (var item in pItems) {
        Product p = item['product_obj'] as Product;
        double reqQty = (item['request_qty'] as num).toDouble();
        String uType = (item['unit_type'] ?? '').toString().toLowerCase();
        
        double volCmPerBatang = 0.0;
        String dim = (p.dimensions ?? '').toLowerCase().replaceAll(' ', '').replaceAll('*', 'x');
        List<String> parts = dim.split('x');
        
        if (parts.length == 3) {
          double t = double.tryParse(parts[0]) ?? 0;
          double l = double.tryParse(parts[1]) ?? 0;
          double pLen = double.tryParse(parts[2]) ?? 0;
          if (t > 0 && l > 0 && pLen > 0) volCmPerBatang = (t * l * pLen);
          else volCmPerBatang = p.packContent > 0 ? 10000.0 / p.packContent : 0.0;
        } else if (p.type == 'RENG') {
          if (dim == '2x3') volCmPerBatang = 24.0;
          else if (dim == '3x4') volCmPerBatang = 48.0;
          else volCmPerBatang = p.packContent > 0 ? 10000.0 / p.packContent : 0.0;
        } else {
          volCmPerBatang = p.packContent > 0 ? 10000.0 / p.packContent : 0.0;
        }

        double itemVolCmTotal = 0.0;
        double batangEquivalent = 0.0;

        if (uType.contains('kubik') || uType.contains('m3') || uType.contains('m³')) {
          itemVolCmTotal = reqQty * 10000.0;
          if (volCmPerBatang > 0) batangEquivalent = itemVolCmTotal / volCmPerBatang;
        } else if (uType.contains('ikat')) {
          int isi = p.packContent > 0 ? p.packContent.toInt() : 1;
          batangEquivalent = reqQty * isi;
          itemVolCmTotal = batangEquivalent * volCmPerBatang;
        } else {
          batangEquivalent = reqQty;
          itemVolCmTotal = batangEquivalent * volCmPerBatang;
        }

        int eceranAsliItem = (p.type == 'RENG' && uType.contains('ikat'))
            ? (reqQty * p.effectiveSellPricePack).round()
            : (batangEquivalent * p.sellPriceUnit).round();
        item['temp_vol_cm_total'] = itemVolCmTotal;
        item['temp_eceran'] = eceranAsliItem;
        
        totalCm += itemVolCmTotal;
        totalEceranAsli += eceranAsliItem;
      }

      int hitunganKubikMurni = ((totalCm / 10000.0) * cubicPrice).round();

      int hargaFinalYangDisetujui = hitunganKubikMurni;
      if (hasCustomFinalPrice) {
        hargaFinalYangDisetujui = customFinalPrice;
      } else if (!hasCustomCubicPrice && hitunganKubikMurni > totalEceranAsli) {
        hargaFinalYangDisetujui = totalEceranAsli; 
      } else {
        hargaFinalYangDisetujui = (hitunganKubikMurni / 1000).floor() * 1000; 
      }

      int remainingPrice = hargaFinalYangDisetujui;

      for (int i = 0; i < pItems.length; i++) {
        var item = pItems[i];
        Product p = item['product_obj'] as Product;
        
        double reqQty = (item['request_qty'] as num).toDouble();
        int eceranItem = item['temp_eceran'] as int;
        double itemVolCm = item['temp_vol_cm_total'] as double;
        
        int agreedTotalItem = 0;
        if (i == pItems.length - 1) {
          agreedTotalItem = remainingPrice;
        } else if (totalCm > 0) {
          agreedTotalItem = (itemVolCm / totalCm * hargaFinalYangDisetujui).round();
          remainingPrice -= agreedTotalItem;
        } else if (totalEceranAsli > 0) {
          agreedTotalItem = (eceranItem / totalEceranAsli * hargaFinalYangDisetujui).round();
          remainingPrice -= agreedTotalItem;
        } else {
          agreedTotalItem = 0;
        }

        item['agreed_total'] = agreedTotalItem;
        item['normal_eceran_total'] = eceranItem;
        item['package_pure_cubic_total'] = hitunganKubikMurni;
        if (hasCustomCubicPrice) {
          item['package_custom_cubic_price'] = cubicPrice;
        } else {
          item.remove('package_custom_cubic_price');
        }
        if (hasCustomFinalPrice) {
          item['package_custom_final_price'] = hargaFinalYangDisetujui;
        } else {
          item.remove('package_custom_final_price');
        }
        item['sell_price'] = reqQty > 0 ? (agreedTotalItem / reqQty).round() : 0;
        
        int capitalCubic = p.buyPriceCubic > 0 ? p.buyPriceCubic : (p.buyPriceUnit * p.packContent).round();
        int capitalPerPiece = capitalCubic > 0 && reqQty > 0 ? (((itemVolCm / 10000.0) * capitalCubic) / reqQty).round() : p.buyPriceUnit;
        item['capital_price'] = capitalPerPiece;
        item['capital_total'] = ((itemVolCm / 10000.0) * capitalCubic).round();
        item['is_grosir'] = false; 
        
        String volCmStr = NumberFormat('#,###', 'id_ID').format(itemVolCm);
        
        String currentUnit = item['unit_type'] as String;
        String originalUnit = currentUnit;
        if (currentUnit.contains('[PAKET_')) {
            originalUnit = currentUnit.substring(0, currentUnit.indexOf('[PAKET_')).trim();
        }
        if (originalUnit.contains('(')) {
            originalUnit = originalUnit.substring(0, originalUnit.indexOf('(')).trim();
        }

        item['unit_type'] = '$originalUnit ($volCmStr cm)[PAKET_${cubicPrice}_${hargaFinalYangDisetujui}_$uniqueId]';

        item.remove('temp_vol_cm_total');
        item.remove('temp_eceran');
      }
    }
    return cartItems;
  }

  Future<Map<String, dynamic>> saveTransaction({
    required List<Map<String, dynamic>> cartItems,
    required String customerName,
    required String customerPhone,
    required String customerAddress,
    required int totalPrice,
    required int operationalCost,
    required int discount,
    required String paymentMethod,
    required String paymentStatus,
    required DateTime transactionDate, 
    int cutProfit = 0,
    String deliveryStatus = 'Selesai',
  }) async {
    return await _reviewDS.saveTransactionToDb(
      cartItems: cartItems, customerName: customerName, customerPhone: customerPhone, 
      customerAddress: customerAddress, totalPrice: totalPrice, operationalCost: operationalCost, 
      discount: discount, paymentMethod: paymentMethod, paymentStatus: paymentStatus,
      transactionDate: transactionDate, cutProfit: cutProfit,
      deliveryStatus: deliveryStatus,
    );
  }

}