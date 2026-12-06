import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../controllers/product_controller.dart';
import '../helpers/app_notification.dart';
import '../helpers/product_weight_helper.dart';
import '../helpers/search_helper.dart';
import '../models/product.dart';
import '../theme/app_colors.dart';
import '../theme/glass_widgets.dart';

class ProductWeightManagementScreen extends StatefulWidget {
  const ProductWeightManagementScreen({super.key});

  @override
  State<ProductWeightManagementScreen> createState() =>
      _ProductWeightManagementScreenState();
}

class _ProductWeightManagementScreenState
    extends State<ProductWeightManagementScreen> {
  final ProductController _productController = ProductController();
  final TextEditingController _searchController = TextEditingController();
  StreamSubscription<List<Product>>? _sub;

  List<Product> _allProducts = [];
  bool _isLoading = true;
  String _searchQuery = '';
  String _typeFilter = 'Semua'; // 'Semua', 'Bangunan', 'Kayu & Reng'
  String _statusFilter = 'Semua'; // 'Semua', 'Belum Diatur', 'Sudah Diatur'

  @override
  void initState() {
    super.initState();
    _sub = _productController.watchAllProducts().listen(
      (products) {
        if (!mounted) return;
        setState(() {
          _allProducts = products;
          _isLoading = false;
        });
      },
      onError: (_) {
        if (mounted) setState(() => _isLoading = false);
      },
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  List<Product> get _filteredProducts {
    return _allProducts.where((p) {
      if (_typeFilter == 'Bangunan' && p.type != 'BANGUNAN') return false;
      if (_typeFilter == 'Kayu & Reng' && p.type == 'BANGUNAN') return false;

      if (_statusFilter == 'Sudah Diatur' && !p.hasAnyWeight) return false;
      if (_statusFilter == 'Belum Diatur' && p.hasAnyWeight) return false;

      if (_searchQuery.trim().isNotEmpty) {
        final String display = ProductWeightHelper.cleanDisplayName(p);
        final String haystack =
            '$display ${p.category ?? ''} ${p.dimensions ?? ''} ${p.grosirUnit ?? ''}';
        return SearchHelper.smartSearch(_searchQuery, haystack);
      }
      return true;
    }).toList();
  }

  int get _configuredCount => _allProducts.where((p) => p.hasAnyWeight).length;

  void _openWeightEditorSheet(Product product) {
    final slots = ProductWeightHelper.getSlotsForProduct(product);
    final Map<WeightUnitSlot, TextEditingController> ctrls = {};
    final Map<WeightUnitSlot, FocusNode> focuses = {};
    final Map<WeightUnitSlot, bool> isAutoFilled = {};

    for (final slot in slots) {
      final double initVal = slot.effectiveWeightKg;
      ctrls[slot.slot] = TextEditingController(
        text: initVal > 0
            ? ProductWeightHelper.formatKg(initVal, useComma: false)
            : '',
      );
      focuses[slot.slot] = FocusNode();
      isAutoFilled[slot.slot] = slot.isAutoConverted;
    }

    bool isSaving = false;
    bool isSyncing = false;
    final String displayName = ProductWeightHelper.cleanDisplayName(product);
    final String? convHint = ProductWeightHelper.conversionSubtitle(product);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          void onSlotChanged(WeightUnitSlot sourceSlot, String rawVal) {
            if (isSyncing) return;
            isSyncing = true;
            try {
              isAutoFilled[sourceSlot] = false;
              final double? parsed = ProductWeightHelper.parseKg(rawVal);
              if (parsed != null && parsed > 0) {
                for (final other in slots) {
                  if (other.slot == sourceSlot) continue;
                  final double? conv =
                      ProductWeightHelper.convertWeightBetweenSlots(
                    product,
                    fromSlot: sourceSlot,
                    fromWeightKg: parsed,
                    toSlot: other.slot,
                  );
                  if (conv != null && conv > 0) {
                    ctrls[other.slot]!.text =
                        ProductWeightHelper.formatKg(conv, useComma: false);
                    isAutoFilled[other.slot] = true;
                  }
                }
              }
              setSheetState(() {});
            } finally {
              isSyncing = false;
            }
          }

          Future<void> saveWeights() async {
            if (product.id == null) return;
            setSheetState(() => isSaving = true);
            try {
              double? wUnit;
              double? wGrosir;
              double? wPack;

              for (final slot in slots) {
                final double parsed =
                    ProductWeightHelper.parseKg(ctrls[slot.slot]!.text) ?? 0.0;
                switch (slot.slot) {
                  case WeightUnitSlot.unit:
                    wUnit = parsed;
                    break;
                  case WeightUnitSlot.grosir:
                    wGrosir = parsed;
                    break;
                  case WeightUnitSlot.pack:
                    wPack = parsed;
                    break;
                }
              }

              await _productController.updateProductWeights(
                product.id!,
                weightUnit: wUnit,
                weightGrosir: wGrosir,
                weightPack: wPack,
              );

              if (sheetCtx.mounted) Navigator.pop(sheetCtx);
              if (mounted) {
                AppNotification.show(
                  context,
                  message: "Berat $displayName berhasil disimpan!",
                  type: AppNotificationType.success,
                );
              }
            } catch (e) {
              if (mounted) {
                AppNotification.show(
                  context,
                  message: "Gagal menyimpan berat: $e",
                  type: AppNotificationType.error,
                );
              }
            } finally {
              if (sheetCtx.mounted) {
                setSheetState(() => isSaving = false);
              }
            }
          }

          final double sheetKbInset = MediaQuery.viewInsetsOf(ctx).bottom;
          return GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
            child: SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  14,
                  20,
                  sheetKbInset + 20,
                ),
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 42,
                          height: 4,
                          decoration: BoxDecoration(
                            color: AppColors.borderLight,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          GlassIconBadge(
                            icon: Icons.scale_rounded,
                            iconColor: AppColors.menuCyanIcon,
                            bgColor: AppColors.menuCyanBg,
                            size: 44,
                            iconSize: 22,
                            radius: 13,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  displayName,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 16,
                                    color: AppColors.textDark,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  convHint ??
                                      "Atur berat per satuan untuk hitung ongkir",
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textGrey,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (sheetKbInset > 0)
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
                              onPressed: () =>
                                  FocusManager.instance.primaryFocus?.unfocus(),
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
                            ),
                        ],
                      ),
                    const SizedBox(height: 14),
                    if (slots.length > 1)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.menuCyanBg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.menuCyanBorder),
                        ),
                        child: const Row(
                          children: [
                            Icon(
                              Icons.auto_awesome_rounded,
                              size: 16,
                              color: AppColors.menuCyanIcon,
                            ),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                "Isi salah satu satuan, satuan lainnya otomatis terkonversi & tetap bisa kamu edit manual.",
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.menuCyanIcon,
                                  height: 1.3,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 16),
                    ...slots.map((slot) {
                      final bool autoTag = isAutoFilled[slot.slot] == true;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  "Berat per ${slot.unitLabel}",
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                    color: AppColors.textDark,
                                  ),
                                ),
                                if (autoTag)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.menuBlueBg,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: const Text(
                                      "Auto-konversi",
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.menuBlueIcon,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: ctrls[slot.slot],
                              focusNode: focuses[slot.slot],
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                  RegExp(r'[0-9.,]'),
                                ),
                              ],
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: AppColors.textDark,
                              ),
                              decoration: InputDecoration(
                                hintText:
                                    "Contoh: ${slot.slot == WeightUnitSlot.grosir ? '40' : '2'}",
                                suffixText: "kg / ${slot.unitLabel}",
                                suffixStyle: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12.5,
                                  color: AppColors.menuCyanIcon,
                                ),
                                filled: true,
                                fillColor: AppColors.surfaceGrey,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide(
                                    color: AppColors.borderLight,
                                  ),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide(
                                    color: AppColors.borderLight,
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: const BorderSide(
                                    color: AppColors.menuCyanIcon,
                                    width: 2,
                                  ),
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 14,
                                ),
                              ),
                              onChanged: (v) => onSlotChanged(slot.slot, v),
                            ),
                          ],
                        ),
                      );
                    }),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        if (product.hasAnyWeight)
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 14),
                                side: BorderSide(color: AppColors.menuRoseBorder),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              onPressed: isSaving
                                  ? null
                                  : () {
                                      setSheetState(() {
                                        for (final s in slots) {
                                          ctrls[s.slot]!.clear();
                                          isAutoFilled[s.slot] = false;
                                        }
                                      });
                                    },
                              icon: const Icon(
                                Icons.delete_sweep_rounded,
                                size: 18,
                                color: AppColors.statusRed,
                              ),
                              label: const Text(
                                "Kosongkan",
                                style: TextStyle(
                                  color: AppColors.statusRed,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        if (product.hasAnyWeight) const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primaryNavy,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              elevation: 0,
                            ),
                            onPressed: isSaving ? null : saveWeights,
                            icon: isSaving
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
                                    size: 19,
                                    color: Colors.white,
                                  ),
                            label: Text(
                              isSaving ? "MENYIMPAN..." : "SIMPAN BERAT",
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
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
            ),
          );
        },
      ),
    ).whenComplete(() {
      for (final c in ctrls.values) {
        c.dispose();
      }
      for (final f in focuses.values) {
        f.dispose();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredProducts;
    final int total = _allProducts.length;
    final int done = _configuredCount;
    final int missing = (total - done).clamp(0, total);
    final double progress = total > 0 ? done / total : 0.0;

    return Scaffold(
      backgroundColor: AppColors.liquidBackground,
      appBar: AppBar(
        title: const Text(
          "Berat Barang",
          style: TextStyle(
            color: AppColors.pureWhite,
            fontWeight: FontWeight.bold,
          ),
        ),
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
          maxWidth: 960,
          child: Column(
            children: [
              // Summary + Search + Filters
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Column(
                  children: [
                    // Summary Card
                    Container(
                      padding: const EdgeInsets.all(15),
                      decoration: AppColors.liquidGlassCard(
                        tint: AppColors.menuCyanIcon,
                        radius: 20,
                        borderColor: AppColors.menuCyanBorder,
                      ),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              GlassIconBadge(
                                icon: Icons.scale_rounded,
                                iconColor: AppColors.menuCyanIcon,
                                bgColor: AppColors.menuCyanBg,
                                size: 42,
                                iconSize: 21,
                                radius: 13,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      "Master Berat Barang",
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 15,
                                        color: AppColors.textDark,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      "Tersinkron otomatis ke fitur Bagi Ongkir & semua HP",
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: AppColors.textGrey,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              _statBadge(
                                "Sudah Diatur",
                                "$done",
                                AppColors.menuTealBg,
                                AppColors.menuTealIcon,
                              ),
                              const SizedBox(width: 8),
                              _statBadge(
                                "Belum Diatur",
                                "$missing",
                                AppColors.menuRoseBg,
                                AppColors.menuRoseIcon,
                              ),
                              const SizedBox(width: 8),
                              _statBadge(
                                "Total Produk",
                                "$total",
                                AppColors.menuBlueBg,
                                AppColors.menuBlueIcon,
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: LinearProgressIndicator(
                              value: progress,
                              minHeight: 6,
                              backgroundColor: AppColors.surfaceGrey,
                              valueColor: const AlwaysStoppedAnimation<Color>(
                                AppColors.menuCyanIcon,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Search bar
                    TextField(
                      controller: _searchController,
                      style: TextStyle(color: AppColors.textDark),
                      decoration: InputDecoration(
                        hintText: "Cari nama barang, satuan, atau kategori...",
                        hintStyle: TextStyle(
                          color: AppColors.textGrey,
                          fontSize: 13.5,
                        ),
                        prefixIcon: Icon(
                          LucideIcons.search,
                          size: 18,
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
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: AppColors.borderLight),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: AppColors.borderLight),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(
                            color: AppColors.menuCyanIcon,
                            width: 1.8,
                          ),
                        ),
                      ),
                      onChanged: (v) => setState(() => _searchQuery = v),
                    ),
                    const SizedBox(height: 10),

                    // Filter chips row
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          ...['Semua', 'Bangunan', 'Kayu & Reng'].map(
                            (f) => Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: _filterChip(
                                label: f,
                                selected: _typeFilter == f,
                                accent: AppColors.primaryNavy,
                                onTap: () => setState(() => _typeFilter = f),
                              ),
                            ),
                          ),
                          Container(
                            width: 1,
                            height: 20,
                            margin: const EdgeInsets.symmetric(horizontal: 6),
                            color: AppColors.borderLight,
                          ),
                          ...['Semua', 'Belum Diatur', 'Sudah Diatur'].map(
                            (s) => Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: _filterChip(
                                label: s,
                                selected: _statusFilter == s,
                                accent: s == 'Belum Diatur'
                                    ? AppColors.menuRoseIcon
                                    : (s == 'Sudah Diatur'
                                        ? AppColors.menuTealIcon
                                        : AppColors.menuCyanIcon),
                                onTap: () => setState(() => _statusFilter = s),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Product list
              Expanded(
                child: _isLoading
                    ? const Center(child: DepotLoadingIndicator())
                    : filtered.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.scale_rounded,
                                    size: 48,
                                    color: AppColors.textGrey
                                        .withValues(alpha: 0.45),
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    "Tidak ada produk yang cocok",
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.textDark,
                                      fontSize: 15,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    "Coba ganti kata kunci atau filter di atas.",
                                    style: TextStyle(
                                      color: AppColors.textGrey,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                            itemCount: filtered.length,
                            itemBuilder: (ctx, i) =>
                                _buildProductWeightCard(filtered[i]),
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statBadge(String label, String value, Color bg, Color fg) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(12),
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
                color: fg.withValues(alpha: 0.85),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w900,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filterChip({
    required String label,
    required bool selected,
    required Color accent,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? accent : AppColors.cardSurface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? accent : AppColors.borderLight,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : AppColors.textDark,
          ),
        ),
      ),
    );
  }

  Widget _buildProductWeightCard(Product p) {
    final String displayName = ProductWeightHelper.cleanDisplayName(p);
    final List<ProductWeightSlotInfo> slots =
        ProductWeightHelper.getSlotsForProduct(p);
    final String? conv = ProductWeightHelper.conversionSubtitle(p);
    final bool hasAny = p.hasAnyWeight;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: AppColors.liquidGlassCard(
        radius: 18,
        borderColor: hasAny ? AppColors.menuCyanBorder : AppColors.borderLight,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _openWeightEditorSheet(p),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2.5,
                              ),
                              decoration: BoxDecoration(
                                color: p.type == 'BANGUNAN'
                                    ? AppColors.menuBlueBg
                                    : AppColors.menuTealBg,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                p.type,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: p.type == 'BANGUNAN'
                                      ? AppColors.menuBlueIcon
                                      : AppColors.menuTealIcon,
                                ),
                              ),
                            ),
                            if (conv != null) ...[
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  conv,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textGrey,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          displayName,
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14.5,
                            color: AppColors.textDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: hasAny
                          ? AppColors.menuCyanBg
                          : AppColors.primaryNavy,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          hasAny ? Icons.edit_rounded : Icons.add_rounded,
                          size: 14,
                          color: hasAny
                              ? AppColors.menuCyanIcon
                              : Colors.white,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          hasAny ? "Edit" : "Atur",
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: hasAny
                                ? AppColors.menuCyanIcon
                                : Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: slots.map((slot) {
                  final bool filled = slot.hasWeight;
                  final Color bg = !filled
                      ? AppColors.surfaceGrey
                      : (slot.isAutoConverted
                          ? AppColors.menuBlueBg
                          : AppColors.menuTealBg);
                  final Color fg = !filled
                      ? AppColors.textGrey
                      : (slot.isAutoConverted
                          ? AppColors.menuBlueIcon
                          : AppColors.menuTealIcon);
                  final String text = !filled
                      ? "${slot.unitLabel}: Belum diisi"
                      : "${slot.unitLabel}: ${ProductWeightHelper.formatKg(slot.effectiveWeightKg)} kg${slot.isAutoConverted ? ' (Auto)' : ''}";
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: filled
                            ? fg.withValues(alpha: 0.25)
                            : AppColors.borderLight,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          filled
                              ? (slot.isAutoConverted
                                  ? Icons.auto_awesome_rounded
                                  : Icons.check_circle_rounded)
                              : Icons.help_outline_rounded,
                          size: 13,
                          color: fg,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          text,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: fg,
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
