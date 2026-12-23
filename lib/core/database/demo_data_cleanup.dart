import 'package:drift/drift.dart';

import 'storeox_database.dart';

class DemoDataCleanup {
  DemoDataCleanup(this._database);
  final StoreOxDatabase _database;

  Future<void> removeLegacyDemoData(String storeId) async {
    final marker =
        await (_database.select(_database.storeSettings)..where(
              (row) =>
                  row.storeId.equals(storeId) &
                  row.key.equals('demo.data.cleaned'),
            ))
            .getSingleOrNull();
    if (marker != null) return;

    final demoProducts =
        await (_database.select(_database.products)..where(
              (row) => row.storeId.equals(storeId) & row.sku.like('DEMO-%'),
            ))
            .get();
    final ids = demoProducts.map((product) => product.id).toList();
    final soldIds = <String>{};
    if (ids.isNotEmpty) {
      final linkedItems =
          await (_database.select(_database.saleItems)..where(
                (row) => row.storeId.equals(storeId) & row.productId.isIn(ids),
              ))
              .get();
      soldIds.addAll(
        linkedItems.map((item) => item.productId).whereType<String>(),
      );
    }
    final unusedIds = ids.where((id) => !soldIds.contains(id)).toList();
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;

    await _database.transaction(() async {
      for (final id in soldIds) {
        await (_database.update(_database.products)
              ..where((row) => row.id.equals(id) & row.storeId.equals(storeId)))
            .write(
              ProductsCompanion(
                isActive: const Value(false),
                updatedAt: Value(now),
              ),
            );
      }
      if (ids.isNotEmpty) {
        await (_database.delete(_database.productBarcodes)..where(
              (row) => row.storeId.equals(storeId) & row.productId.isIn(ids),
            ))
            .go();
      }
      if (unusedIds.isNotEmpty) {
        await (_database.delete(_database.stockBalances)..where(
              (row) =>
                  row.storeId.equals(storeId) & row.productId.isIn(unusedIds),
            ))
            .go();
        await (_database.delete(_database.stockMovements)..where(
              (row) =>
                  row.storeId.equals(storeId) & row.productId.isIn(unusedIds),
            ))
            .go();
        await (_database.delete(_database.auditLog)..where(
              (row) =>
                  row.storeId.equals(storeId) &
                  row.entityType.equals('product') &
                  row.entityId.isIn(unusedIds),
            ))
            .go();
        await (_database.delete(_database.products)..where(
              (row) => row.storeId.equals(storeId) & row.id.isIn(unusedIds),
            ))
            .go();
      }
      await (_database.delete(_database.auditLog)..where(
            (row) =>
                row.storeId.equals(storeId) &
                row.actionCode.equals('demo.catalog_seeded'),
          ))
          .go();
      await (_database.delete(_database.storeSettings)..where(
            (row) =>
                row.storeId.equals(storeId) &
                row.key.equals('demo.catalog.seeded'),
          ))
          .go();
      await _database
          .into(_database.storeSettings)
          .insertOnConflictUpdate(
            StoreSettingsCompanion.insert(
              storeId: storeId,
              key: 'demo.data.cleaned',
              valueJson: 'true',
              updatedAt: now,
            ),
          );
    });
  }
}
