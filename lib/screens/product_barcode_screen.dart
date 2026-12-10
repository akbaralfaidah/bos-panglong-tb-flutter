import 'package:flutter/material.dart';
import 'dart:typed_data';
import 'dart:io';
import 'package:barcode_widget/barcode_widget.dart';
import 'package:intl/intl.dart';
import '../models/product.dart';
import '../helpers/printer_helper.dart';
import '../helpers/thermal_receipt_encoder.dart';
import '../theme/app_colors.dart';
import '../theme/glass_widgets.dart';
import '../helpers/app_notification.dart';

class ProductBarcodeScreen extends StatefulWidget {
  final Product product;

  const ProductBarcodeScreen({super.key, required this.product});

  @override
  State<ProductBarcodeScreen> createState() => _ProductBarcodeScreenState();
}

class _ProductBarcodeScreenState extends State<ProductBarcodeScreen> {
  final GlobalKey _printKey = GlobalKey();
  bool _isPrinting = false;
  int _paperWidthMm = ThermalReceiptEncoder.paper80mm;
  double _barcodeScale = 1.0;
  bool _showBarcode = true;
  ThermalPrintBoldness _boldness = ThermalPrintBoldness.bold;

  @override
  void initState() {
    super.initState();
    _loadPrinterPreferences();
  }

  Future<void> _loadPrinterPreferences() async {
    final paperMm = await PrinterHelper.getPaperWidthMm();
    final scale = await PrinterHelper.getBarcodeScale();
    final showBarcode = await PrinterHelper.getShowBarcodeOnSticker();
    final boldness = await PrinterHelper.getPrintBoldness();
    if (!mounted) return;
    setState(() {
      _paperWidthMm = paperMm;
      _barcodeScale = scale;
      _showBarcode = showBarcode;
      _boldness = boldness;
    });
  }

  Future<void> _setShowBarcode(bool show) async {
    setState(() => _showBarcode = show);
    await PrinterHelper.setShowBarcodeOnSticker(show);
  }

  Future<void> _setBoldness(ThermalPrintBoldness boldness) async {
    setState(() => _boldness = boldness);
    await PrinterHelper.setPrintBoldness(boldness);
  }

  Future<void> _setPaperWidth(int paperMm) async {
    await PrinterHelper.setPaperWidthMm(paperMm);
    if (!mounted) return;
    setState(() => _paperWidthMm = paperMm);
  }

  Future<void> _setScale(double scale) async {
    final normalized = ThermalReceiptEncoder.normalizePrintScale(scale);
    setState(() => _barcodeScale = normalized);
    await PrinterHelper.setBarcodeScale(normalized);
  }

  String _formatRp(int number) => NumberFormat.currency(
    locale: 'id',
    symbol: 'Rp ',
    decimalDigits: 0,
  ).format(number);

  Future<Uint8List?> _generateImageBytes() async {
    try {
      return await PrinterHelper.captureBoundaryPng(
        _printKey,
        forPrint: true,
        paperWidthMm: _paperWidthMm,
      );
    } catch (e) {
      debugPrint('Generate barcode PNG error: $e');
      return null;
    }
  }

