import 'package:flutter_test/flutter_test.dart';
import 'package:bos_panglong_app/helpers/stock_history_grouper.dart';

void main() {
  group('StockHistoryGrouper - Pengelompokan Stok Masuk per Nota', () {
    test('Menggabungkan beberapa barang dengan timestamp sama ke dalam 1 Nota dengan total & preview akurat', () {
      final logs = <Map<String, dynamic>>[
        {
          'id': 1,
          'product_id': 10,
          'product_name': 'Kayu Kelas 1 (Kulim)',
          'prod_type': 'KAYU',
          'dimensions': '6x12x2',
          'quantity': 10,
          'input_qty': 10,
          'input_unit': 'Btg',
          'price': 95000,
          'total_price': 950000,
          'source': 'CV Rimba',
          'cashier_name': 'Bos',
          'note': 'Stok Tambahan (Btg)',
          'date': '2026-12-06T10:15:00.000',
        },
        {
          'id': 2,
          'product_id': 11,
          'product_name': 'Reng',
          'prod_type': 'RENG',
          'dimensions': '3x4',
          'quantity': 20,
          'input_qty': 2,
          'input_unit': 'Ikat',
          'price': 120000,
          'total_price': 240000,
          'source': 'CV Rimba',
          'cashier_name': 'Bos',
          'note': 'Stok Tambahan (Ikat)',
          'date': '2026-12-06T10:15:00.000',
        },
        {
          'id': 3,
          'product_id': 12,
          'product_name': 'Kayu Kelas 2 (Meranti)',
          'prod_type': 'KAYU',
          'dimensions': '5x7x4',
          'quantity': 5,
          'input_qty': 5,
          'input_unit': 'Btg',
          'price': 40000,
          'total_price': 200000,
          'source': 'CV Rimba',
          'cashier_name': 'Bos',
          'note': 'Stok Tambahan (Btg)',
          'date': '2026-12-06T10:15:00.000',
        },
      ];

      final groups = StockHistoryGrouper.groupLogsByNota(logs);
      expect(groups.length, 1);

      final nota = groups.first;
      expect(nota.itemCount, 3);
      expect(nota.totalModal, 1390000);
      expect(nota.primarySource, 'CV Rimba');
      expect(nota.cashierName, 'Bos');
      expect(nota.isAuditLog, isFalse);
      expect(nota.isNewProduct, isFalse);
      expect(
        nota.previewItemsSummary,
        'Kayu 6x12x2 Kulim, Reng 3x4 +1 lainnya',
      );
      // Volume: 10*(6*12*2=144) + 20*48 + 5*(5*7*4=140) = 1440 + 960 + 700 = 3100 cm
      expect(nota.totalVolumeCm, 3100.0);
      expect(nota.items[1].hasDistinctInputUnit, isTrue);
    });

    test('Memisahkan Nota berbeda tanggal, Produk Baru (Stok Awal), dan Audit Log (EDIT INFO)', () {
      final logs = <Map<String, dynamic>>[
        {
          'id': 10,
          'product_name': 'Seng Gelombang (Keping)',
          'prod_type': 'BANGUNAN',
          'dimensions': 'Keping',
          'quantity': 20,
          'input_qty': 1,
          'input_unit': 'Kodi',
          'price': 1000000,
          'total_price': 1000000,
          'note': 'Stok Tambahan (Kodi)',
          'date': '2026-12-05T09:00:00.000',
        },
        {
          'id': 11,
          'product_name': 'Semen Padang (Sak)',
          'prod_type': 'BANGUNAN',
          'dimensions': 'Sak',
          'quantity': 10,
          'input_qty': 10,
          'input_unit': 'Sak',
          'price': 60000,
          'total_price': 600000,
          'note': 'Stok Awal',
          'date': '2026-12-06T08:00:00.000',
        },
        {
          'id': 12,
          'product_name': 'Seng Gelombang (Keping)',
          'prod_type': 'BANGUNAN',
          'dimensions': 'Keping',
          'quantity': 0,
          'price': 0,
          'total_price': 0,
          'note': 'EDIT INFO | Jual(Satuan): 55.000 -> 60.000',
          'date': '2026-12-06T11:00:00.000',
        },
      ];

      final groups = StockHistoryGrouper.groupLogsByNota(logs);
      expect(groups.length, 3);

      // Urutan terbaru di atas
      expect(groups[0].isAuditLog, isTrue);
      expect(groups[1].isNewProduct, isTrue);
      expect(groups[1].items.first.displayName, 'Semen Padang');
      expect(groups[2].isAuditLog, isFalse);
      expect(groups[2].isNewProduct, isFalse);
      expect(groups[2].items.first.displayName, 'Seng Gelombang');
    });

    test('Filter pencarian menemukan Nota yang berisi barang cocok', () {
      final logs = <Map<String, dynamic>>[
        {
          'id': 1,
          'product_name': 'Seng Gelombang (Keping)',
          'prod_type': 'BANGUNAN',
          'dimensions': 'Keping',
          'quantity': 20,
          'price': 50000,
          'total_price': 1000000,
          'note': 'Stok Tambahan (Kodi)',
          'date': '2026-12-06T10:00:00.000',
        },
        {
          'id': 2,
          'product_name': 'Paku 5cm (Kg)',
          'prod_type': 'BANGUNAN',
          'dimensions': 'Kg',
          'quantity': 5,
          'price': 20000,
          'total_price': 100000,
          'note': 'Stok Tambahan (Kg)',
          'date': '2026-12-06T10:00:00.000',
        },
        {
          'id': 3,
          'product_name': 'Cat Tembok (Kaleng)',
          'prod_type': 'BANGUNAN',
          'dimensions': 'Kaleng',
          'quantity': 3,
          'price': 70000,
          'total_price': 210000,
          'note': 'Stok Tambahan (Kaleng)',
          'date': '2026-12-06T09:00:00.000',
        },
      ];

      final filtered = StockHistoryGrouper.groupLogsByNota(
        logs,
        searchQuery: 'Paku',
      );
      expect(filtered.length, 1);
      expect(filtered.first.itemCount, 2);
      expect(filtered.first.totalModal, 1100000);
    });
  });
}
