import '../helpers/search_helper.dart';

/// Satu baris item ringkas di dalam sebuah Nota Stok Masuk.
class StockNotaItem {
  final Map<String, dynamic> raw;
  final String displayName;
  final String prodType;
  final String dimensions;
  final double quantity;
  final double inputQty;
  final String inputUnit;
  final String baseUnit;
  final int unitPrice;
  final int totalModal;
  final String note;
  final String source;
  final String woodClass;
  final double volumeCm;
  final int? modalSebelum;
  final int? modalSesudah;

  const StockNotaItem({
    required this.raw,
    required this.displayName,
    required this.prodType,
    required this.dimensions,
    required this.quantity,
    required this.inputQty,
    required this.inputUnit,
    required this.baseUnit,
    required this.unitPrice,
    required this.totalModal,
    required this.note,
    required this.source,
    required this.woodClass,
    required this.volumeCm,
    this.modalSebelum,
    this.modalSesudah,
  });

  String get qtyFormatted => _fmtNumber(inputQty);
  String get baseQtyFormatted => _fmtNumber(quantity);

  bool get hasDistinctInputUnit =>
      inputUnit.trim().isNotEmpty &&
      inputUnit.trim() != '-' &&
      (inputQty != quantity ||
          inputUnit.trim().toLowerCase() != baseUnit.trim().toLowerCase());

  static String _fmtNumber(double value) {
    if ((value - value.roundToDouble()).abs() < 0.001) {
      return value.round().toString();
    }
    return value
        .toStringAsFixed(2)
        .replaceAll(RegExp(r'0+$'), '')
        .replaceAll(RegExp(r'\.$'), '');
  }
}

/// Satu grup Nota Stok Masuk (atau entri Produk Baru / Audit Log).
class StockReceiptGroup {
  final String groupKey;
  final String exactDate;
  final DateTime dateTime;
  final bool isAuditLog;
  final bool isNewProduct;
  final String cashierName;
  final String primarySource;
  final int totalModal;
  final double totalBaseQty;
  final double totalVolumeCm;
  final bool hasReceiptProof;
  final List<StockNotaItem> items;

  const StockReceiptGroup({
    required this.groupKey,
    required this.exactDate,
    required this.dateTime,
    required this.isAuditLog,
    required this.isNewProduct,
    required this.cashierName,
    required this.primarySource,
    required this.totalModal,
    required this.totalBaseQty,
    required this.totalVolumeCm,
    required this.hasReceiptProof,
    required this.items,
  });

  int get itemCount => items.length;

  /// Ringkasan singkat nama barang pada kartu nota sebelum dropdown dibuka
  /// (misal: "Kayu 6x12x2 Kulim, Reng 3x4 +2 lainnya").
  String get previewItemsSummary {
    if (items.isEmpty) return '-';
    if (items.length == 1) return items.first.displayName;
    if (items.length == 2) {
      return '${items[0].displayName}, ${items[1].displayName}';
    }
    final int rest = items.length - 2;
    return '${items[0].displayName}, ${items[1].displayName} +$rest lainnya';
  }
}

/// Helper murni untuk membersihkan nama item stok log dan mengelompokkannya
/// berdasarkan Nota (`date` yang sama) secara kronologis.
class StockHistoryGrouper {
  static StockNotaItem parseItem(Map<String, dynamic> raw) {
    final double qty = (raw['quantity'] as num?)?.toDouble() ?? 0.0;
    final int price = (raw['price'] as num?)?.toInt() ?? 0;
    final int totalModal =
        raw.containsKey('total_price') && raw['total_price'] != null
            ? (raw['total_price'] as num).toInt()
            : (qty * price).round();

    final String rawName = (raw['product_name'] ?? '').toString();
    final String prodType = (raw['prod_type'] ?? raw['type'] ?? '').toString();
    final String dim = (raw['dimensions'] ?? '').toString();
    final String note = (raw['note'] ?? '').toString();
    final String source = (raw['source'] ?? '').toString();
    final String woodClass = (raw['wood_class'] ?? '').toString();

    String finalDisplayName = rawName;
    if (prodType == 'KAYU') {
      String jenis = '';
      if (rawName.contains('(') && rawName.contains(')')) {
        final int start = rawName.indexOf('(') + 1;
        final int end = rawName.indexOf(')');
        if (end > start) {
          jenis = rawName.substring(start, end).trim();
        }
      }
      finalDisplayName = 'Kayu $dim $jenis'.trim();
    } else if (prodType == 'RENG') {
      if (dim.isNotEmpty && !rawName.toLowerCase().contains(dim.toLowerCase())) {
        finalDisplayName = 'Reng $dim'.trim();
      }
    } else if (prodType == 'BANGUNAN' && dim.isNotEmpty) {
      final String dimSuffix = '($dim)';
      if (finalDisplayName.endsWith(dimSuffix)) {
        finalDisplayName = finalDisplayName
            .substring(0, finalDisplayName.length - dimSuffix.length)
            .trim();
      }
    }
    if (finalDisplayName.isEmpty) finalDisplayName = 'Produk';

    final String baseUnit =
        prodType == 'BANGUNAN' ? (dim.isNotEmpty ? dim : 'Pcs') : 'Btg';

    final double inputQty =
        raw.containsKey('input_qty') &&
                raw['input_qty'] != null &&
                (raw['input_qty'] as num).toDouble() > 0
            ? (raw['input_qty'] as num).toDouble()
            : qty;

    final String rawInputUnit =
        raw.containsKey('input_unit') &&
                raw['input_unit'] != null &&
                raw['input_unit'].toString().trim().isNotEmpty &&
                raw['input_unit'].toString().trim() != '-'
            ? raw['input_unit'].toString().trim()
            : baseUnit;

    double volCmPerUnit = 0.0;
    if (prodType == 'KAYU' && dim.contains('x')) {
      final d = dim.split('x');
      if (d.length >= 3) {
        final double t = double.tryParse(d[0]) ?? 0;
        final double l = double.tryParse(d[1]) ?? 0;
        final double p = double.tryParse(d[2]) ?? 0;
        volCmPerUnit = t * l * p;
      }
    } else if (prodType == 'RENG') {
      if (dim == '2x3') {
        volCmPerUnit = 24.0;
      } else if (dim == '3x4') {
        volCmPerUnit = 48.0;
      }
    }

    return StockNotaItem(
      raw: raw,
      displayName: finalDisplayName,
      prodType: prodType,
      dimensions: dim,
      quantity: qty,
      inputQty: inputQty,
      inputUnit: rawInputUnit,
      baseUnit: baseUnit,
      unitPrice: price,
      totalModal: totalModal,
      note: note,
      source: source,
      woodClass: woodClass,
      volumeCm: qty * volCmPerUnit,
      modalSebelum: (raw['modal_sebelum'] as num?)?.toInt(),
      modalSesudah: (raw['modal_sesudah'] as num?)?.toInt(),
    );
  }

