import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Animasi logo resmi Pilihan 1 ("Bos Depot & TB") dengan gerakan "whoosh"
/// di mana tiap elemen logo (tile biru royal, rumah putih, cerobong mint emerald,
/// potongan huruf "B", serta kilau cahaya whoosh) meluncur & berkumpul menjadi logo utuh.
class BosLogoWhoosh extends StatefulWidget {
  final double size;
  final Duration introDuration;
  final bool loopIdleFloat;
  final bool showWhooshRings;

  const BosLogoWhoosh({
    super.key,
    this.size = 156,
    this.introDuration = const Duration(milliseconds: 1450),
    this.loopIdleFloat = true,
    this.showWhooshRings = true,
  });

  @override
  State<BosLogoWhoosh> createState() => _BosLogoWhooshState();
}

class _BosLogoWhooshState extends State<BosLogoWhoosh>
    with TickerProviderStateMixin {
  late final AnimationController _introCtrl;
  late final AnimationController _idleCtrl;

  @override
  void initState() {
    super.initState();
    _introCtrl = AnimationController(
      vsync: this,
      duration: widget.introDuration,
    );
    _idleCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );

    _introCtrl.forward().whenComplete(() {
      if (mounted && widget.loopIdleFloat) {
        _idleCtrl.repeat(reverse: true);
      }
    });
  }

  @override
  void dispose() {
    _introCtrl.dispose();
    _idleCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool reduceMotion =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    if (reduceMotion) {
      return SizedBox(
        width: widget.size,
        height: widget.size,
        child: CustomPaint(
          painter: _BosLogoWhooshPainter(
            t: 1.0,
            idleT: 0.0,
            showWhooshRings: false,
          ),
        ),
      );
    }

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: Listenable.merge([_introCtrl, _idleCtrl]),
        builder: (context, _) {
          final double floatY = widget.loopIdleFloat
              ? math.sin(_idleCtrl.value * math.pi) * -5.0
              : 0.0;
          return Transform.translate(
            offset: Offset(0, floatY),
            child: SizedBox(
              width: widget.size,
              height: widget.size,
              child: CustomPaint(
                painter: _BosLogoWhooshPainter(
                  t: _introCtrl.value,
                  idleT: _idleCtrl.value,
                  showWhooshRings: widget.showWhooshRings,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _BosLogoWhooshPainter extends CustomPainter {
  final double t;
  final double idleT;
  final bool showWhooshRings;

  const _BosLogoWhooshPainter({
    required this.t,
    required this.idleT,
    required this.showWhooshRings,
  });

  double _interval(double start, double end, Curve curve) {
    if (t <= start) return 0.0;
    if (t >= end) return 1.0;
    return curve.transform(((t - start) / (end - start)).clamp(0.0, 1.0));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final double s = math.min(size.width, size.height);
    final Offset center = Offset(size.width / 2, size.height / 2);

    // 1. Garis & cincin kecepatan "WHOOSH" di belakang tile saat elemen meluncur masuk
    if (showWhooshRings) {
      final double whooshIn = _interval(0.0, 0.58, Curves.easeOutCubic);
      final double whooshFade = 1.0 - _interval(0.42, 0.92, Curves.easeInCubic);
      final double alpha = (whooshIn * whooshFade).clamp(0.0, 1.0);
      if (alpha > 0.01) {
        final double ringRadius = s * (0.34 + whooshIn * 0.28);
        final Paint arcPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = s * 0.022
          ..color = const Color(0xFF67E8F9).withValues(alpha: 0.60 * alpha);

        final Rect arcRect = Rect.fromCircle(center: center, radius: ringRadius);
        final double rot = -0.9 + whooshIn * 2.1;
        canvas.drawArc(arcRect, rot, 1.15, false, arcPaint);
        canvas.drawArc(
          arcRect,
          rot + math.pi,
          1.05,
          false,
          arcPaint
            ..color = const Color(0xFF34D399).withValues(alpha: 0.58 * alpha),
        );

        // Garis trail whoosh dinamis kiri -> kanan
        final Paint trailPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = s * 0.014
          ..color = Colors.white.withValues(alpha: 0.45 * alpha);
        final double dx = (whooshIn - 0.5) * s * 0.65;
        canvas.drawLine(
          Offset(center.dx - s * 0.54 + dx, center.dy - s * 0.30),
          Offset(center.dx - s * 0.34 + dx, center.dy - s * 0.30),
          trailPaint,
        );
        canvas.drawLine(
          Offset(center.dx + s * 0.28 - dx, center.dy + s * 0.34),
          Offset(center.dx + s * 0.50 - dx, center.dy + s * 0.34),
          trailPaint,
        );
      }
    }

    // Area squircle ikon utama (76% dari canvas agar ruang whoosh lega)
    final double iconSize = s * 0.78;
    final double tileProgress = _interval(0.0, 0.36, Curves.easeOutBack);
    final double tileScale = ui.lerpDouble(0.38, 1.0, tileProgress) ?? 1.0;
    final double tileRot = (1.0 - _interval(0.0, 0.34, Curves.easeOutCubic)) * -0.18;
    final double tileOpacity = _interval(0.0, 0.18, Curves.easeOut);

    if (tileOpacity <= 0.01) return;

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(tileRot);
    canvas.scale(tileScale);

    final Rect tileRect = Rect.fromCenter(
      center: Offset.zero,
      width: iconSize,
      height: iconSize,
    );
    final RRect tileRRect = RRect.fromRectAndRadius(
      tileRect,
      Radius.circular(iconSize * 0.24),
    );

    // Bayangan lembut di bawah squircle logo
    final Paint shadowPaint = Paint()
      ..color = const Color(0xFF0A1638).withValues(alpha: 0.36 * tileOpacity)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18);
    canvas.drawRRect(tileRRect.shift(const Offset(0, 10)), shadowPaint);

    // Klip semua elemen logo Pilihan 1 di dalam squircle tile
    canvas.save();
    canvas.clipRRect(tileRRect);

    // 2. Background Royal Sapphire 2D (sama persis dengan Pilihan 1)
    final Paint bgPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF2563EB), Color(0xFF1E40AF)],
      ).createShader(tileRect);
    canvas.drawRect(tileRect, bgPaint);

    // Skala koordinat dari sistem 1024x1024 milik icon_2d_opsi_1 ke tileRect
    canvas.save();
    canvas.translate(tileRect.left, tileRect.top);
    final double u = iconSize / 1024.0;
    canvas.scale(u, u);

    // 3. Elemen Cerobong Mint Emerald meluncur masuk dari kanan-atas ("whoosh!")
    final double chimneyT = _interval(0.32, 0.66, Curves.easeOutBack);
    final double chimneyAlpha = _interval(0.32, 0.48, Curves.easeOut);
    if (chimneyAlpha > 0.01) {
      final double cDx = (1.0 - chimneyT) * 260.0;
      final double cDy = (1.0 - chimneyT) * -260.0;
      canvas.save();
      canvas.translate(cDx, cDy);
      final Paint chimneyPaint = Paint()
        ..color = const Color(0xFF34D399).withValues(alpha: chimneyAlpha);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(646, 232, 76, 120),
          const Radius.circular(28),
        ),
        chimneyPaint,
      );
      canvas.restore();
    }

    // 4. Elemen Rumah/Depot Putih Solid meluncur dari bawah-kiri dengan efek whoosh
    final double houseT = _interval(0.14, 0.56, Curves.easeOutBack);
    final double houseAlpha = _interval(0.14, 0.34, Curves.easeOut);
    if (houseAlpha > 0.01) {
      final double hDx = (1.0 - houseT) * -170.0;
      final double hDy = (1.0 - houseT) * 240.0;
      final double hScale = ui.lerpDouble(0.74, 1.0, houseT) ?? 1.0;

      canvas.save();
      canvas.translate(512 + hDx, 512 + hDy);
      canvas.scale(hScale);
      canvas.translate(-512, -512);

      final Path housePath = Path()
        ..moveTo(476, 206)
        ..cubicTo(497, 189, 527, 189, 548, 206)
        ..lineTo(794, 402)
        ..cubicTo(810, 415, 818, 434, 818, 455)
        ..lineTo(818, 730)
        ..cubicTo(818, 776, 781, 814, 734, 814)
        ..lineTo(290, 814)
        ..cubicTo(243, 814, 206, 776, 206, 730)
        ..lineTo(206, 455)
        ..cubicTo(206, 434, 214, 415, 230, 402)
        ..close();

      final Paint housePaint = Paint()
        ..color = Colors.white.withValues(alpha: houseAlpha);
      canvas.drawPath(housePath, housePaint);

      // 5. Elemen Huruf "B" Biru Royal meluncur/menghentak presisi di tengah rumah
      final double bT = _interval(0.44, 0.78, Curves.easeOutBack);
      final double bAlpha = _interval(0.44, 0.62, Curves.easeOut);
      if (bAlpha > 0.01) {
        final double bScale = ui.lerpDouble(1.42, 1.0, bT) ?? 1.0;
        final double bDx = (1.0 - bT) * 140.0;

        canvas.save();
        canvas.translate(512 + bDx, 572);
        canvas.scale(bScale);
        canvas.translate(-512, -572);

        final Color bColor = const Color(0xFF1F49C8).withValues(alpha: bAlpha);
        final Paint bFill = Paint()..color = bColor;
        final Paint bStroke = Paint()
          ..color = bColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 60
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;

        // Batang vertikal huruf B
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(378, 424, 66, 296),
            const Radius.circular(22),
          ),
          bFill,
        );

        // Lengkung atas huruf B
        final Path upperBowl = Path()
          ..moveTo(412, 454)
          ..lineTo(542, 454)
          ..cubicTo(594, 454, 624, 476, 624, 510)
          ..cubicTo(624, 544, 594, 566, 542, 566)
          ..lineTo(412, 566);
        canvas.drawPath(upperBowl, bStroke);

        // Lengkung bawah huruf B
        final Path lowerBowl = Path()
          ..moveTo(412, 574)
          ..lineTo(558, 574)
          ..cubicTo(618, 574, 652, 600, 652, 638)
          ..cubicTo(652, 676, 618, 690, 558, 690)
          ..lineTo(412, 690);
        canvas.drawPath(lowerBowl, bStroke);

        canvas.restore();
      }

      canvas.restore();
    }

    canvas.restore(); // selesai koordinat 1024

    // 6. Kilau cahaya diagonal "WHOOSH" menyapu selesai saat logo sudah menyatu
    final double sweepT = _interval(0.66, 1.0, Curves.easeInOutCubic);
    if (sweepT > 0.01 && sweepT < 0.99) {
      final double sweepX = ui.lerpDouble(
            tileRect.left - iconSize * 0.7,
            tileRect.right + iconSize * 0.7,
            sweepT,
          ) ??
          0.0;
      canvas.save();
      canvas.translate(sweepX, tileRect.center.dy);
      canvas.rotate(0.42);
      final Rect sheenRect = Rect.fromCenter(
        center: Offset.zero,
        width: iconSize * 0.30,
        height: iconSize * 1.8,
      );
      final Paint sheenPaint = Paint()
        ..shader = LinearGradient(
          colors: [
            Colors.white.withValues(alpha: 0.0),
            Colors.white.withValues(alpha: 0.34),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(sheenRect);
      canvas.drawRect(sheenRect, sheenPaint);
      canvas.restore();
    }

    canvas.restore(); // selesai clipRRect

    // Bingkai kaca tipis elegan di pinggir squircle
    final Paint rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = Colors.white.withValues(alpha: 0.42 * tileOpacity);
    canvas.drawRRect(tileRRect, rimPaint);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _BosLogoWhooshPainter oldDelegate) {
    return oldDelegate.t != t ||
        oldDelegate.idleT != idleT ||
        oldDelegate.showWhooshRings != showWhooshRings;
  }
}
