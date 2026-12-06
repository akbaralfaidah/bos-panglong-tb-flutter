import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../controllers/stock_history_controller.dart';
import '../helpers/app_notification.dart';
import '../helpers/search_helper.dart';
import '../helpers/session_manager.dart';
import '../helpers/stock_history_grouper.dart';
import '../models/product.dart';
import '../theme/app_colors.dart';
import '../theme/glass_widgets.dart';
import 'new_product_receipt_screen.dart';
import 'product_list_screen.dart';
import 'stock_receipt_screen.dart';

class StockHistoryScreen extends StatefulWidget {
  const StockHistoryScreen({super.key});

  @override
  State<StockHistoryScreen> createState() => _StockHistoryScreenState();
}

class _StockHistoryScreenState extends State<StockHistoryScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final StockHistoryController _controller = StockHistoryController();

  List<Map<String, dynamic>> _historyData = [];
  bool _isLoading = true;

  int _grandTotalUangKeluar = 0;
  String _selectedFilter = 'Semua';

  // Sisa stok real-time gudang
  int _sisaBatangKayu = 0;
  double _sisaVolumeKayu = 0;
  int _sisaItemBangunan = 0;

  // Pencarian & state dropdown nota
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  final ScrollController _scrollController = ScrollController();
  final Set<String> _expandedNotaKeys = {};

  final List<String> _filters = const [
    'Semua',
    'Hari Ini',
    'Kemarin',
    '7 Hari',
    'Bulan Ini',
    'Pilih Tanggal',
  ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging) {
        _expandedNotaKeys.clear();
        _fetchData();
      }
    });
    _fetchData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _fetchData() async {
    setState(() => _isLoading = true);

    try {
      final results = await Future.wait([
        _controller.getStockHistory('KAYU', _selectedFilter),
        _controller.getStockHistory('BANGUNAN', _selectedFilter),
      ]);

      final dataKayu = results[0];
      final dataBangunan = results[1];

      int grandTotal = 0;
      for (final item in [...dataKayu, ...dataBangunan]) {
        final double qty = (item['quantity'] as num?)?.toDouble() ?? 0.0;
        final int price = (item['price'] as num?)?.toInt() ?? 0;
        final int itemTotal =
            item.containsKey('total_price') && item['total_price'] != null
                ? (item['total_price'] as num).toInt()
                : (qty * price).round();
        grandTotal += itemTotal;
      }

      // Tarik sisa stok real-time gudang
      final String storeId = SessionManager().uid ?? 'UNKNOWN_STORE';
      final prodSnap = await FirebaseFirestore.instance
          .collection('stores')
          .doc(storeId)
          .collection('products')
          .get();

      int tempSisaBatangKayu = 0;
      double tempSisaVolumeKayu = 0;
      int tempSisaItemBangunan = 0;

      for (final doc in prodSnap.docs) {
        final p = doc.data();
        if (p['is_active'] == false) continue;
        final String type = (p['type'] ?? '').toString();
        final double stock = (p['stock'] as num?)?.toDouble() ?? 0;
        final String dim = (p['dimensions'] ?? '').toString();

        if (type == 'KAYU' || type == 'RENG' || type == 'BULAT') {
          tempSisaBatangKayu += stock.toInt();
          double volCm = 0;
          if (type == 'KAYU' && dim.contains('x')) {
            final d = dim.split('x');
            if (d.length >= 3) {
              final double t = double.tryParse(d[0]) ?? 0;
              final double l = double.tryParse(d[1]) ?? 0;
              final double panjang = double.tryParse(d[2]) ?? 0;
              volCm = t * l * panjang;
            }
          } else if (type == 'RENG') {
            if (dim == '2x3') {
              volCm = 24.0;
            } else if (dim == '3x4') {
              volCm = 48.0;
            }
          }
          tempSisaVolumeKayu += (stock * volCm);
        } else if (type == 'BANGUNAN') {
          tempSisaItemBangunan += stock.toInt();
        }
      }

      if (mounted) {
        setState(() {
          _grandTotalUangKeluar = grandTotal;
          _historyData = _tabController.index == 0 ? dataKayu : dataBangunan;
          _sisaBatangKayu = tempSisaBatangKayu;
          _sisaVolumeKayu = tempSisaVolumeKayu;
          _sisaItemBangunan = tempSisaItemBangunan;
        });
      }
    } catch (e) {
      if (mounted) {
        AppNotification.show(
          context,
          message: "Error filter: $e",
          type: AppNotificationType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _pickDateRange() async {
    final bool isDark = AppColors.isDark;
    final DateTimeRange? range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      builder: (context, child) {
        return Theme(
          data: isDark
              ? ThemeData.dark().copyWith(
                  colorScheme: const ColorScheme.dark(
                    primary: AppColors.secondaryNavy,
                    onPrimary: Colors.white,
                  ),
                )
              : ThemeData.light().copyWith(
                  colorScheme: const ColorScheme.light(
                    primary: AppColors.primaryNavy,
                    onPrimary: Colors.white,
                  ),
                ),
          child: child!,
        );
      },
    );

    if (range != null) {
      final String start = DateFormat('yyyy-MM-dd').format(range.start);
      final String end = DateFormat('yyyy-MM-dd').format(range.end);
      setState(() {
        _selectedFilter = "CUSTOM|$start|$end";
        _expandedNotaKeys.clear();
      });
      _fetchData();
    }
  }

  String _formatDateHeader(DateTime date) {
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    final DateTime yesterday = today.subtract(const Duration(days: 1));
    final DateTime target = DateTime(date.year, date.month, date.day);

    if (target == today) return "Hari Ini";
    if (target == yesterday) return "Kemarin";
    return DateFormat('dd MMM yyyy').format(target);
  }

  String _formatRp(dynamic number) => NumberFormat.currency(
        locale: 'id',
        symbol: 'Rp ',
        decimalDigits: 0,
      ).format(number);

  Future<void> _openNotaReceipt(StockReceiptGroup group) async {
    if (group.isAuditLog) {
      AppNotification.show(
        context,
        message: "Ini adalah log otomatis edit info, bukan nota transaksi.",
        type: AppNotificationType.warning,
      );
      return;
    }

    if (group.isNewProduct && group.items.isNotEmpty) {
      final first = group.items.first;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => NewProductReceiptScreen(
            productName: first.displayName,
            addedQty: first.inputQty,
            unitName: first.inputUnit,
            totalExpense: first.totalModal,
            transactionDate: group.exactDate,
          ),
        ),
      );
      if (mounted) _fetchData();
      return;
    }

    final batchData =
        await DepotLoadingIndicator.runWithDialog<List<Map<String, dynamic>>>(
      context,
      message: "Memuat bukti stok masuk...",
      task: () => _controller.getStockLogsByExactDate(group.exactDate),
    );
    if (!mounted) return;

    final List<StockCartItem> batchItems = [];
    int grandTotalExpense = 0;

    for (final bItem in batchData) {
      final parsed = StockHistoryGrouper.parseItem(bItem);
      grandTotalExpense += parsed.totalModal;

      final double bCurrentStock =
          (bItem['current_stock'] as num?)?.toDouble() ?? 0.0;
      double bStokAwal = bCurrentStock - parsed.quantity;
      if (bStokAwal < 0) bStokAwal = 0;

      final Product p = Product(
        id: bItem['product_id'] as int?,
        name: parsed.displayName,
        type: parsed.prodType,
        woodClass: bItem['wood_class']?.toString(),
        source: parsed.source,
        dimensions: parsed.dimensions,
        stock: bCurrentStock,
        buyPriceUnit: 0,
        sellPriceUnit: 0,
        buyPriceCubic: 0,
        sellPriceCubic: 0,
        packContent: 1,
      );

      batchItems.add(
        StockCartItem(
          product: p,
          addedQty: parsed.inputQty,
          totalExpense: parsed.totalModal,
          isGrosir: false,
          unitName: parsed.inputUnit,
          finalStockAdd: bStokAwal + parsed.quantity,
        ),
      );
    }

    if (mounted) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => StockReceiptScreen(
            items: batchItems,
            totalExpense: grandTotalExpense,
            transactionDate: group.exactDate,
          ),
        ),
      );
      if (mounted) _fetchData();
    }
  }

  Widget _buildNotaCard(StockReceiptGroup group) {
    final bool hasSearch = _searchQuery.trim().isNotEmpty;
    final bool isExpanded =
        hasSearch || _expandedNotaKeys.contains(group.groupKey);
    final String formattedTime = DateFormat('HH:mm').format(group.dateTime);

    final IconData leadingIcon = group.isAuditLog
        ? Icons.edit_note_rounded
        : (group.isNewProduct
            ? Icons.add_box_rounded
            : Icons.receipt_long_rounded);
    final Color accentColor = group.isAuditLog
        ? AppColors.menuAmberIcon
        : (group.isNewProduct
            ? AppColors.menuTealIcon
            : AppColors.menuBlueIcon);
    final Color accentBg = group.isAuditLog
        ? AppColors.menuAmberBg
        : (group.isNewProduct ? AppColors.menuTealBg : AppColors.menuBlueBg);
    final String titleLabel = group.isAuditLog
        ? "Edit Info"
        : (group.isNewProduct ? "Produk Baru" : "Nota Stok Masuk");

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: AppColors.liquidGlassCard(
        radius: 18,
        borderColor: isExpanded
            ? accentColor.withValues(alpha: 0.45)
            : AppColors.borderLight,
      ),
      child: Column(
        children: [
          // Header minimalis nota (tap untuk buka/tutup dropdown daftar barang)
          InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () {
              FocusManager.instance.primaryFocus?.unfocus();
              if (hasSearch) return;
              setState(() {
                if (_expandedNotaKeys.contains(group.groupKey)) {
                  _expandedNotaKeys.remove(group.groupKey);
                } else {
                  _expandedNotaKeys.add(group.groupKey);
                }
              });
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  GlassIconBadge(
                    icon: leadingIcon,
                    iconColor: accentColor,
                    bgColor: accentBg,
                    size: 40,
                    iconSize: 20,
                    radius: 12,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                "$titleLabel • $formattedTime",
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13.5,
                                  color: AppColors.textDark,
                                ),
                              ),
                            ),
                            if (!group.isAuditLog) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: accentBg,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  "${group.itemCount} Brg",
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: accentColor,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          group.primarySource != '-'
                              ? "${group.primarySource} • ${group.cashierName}"
                              : "Admin: ${group.cashierName}",
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textGrey,
                          ),
                        ),
                        if (!isExpanded) ...[
                          const SizedBox(height: 3),
                          Text(
                            group.previewItemsSummary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.primaryInk,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!group.isAuditLog)
                        Text(
                          _formatRp(group.totalModal),
                          style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 13.5,
                            color: AppColors.statusGreen,
                          ),
                        ),
                      const SizedBox(height: 2),
                      AnimatedRotation(
                        turns: isExpanded ? 0.5 : 0.0,
                        duration: const Duration(milliseconds: 200),
                        child: Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 22,
                          color: AppColors.textGrey,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // Dropdown daftar barang dalam nota
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: isExpanded
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: Column(
                      children: [
                        Divider(height: 1, color: AppColors.borderLight),
                        const SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceGrey,
                            borderRadius: BorderRadius.circular(13),
                          ),
                          child: Column(
                            children: [
                              for (int idx = 0; idx < group.items.length; idx++) ...[
                                _buildNotaItemRow(
                                  group.items[idx],
                                  index: idx,
                                  isAudit: group.isAuditLog,
                                ),
                                if (idx < group.items.length - 1)
                                  Divider(
                                    height: 14,
                                    color: AppColors.borderLight,
                                  ),
                              ],
                            ],
                          ),
                        ),
                        if (!group.isAuditLog) ...[
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  group.totalVolumeCm > 0
                                      ? "Vol: ${NumberFormat('#,###', 'id_ID').format(group.totalVolumeCm.round())} cm"
                                      : "${group.itemCount} item dalam nota ini",
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textGrey,
                                  ),
                                ),
                              ),
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.primaryNavy,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  elevation: 0,
                                ),
                                onPressed: () => _openNotaReceipt(group),
                                icon: const Icon(
                                  Icons.receipt_long_rounded,
                                  size: 15,
                                  color: AppColors.accentGold,
                                ),
                                label: const Text(
                                  "Lihat / Cetak Nota",
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.accentGold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  Widget _buildNotaItemRow(
    StockNotaItem item, {
    required int index,
    required bool isAudit,
  }) {
    final bool isSearchMatch = _searchQuery.trim().isNotEmpty &&
        (SearchHelper.smartSearch(_searchQuery, item.displayName) ||
            SearchHelper.smartSearch(_searchQuery, item.note));

    if (isAudit) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            item.displayName,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 13,
              color: AppColors.textDark,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            item.note,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: AppColors.menuAmberIcon,
              height: 1.35,
            ),
          ),
        ],
      );
    }

    return Container(
      padding: isSearchMatch
          ? const EdgeInsets.symmetric(horizontal: 6, vertical: 4)
          : EdgeInsets.zero,
      decoration: isSearchMatch
          ? BoxDecoration(
              color: AppColors.menuBlueBg,
              borderRadius: BorderRadius.circular(8),
            )
          : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.cardSurface,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: AppColors.borderLight),
            ),
            child: Text(
              "${index + 1}",
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: AppColors.textGrey,
              ),
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.displayName,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    color: AppColors.textDark,
                  ),
                ),
                const SizedBox(height: 2),
                Wrap(
                  spacing: 6,
                  runSpacing: 2,
                  children: [
                    Text(
                      item.hasDistinctInputUnit
                          ? "+${item.qtyFormatted} ${item.inputUnit} (${item.baseQtyFormatted} ${item.baseUnit})"
                          : "+${item.qtyFormatted} ${item.inputUnit}",
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.menuBlueIcon,
                      ),
                    ),
                    if (item.woodClass.isNotEmpty)
                      Text(
                        "• ${item.woodClass}",
                        style: TextStyle(
                          fontSize: 11,
                          color: AppColors.textGrey,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
                if (item.modalSebelum != null &&
                    item.modalSesudah != null &&
                    item.modalSesudah! > 0 &&
                    item.modalSebelum != item.modalSesudah)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      "Modal: ${_formatRp(item.modalSebelum)} → ${_formatRp(item.modalSesudah)}",
                      style: TextStyle(
                        fontSize: 10.5,
                        color: AppColors.textGrey,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            _formatRp(item.totalModal),
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 12.5,
              color: AppColors.textDark,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<StockReceiptGroup> notaGroups =
        StockHistoryGrouper.groupLogsByNota(
      _historyData,
      searchQuery: _searchQuery,
    );

    int totalUangKeluarTabAktif = 0;
    int totalBatangMasuk = 0;
    double totalVolumeMasuk = 0;
    int totalItemsCount = 0;

    for (final g in notaGroups) {
      totalUangKeluarTabAktif += g.totalModal;
      totalBatangMasuk += g.totalBaseQty.round();
      totalVolumeMasuk += g.totalVolumeCm;
      totalItemsCount += g.itemCount;
    }

    final String summaryUnit = _tabController.index == 0 ? "Btg" : "Item";
    final bool allExpanded = notaGroups.isNotEmpty &&
        notaGroups.every((g) => _expandedNotaKeys.contains(g.groupKey));

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: Scaffold(
        backgroundColor: AppColors.liquidBackground,
        appBar: AppBar(
          title: const Text(
            "Riwayat Stok Masuk",
            style: TextStyle(
              color: AppColors.pureWhite,
              fontWeight: FontWeight.bold,
            ),
          ),
          backgroundColor: AppColors.navyGlassStart,
          flexibleSpace: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [AppColors.navyGlassStart, AppColors.navyGlassMid],
              ),
            ),
          ),
          iconTheme: const IconThemeData(color: AppColors.pureWhite),
          elevation: 0,
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(105),
            child: Column(
              children: [
                const Text(
                  "TOTAL (KAYU + BANGUNAN)",
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _formatRp(_grandTotalUangKeluar),
                  style: const TextStyle(
                    color: AppColors.accentGold,
                    fontSize: 32,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 15),
                TabBar(
                  controller: _tabController,
                  indicatorColor: AppColors.accentGold,
                  indicatorWeight: 4,
                  labelColor: AppColors.accentGold,
                  unselectedLabelColor: Colors.white60,
                  tabs: const [
                    Tab(
                      child: Text(
                        "KAYU & RENG",
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    Tab(
                      child: Text(
                        "BANGUNAN",
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        body: LiquidAmbientBackground(
          child: ResponsiveLayout.constrained(
            context: context,
            maxWidth: 960,
            child: Column(
              children: [
                Container(
                  decoration: AppColors.liquidNavyHeader(bottomRadius: 26),
                  padding: const EdgeInsets.only(top: 10, bottom: 16),
                  child: Column(
                    children: [
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: _filters.map((filter) {
                            bool isSelected = false;
                            String displayLabel = filter;

                            if (filter == 'Pilih Tanggal') {
                              if (_selectedFilter.startsWith('CUSTOM|')) {
                                isSelected = true;
                                final parts = _selectedFilter.split('|');
                                displayLabel =
                                    "${DateFormat('dd MMM').format(DateTime.parse(parts[1]))} - ${DateFormat('dd MMM').format(DateTime.parse(parts[2]))}";
                              }
                            } else {
                              isSelected = _selectedFilter == filter;
                            }

                            return Padding(
                              padding: const EdgeInsets.only(right: 10),
                              child: LiquidPressWrapper(
                                pressedScale: 0.93,
                                child: InkWell(
                                  onTap: () {
                                    if (filter == 'Pilih Tanggal') {
                                      _pickDateRange();
                                    } else {
                                      setState(() {
                                        _selectedFilter = filter;
                                        _expandedNotaKeys.clear();
                                      });
                                      _fetchData();
                                    }
                                  },
                                  borderRadius: BorderRadius.circular(22),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 8,
                                    ),
                                    decoration: AppColors.glassFilterPill(
                                      isSelected: isSelected,
                                    ),
                                    child: Row(
                                      children: [
                                        if (isSelected &&
                                            filter != 'Pilih Tanggal')
                                          const Padding(
                                            padding: EdgeInsets.only(right: 6),
                                            child: Icon(
                                              Icons.check,
                                              color: AppColors.primaryNavy,
                                              size: 16,
                                            ),
                                          ),
                                        if (filter == 'Pilih Tanggal')
                                          Padding(
                                            padding:
                                                const EdgeInsets.only(right: 6),
                                            child: Icon(
                                              Icons.calendar_month,
                                              color: isSelected
                                                  ? AppColors.primaryNavy
                                                  : Colors.white70,
                                              size: 16,
                                            ),
                                          ),
                                        Text(
                                          displayLabel,
                                          style: TextStyle(
                                            color: isSelected
                                                ? AppColors.primaryNavy
                                                : Colors.white70,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: TextField(
                          controller: _searchController,
                          style: TextStyle(color: AppColors.textDark),
                          onChanged: (val) =>
                              setState(() => _searchQuery = val),
                          decoration: InputDecoration(
                            hintText: "Cari nama barang, sumber, atau admin...",
                            hintStyle: TextStyle(
                              color: AppColors.textGrey,
                              fontSize: 13,
                            ),
                            prefixIcon: Icon(
                              Icons.search,
                              color: AppColors.textGrey,
                            ),
                            suffixIcon: _searchQuery.isNotEmpty
                                ? IconButton(
                                    icon: Icon(
                                      Icons.close_rounded,
                                      size: 18,
                                      color: AppColors.textGrey,
                                    ),
                                    onPressed: () {
                                      _searchController.clear();
                                      setState(() => _searchQuery = '');
                                    },
                                  )
                                : null,
                            filled: true,
                            fillColor: AppColors.cardSurface,
                            contentPadding:
                                const EdgeInsets.symmetric(vertical: 0),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Summary Card 3 Kolom
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                  child: GlassContainer(
                    borderRadius: 20,
                    padding: const EdgeInsets.all(14),
                    child: IntrinsicHeight(
                      child: Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  "Keluar (${_tabController.index == 0 ? 'Kayu' : 'Bgn'})",
                                  style: TextStyle(
                                    color: AppColors.textGrey,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    _formatRp(totalUangKeluarTabAktif),
                                    style: const TextStyle(
                                      color: AppColors.statusRed,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          VerticalDivider(
                            color: AppColors.borderLight,
                            thickness: 1,
                            width: 18,
                          ),
                          Expanded(
                            flex: 4,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  "Masuk",
                                  style: TextStyle(
                                    color: AppColors.textGrey,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    "${NumberFormat('#,###', 'id_ID').format(totalBatangMasuk)} $summaryUnit",
                                    style: const TextStyle(
                                      color: AppColors.menuBlueIcon,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                                if (_tabController.index == 0)
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      "${NumberFormat('#,###', 'id_ID').format(totalVolumeMasuk.round())} cm",
                                      style: TextStyle(
                                        color: AppColors.textDark,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          VerticalDivider(
                            color: AppColors.borderLight,
                            thickness: 1,
                            width: 18,
                          ),
                          Expanded(
                            flex: 4,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  "Sisa Gudang",
                                  style: TextStyle(
                                    color: AppColors.textGrey,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    "${NumberFormat('#,###', 'id_ID').format(_tabController.index == 0 ? _sisaBatangKayu : _sisaItemBangunan)} $summaryUnit",
                                    style: TextStyle(
                                      color: AppColors.primaryInk,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                                if (_tabController.index == 0)
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      "${NumberFormat('#,###', 'id_ID').format(_sisaVolumeKayu.round())} cm",
                                      style: TextStyle(
                                        color: AppColors.primaryInk,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // Bar jumlah nota + tombol Buka/Tutup Semua
                if (!_isLoading && notaGroups.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 2, 16, 6),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          "${notaGroups.length} Nota • $totalItemsCount Barang",
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textGrey,
                          ),
                        ),
                        if (_searchQuery.trim().isEmpty)
                          InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () {
                              setState(() {
                                if (allExpanded) {
                                  _expandedNotaKeys.clear();
                                } else {
                                  _expandedNotaKeys.addAll(
                                    notaGroups.map((g) => g.groupKey),
                                  );
                                }
                              });
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.menuBlueBg,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    allExpanded
                                        ? Icons.unfold_less_rounded
                                        : Icons.unfold_more_rounded,
                                    size: 15,
                                    color: AppColors.menuBlueIcon,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    allExpanded ? "Tutup Semua" : "Buka Semua",
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.menuBlueIcon,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),

                // Daftar Nota (Minimalis + Dropdown)
                Expanded(
                  child: DepotLoadingGate(
                    isLoading: _isLoading,
                    message: "Memuat riwayat stok masuk...",
                    child: notaGroups.isEmpty
                        ? Center(
                            child: Text(
                              "Tidak ada riwayat / tidak ditemukan.",
                              style: TextStyle(color: AppColors.textGrey),
                            ),
                          )
                        : ListView.builder(
                            controller: _scrollController,
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                            itemCount: notaGroups.length,
                            itemBuilder: (ctx, i) {
                              final group = notaGroups[i];
                              final String currDateStr =
                                  _formatDateHeader(group.dateTime);
                              bool showHeader = false;
                              if (i == 0) {
                                showHeader = true;
                              } else {
                                final String prevDateStr = _formatDateHeader(
                                  notaGroups[i - 1].dateTime,
                                );
                                if (currDateStr != prevDateStr) {
                                  showHeader = true;
                                }
                              }

                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (showHeader)
                                    Padding(
                                      padding: const EdgeInsets.only(
                                        top: 8,
                                        bottom: 8,
                                        left: 4,
                                      ),
                                      child: Text(
                                        currDateStr,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          color: AppColors.primaryInk,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                  _buildNotaCard(group),
                                ],
                              );
                            },
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