  /// Mengelompokkan daftar `stock_logs` menjadi daftar Nota (`StockReceiptGroup`).
  ///
  /// - Semua item stok masuk dengan `date` persis sama digabung jadi 1 Nota.
  /// - `Stok Awal` (produk baru) dan `EDIT INFO` (audit log) dipisah rapi agar tidak
  ///   bercampur dengan Nota restok biasa.
  /// - Jika [searchQuery] diisi, hanya Nota yang cocok pada nama barang / catatan /
  ///   sumber / nama admin yang dikembalikan.
  static List<StockReceiptGroup> groupLogsByNota(
    List<Map<String, dynamic>> rawLogs, {
    String searchQuery = '',
  }) {
    final Map<String, List<StockNotaItem>> grouped = {};
    final Map<String, String> exactDates = {};
    final Map<String, bool> auditFlags = {};
    final Map<String, bool> newProdFlags = {};
    final List<String> orderedKeys = [];

    for (int i = 0; i < rawLogs.length; i++) {
      final raw = rawLogs[i];
      final item = parseItem(raw);
      final String dateStr = (raw['date'] ?? '').toString();
      final String idStr = (raw['id'] ?? i).toString();
      final bool isAudit = item.note.contains('EDIT INFO');
      final bool isNewProd = item.note == 'Stok Awal';

      final String key;
      if (isAudit) {
        key = 'AUDIT|$dateStr|$idStr';
      } else if (isNewProd) {
        key = 'NEW|$dateStr|$idStr';
      } else {
        key = 'NOTA|$dateStr';
      }

      if (!grouped.containsKey(key)) {
        grouped[key] = [];
        exactDates[key] = dateStr;
        auditFlags[key] = isAudit;
        newProdFlags[key] = isNewProd;
        orderedKeys.add(key);
      }
      grouped[key]!.add(item);
    }

    final List<StockReceiptGroup> groups = [];
    for (final key in orderedKeys) {
      final items = grouped[key]!;
      final String dateStr = exactDates[key]!;
      final DateTime parsedDate =
          DateTime.tryParse(dateStr) ?? DateTime.fromMillisecondsSinceEpoch(0);

      String cashier = 'Tidak Diketahui';
      String source = '';
      int totalModal = 0;
      double totalQty = 0.0;
      double totalVol = 0.0;
      bool hasProof = false;

      for (final it in items) {
        totalModal += it.totalModal;
        totalQty += it.quantity;
        totalVol += it.volumeCm;
        if (it.raw['receipt_proof'] != null) hasProof = true;
        final String c = (it.raw['cashier_name'] ?? '').toString().trim();
        if (cashier == 'Tidak Diketahui' && c.isNotEmpty) {
          cashier = c;
        }
        if (source.isEmpty && it.source.trim().isNotEmpty) {
          source = it.source.trim();
        }
      }

      groups.add(
        StockReceiptGroup(
          groupKey: key,
          exactDate: dateStr,
          dateTime: parsedDate,
          isAuditLog: auditFlags[key] == true,
          isNewProduct: newProdFlags[key] == true,
          cashierName: cashier,
          primarySource: source.isEmpty ? '-' : source,
          totalModal: totalModal,
          totalBaseQty: totalQty,
          totalVolumeCm: totalVol,
          hasReceiptProof: hasProof,
          items: items,
        ),
      );
    }

    // Urutkan terbaru di atas
    groups.sort((a, b) => b.dateTime.compareTo(a.dateTime));

    final String q = searchQuery.trim();
    if (q.isEmpty) return groups;

    return groups.where((group) {
      if (SearchHelper.smartSearch(q, group.cashierName) ||
          SearchHelper.smartSearch(q, group.primarySource)) {
        return true;
      }
      for (final it in group.items) {
        if (SearchHelper.smartSearch(q, it.displayName) ||
            SearchHelper.smartSearch(q, it.note) ||
            SearchHelper.smartSearch(q, it.source) ||
            SearchHelper.smartSearch(q, (it.raw['product_name'] ?? '').toString())) {
          return true;
        }
      }
      return false;
    }).toList();
  }
}
