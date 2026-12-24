import 'package:drift/drift.dart';

class Stores extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get gstMode => text().withDefault(const Constant('non_gst'))();
  TextColumn get gstin => text().nullable()();
  TextColumn get currencyCode => text().withDefault(const Constant('INR'))();
  TextColumn get timezone =>
      text().withDefault(const Constant('Asia/Kolkata'))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class StaffUsers extends Table {
  TextColumn get id => text()();
  TextColumn get storeId => text().references(Stores, #id)();
  TextColumn get username => text()();
  TextColumn get normalizedUsername => text()();
  TextColumn get passwordHash => text()();
  TextColumn get passwordSalt => text()();
  TextColumn get displayName => text()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
    {storeId, normalizedUsername},
  ];
}

class Roles extends Table {
  TextColumn get id => text()();
  TextColumn get storeId => text().references(Stores, #id)();
  TextColumn get code => text()();
  TextColumn get name => text()();
  BoolColumn get isSystemRole => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class Permissions extends Table {
  TextColumn get code => text()();
  TextColumn get description => text()();

  @override
  Set<Column<Object>> get primaryKey => {code};
}

class StaffRoleAssignments extends Table {
  TextColumn get storeId => text().references(Stores, #id)();
  TextColumn get staffUserId => text().references(StaffUsers, #id)();
  TextColumn get roleId => text().references(Roles, #id)();

  @override
  Set<Column<Object>> get primaryKey => {staffUserId, roleId};
}

class RolePermissions extends Table {
  TextColumn get roleId => text().references(Roles, #id)();
  TextColumn get permissionCode => text().references(Permissions, #code)();

  @override
  Set<Column<Object>> get primaryKey => {roleId, permissionCode};
}

class Categories extends Table {
  TextColumn get id => text()();
  TextColumn get storeId => text().references(Stores, #id)();
  TextColumn get name => text()();
  TextColumn get parentId => text().nullable()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class Products extends Table {
  TextColumn get id => text()();
  TextColumn get storeId => text().references(Stores, #id)();
  TextColumn get categoryId => text().nullable().references(Categories, #id)();
  TextColumn get name => text()();
  TextColumn get normalizedName => text()();
  TextColumn get sku => text().nullable()();
  TextColumn get unitCode => text().withDefault(const Constant('piece'))();
  IntColumn get quantityScale => integer().withDefault(const Constant(1))();
  IntColumn get packQuantityBaseUnits => integer().nullable()();
  IntColumn get sellingPricePaise => integer()();
  IntColumn get mrpPaise => integer().withDefault(const Constant(0))();
  IntColumn get costPricePaise => integer().nullable()();
  IntColumn get gstRateBps => integer().nullable()();
  BoolColumn get trackStock => boolean().withDefault(const Constant(true))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class ProductBarcodes extends Table {
  TextColumn get id => text()();
  TextColumn get storeId => text().references(Stores, #id)();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get barcode => text()();
  BoolColumn get isPrimary => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
    {storeId, barcode},
  ];
}

class StockBalances extends Table {
  TextColumn get storeId => text().references(Stores, #id)();
  TextColumn get productId => text().references(Products, #id)();
  IntColumn get quantityBaseUnits => integer().withDefault(const Constant(0))();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {storeId, productId};
}

class StockMovements extends Table {
  TextColumn get id => text()();
  TextColumn get storeId => text().references(Stores, #id)();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get kind => text()();
  IntColumn get quantityDelta => integer()();
  IntColumn get unitCostPaise => integer().nullable()();
  TextColumn get sourceType => text()();
  TextColumn get sourceId => text().nullable()();
  TextColumn get staffUserId => text().nullable().references(StaffUsers, #id)();
  TextColumn get reason => text().nullable()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class Sales extends Table {
  TextColumn get id => text()();
  TextColumn get storeId => text().references(Stores, #id)();
  TextColumn get invoiceNumber => text()();
  TextColumn get status => text().withDefault(const Constant('completed'))();
  IntColumn get subtotalPaise => integer()();
  IntColumn get discountPaise => integer().withDefault(const Constant(0))();
  IntColumn get taxablePaise => integer().withDefault(const Constant(0))();
  IntColumn get cgstPaise => integer().withDefault(const Constant(0))();
  IntColumn get sgstPaise => integer().withDefault(const Constant(0))();
  IntColumn get igstPaise => integer().withDefault(const Constant(0))();
  IntColumn get roundingPaise => integer().withDefault(const Constant(0))();
  IntColumn get totalPaise => integer()();
  TextColumn get staffUserId => text().nullable().references(StaffUsers, #id)();
  TextColumn get shopSnapshotJson => text()();
  IntColumn get createdAt => integer()();
  IntColumn get finalizedAt => integer().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
    {storeId, invoiceNumber},
  ];
}

class SaleItems extends Table {
  TextColumn get id => text()();
  TextColumn get storeId => text().references(Stores, #id)();
  TextColumn get saleId => text().references(Sales, #id)();
  TextColumn get productId => text().nullable().references(Products, #id)();
  TextColumn get productNameSnapshot => text()();
  TextColumn get skuSnapshot => text().nullable()();
  TextColumn get unitCodeSnapshot => text()();
  IntColumn get packQuantityBaseUnitsSnapshot => integer().nullable()();
  IntColumn get quantityBaseUnits => integer()();
  IntColumn get unitPricePaise => integer()();
  IntColumn get mrpPaiseSnapshot => integer().nullable()();
  IntColumn get overridePricePaise => integer().nullable()();
  TextColumn get overrideReason => text().nullable()();
  IntColumn get discountPaise => integer().withDefault(const Constant(0))();
  IntColumn get gstRateBps => integer().nullable()();
  IntColumn get taxablePaise => integer()();
  IntColumn get cgstPaise => integer().withDefault(const Constant(0))();
  IntColumn get sgstPaise => integer().withDefault(const Constant(0))();
  IntColumn get igstPaise => integer().withDefault(const Constant(0))();
  IntColumn get lineTotalPaise => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class SalePayments extends Table {
  TextColumn get id => text()();
  TextColumn get storeId => text().references(Stores, #id)();
  TextColumn get saleId => text().references(Sales, #id)();
  TextColumn get method => text()();
  IntColumn get amountPaise => integer()();
  TextColumn get upiReference => text().nullable()();
  IntColumn get recordedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class AuditLog extends Table {
  TextColumn get id => text()();
  TextColumn get storeId => text().references(Stores, #id)();
  TextColumn get actorUserId => text().nullable().references(StaffUsers, #id)();
  TextColumn get actionCode => text()();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get beforeJson => text().nullable()();
  TextColumn get afterJson => text().nullable()();
  TextColumn get reason => text().nullable()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class StoreSettings extends Table {
  TextColumn get storeId => text().references(Stores, #id)();
  TextColumn get key => text()();
  TextColumn get valueJson => text()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {storeId, key};
}
