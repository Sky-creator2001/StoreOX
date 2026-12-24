import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'tables.dart';

part 'storeox_database.g.dart';

@DriftDatabase(
  tables: [
    Stores,
    StaffUsers,
    Roles,
    Permissions,
    StaffRoleAssignments,
    RolePermissions,
    Categories,
    Products,
    ProductBarcodes,
    StockBalances,
    StockMovements,
    Sales,
    SaleItems,
    SalePayments,
    AuditLog,
    StoreSettings,
  ],
)
class StoreOxDatabase extends _$StoreOxDatabase {
  StoreOxDatabase() : super(_openConnection());

  StoreOxDatabase.forTesting(super.connection);

  @override
  int get schemaVersion => 4;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) async {
      await migrator.createAll();
      await _createIndexes();
    },
    onUpgrade: (migrator, from, to) async {
      if (from < 2) {
        await migrator.addColumn(products, products.packQuantityBaseUnits);
        await migrator.addColumn(
          saleItems,
          saleItems.packQuantityBaseUnitsSnapshot,
        );
      }
      if (from < 3) {
        await migrator.addColumn(products, products.mrpPaise);
        await migrator.addColumn(saleItems, saleItems.mrpPaiseSnapshot);
        await customStatement(
          'UPDATE products SET mrp_paise = selling_price_paise WHERE mrp_paise = 0',
        );
        await customStatement(
          'UPDATE sale_items SET mrp_paise_snapshot = unit_price_paise WHERE mrp_paise_snapshot IS NULL',
        );
      }
      if (from < 4) await _createIndexes();
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
      await customStatement('PRAGMA journal_mode = WAL');
    },
  );
}

extension on StoreOxDatabase {
  /// Indexes for the lookups that grow with sales history: a bill's items and
  /// payments, a product's barcodes and stock movements, and bills by date.
  /// They only speed up reads; no query results change.
  Future<void> _createIndexes() async {
    const statements = [
      'CREATE INDEX IF NOT EXISTS idx_sale_items_sale ON sale_items (sale_id)',
      'CREATE INDEX IF NOT EXISTS idx_sale_payments_sale ON sale_payments (sale_id)',
      'CREATE INDEX IF NOT EXISTS idx_stock_movements_product ON stock_movements (product_id)',
      'CREATE INDEX IF NOT EXISTS idx_product_barcodes_product ON product_barcodes (product_id)',
      'CREATE INDEX IF NOT EXISTS idx_sales_store_created ON sales (store_id, created_at)',
    ];
    for (final statement in statements) {
      await customStatement(statement);
    }
  }
}

LazyDatabase _openConnection() => LazyDatabase(() async {
  final supportDirectory = await getApplicationSupportDirectory();
  final databaseDirectory = Directory(p.join(supportDirectory.path, 'StoreOX'));
  await databaseDirectory.create(recursive: true);
  final file = File(p.join(databaseDirectory.path, 'storeox.sqlite'));
  return NativeDatabase.createInBackground(file);
});