  Future<void> _printBarcode({bool forceSelectDevice = false}) async {
    setState(() => _isPrinting = true);
    await Future.delayed(const Duration(milliseconds: 120));
    try {
      PrinterHelper printer = PrinterHelper();

      String displayName = widget.product.name;
      if (widget.product.type == 'BANGUNAN' &&
          widget.product.dimensions != null) {
        String dimSuffix = "(${widget.product.dimensions})";
        if (displayName.endsWith(dimSuffix)) {
          displayName = displayName
              .substring(0, displayName.length - dimSuffix.length)
              .trim();
        }
      }

      String unitSatuan = "Pcs";
      String unitGrosir = "Grosir";

      if (widget.product.type == 'KAYU') {
        unitSatuan = "Btg";
        unitGrosir = "m³";
      } else if (widget.product.type == 'RENG') {
        unitSatuan = "Btg";
        unitGrosir = widget.product.packContent > 1 ? "Ikat" : "m³";
      } else if (widget.product.type == 'BANGUNAN') {
        unitSatuan = widget.product.dimensions ?? "Ecer";
        unitGrosir = widget.product.grosirUnit ?? "Grosir";
      } else if (widget.product.type == 'BULAT') {
        unitSatuan = "Btg";
        unitGrosir = "Btg";
      }

      final int resolvedPriceGrosir =
          (widget.product.type == 'RENG' && widget.product.packContent > 1)
              ? widget.product.effectiveSellPricePack
              : widget.product.sellPriceCubic;

      final bool hasBarcodeCode =
          widget.product.barcode != null && widget.product.barcode!.trim().isNotEmpty;
      final bool includeBarcode = _showBarcode && hasBarcodeCode;

      if (_showBarcode && !hasBarcodeCode) {
        if (mounted) {
          AppNotification.show(
            context,
            message:
                "Barang ini belum punya kode Barcode. Matikan 'Tampilkan Barcode' untuk cetak Nama & Harga saja.",
            type: AppNotificationType.warning,
          );
        }
        return;
      }

      if (Platform.isIOS) {
        if (!mounted) return;
        await printer.printBarcodeIOS(
          context,
          productName: displayName,
          barcodeData: widget.product.barcode,
          priceEcer: widget.product.sellPriceUnit,
          priceGrosir: resolvedPriceGrosir,
          unitEcer: unitSatuan,
          unitGrosir: unitGrosir,
          scale: _barcodeScale,
          showBarcode: includeBarcode,
          paperWidthMm: _paperWidthMm,
          forceSelectDevice: forceSelectDevice,
          boldness: _boldness,
        );
      } else {
        Uint8List? pngBytes = await _generateImageBytes();
        if (pngBytes == null) {
          throw Exception("Gagal memproses gambar stiker");
        }
        if (!mounted) return;
        await printer.printReceiptImage(
          context,
          pngBytes,
          paperWidthMm: _paperWidthMm,
          forceSelectDevice: forceSelectDevice,
          jobLabel: includeBarcode ? "Barcode" : "Label Harga",
          luminanceThreshold:
              ThermalReceiptEncoder.thresholdForBoldness(_boldness),
          boldDilate: ThermalReceiptEncoder.shouldDilateRaster(
            _boldness,
            hasBarcode: includeBarcode,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        AppNotification.show(
          context,
          message: "Gagal Cetak: $e",
          type: AppNotificationType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _isPrinting = false);
    }
  }

  /// Merender teks thermal ekstra tegas menggunakan `FontWeight.w900` + stroke vektor hitam
  /// sehingga huruf tetap tebal & jelas di kertas thermal meski font bawaan HP tidak punya bobot w900.
  Widget _buildThermalText(
    String text, {
    required double fontSize,
    required bool isPrice,
    TextAlign textAlign = TextAlign.center,
    int? maxLines,
    TextOverflow? overflow,
    double letterSpacing = 0.25,
  }) {
    final double strokeWidth = ThermalReceiptEncoder.strokeWidthForBoldness(
      _boldness,
      isPrice: isPrice,
    );
    final TextStyle baseStyle = TextStyle(
      fontSize: fontSize,
      fontWeight: FontWeight.w900,
      letterSpacing: letterSpacing,
      height: 1.15,
    );

    if (strokeWidth <= 0.01) {
      return Text(
        text,
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: overflow,
        style: baseStyle.copyWith(color: Colors.black),
      );
    }

    return Stack(
      alignment: Alignment.center,
      children: [
        ExcludeSemantics(
          child: Text(
            text,
            textAlign: textAlign,
            maxLines: maxLines,
            overflow: overflow,
            style: baseStyle.copyWith(
              foreground: Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = strokeWidth
                ..strokeJoin = StrokeJoin.round
                ..strokeCap = StrokeCap.round
                ..color = Colors.black,
            ),
          ),
        ),
        Text(
          text,
          textAlign: textAlign,
          maxLines: maxLines,
          overflow: overflow,
          style: baseStyle.copyWith(color: Colors.black),
        ),
      ],
    );
  }

  Widget _buildPriceLine(String text, double fontSize) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
        child: _buildThermalText(
          text,
          fontSize: fontSize,
          isPrice: true,
          maxLines: 1,
          letterSpacing: 0.35,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool hasBarcodeCode = widget.product.barcode != null &&
        widget.product.barcode!.trim().isNotEmpty;
    final bool effectiveShowBarcode = _showBarcode && hasBarcodeCode;

    String displayName = widget.product.name;
    if (widget.product.type == 'BANGUNAN' &&
        widget.product.dimensions != null) {
      String dimSuffix = "(${widget.product.dimensions})";
      if (displayName.endsWith(dimSuffix)) {
        displayName = displayName
            .substring(0, displayName.length - dimSuffix.length)
            .trim();
      }
    }

    String unitSatuan = "Pcs";
    String unitGrosir = "Grosir";

    if (widget.product.type == 'KAYU') {
      unitSatuan = "Btg";
      unitGrosir = "m³";
    } else if (widget.product.type == 'RENG') {
      unitSatuan = "Btg";
      unitGrosir = widget.product.packContent > 1 ? "Ikat" : "m³";
    } else if (widget.product.type == 'BANGUNAN') {
      unitSatuan = widget.product.dimensions ?? "Ecer";
      unitGrosir = widget.product.grosirUnit ?? "Grosir";
    } else if (widget.product.type == 'BULAT') {
      unitSatuan = "Btg";
      unitGrosir = "Btg";
    }

    final int resolvedPriceGrosir =
        (widget.product.type == 'RENG' && widget.product.packContent > 1)
            ? widget.product.effectiveSellPricePack
            : widget.product.sellPriceCubic;
    final bool showEcer = widget.product.sellPriceUnit > 0;
    final bool showGrosir = resolvedPriceGrosir > 0;

    final BarcodeStickerMetrics metrics =
        ThermalReceiptEncoder.barcodeStickerLayout(
      paperWidthMm: _paperWidthMm,
      scale: _barcodeScale,
    );
    final int scalePct = (_barcodeScale * 100).round();

    return Scaffold(
      backgroundColor: AppColors.liquidBackground,
      appBar: AppBar(
        title: Text(
          _showBarcode ? "Cetak Stiker Barcode" : "Cetak Label Harga",
          style: const TextStyle(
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
      ),
      body: LiquidAmbientBackground(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 32),
          child: ResponsiveLayout.constrained(
            context: context,
            maxWidth: 640,
            child: Column(
              children: [
                Text(
                  "Preview Stiker (${_paperWidthMm}mm • $scalePct%)",
                  style: TextStyle(
                    color: AppColors.textGrey,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 14),

                // AREA CETAK STIKER (LIVE PREVIEW SESUAI UKURAN KERTAS & SKALA)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Container(
                    padding: _isPrinting
                        ? EdgeInsets.zero
                        : const EdgeInsets.all(6),
                    decoration: _isPrinting
                        ? const BoxDecoration()
                        : AppColors.liquidGlassCard(radius: 20),
                    child: RepaintBoundary(
                      key: _printKey,
                      child: Theme(
                        data: Theme.of(context).copyWith(
                          textTheme: ThemeData.light().textTheme,
                        ),
                        child: Container(
                          width: metrics.canvasWidth,
                          padding: EdgeInsets.fromLTRB(
                            metrics.horizontalPadding,
                            10,
                            metrics.horizontalPadding,
                            metrics.bottomPadding,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: _isPrinting
                                ? BorderRadius.zero
                                : BorderRadius.circular(14),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 2),
                                child: _buildThermalText(
                                  displayName,
                                  fontSize: metrics.titleFontSize,
                                  isPrice: false,
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(height: 6),

                              if (showEcer && showGrosir)
                                Column(
                                  children: [
                                    _buildPriceLine(
                                      "${_formatRp(widget.product.sellPriceUnit)} / $unitSatuan",
                                      metrics.priceFontSize,
                                    ),
                                    _buildPriceLine(
                                      "${_formatRp(resolvedPriceGrosir)} / $unitGrosir",
                                      metrics.priceFontSize,
                                    ),
                                  ],
                                )
                              else if (showEcer)
                                _buildPriceLine(
                                  "${_formatRp(widget.product.sellPriceUnit)} / $unitSatuan",
                                  metrics.priceFontSize,
                                )
                              else if (showGrosir)
                                _buildPriceLine(
                                  "${_formatRp(resolvedPriceGrosir)} / $unitGrosir",
                                  metrics.priceFontSize,
                                ),

                              if (effectiveShowBarcode) ...[
                                const SizedBox(height: 10),
                                BarcodeWidget(
                                  barcode: Barcode.code128(),
                                  data: widget.product.barcode!.trim(),
                                  width: metrics.barcodeWidth,
                                  height: metrics.barcodeHeight,
                                  style: TextStyle(
                                    fontSize: metrics.codeFontSize,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 1.4,
                                    color: Colors.black,
                                  ),
                                ),
                              ] else
                                const SizedBox(height: 4),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                if (_showBarcode && !hasBarcodeCode) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.menuAmberBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.menuVioletBorder),
                    ),
                    child: const Row(
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          size: 18,
                          color: AppColors.menuAmberIcon,
                        ),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            "Barang ini belum punya kode Barcode. Matikan 'Tampilkan Barcode' di bawah untuk cetak Nama & Harga saja.",
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.menuAmberIcon,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 20),

                // PANEL PENGATURAN UKURAN KERTAS, TAMPILAN BARCODE & BESAR-KECIL STIKER
                GlassContainer(
                  borderRadius: 20,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  "Tampilkan Barcode",
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13.5,
                                    color: AppColors.primaryInk,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _showBarcode
                                      ? "Cetak Nama Barang, Harga, dan Barcode"
                                      : "Hanya cetak Nama Barang dan Harga saja",
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: AppColors.textGrey,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            value: _showBarcode,
                            activeThumbColor: AppColors.menuBlueIcon,
                            onChanged: _setShowBarcode,
                          ),
                        ],
                      ),
                      const Divider(height: 22),
                      Text(
                        "Ukuran Kertas Printer",
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13.5,
                          color: AppColors.primaryInk,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: ChoiceChip(
                              selectedColor: AppColors.menuBlueBg,
                              checkmarkColor: AppColors.primaryNavy,
                              side: BorderSide(
                                color: _paperWidthMm ==
                                        ThermalReceiptEncoder.paper80mm
                                    ? AppColors.primaryNavy
                                    : AppColors.borderLight,
                                width: _paperWidthMm ==
                                        ThermalReceiptEncoder.paper80mm
                                    ? 1.5
                                    : 1.0,
                              ),
                              label: const Center(
                                child: Text(
                                  "80mm (Standar)",
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                              ),
                              selected: _paperWidthMm ==
                                  ThermalReceiptEncoder.paper80mm,
                              onSelected: (v) {
                                if (v) {
                                  _setPaperWidth(
                                    ThermalReceiptEncoder.paper80mm,
                                  );
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ChoiceChip(
                              selectedColor: AppColors.menuTealBg,
                              checkmarkColor: AppColors.menuTealDark,
                              side: BorderSide(
                                color: _paperWidthMm ==
                                        ThermalReceiptEncoder.paper58mm
                                    ? AppColors.menuTealIcon
                                    : AppColors.borderLight,
                                width: _paperWidthMm ==
                                        ThermalReceiptEncoder.paper58mm
                                    ? 1.5
                                    : 1.0,
                              ),
                              label: const Center(
                                child: Text(
                                  "58mm (Mini)",
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                              ),
                              selected: _paperWidthMm ==
                                  ThermalReceiptEncoder.paper58mm,
                              onSelected: (v) {
                                if (v) {
                                  _setPaperWidth(
                                    ThermalReceiptEncoder.paper58mm,
                                  );
                                }
                              },
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            "Besar-Kecil Stiker & Huruf",
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13.5,
                              color: AppColors.primaryInk,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.menuBlueBg,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              "$scalePct%",
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 12,
                                color: AppColors.primaryNavy,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),

                      Row(
                        children: [
                          Expanded(
                            child: ChoiceChip(
                              label: const Center(child: Text("Kecil")),
                              selected: _barcodeScale <= 0.85,
                              onSelected: (_) => _setScale(0.75),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: ChoiceChip(
                              label: const Center(child: Text("Normal")),
                              selected:
                                  _barcodeScale > 0.85 && _barcodeScale < 1.12,
                              onSelected: (_) => _setScale(1.0),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: ChoiceChip(
                              label: const Center(child: Text("Besar")),
                              selected: _barcodeScale >= 1.12,
                              onSelected: (_) => _setScale(1.20),
                            ),
                          ),
                        ],
                      ),

                      Slider(
                        value: _barcodeScale,
                        min: ThermalReceiptEncoder.minPrintScale,
                        max: ThermalReceiptEncoder.maxPrintScale,
                        divisions: 13,
                        activeColor: AppColors.primaryNavy,
                        label: "$scalePct%",
                        onChanged: (val) => _setScale(val),
                      ),

                      const Divider(height: 20),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            "Ketebalan Tulisan",
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13.5,
                              color: AppColors.primaryInk,
                            ),
                          ),
                          Text(
                            _boldness == ThermalPrintBoldness.extraBold
                                ? "Paling Hitam"
                                : _boldness == ThermalPrintBoldness.bold
                                    ? "Jelas & Tegas"
                                    : "Standar",
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textGrey,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: ChoiceChip(
                              selectedColor: AppColors.menuBlueBg,
                              checkmarkColor: AppColors.primaryNavy,
                              label: const Center(child: Text("Normal")),
                              selected: _boldness == ThermalPrintBoldness.normal,
                              onSelected: (v) {
                                if (v) _setBoldness(ThermalPrintBoldness.normal);
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: ChoiceChip(
                              selectedColor: AppColors.menuBlueBg,
                              checkmarkColor: AppColors.primaryNavy,
                              label: const Center(child: Text("Tebal")),
                              selected: _boldness == ThermalPrintBoldness.bold,
                              onSelected: (v) {
                                if (v) _setBoldness(ThermalPrintBoldness.bold);
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: ChoiceChip(
                              selectedColor: AppColors.menuBlueBg,
                              checkmarkColor: AppColors.primaryNavy,
                              label: const Center(child: Text("Ekstra Tebal")),
                              selected:
                                  _boldness == ThermalPrintBoldness.extraBold,
                              onSelected: (v) {
                                if (v) {
                                  _setBoldness(ThermalPrintBoldness.extraBold);
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 22),

                Row(
                  children: [
                    SizedBox(
                      height: 55,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.primaryInk,
                          side: BorderSide(
                            color: AppColors.menuBlueBorder,
                            width: 1.4,
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(15),
                          ),
                        ),
                        onPressed:
                            (_isPrinting || (_showBarcode && !hasBarcodeCode))
                                ? null
                                : () => _printBarcode(forceSelectDevice: true),
                        icon: const Icon(
                          Icons.bluetooth_searching_rounded,
                          size: 19,
                        ),
                        label: const Text(
                          "Ganti Printer",
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: SizedBox(
                        height: 55,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primaryNavy,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(15),
                            ),
                          ),
                          onPressed:
                              (_isPrinting || (_showBarcode && !hasBarcodeCode))
                                  ? null
                                  : () => _printBarcode(),
                          icon: _isPrinting
                              ? DepotLoadingIndicator.compact(
                                  size: 22,
                                  color: Colors.white,
                                )
                              : const Icon(Icons.print, color: Colors.white),
                          label: Text(
                            _isPrinting
                                ? "MEMPROSES..."
                                : (_showBarcode
                                    ? "CETAK BARCODE"
                                    : "CETAK LABEL HARGA"),
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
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
        ),
      ),
    );
  }
}
