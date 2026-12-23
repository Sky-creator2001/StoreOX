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
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) async => migrator.createAll(),
    onUpgrade: (migrator, from, to) async {
      if (from < 2) {
        await migrator.addColumn(products, products.packQuantityBaseUnits);
        await migrator.addColumn(
          saleItems,
          saleItems.packQuantityBaseUnitsSnapshot,
        );
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
      await customStatement('PRAGMA journal_mode = WAL');
    },
  );
}

LazyDatabase _openConnection() => LazyDatabase(() async {
  final supportDirectory = await getApplicationSupportDirectory();
  final databaseDirectory = Directory(p.join(supportDirectory.path, 'StoreOX'));
  await databaseDirectory.create(recursive: true);
  final file = File(p.join(databaseDirectory.path, 'storeox.sqlite'));
  return NativeDatabase.createInBackground(file);
});
