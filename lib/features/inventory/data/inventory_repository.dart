import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/database_provider.dart';
import '../../../core/database/storeox_database.dart';

class InventoryRepository {
  InventoryRepository(this._db);
  final StoreOxDatabase _db;
  static const _uuid = Uuid();

  Future<void> adjust({
    required String storeId,
    required String productId,
    required int quantityBaseUnits,
    required bool add,
    required String reason,
  }) async {
    if (quantityBaseUnits <= 0) {
      throw ArgumentError('Quantity must be greater than zero.');
    }
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await _db.transaction(() async {
      final product =
          await (_db.select(_db.products)..where(
                (p) =>
                    p.id.equals(productId) &
                    p.storeId.equals(storeId) &
                    p.isActive.equals(true),
              ))
              .getSingleOrNull();
      if (product == null) throw StateError('Product is no longer available.');
      final current =
          await (_db.select(_db.stockBalances)..where(
                (b) =>
                    b.storeId.equals(storeId) & b.productId.equals(productId),
              ))
              .getSingleOrNull();
      final delta = add ? quantityBaseUnits : -quantityBaseUnits;
      final next = (current?.quantityBaseUnits ?? 0) + delta;
      if (next < 0) throw StateError('Stock cannot be reduced below zero.');
      await _db
          .into(_db.stockBalances)
          .insertOnConflictUpdate(
            StockBalancesCompanion.insert(
              storeId: storeId,
              productId: productId,
              quantityBaseUnits: Value(next),
              updatedAt: now,
            ),
          );
      await _db
          .into(_db.stockMovements)
          .insert(
            StockMovementsCompanion.insert(
              id: _uuid.v4(),
              storeId: storeId,
              productId: productId,
              kind: add ? 'stock_in' : 'stock_out',
              quantityDelta: delta,
              sourceType: 'manual_adjustment',
              reason: Value(
                reason.trim().isEmpty
                    ? (add ? 'Stock received' : 'Stock removed')
                    : reason.trim(),
              ),
              createdAt: now,
            ),
          );
      await _db
          .into(_db.auditLog)
          .insert(
            AuditLogCompanion.insert(
              id: _uuid.v4(),
              storeId: storeId,
              actionCode: 'inventory.adjusted',
              entityType: 'product',
              entityId: productId,
              beforeJson: Value(
                '{"quantity_base_units":${current?.quantityBaseUnits ?? 0}}',
              ),
              afterJson: Value('{"quantity_base_units":$next}'),
              reason: Value(
                reason.trim().isEmpty
                    ? 'Manual stock adjustment'
                    : reason.trim(),
              ),
              createdAt: now,
            ),
          );
    });
  }
}

final inventoryRepositoryProvider = Provider<InventoryRepository>(
  (ref) => InventoryRepository(ref.watch(storeOxDatabaseProvider)),
);
