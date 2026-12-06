import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../controllers/bulk_stock_controller.dart';
import '../controllers/product_controller.dart';
import '../helpers/app_notification.dart';
import '../helpers/product_weight_helper.dart';
import '../helpers/stock_cost_calculator.dart';
import '../models/product.dart';
import '../theme/app_colors.dart';
import '../theme/glass_widgets.dart';
import 'product_list_screen.dart';
import 'stock_receipt_screen.dart';

class ReviewStockScreen extends StatefulWidget {
  final List<StockCartItem> cartItems;

  const ReviewStockScreen({super.key, required this.cartItems});

  @override
  State<ReviewStockScreen> createState() => _ReviewStockScreenState();
}

class _ReviewStockScreenState extends State<ReviewStockScreen> {
  final BulkStockController _bulkController = BulkStockController();
  final ProductController _productController = ProductController();

  late List<StockCartItem> _items;
  bool _isLoading = false;

  DateTime _transactionDate = DateTime.now();

  // 🚚 FITUR BAGI ONGKIR (MULTI-SATUAN & FLEKSIBEL)
  bool _ongkirEnabled = false;
  bool _ongkirApplied = false;
  HppRoundingMode _roundingMode = HppRoundingMode.exact;
  final TextEditingController _ongkirController = TextEditingController();
  List<int> _originalExpenses = [];
  ShippingAllocationResult? _appliedAllocation;

  @override
  void initState() {
    super.initState();
    _items = List.from(widget.cartItems);
    _originalExpenses = _items.map((e) => e.totalExpense).toList();
    _syncLatestProductWeights();
  }

  @override
  void dispose() {
    _ongkirController.dispose();
    super.dispose();
  }

  /// Ambil data berat produk terbaru dari Firestore agar selalu sinkron dengan
  /// menu "Berat Barang" di Dashboard & perangkat lain.
  Future<void> _syncLatestProductWeights() async {
    try {
      final latestProducts = await _productController.getAllProducts();
      if (!mounted || latestProducts.isEmpty) return;

      final Map<int, Product> byId = {
        for (final p in latestProducts)
          if (p.id != null) p.id!: p,
      };

      bool changed = false;
      final List<StockCartItem> refreshed = [];
      for (final item in _items) {
        final Product? fresh =
            item.product.id != null ? byId[item.product.id!] : null;
        if (fresh != null &&
            (fresh.weightUnit != item.product.weightUnit ||
                fresh.weightGrosir != item.product.weightGrosir ||
                fresh.weightPack != item.product.weightPack)) {
          changed = true;
          refreshed.add(
            StockCartItem(
              product: item.product.copyWithWeights(
                weightUnit: fresh.weightUnit,
                weightGrosir: fresh.weightGrosir,
                weightPack: fresh.weightPack,
              ),
              addedQty: item.addedQty,
              isGrosir: item.isGrosir,
              totalExpense: item.totalExpense,
              unitName: item.unitName,
              finalStockAdd: item.finalStockAdd,
              useProfitForCapital: item.useProfitForCapital,
            ),
          );
        } else {
          refreshed.add(item);
        }
      }
      if (changed && mounted) {
        setState(() => _items = refreshed);
      }
    } catch (_) {
      // Offline / cache: pakai berat yang sudah menempel pada item.product
    }
  }

  int get _totalExpense =>
      _items.fold(0, (sum, item) => sum + item.totalExpense);

  int get _totalOriginalExpense =>
      _originalExpenses.fold(0, (sum, exp) => sum + exp);

  int get _missingWeightCount {
    int missing = 0;
    for (final item in _items) {
      final info = ProductWeightHelper.resolveForStockEntry(
        item.product,
        unitName: item.unitName,
        isGrosir: item.isGrosir,
      );
      if (!info.hasWeight) missing++;
    }
    return missing;
  }

  String _formatRp(int number) => NumberFormat.currency(
        locale: 'id',
        symbol: 'Rp ',
        decimalDigits: 0,
      ).format(number);

  /// Reset ongkir -> kembalikan seluruh totalExpense ke harga beli asli.
  /// Dipanggil di dalam setState.
  void _resetOngkir() {
    for (int i = 0; i < _items.length; i++) {
      if (i < _originalExpenses.length) {
        _items[i] = StockCartItem(
          product: _items[i].product,
          addedQty: _items[i].addedQty,
          isGrosir: _items[i].isGrosir,
          totalExpense: _originalExpenses[i],
          unitName: _items[i].unitName,
          finalStockAdd: _items[i].finalStockAdd,
          useProfitForCapital: _items[i].useProfitForCapital,
        );
      }
    }
    _ongkirApplied = false;
    _appliedAllocation = null;
  }

  void _dismissKeyboard() {
    FocusManager.instance.primaryFocus?.unfocus();
  }

