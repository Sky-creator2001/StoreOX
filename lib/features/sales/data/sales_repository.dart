import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/database_provider.dart';
import '../../../core/database/storeox_database.dart';

class SaleListRow {
  const SaleListRow({
    required this.sale,
    required this.itemCount,
    required this.paymentMethod,
  });
  final Sale sale;
  final int itemCount;
  final String paymentMethod;
}

class SaleDetails {
  const SaleDetails({
    required this.sale,
    required this.items,
    required this.payments,
  });
  final Sale sale;
  final List<SaleItem> items;
  final List<SalePayment> payments;
}

class SalesRepository {
  SalesRepository(this._database);
  final StoreOxDatabase _database;

  Stream<List<SaleListRow>> watchSales(String storeId, String search) {
    final statement = _database.customSelect(
      "SELECT s.id, s.store_id, s.invoice_number, s.status, s.subtotal_paise, s.discount_paise, s.taxable_paise, s.cgst_paise, s.sgst_paise, s.igst_paise, s.rounding_paise, s.total_paise, s.staff_user_id, s.shop_snapshot_json, s.created_at, s.finalized_at, (SELECT COUNT(*) FROM sale_items si WHERE si.sale_id = s.id AND si.store_id = s.store_id) AS item_count, COALESCE((SELECT p.method FROM sale_payments p WHERE p.sale_id = s.id AND p.store_id = s.store_id LIMIT 1), '') AS payment_method FROM sales s WHERE s.store_id = ? AND (? = '' OR s.invoice_number LIKE ?) ORDER BY s.created_at DESC LIMIT 500",
      variables: [
        Variable<String>(storeId),
        Variable<String>(search.trim()),
        Variable<String>('%${search.trim()}%'),
      ],
      readsFrom: {_database.sales, _database.saleItems, _database.salePayments},
    );
    return statement.watch().map(
      (rows) => rows
          .map(
            (row) => SaleListRow(
              sale: Sale(
                id: row.read<String>('id'),
                storeId: row.read<String>('store_id'),
                invoiceNumber: row.read<String>('invoice_number'),
                status: row.read<String>('status'),
                subtotalPaise: row.read<int>('subtotal_paise'),
                discountPaise: row.read<int>('discount_paise'),
                taxablePaise: row.read<int>('taxable_paise'),
                cgstPaise: row.read<int>('cgst_paise'),
                sgstPaise: row.read<int>('sgst_paise'),
                igstPaise: row.read<int>('igst_paise'),
                roundingPaise: row.read<int>('rounding_paise'),
                totalPaise: row.read<int>('total_paise'),
                staffUserId: row.readNullable<String>('staff_user_id'),
                shopSnapshotJson: row.read<String>('shop_snapshot_json'),
                createdAt: row.read<int>('created_at'),
                finalizedAt: row.readNullable<int>('finalized_at'),
              ),
              itemCount: row.read<int>('item_count'),
              paymentMethod: row.read<String>('payment_method'),
            ),
          )
          .toList(growable: false),
    );
  }

  Future<SaleDetails?> loadDetails(String saleId) async {
    final sale = await (_database.select(
      _database.sales,
    )..where((row) => row.id.equals(saleId))).getSingleOrNull();
    if (sale == null) return null;
    final items =
        await (_database.select(_database.saleItems)
              ..where((row) => row.saleId.equals(saleId))
              ..orderBy([(row) => OrderingTerm.asc(row.productNameSnapshot)]))
            .get();
    final payments = await (_database.select(
      _database.salePayments,
    )..where((row) => row.saleId.equals(saleId))).get();
    return SaleDetails(sale: sale, items: items, payments: payments);
  }

  Future<void> deleteBill(String storeId, String saleId) async {
    await _database.transaction(() async {
      await (_database.delete(_database.saleItems)..where(
            (row) => row.storeId.equals(storeId) & row.saleId.equals(saleId),
          ))
          .go();
      await (_database.delete(_database.salePayments)..where(
            (row) => row.storeId.equals(storeId) & row.saleId.equals(saleId),
          ))
          .go();
      await (_database.delete(_database.sales)..where(
            (row) => row.storeId.equals(storeId) & row.id.equals(saleId),
          ))
          .go();
    });
    await _database.customStatement('VACUUM');
  }

  Future<int> clearBills(String storeId) async {
    final saleIds =
        await (_database.selectOnly(_database.sales)
              ..addColumns([_database.sales.id])
              ..where(_database.sales.storeId.equals(storeId)))
            .map((row) => row.read(_database.sales.id)!)
            .get();
    if (saleIds.isEmpty) return 0;
    await _database.transaction(() async {
      await (_database.delete(_database.saleItems)..where(
            (row) => row.storeId.equals(storeId) & row.saleId.isIn(saleIds),
          ))
          .go();
      await (_database.delete(_database.salePayments)..where(
            (row) => row.storeId.equals(storeId) & row.saleId.isIn(saleIds),
          ))
          .go();
      await (_database.delete(
            _database.sales,
          )..where((row) => row.storeId.equals(storeId) & row.id.isIn(saleIds)))
          .go();
    });
    await _database.customStatement('VACUUM');
    return saleIds.length;
  }
}

final salesRepositoryProvider = Provider<SalesRepository>(
  (ref) => SalesRepository(ref.watch(storeOxDatabaseProvider)),
);

final salesListProvider =
    StreamProvider.family<List<SaleListRow>, ({String storeId, String search})>(
      (ref, request) => ref
          .watch(salesRepositoryProvider)
          .watchSales(request.storeId, request.search),
    );
