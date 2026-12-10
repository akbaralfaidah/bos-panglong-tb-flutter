import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:bos_panglong_app/models/product.dart';
import 'package:bos_panglong_app/screens/product_list_screen.dart';
import 'package:bos_panglong_app/screens/review_stock_screen.dart';
import 'package:bos_panglong_app/theme/app_colors.dart';
import 'package:bos_panglong_app/theme/glass_widgets.dart';

void main() {
  testWidgets(
    'LiquidAmbientBackground, LiquidEntrance, dan StaggeredItemEntrance merender halus di HP & tablet',
    (WidgetTester tester) async {
      for (final Size viewport in [const Size(360, 780), const Size(900, 1200)]) {
        await tester.binding.setSurfaceSize(viewport);

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              appBar: PreferredSize(
                preferredSize: Size.fromHeight(64),
                child: CobaltAppBarBackdrop(),
              ),
              body: LiquidAmbientBackground(
                child: Column(
                  children: [
                    LiquidEntrance(
                      delayMs: 30,
                      child: LiquidShimmerSweep(
                        initialDelayMs: 60,
                        child: Text('Konten Terang'),
                      ),
                    ),
                    StaggeredItemEntrance(
                      index: 0,
                      child: Text('Item Pertama'),
                    ),
                    LivePulseDot(animateContinuously: false),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Konten Terang'), findsOneWidget);
        expect(find.text('Item Pertama'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: LiquidAmbientBackground(
                isDark: true,
                child: Center(
                  child: LiquidFloatBadge(
                    animateContinuously: false,
                    child: Text('Konten Gelap'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Konten Gelap'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }

      await tester.binding.setSurfaceSize(null);
    },
  );

  testWidgets(
    'GlassIconBadge solid/pastel, GlassContainer, AnimatedMoneyText, dan LiquidPressWrapper berfungsi',
    (WidgetTester tester) async {
      bool tapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                GlassIconBadge(
                  icon: LucideIcons.package,
                  iconColor: AppColors.menuRoseIcon,
                  bgColor: AppColors.menuRoseBg,
                  isSolid: true,
                ),
                GlassContainer(
                  onTap: () => tapped = true,
                  tintColor: AppColors.menuTealIcon,
                  padding: const EdgeInsets.all(12),
                  child: const AnimatedMoneyText(value: 1500000),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AnimatedScale), findsOneWidget);
      expect(find.text('Rp 1.500.000'), findsOneWidget);

      await tester.tap(find.byType(GlassContainer));
      await tester.pumpAndSettle();

      expect(tapped, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('GlassPageRoute (SharedAxisTransition) menavigasi halaman baru dengan mulus', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () {
                Navigator.push(
                  context,
                  GlassPageRoute(
                    builder: (_) => const Scaffold(
                      body: Center(child: Text('Halaman Tujuan')),
                    ),
                  ),
                );
              },
              child: const Text('Buka'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();

    expect(find.text('Halaman Tujuan'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'ReviewStockScreen di tablet landscape menampilkan seluruh daftar barang & GlassDock tetap ringkas di bawah (tidak nutup layar)',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final items = <StockCartItem>[
        StockCartItem(
          product: Product(
            id: 901,
            name: 'Angkong artco (Pcs)',
            type: 'BANGUNAN',
            dimensions: 'Pcs',
            grosirUnit: 'Dus',
            stock: 2,
            buyPriceUnit: 660000,
            sellPriceUnit: 750000,
          ),
          addedQty: 1,
          isGrosir: false,
          totalExpense: 660000,
          unitName: 'Pcs',
          finalStockAdd: 1,
        ),
        StockCartItem(
          product: Product(
            id: 902,
            name: 'Kayu 4x25x4 Medang',
            type: 'KAYU',
            stock: 9,
            buyPriceUnit: 80000,
            sellPriceUnit: 120000,
          ),
          addedQty: 1,
          isGrosir: false,
          totalExpense: 80000,
          unitName: 'Btg',
          finalStockAdd: 1,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: ReviewStockScreen(cartItems: items),
        ),
      );
      await tester.pumpAndSettle();

      // Pastikan seluruh konten atas (AppBar, Bagi Ongkir, Daftar Barang) tampil & bisa diklik
      expect(find.text('Review Penambahan Stok'), findsOneWidget);
      expect(find.text('Bagi Ongkir Berbasis Berat').hitTestable(), findsOneWidget);
      expect(find.text('Daftar Barang Masuk').hitTestable(), findsOneWidget);
      expect(find.text('Angkong artco').hitTestable(), findsOneWidget);
      expect(find.text('SIMPAN & BUAT BUKTI MASUK').hitTestable(), findsOneWidget);

      // Pastikan GlassDock ringkas di bagian bawah layar (BUKAN memenuhi tinggi 800dp!)
      final Rect dockRect = tester.getRect(find.byType(GlassDock));
      expect(
        dockRect.height,
        lessThan(220),
        reason: 'GlassDock di bottomNavigationBar tidak boleh meluas menutupi layar tablet!',
      );
      expect(
        dockRect.top,
        greaterThan(550),
        reason: 'GlassDock harus menempel di bagian bawah layar tablet (800dp), bukan dari atas layar.',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ResponsiveLayout.constrained di dalam bottomNavigationBar tablet tidak membesar menjadi setinggi layar',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: const Center(child: Text('Konten Utama Tablet')),
              bottomNavigationBar: GlassDock(
                child: ResponsiveLayout.constrained(
                  context: context,
                  maxWidth: 920,
                  child: const SizedBox(
                    height: 52,
                    child: Center(child: Text('Tombol Bawah')),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Konten Utama Tablet').hitTestable(), findsOneWidget);
      expect(find.text('Tombol Bawah').hitTestable(), findsOneWidget);
      final Rect dockRect = tester.getRect(find.byType(GlassDock));
      expect(dockRect.height, lessThan(140));
      expect(dockRect.top, greaterThan(640));
    },
  );
}