  /// Bottom Sheet modern untuk input berat sesuai satuan masuk + LIVE preview ongkir.
  void _showOngkirSheet() {
    _dismissKeyboard();
    final int ongkirTotal = int.tryParse(
          _ongkirController.text.replaceAll(RegExp(r'[^0-9]'), ''),
        ) ??
        0;
    if (ongkirTotal <= 0) {
      AppNotification.show(
        context,
        message: "Masukkan nominal Total Ongkos Kirim terlebih dahulu!",
        type: AppNotificationType.warning,
      );
      return;
    }
    if (_items.isEmpty) return;

    // Resolve slot & pre-fill berat yang 100% sesuai satuan tiap baris item
    final List<ProductWeightSlotInfo> slotInfos = [];
    final List<TextEditingController> weightControllers = [];
    final List<bool> userTouched = List.filled(_items.length, false);

    for (int i = 0; i < _items.length; i++) {
      final item = _items[i];
      final info = ProductWeightHelper.resolveForStockEntry(
        item.product,
        unitName: item.unitName,
        isGrosir: item.isGrosir,
      );
      slotInfos.add(info);

      double initWeight = info.effectiveWeightKg;
      if (_appliedAllocation != null && i < _appliedAllocation!.items.length) {
        initWeight = _appliedAllocation!.items[i].weightPerEntryUnitKg;
      }

      weightControllers.add(
        TextEditingController(
          text: initWeight > 0
              ? ProductWeightHelper.formatKg(initWeight, useComma: false)
              : '',
        ),
      );
    }

    HppRoundingMode selectedRounding = _roundingMode;
    bool saveWeightsToDb = true;
    bool isSavingApply = false;

    ShippingAllocationResult? computeLiveAllocation() {
      final List<ShippingItemInput> inputs = [];
      for (int i = 0; i < _items.length; i++) {
        final double? parsedKg =
            ProductWeightHelper.parseKg(weightControllers[i].text);
        if (parsedKg == null || parsedKg <= 0) return null;
        final item = _items[i];
        inputs.add(
          ShippingItemInput(
            addedQty: item.addedQty,
            finalStockAdd: item.finalStockAdd,
            originalExpense: _originalExpenses[i],
            weightPerEntryUnitKg: parsedKg,
            entryUnitLabel: item.unitName,
            baseUnitLabel: ProductWeightHelper.unitLabel(item.product),
            slot: slotInfos[i].slot,
          ),
        );
      }
      return ShippingAllocationCalculator.calculate(
        items: inputs,
        totalShipping: ongkirTotal,
        roundingMode: selectedRounding,
      );
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final ShippingAllocationResult? liveResult = computeLiveAllocation();
          int emptyCount = 0;
          for (int i = 0; i < _items.length; i++) {
            final double? w =
                ProductWeightHelper.parseKg(weightControllers[i].text);
            if (w == null || w <= 0) emptyCount++;
          }

          Future<void> applyOngkir() async {
            if (liveResult == null) {
              AppNotification.show(
                sheetCtx,
                message:
                    "Masih ada $emptyCount barang yang beratnya kosong/0 kg!",
                type: AppNotificationType.error,
              );
              return;
            }

            setSheetState(() => isSavingApply = true);
            try {
              // Kumpulkan update berat per produk berdasarkan slot satuan masing-masing
              final Map<int, Map<String, double>> dbBatchUpdates = {};
              final List<StockCartItem> updatedItems = List.from(_items);

              for (int i = 0; i < _items.length; i++) {
                final item = _items[i];
                final alloc = liveResult.items[i];
                final WeightUnitSlot slot = slotInfos[i].slot;
                final double enteredKg = alloc.weightPerEntryUnitKg;

                Product updatedProd = item.product;
                String fieldKey;
                switch (slot) {
                  case WeightUnitSlot.unit:
                    fieldKey = 'weight_unit';
                    updatedProd = updatedProd.copyWithWeights(
                      weightUnit: enteredKg,
                    );
                    break;
                  case WeightUnitSlot.pack:
                    fieldKey = 'weight_pack';
                    updatedProd = updatedProd.copyWithWeights(
                      weightPack: enteredKg,
                    );
                    break;
                  case WeightUnitSlot.grosir:
                    fieldKey = 'weight_grosir';
                    updatedProd = updatedProd.copyWithWeights(
                      weightGrosir: enteredKg,
                    );
                    break;
                }

                if (saveWeightsToDb && item.product.id != null) {
                  dbBatchUpdates.putIfAbsent(item.product.id!, () => {});
                  dbBatchUpdates[item.product.id!]![fieldKey] = enteredKg;
                }

                updatedItems[i] = StockCartItem(
                  product: updatedProd,
                  addedQty: item.addedQty,
                  isGrosir: item.isGrosir,
                  totalExpense: alloc.newTotalExpense,
                  unitName: item.unitName,
                  finalStockAdd: item.finalStockAdd,
                  useProfitForCapital: item.useProfitForCapital,
                );
              }

              // Sinkronkan juga antar baris produk yang sama di keranjang
              // (misal 1 Kodi & 5 Keping dari produk Seng yang sama)
              for (int i = 0; i < updatedItems.length; i++) {
                final int? pid = updatedItems[i].product.id;
                if (pid != null && dbBatchUpdates.containsKey(pid)) {
                  final u = dbBatchUpdates[pid]!;
                  updatedItems[i] = StockCartItem(
                    product: updatedItems[i].product.copyWithWeights(
                      weightUnit: u['weight_unit'],
                      weightGrosir: u['weight_grosir'],
                      weightPack: u['weight_pack'],
                    ),
                    addedQty: updatedItems[i].addedQty,
                    isGrosir: updatedItems[i].isGrosir,
                    totalExpense: updatedItems[i].totalExpense,
                    unitName: updatedItems[i].unitName,
                    finalStockAdd: updatedItems[i].finalStockAdd,
                    useProfitForCapital: updatedItems[i].useProfitForCapital,
                  );
                }
              }

              if (saveWeightsToDb && dbBatchUpdates.isNotEmpty) {
                await _productController
                    .updateProductWeightsBatch(dbBatchUpdates);
              }

              if (mounted) {
                setState(() {
                  _items = updatedItems;
                  _roundingMode = selectedRounding;
                  _ongkirApplied = true;
                  _appliedAllocation = liveResult;
                });
                FocusScope.of(context).unfocus();
              }

              if (sheetCtx.mounted) Navigator.pop(sheetCtx);
              if (mounted) {
                AppNotification.show(
                  context,
                  message: saveWeightsToDb
                      ? "Ongkir diterapkan & berat barang tersimpan ke produk!"
                      : "Ongkir berhasil diterapkan ke harga modal!",
                  type: AppNotificationType.success,
                );
              }
            } catch (e) {
              if (mounted) {
                AppNotification.show(
                  context,
                  message: "Gagal menerapkan ongkir: $e",
                  type: AppNotificationType.error,
                );
              }
            } finally {
              if (sheetCtx.mounted) {
                setSheetState(() => isSavingApply = false);
              }
            }
          }

          return DraggableScrollableSheet(
            initialChildSize: 0.9,
            minChildSize: 0.55,
            maxChildSize: 0.96,
            expand: false,
            builder: (_, scrollController) {
              final double sheetKeyboardInset =
                  MediaQuery.viewInsetsOf(ctx).bottom;
              final bool sheetKeyboardOpen = sheetKeyboardInset > 0;
              return GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: _dismissKeyboard,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    18,
                    12,
                    18,
                    sheetKeyboardInset + 16,
                  ),
                  child: Column(
                    children: [
                      // Handle bar
                      Container(
                        width: 42,
                        height: 4,
                        decoration: BoxDecoration(
                          color: AppColors.borderLight,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Header
                      Row(
                        children: [
                          GlassIconBadge(
                            icon: LucideIcons.truck,
                            iconColor: AppColors.menuBlueIcon,
                            bgColor: AppColors.menuBlueBg,
                            size: 44,
                            iconSize: 21,
                            radius: 13,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  "Bagi Ongkir & Berat Barang",
                                  style: TextStyle(
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.textDark,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  "Total Ongkir: ${_formatRp(ongkirTotal)} • ${_items.length} Barang",
                                  style: const TextStyle(
                                    color: AppColors.statusRed,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (sheetKeyboardOpen)
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                backgroundColor: AppColors.menuBlueBg,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              onPressed: _dismissKeyboard,
                              icon: const Icon(
                                Icons.keyboard_hide_rounded,
                                size: 16,
                                color: AppColors.menuBlueIcon,
                              ),
                              label: const Text(
                                "Selesai",
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.menuBlueIcon,
                                ),
                              ),
                            )
                          else
                            IconButton(
                              icon: Icon(
                                Icons.close_rounded,
                                color: AppColors.textGrey,
                              ),
                              onPressed: () {
                                _dismissKeyboard();
                                Navigator.pop(sheetCtx);
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Scrollable Body
                      Expanded(
                        child: ListView(
                          controller: scrollController,
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                        children: [
                          // Info anti-tertukar satuan
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.menuCyanBg,
                              borderRadius: BorderRadius.circular(12),
                              border:
                                  Border.all(color: AppColors.menuCyanBorder),
                            ),
                            child: const Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.scale_rounded,
                                  size: 16,
                                  color: AppColors.menuCyanIcon,
                                ),
                                SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    "Isi berat sesuai satuan yang tertera di setiap barang (misal kg/Kodi atau kg/Keping). Hasil HPP langsung terhitung otomatis.",
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.menuCyanIcon,
                                      height: 1.35,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),

                          // Section 1: Input berat per item
                          ...List.generate(_items.length, (i) {
                            final item = _items[i];
                            final slotInfo = slotInfos[i];
                            final String displayName =
                                ProductWeightHelper.cleanDisplayName(
                              item.product,
                            );
                            final String qtyStr =
                                ProductWeightHelper.formatQty(item.addedQty);
                            final double? enteredKg =
                                ProductWeightHelper.parseKg(
                              weightControllers[i].text,
                            );
                            final bool hasInput =
                                enteredKg != null && enteredKg > 0;
                            final double lineTotalKg =
                                hasInput ? enteredKg * item.addedQty : 0.0;
                            final ShippingItemAllocation? allocItem =
                                liveResult?.items[i];

                            final int origPerUnit = item.addedQty > 0
                                ? (_originalExpenses[i] / item.addedQty).round()
                                : 0;

                            // Badge status sumber berat
                            String statusLabel;
                            Color statusBg;
                            Color statusFg;
                            IconData statusIcon;

                            if (!hasInput) {
                              statusLabel =
                                  "Belum ada berat/${item.unitName} — wajib diisi";
                              statusBg = AppColors.menuRoseBg;
                              statusFg = AppColors.menuRoseIcon;
                              statusIcon = Icons.warning_amber_rounded;
                            } else if (userTouched[i]) {
                              statusLabel = "Diisi manual";
                              statusBg = AppColors.menuCyanBg;
                              statusFg = AppColors.menuCyanIcon;
                              statusIcon = Icons.edit_rounded;
                            } else if (slotInfo.isAutoConverted &&
                                slotInfo.autoSourceHint != null) {
                              statusLabel = slotInfo.autoSourceHint!;
                              statusBg = AppColors.menuBlueBg;
                              statusFg = AppColors.menuBlueIcon;
                              statusIcon = Icons.auto_awesome_rounded;
                            } else if (slotInfo.savedWeightKg > 0) {
                              statusLabel =
                                  "Tersimpan di produk (per ${item.unitName})";
                              statusBg = AppColors.menuTealBg;
                              statusFg = AppColors.menuTealIcon;
                              statusIcon = Icons.check_circle_rounded;
                            } else {
                              statusLabel = "Siap dihitung";
                              statusBg = AppColors.menuTealBg;
                              statusFg = AppColors.menuTealIcon;
                              statusIcon = Icons.check_circle_rounded;
                            }

                            return Container(
                              margin: const EdgeInsets.only(bottom: 12),
                              padding: const EdgeInsets.all(13),
                              decoration: BoxDecoration(
                                color: AppColors.surfaceGrey,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: hasInput
                                      ? AppColors.borderLight
                                      : AppColors.menuRoseIcon
                                          .withValues(alpha: 0.55),
                                  width: hasInput ? 1.0 : 1.4,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              displayName,
                                              style: TextStyle(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 14,
                                                color: AppColors.textDark,
                                              ),
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            const SizedBox(height: 5),
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 4,
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.center,
                                              children: [
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 8,
                                                    vertical: 3,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: AppColors.primaryNavy,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            7),
                                                  ),
                                                  child: Text(
                                                    "$qtyStr ${item.unitName}",
                                                    style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                    ),
                                                  ),
                                                ),
                                                Text(
                                                  "Modal: ${_formatRp(origPerUnit)}/${item.unitName}",
                                                  style: TextStyle(
                                                    color: AppColors.textGrey,
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      SizedBox(
                                        width: 138,
                                        child: TextField(
                                          controller: weightControllers[i],
                                          keyboardType: const TextInputType
                                              .numberWithOptions(decimal: true),
                                          inputFormatters: [
                                            FilteringTextInputFormatter.allow(
                                              RegExp(r'[0-9.,]'),
                                            ),
                                          ],
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w800,
                                            color: AppColors.textDark,
                                          ),
                                          decoration: InputDecoration(
                                            labelText: "per ${item.unitName}",
                                            labelStyle: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.textGrey,
                                            ),
                                            hintText: "0",
                                            suffixText: "kg",
                                            suffixStyle: const TextStyle(
                                              color: AppColors.menuCyanIcon,
                                              fontWeight: FontWeight.w800,
                                              fontSize: 12,
                                            ),
                                            filled: true,
                                            fillColor: AppColors.cardSurface,
                                            border: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              borderSide: BorderSide(
                                                color: AppColors.borderLight,
                                              ),
                                            ),
                                            enabledBorder: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              borderSide: BorderSide(
                                                color: hasInput
                                                    ? AppColors.borderLight
                                                    : AppColors.menuRoseIcon,
                                              ),
                                            ),
                                            focusedBorder: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              borderSide: const BorderSide(
                                                color: AppColors.menuCyanIcon,
                                                width: 1.8,
                                              ),
                                            ),
                                            contentPadding:
                                                const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 10,
                                            ),
                                          ),
                                          onChanged: (_) {
                                            userTouched[i] = true;
                                            setSheetState(() {});
                                          },
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: statusBg,
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                statusIcon,
                                                size: 13,
                                                color: statusFg,
                                              ),
                                              const SizedBox(width: 5),
                                              Flexible(
                                                child: Text(
                                                  statusLabel,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w700,
                                                    color: statusFg,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      if (hasInput) ...[
                                        const SizedBox(width: 8),
                                        Text(
                                          "Total: ${ProductWeightHelper.formatKg(lineTotalKg)} kg${allocItem != null ? ' (${allocItem.weightSharePercent.toStringAsFixed(0)}%)' : ''}",
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w800,
                                            color: AppColors.primaryInk,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ],
                              ),
                            );
                          }),

                          const SizedBox(height: 6),

                          // Section 2: Mode Pembulatan HPP
                          Text(
                            "Mode Pembulatan HPP:",
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textDark,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: HppRoundingMode.values.map((mode) {
                              final bool selected = selectedRounding == mode;
                              return InkWell(
                                borderRadius: BorderRadius.circular(18),
                                onTap: () => setSheetState(
                                  () => selectedRounding = mode,
                                ),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 7,
                                  ),
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? AppColors.primaryNavy
                                        : AppColors.surfaceGrey,
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                      color: selected
                                          ? AppColors.primaryNavy
                                          : AppColors.borderLight,
                                    ),
                                  ),
                                  child: Text(
                                    mode.shortLabel,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: selected
                                          ? Colors.white
                                          : AppColors.textDark,
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            selectedRounding.description,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: AppColors.textGrey,
                            ),
                          ),

                          const SizedBox(height: 16),

                          // Section 3: LIVE Preview Hasil Kalkulasi
                          if (liveResult == null)
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: AppColors.menuAmberBg,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: AppColors.menuVioletBorder,
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.info_outline_rounded,
                                    color: AppColors.menuAmberIcon,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      "Lengkapi berat untuk $emptyCount barang lagi agar hasil pembagian ongkir & HPP langsung muncul di sini.",
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.menuAmberIcon,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: AppColors.menuTealBg,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: AppColors.menuEmeraldBorder,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Icon(
                                        Icons.check_circle_rounded,
                                        color: AppColors.statusGreen,
                                        size: 20,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          "Preview Pembagian Ongkir",
                                          style: TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 15,
                                            color: AppColors.textDark,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Row(
                                    children: [
                                      _miniSummaryBox(
                                        "Total Berat",
                                        "${ProductWeightHelper.formatKg(liveResult.totalWeightKg)} kg",
                                        AppColors.menuCyanIcon,
                                      ),
                                      const SizedBox(width: 8),
                                      _miniSummaryBox(
                                        "Tarif / kg",
                                        _formatRp(
                                          liveResult.shippingPerKg.round(),
                                        ),
                                        AppColors.menuBlueIcon,
                                      ),
                                      const SizedBox(width: 8),
                                      _miniSummaryBox(
                                        "Total Baru",
                                        _formatRp(liveResult.totalNewExpense),
                                        AppColors.statusGreen,
                                      ),
                                    ],
                                  ),
                                  if (liveResult.roundingDifference != 0) ...[
                                    const SizedBox(height: 8),
                                    Text(
                                      "Selisih pembulatan (${selectedRounding.shortLabel}): ${liveResult.roundingDifference > 0 ? '+' : ''}${_formatRp(liveResult.roundingDifference)}",
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.textGrey,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 12),
                                  ...liveResult.items.map((alloc) {
                                    final item = _items[alloc.index];
                                    final String name =
                                        ProductWeightHelper.cleanDisplayName(
                                      item.product,
                                    );
                                    return Container(
                                      margin: const EdgeInsets.only(bottom: 8),
                                      padding: const EdgeInsets.all(11),
                                      decoration: BoxDecoration(
                                        color: AppColors.cardSurface,
                                        borderRadius: BorderRadius.circular(13),
                                        border: Border.all(
                                          color: AppColors.borderLight,
                                        ),
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  name,
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.w800,
                                                    fontSize: 13,
                                                    color: AppColors.textDark,
                                                  ),
                                                ),
                                              ),
                                              Text(
                                                "${alloc.weightSharePercent.toStringAsFixed(1)}% berat",
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w700,
                                                  color: AppColors.menuCyanIcon,
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 6),
                                          _previewRow(
                                            "Harga Beli",
                                            "${_formatRp(alloc.originalPricePerEntryUnit.round())}/${alloc.entryUnitLabel}",
                                            AppColors.textGrey,
                                            AppColors.textDark,
                                          ),
                                          _previewRow(
                                            "Ongkir (${ProductWeightHelper.formatKg(alloc.totalWeightKg)} kg)",
                                            "+ ${_formatRp(alloc.shippingPerEntryUnit.round())}/${alloc.entryUnitLabel}",
                                            AppColors.textGrey,
                                            AppColors.menuAmberIcon,
                                          ),
                                          const Divider(height: 12),
                                          _previewRow(
                                            "HPP Final / ${alloc.entryUnitLabel}",
                                            _formatRp(alloc.hppPerEntryUnit),
                                            AppColors.textDark,
                                            AppColors.statusGreen,
                                            boldValue: true,
                                          ),
                                          if (alloc.hasDistinctBaseUnit)
                                            Padding(
                                              padding:
                                                  const EdgeInsets.only(top: 3),
                                              child: _previewRow(
                                                "Estimasi HPP / ${alloc.baseUnitLabel}",
                                                "≈ ${_formatRp(alloc.hppPerBaseUnit)}/${alloc.baseUnitLabel}",
                                                AppColors.textGrey,
                                                AppColors.primaryInk,
                                                boldValue: true,
                                              ),
                                            ),
                                        ],
                                      ),
                                    );
                                  }),
                                ],
                              ),
                            ),

                          const SizedBox(height: 10),

                          // Simpan berat ke produk Firestore
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            activeColor: AppColors.menuCyanIcon,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text(
                              "Simpan berat barang ke database produk",
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                                color: AppColors.textDark,
                              ),
                            ),
                            subtitle: Text(
                              "Tersinkron ke semua HP/tablet sesuai satuan masing-masing.",
                              style: TextStyle(
                                fontSize: 11,
                                color: AppColors.textGrey,
                              ),
                            ),
                            value: saveWeightsToDb,
                            onChanged: (v) => setSheetState(
                              () => saveWeightsToDb = v ?? true,
                            ),
                          ),
                          const SizedBox(height: 10),
                        ],
                      ),
                    ),

                    // Sticky Apply Button + Tombol Tutup Keyboard (iPhone friendly)
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        if (sheetKeyboardOpen) ...[
                          SizedBox(
                            height: 52,
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                side: BorderSide(color: AppColors.menuBlueBorder),
                                backgroundColor: AppColors.menuBlueBg,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 12),
                              ),
                              onPressed: _dismissKeyboard,
                              child: const Icon(
                                Icons.keyboard_hide_rounded,
                                color: AppColors.menuBlueIcon,
                                size: 22,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: SizedBox(
                            height: 52,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: liveResult != null
                                    ? AppColors.statusGreen
                                    : AppColors.textGrey.withValues(alpha: 0.4),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                elevation: 0,
                              ),
                              onPressed:
                                  (liveResult == null || isSavingApply)
                                      ? null
                                      : () {
                                          _dismissKeyboard();
                                          applyOngkir();
                                        },
                              icon: isSavingApply
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.check_circle_rounded,
                                      color: Colors.white,
                                      size: 20,
                                    ),
                              label: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  isSavingApply
                                      ? "MENERAPKAN..."
                                      : (liveResult != null
                                          ? "TERAPKAN ONGKIR (${_formatRp(liveResult.totalNewExpense)})"
                                          : "LENGKAPI BERAT DAHULU"),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              );
            },
          );
        },
      ),
    ).whenComplete(() {
      for (final c in weightControllers) {
        c.dispose();
      }
    });
  }

  Widget _miniSummaryBox(String label, String value, Color accent) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
        decoration: BoxDecoration(
          color: AppColors.cardSurface,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: AppColors.borderLight),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textGrey,
              ),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w900,
                  color: accent,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _previewRow(
    String label,
    String value,
    Color labelColor,
    Color valueColor, {
    bool boldValue = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: boldValue ? FontWeight.w800 : FontWeight.w500,
                color: labelColor,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: TextStyle(
              fontSize: boldValue ? 13 : 12,
              fontWeight: boldValue ? FontWeight.w900 : FontWeight.w700,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════
  // PROSES SIMPAN STOK
  // ═══════════════════════════════════════════════════════════

  Future<void> _processSaveStock() async {
    _dismissKeyboard();
    if (_items.isEmpty) {
      AppNotification.show(
        context,
        message: "Daftar stok kosong!",
        type: AppNotificationType.error,
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      await DepotLoadingIndicator.runWithDialog<void>(
        context,
        message: "Menyimpan stok masuk gudang...",
        task: () async {
          await _bulkController.saveBulkStock(
            _items,
            _transactionDate.toIso8601String(),
          );
          final prefs = await SharedPreferences.getInstance();
          await prefs.remove('warehouse_cart');
        },
      );

      if (mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => StockReceiptScreen(
              items: _items,
              totalExpense: _totalExpense,
              transactionDate: _transactionDate.toIso8601String(),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        AppNotification.show(
          context,
          message: "Gagal menyimpan stok: $e",
          type: AppNotificationType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showEditDialog(int index, StockCartItem item) {
    final String initialQty = ProductWeightHelper.formatQty(item.addedQty);

    final int displayExpense =
        _ongkirApplied && index < _originalExpenses.length
            ? _originalExpenses[index]
            : item.totalExpense;

    final TextEditingController stockController =
        TextEditingController(text: initialQty);
    final TextEditingController moneyController = TextEditingController(
      text: NumberFormat('#,###', 'id_ID').format(displayExpense),
    );

    final WeightUnitSlot slot = ProductWeightHelper.detectSlotForStockEntry(
      item.product,
      unitName: item.unitName,
      isGrosir: item.isGrosir,
    );
    final String baseUnit = ProductWeightHelper.unitLabel(item.product);

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final double currentInputQty =
              double.tryParse(stockController.text.replaceAll(',', '.')) ?? 0;
          final double calculatedBaseQty =
              ProductWeightHelper.calculateFinalStockAddForEntry(
            item.product,
            inputQty: currentInputQty,
            unitName: item.unitName,
            isGrosir: item.isGrosir,
          );

          return AlertDialog(
            backgroundColor: AppColors.cardSurface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            title: Text(
              "Edit: ${ProductWeightHelper.cleanDisplayName(item.product)}",
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppColors.primaryInk,
              ),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: AppColors.menuBlueBg,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      "Satuan Masuk: ${item.unitName}",
                      style: const TextStyle(
                        color: AppColors.menuBlueIcon,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: stockController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: TextStyle(
                      color: AppColors.textDark,
                      fontWeight: FontWeight.bold,
                    ),
                    decoration: InputDecoration(
                      labelText: "Jumlah (${item.unitName})",
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onChanged: (v) {
                      setDialogState(() {
                        final double qty =
                            double.tryParse(v.replaceAll(',', '.')) ?? 0;
                        int unitCost;
                        if (slot == WeightUnitSlot.grosir) {
                          unitCost = item.product.buyPriceCubic;
                        } else if (slot == WeightUnitSlot.pack) {
                          unitCost = (item.product.buyPriceUnit *
                                  ProductWeightHelper.rengPackContent(
                                    item.product,
                                  ))
                              .round();
                        } else {
                          unitCost = item.product.buyPriceUnit;
                        }
                        final int total = (qty * unitCost).round();
                        moneyController.text =
                            NumberFormat('#,###', 'id_ID').format(total);
                      });
                    },
                  ),
                  if (currentInputQty > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 8, bottom: 10),
                      child: Text(
                        "Total konversi stok: ${ProductWeightHelper.formatQty(calculatedBaseQty)} $baseUnit",
                        style: const TextStyle(
                          color: AppColors.statusGreen,
                          fontWeight: FontWeight.bold,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  TextField(
                    controller: moneyController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      CurrencyInputFormatter(),
                    ],
                    style: TextStyle(
                      color: AppColors.textDark,
                      fontWeight: FontWeight.bold,
                    ),
                    decoration: InputDecoration(
                      labelText: "Total Harga Beli (Asli)",
                      prefixText: "Rp ",
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  if (_ongkirApplied)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: AppColors.menuAmberBg,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Row(
                          children: [
                            Icon(
                              Icons.info_outline,
                              color: AppColors.menuAmberIcon,
                              size: 16,
                            ),
                            SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                "Ongkir akan di-reset setelah edit. Silakan hitung ulang.",
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppColors.menuAmberIcon,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(
                  "BATAL",
                  style: TextStyle(color: AppColors.textGrey),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryNavy,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: () {
                  final double newQty = double.tryParse(
                        stockController.text.replaceAll(',', '.'),
                      ) ??
                      0;
                  final int newTotalExp = int.tryParse(
                        moneyController.text.replaceAll(RegExp(r'[^0-9]'), ''),
                      ) ??
                      0;

                  if (newQty > 0) {
                    final bool wasApplied = _ongkirApplied;
                    setState(() {
                      if (index < _originalExpenses.length) {
                        _originalExpenses[index] = newTotalExp;
                      }
                      if (_ongkirApplied) {
                        _resetOngkir();
                      }
                      _items[index] = StockCartItem(
                        product: item.product,
                        addedQty: newQty,
                        isGrosir: item.isGrosir,
                        totalExpense: newTotalExp,
                        unitName: item.unitName,
                        finalStockAdd: calculatedBaseQty,
                        useProfitForCapital: item.useProfitForCapital,
                      );
                    });
                    Navigator.pop(ctx);
                    if (wasApplied) {
                      AppNotification.show(
                        context,
                        message:
                            "Item diedit — ongkir di-reset. Silakan hitung ulang.",
                        type: AppNotificationType.info,
                      );
                    }
                  }
                },
                child: const Text(
                  "SIMPAN PERUBAHAN",
                  style: TextStyle(
                    color: AppColors.accentGold,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ).whenComplete(() {
      stockController.dispose();
      moneyController.dispose();
    });
  }

  // ═══════════════════════════════════════════════════════════
  // 🚚 WIDGET ONGKIR SECTION (ROMBAK MODERN & ADAPTIVE)
  // ═══════════════════════════════════════════════════════════

  Widget _buildOngkirSection() {
    final int missing = _missingWeightCount;
    final int readyCount = (_items.length - missing).clamp(0, _items.length);

    return Container(
      padding: const EdgeInsets.all(15),
      decoration: AppColors.liquidGlassCard(
        tint: _ongkirEnabled ? AppColors.menuBlueIcon : null,
        radius: 20,
        borderColor: _ongkirEnabled
            ? AppColors.menuBlueIcon.withValues(alpha: 0.45)
            : AppColors.borderLight,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              GlassIconBadge(
                icon: LucideIcons.truck,
                iconColor:
                    _ongkirEnabled ? AppColors.menuBlueIcon : AppColors.textGrey,
                bgColor: _ongkirEnabled
                    ? AppColors.menuBlueBg
                    : AppColors.surfaceGrey,
                size: 40,
                iconSize: 20,
                radius: 12,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "Bagi Ongkir Berbasis Berat",
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14.5,
                        color: AppColors.textDark,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      "Distribusi ongkos kirim ke HPP sesuai satuan & berat (kg)",
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textGrey,
                      ),
                    ),
                  ],
                ),
              ),
              Transform.scale(
                scale: 0.88,
                child: Switch(
                  value: _ongkirEnabled,
                  activeThumbColor: AppColors.menuBlueIcon,
                  onChanged: (val) {
                    _dismissKeyboard();
                    setState(() {
                      _ongkirEnabled = val;
                      if (!val && _ongkirApplied) {
                        _resetOngkir();
                      }
                    });
                  },
                ),
              ),
            ],
          ),
          if (_ongkirEnabled) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _ongkirController,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                CurrencyInputFormatter(),
              ],
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 16,
                color: AppColors.textDark,
              ),
              decoration: InputDecoration(
                labelText: "Total Ongkos Kirim",
                hintText: "Contoh: 150.000",
                prefixText: "Rp ",
                prefixStyle: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                  color: AppColors.primaryInk,
                ),
                suffixIcon: Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      backgroundColor: AppColors.menuBlueBg,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                    ),
                    onPressed: _dismissKeyboard,
                    icon: const Icon(
                      Icons.keyboard_hide_rounded,
                      size: 15,
                      color: AppColors.menuBlueIcon,
                    ),
                    label: const Text(
                      "Selesai",
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.menuBlueIcon,
                      ),
                    ),
                  ),
                ),
                suffixIconConstraints: const BoxConstraints(minHeight: 34),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(13),
                  borderSide: BorderSide(color: AppColors.borderLight),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(13),
                  borderSide: BorderSide(color: AppColors.borderLight),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(13),
                  borderSide: const BorderSide(
                    color: AppColors.menuBlueIcon,
                    width: 1.8,
                  ),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                filled: true,
                fillColor: AppColors.cardSurface,
              ),
              textInputAction: TextInputAction.done,
              onEditingComplete: _dismissKeyboard,
              onSubmitted: (_) => _dismissKeyboard(),
            ),
            const SizedBox(height: 10),

            // Status kesiapan data berat barang
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: missing == 0
                    ? AppColors.menuTealBg
                    : AppColors.menuAmberBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(
                    missing == 0
                        ? Icons.check_circle_rounded
                        : Icons.scale_rounded,
                    size: 15,
                    color: missing == 0
                        ? AppColors.menuTealIcon
                        : AppColors.menuAmberIcon,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      missing == 0
                          ? "Semua berat ($readyCount/${_items.length} barang) sudah siap sesuai satuan!"
                          : "$readyCount/${_items.length} barang siap • $missing barang belum ada data beratnya",
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: missing == 0
                            ? AppColors.menuTealIcon
                            : AppColors.menuAmberIcon,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),

            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 44,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _ongkirApplied
                            ? AppColors.menuAmberIcon
                            : AppColors.menuBlueIcon,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        elevation: 0,
                      ),
                      icon: Icon(
                        _ongkirApplied
                            ? Icons.tune_rounded
                            : Icons.calculate_rounded,
                        color: Colors.white,
                        size: 18,
                      ),
                      label: Text(
                        _ongkirApplied
                            ? "UBAH BERAT / ONGKIR"
                            : "ATUR BERAT & HITUNG",
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                      onPressed: _showOngkirSheet,
                    ),
                  ),
                ),
                if (_ongkirApplied) ...[
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 44,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: AppColors.menuRoseBorder),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      onPressed: () {
                        setState(() => _resetOngkir());
                        AppNotification.show(
                          context,
                          message: "Ongkir di-reset ke harga beli asli",
                          type: AppNotificationType.info,
                        );
                      },
                      child: const Text(
                        "Reset",
                        style: TextStyle(
                          color: AppColors.statusRed,
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),

            if (_ongkirApplied && _appliedAllocation != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                decoration: BoxDecoration(
                  color: AppColors.menuTealBg,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: AppColors.menuEmeraldBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(
                          Icons.check_circle_rounded,
                          color: AppColors.statusGreen,
                          size: 16,
                        ),
                        SizedBox(width: 6),
                        Text(
                          "Ongkir aktif diterapkan ke modal",
                          style: TextStyle(
                            color: AppColors.statusGreen,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      "Berat: ${ProductWeightHelper.formatKg(_appliedAllocation!.totalWeightKg)} kg • ${_formatRp(_appliedAllocation!.shippingPerKg.round())}/kg • Mode: ${_appliedAllocation!.roundingMode.shortLabel}",
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textGrey,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildItemCard(int i) {
    final item = _items[i];
    final String qtyStr = ProductWeightHelper.formatQty(item.addedQty);
    final String displayName =
        ProductWeightHelper.cleanDisplayName(item.product);
    final String baseUnit = ProductWeightHelper.unitLabel(item.product);
    final ProductWeightSlotInfo weightInfo =
        ProductWeightHelper.resolveForStockEntry(
      item.product,
      unitName: item.unitName,
      isGrosir: item.isGrosir,
    );
    final ShippingItemAllocation? alloc =
        (_ongkirApplied &&
                _appliedAllocation != null &&
                i < _appliedAllocation!.items.length)
            ? _appliedAllocation!.items[i]
            : null;

    return Container(
      decoration: AppColors.liquidGlassCard(radius: 18),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GlassIconBadge(
                  icon: Icons.inventory_2_rounded,
                  iconColor: AppColors.menuTealIcon,
                  bgColor: AppColors.menuTealBg,
                  size: 42,
                  iconSize: 21,
                  radius: 12,
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        displayName,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                          color: AppColors.textDark,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.menuBlueBg,
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Text(
                              "Masuk: $qtyStr ${item.unitName}",
                              style: const TextStyle(
                                color: AppColors.menuBlueIcon,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (weightInfo.hasWeight)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2.5,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.menuCyanBg,
                                borderRadius: BorderRadius.circular(7),
                              ),
                              child: Text(
                                "${ProductWeightHelper.formatKg(weightInfo.effectiveWeightKg)} kg/${item.unitName}",
                                style: const TextStyle(
                                  color: AppColors.menuCyanIcon,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: AppColors.menuAmberBg,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.edit_rounded,
                      color: AppColors.menuAmberIcon,
                      size: 18,
                    ),
                  ),
                  onPressed: () => _showEditDialog(i, item),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: AppColors.menuRoseBg,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.delete_rounded,
                      color: AppColors.statusRed,
                      size: 18,
                    ),
                  ),
                  onPressed: () {
                    final bool wasApplied = _ongkirApplied;
                    setState(() {
                      _items.removeAt(i);
                      if (i < _originalExpenses.length) {
                        _originalExpenses.removeAt(i);
                      }
                      if (_ongkirApplied) _resetOngkir();
                    });
                    if (wasApplied) {
                      AppNotification.show(
                        context,
                        message:
                            "Item dihapus — ongkir di-reset. Silakan hitung ulang.",
                        type: AppNotificationType.info,
                      );
                    }
                  },
                ),
              ],
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 11),
              child: Divider(height: 1, thickness: 1),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "Total Diterima",
                      style: TextStyle(fontSize: 11, color: AppColors.textGrey),
                    ),
                    Text(
                      "${ProductWeightHelper.formatQty(item.finalStockAdd)} $baseUnit",
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: AppColors.statusGreen,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      alloc != null
                          ? "Total Modal (+ Ongkir)"
                          : "Harga Beli (Modal)",
                      style: TextStyle(fontSize: 11, color: AppColors.textGrey),
                    ),
                    if (alloc != null)
                      Text(
                        _formatRp(alloc.originalExpense),
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textGrey,
                          decoration: TextDecoration.lineThrough,
                        ),
                      ),
                    Text(
                      _formatRp(item.totalExpense),
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        color: AppColors.statusRed,
                        fontSize: 15,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            if (StockCostCalculator.isWoodType(item.product.type) &&
                item.finalStockAdd > 0) ...[
              const SizedBox(height: 6),
              Builder(
                builder: (_) {
                  final int estAvg =
                      StockCostCalculator.calculateWeightedAverageCost(
                    oldStock: item.product.stock,
                    oldCost: item.product.buyPriceUnit,
                    addedQty: item.finalStockAdd,
                    totalAddedExpense: item.totalExpense,
                  );
                  return Text(
                    "Modal lama ${_formatRp(item.product.buyPriceUnit)} → rata-rata baru ${_formatRp(estAvg)}",
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppColors.primaryInk,
                      fontWeight: FontWeight.w700,
                    ),
                  );
                },
              ),
            ],
            if (alloc != null) ...[
              const SizedBox(height: 9),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.menuBlueBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.menuBlueBorder),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              LucideIcons.truck,
                              size: 13,
                              color: AppColors.menuBlueIcon,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              "Ongkir: +${_formatRp(alloc.shippingPerEntryUnit.round())}/${alloc.entryUnitLabel}",
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: AppColors.menuBlueIcon,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        Text(
                          "HPP: ${_formatRp(alloc.hppPerEntryUnit)}/${alloc.entryUnitLabel}",
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w900,
                            color: AppColors.statusGreen,
                          ),
                        ),
                      ],
                    ),
                    if (alloc.hasDistinctBaseUnit) ...[
                      const SizedBox(height: 3),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            "Berat: ${ProductWeightHelper.formatKg(alloc.totalWeightKg)} kg (${alloc.weightSharePercent.toStringAsFixed(0)}%)",
                            style: TextStyle(
                              fontSize: 10.5,
                              color: AppColors.textGrey,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            "≈ ${_formatRp(alloc.hppPerBaseUnit)}/${alloc.baseUnitLabel}",
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primaryInk,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDateSelectorCard(bool isDark) {
    return InkWell(
      onTap: () async {
        _dismissKeyboard();
        final ThemeData pickerTheme = isDark
            ? ThemeData.dark().copyWith(
                colorScheme: const ColorScheme.dark(
                  primary: AppColors.secondaryNavy,
                ),
              )
            : ThemeData.light().copyWith(
                colorScheme: const ColorScheme.light(
                  primary: AppColors.primaryNavy,
                ),
              );
        final DateTime? picked = await showDatePicker(
          context: context,
          initialDate: _transactionDate,
          firstDate: DateTime(2020),
          lastDate: DateTime.now(),
          builder: (context, child) => Theme(data: pickerTheme, child: child!),
        );
        if (picked != null && mounted) {
          final TimeOfDay? time = await showTimePicker(
            context: context,
            initialTime: TimeOfDay.fromDateTime(_transactionDate),
            builder: (context, child) =>
                Theme(data: pickerTheme, child: child!),
          );
          if (time != null && mounted) {
            setState(() {
              _transactionDate = DateTime(
                picked.year,
                picked.month,
                picked.day,
                time.hour,
                time.minute,
              );
            });
          }
        }
      },
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: AppColors.liquidGlassCard(radius: 16),
        child: Row(
          children: [
            GlassIconBadge(
              icon: Icons.calendar_month_rounded,
              iconColor: AppColors.primaryInk,
              bgColor: AppColors.menuBlueBg,
              size: 36,
              iconSize: 18,
              radius: 10,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Tanggal Masuk Stok",
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textGrey,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    DateFormat('dd MMM yyyy, HH:mm').format(_transactionDate),
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13.5,
                      color: AppColors.textDark,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: AppColors.menuBlueBg,
                borderRadius: BorderRadius.circular(9),
              ),
              child: const Text(
                "UBAH",
                style: TextStyle(
                  color: AppColors.menuBlueIcon,
                  fontWeight: FontWeight.w800,
                  fontSize: 11.5,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════
  // BUILD
  // ═══════════════════════════════════════════════════════════

  @override
  Widget build(BuildContext context) {
    final bool isDark = AppColors.isDark;
    final double keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final bool isKeyboardOpen = keyboardInset > 0;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _dismissKeyboard();
          Navigator.pop(context, _items);
        }
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: _dismissKeyboard,
        child: Scaffold(
          backgroundColor: AppColors.liquidBackground,
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(Icons.arrow_back),
              onPressed: () {
                _dismissKeyboard();
                Navigator.pop(context, _items);
              },
            ),
            title: const Text(
              "Review Penambahan Stok",
              style: TextStyle(
                color: AppColors.pureWhite,
                fontWeight: FontWeight.bold,
              ),
            ),
            actions: [
              if (_items.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: 0.18),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: _isLoading ? null : _processSaveStock,
                    icon: const Icon(
                      Icons.check_rounded,
                      color: AppColors.accentGold,
                      size: 18,
                    ),
                    label: const Text(
                      "Simpan",
                      style: TextStyle(
                        color: AppColors.accentGold,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
            ],
            backgroundColor: AppColors.primaryNavy,
            flexibleSpace: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    AppColors.navyGlassStart,
                    AppColors.navyGlassMid,
                    AppColors.navyGlassEnd,
                  ],
                ),
              ),
            ),
            iconTheme: const IconThemeData(color: AppColors.pureWhite),
            elevation: 0,
          ),
          body: LiquidAmbientBackground(
            child: ResponsiveLayout.constrained(
              context: context,
              maxWidth: 920,
              child: _items.isEmpty
                  ? Center(
                      child: Text(
                        "Tidak ada barang untuk di-review",
                        style: TextStyle(color: AppColors.textGrey),
                      ),
                    )
                  : ListView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                      children: [
                        _buildOngkirSection(),
                        const SizedBox(height: 12),
                        _buildDateSelectorCard(isDark),
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              "Daftar Barang Masuk",
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 14.5,
                                color: AppColors.textDark,
                              ),
                            ),
                            Text(
                              "${_items.length} Baris",
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 12.5,
                                color: AppColors.textGrey,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        ...List.generate(_items.length, _buildItemCard),
                      ],
                    ),
            ),
          ),
          bottomNavigationBar: AnimatedPadding(
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOut,
            padding: EdgeInsets.only(bottom: keyboardInset),
            child: GlassDock(
              padding: EdgeInsets.fromLTRB(
                16,
                isKeyboardOpen ? 10 : 14,
                16,
                isKeyboardOpen ? 10 : 14,
              ),
              child: SafeArea(
                top: false,
                bottom: !isKeyboardOpen,
                child: ResponsiveLayout.constrained(
                  context: context,
                  maxWidth: 920,
                  child: isKeyboardOpen
                      ? Row(
                          children: [
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _ongkirApplied
                                        ? "Total (+Ongkir)"
                                        : "Total Modal",
                                    style: TextStyle(
                                      color: AppColors.textGrey,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      _formatRp(_totalExpense),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 16,
                                        color: AppColors.statusRed,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                backgroundColor: AppColors.menuBlueBg,
                                side: BorderSide(color: AppColors.menuBlueBorder),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 10,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              onPressed: _dismissKeyboard,
                              icon: const Icon(
                                Icons.keyboard_hide_rounded,
                                size: 17,
                                color: AppColors.menuBlueIcon,
                              ),
                              label: const Text(
                                "Tutup",
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.menuBlueIcon,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primaryNavy,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                elevation: 0,
                              ),
                              onPressed: _isLoading || _items.isEmpty
                                  ? null
                                  : _processSaveStock,
                              icon: const Icon(
                                Icons.print_rounded,
                                color: AppColors.accentGold,
                                size: 17,
                              ),
                              label: const Text(
                                "SIMPAN",
                                style: TextStyle(
                                  color: AppColors.accentGold,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                          ],
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (_ongkirApplied &&
                                _appliedAllocation != null) ...[
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    "Harga Barang + Ongkir:",
                                    style: TextStyle(
                                      color: AppColors.textGrey,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    "${_formatRp(_totalOriginalExpense)} + ${_formatRp(_appliedAllocation!.totalAllocatedShipping)}",
                                    style: TextStyle(
                                      color: AppColors.textDark,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                            ],
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  _ongkirApplied
                                      ? "Total (Termasuk Ongkir):"
                                      : "Total Uang Keluar:",
                                  style: TextStyle(
                                    color: AppColors.textGrey,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  _formatRp(_totalExpense),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 20,
                                    color: AppColors.statusRed,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              height: 50,
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.primaryNavy,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(15),
                                  ),
                                  elevation: 4,
                                  shadowColor: AppColors.primaryNavy
                                      .withValues(alpha: 0.35),
                                ),
                                onPressed: _isLoading || _items.isEmpty
                                    ? null
                                    : _processSaveStock,
                                icon: _isLoading
                                    ? DepotLoadingIndicator.compact(
                                        size: 20,
                                        color: AppColors.accentGold,
                                      )
                                    : const Icon(
                                        Icons.print,
                                        color: AppColors.accentGold,
                                      ),
                                label: Text(
                                  _isLoading
                                      ? "MEMPROSES..."
                                      : "SIMPAN & BUAT BUKTI MASUK",
                                  style: const TextStyle(
                                    color: AppColors.accentGold,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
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
