import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/storeox_database.dart';
import '../../../core/format/product_units.dart';
import '../../../core/format/quantity_format.dart';

class ProductCatalogEntry {
  const ProductCatalogEntry(this.product, this.barcode, this.stockBaseUnits);

  final Product product;
  final String? barcode;
  final int stockBaseUnits;

  int get packQuantityBaseUnits =>
      product.packQuantityBaseUnits ?? product.quantityScale;
  int get mrpPaise =>
      product.mrpPaise > 0 ? product.mrpPaise : product.sellingPricePaise;

  String get packSizeLabel => formatQuantityWithUnit(
    packQuantityBaseUnits,
    product.quantityScale,
    product.unitCode,
  );

  String get displayName => '${product.name} — $packSizeLabel';
}

class ProductDraft {
  const ProductDraft({
    this.id,
    required this.name,
    this.sku,
    this.barcode,
    required this.unitCode,
    required this.quantityScale,
    required this.packQuantityBaseUnits,
    required this.sellingPricePaise,
    required this.mrpPaise,
    this.costPricePaise,
    this.gstRateBps,
    this.initialStockBaseUnits = 0,
  });

  final String? id;
  final String name;
  final String? sku;
  final String? barcode;
  final String unitCode;
  final int quantityScale;
  final int packQuantityBaseUnits;
  final int sellingPricePaise;
  final int mrpPaise;
  final int? costPricePaise;
  final int? gstRateBps;
  final int initialStockBaseUnits;

  /// Checks the values make a usable product, whether they were typed into
  /// the editor or read out of a catalogue file.
  ///
  /// Throws a [FormatException] whose message is meant to be shown to the
  /// shopkeeper as it is.
  void validate() {
    if (name.trim().isEmpty) {
      throw const FormatException('Enter a product name.');
    }
    if (scaleForUnit(unitCode) == null) {
      throw FormatException('"$unitCode" is not a unit StoreOX sells in.');
    }
    if (scaleForUnit(unitCode) != quantityScale) {
      throw FormatException(
        'A product sold in $unitCode must be counted in '
        '${scaleForUnit(unitCode)} base units, not $quantityScale.',
      );
    }
    if (packQuantityBaseUnits <= 0) {
      throw const FormatException('Pack quantity must be greater than zero.');
    }
    if (sellingPricePaise < 0 || mrpPaise < 0) {
      throw const FormatException('Prices cannot be negative.');
    }
    if (mrpPaise < sellingPricePaise) {
      throw const FormatException(
        'MRP must be equal to or higher than the selling price.',
      );
    }
    if (costPricePaise case final cost? when cost < 0) {
      throw const FormatException('Cost price cannot be negative.');
    }
    if (gstRateBps case final gst? when gst < 0 || gst > 10000) {
      throw const FormatException('GST rate must be between 0% and 100%.');
    }
    if (initialStockBaseUnits < 0) {
      throw const FormatException('Stock quantity cannot be negative.');
    }
  }
}

class ProductRepository {
  ProductRepository(this._database);

  final StoreOxDatabase _database;
  static const _uuid = Uuid();

  Stream<List<ProductCatalogEntry>> watchProducts(
    String storeId,
    String search, {
    bool includeInactive = false,
  }) => _catalogueQuery(
    storeId,
    search,
    includeInactive: includeInactive,
  ).watch().map(_entriesFromRows);

  /// The catalogue as it stands right now, for jobs that run once rather
  /// than watching, such as writing an export file.
  Future<List<ProductCatalogEntry>> listProducts(
    String storeId, {
    bool includeInactive = false,
  }) async => _entriesFromRows(
    await _catalogueQuery(
      storeId,
      '',
      includeInactive: includeInactive,
    ).get(),
  );

  JoinedSelectStatement<HasResultSet, dynamic> _catalogueQuery(
    String storeId,
    String search, {
    required bool includeInactive,
  }) {
    final statement =
        _database.select(_database.products).join([
          leftOuterJoin(
            _database.productBarcodes,
            _database.productBarcodes.productId.equalsExp(
                  _database.products.id,
                ) &
                _database.productBarcodes.storeId.equals(storeId),
          ),
          leftOuterJoin(
            _database.stockBalances,
            _database.stockBalances.productId.equalsExp(_database.products.id) &
                _database.stockBalances.storeId.equals(storeId),
          ),
        ])..where(
          _database.products.storeId.equals(storeId) &
              (includeInactive
                  ? const Constant(true)
                  : _database.products.isActive.equals(true)),
        );

    final term = search.trim();
    if (term.isNotEmpty) {
      final pattern = '%${term.replaceAll('%', r'\%').replaceAll('_', r'\_')}%';
      statement.where(
        _database.products.name.like(pattern) |
            _database.products.normalizedName.like(pattern) |
            _database.products.sku.like(pattern) |
            _database.productBarcodes.barcode.like(pattern),
      );
    }
    statement.orderBy([OrderingTerm.asc(_database.products.name)]);
    return statement;
  }

  /// One entry per product: the left joins repeat a product once per barcode.
  List<ProductCatalogEntry> _entriesFromRows(List<TypedResult> rows) {
    final byId = <String, ProductCatalogEntry>{};
    for (final row in rows) {
      final product = row.readTable(_database.products);
      byId[product.id] = ProductCatalogEntry(
        product,
        row.readTableOrNull(_database.productBarcodes)?.barcode,
        row.readTableOrNull(_database.stockBalances)?.quantityBaseUnits ?? 0,
      );
    }
    return byId.values.toList(growable: false);
  }

  /// Adds or updates a product. [reason] is recorded in the audit log, so an
  /// import can be told apart from an edit made by hand.
  Future<void> save(
    String storeId,
    ProductDraft draft, {
    String reason = 'Product catalogue edit',
  }) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await _database.transaction(() async {
      Product? previous;
      if (draft.id case final id?) {
        previous =
            await (_database.select(_database.products)..where(
                  (product) =>
                      product.id.equals(id) & product.storeId.equals(storeId),
                ))
                .getSingleOrNull();
        if (previous == null) throw StateError('Product no longer exists.');
      }

      final id = previous?.id ?? _uuid.v4();
      final companion = ProductsCompanion.insert(
        id: id,
        storeId: storeId,
        name: draft.name.trim(),
        normalizedName: draft.name.trim().toLowerCase(),
        sku: Value(_cleanOptional(draft.sku)),
        unitCode: Value(draft.unitCode),
        quantityScale: Value(draft.quantityScale),
        packQuantityBaseUnits: Value(draft.packQuantityBaseUnits),
        sellingPricePaise: draft.sellingPricePaise,
        mrpPaise: Value(draft.mrpPaise),
        costPricePaise: Value(draft.costPricePaise),
        gstRateBps: Value(draft.gstRateBps),
        trackStock: const Value(true),
        createdAt: previous?.createdAt ?? now,
        updatedAt: now,
      );
      if (previous == null) {
        await _database.into(_database.products).insert(companion);
      } else {
        await (_database.update(_database.products)..where(
              (product) =>
                  product.id.equals(id) & product.storeId.equals(storeId),
            ))
            .write(companion);
      }

      final barcode = _cleanOptional(draft.barcode);
      final oldBarcode =
          await (_database.select(_database.productBarcodes)..where(
                (item) =>
                    item.productId.equals(id) & item.storeId.equals(storeId),
              ))
              .get();
      if (oldBarcode.map((item) => item.barcode).join('|') != (barcode ?? '')) {
        await (_database.delete(_database.productBarcodes)..where(
              (item) =>
                  item.productId.equals(id) & item.storeId.equals(storeId),
            ))
            .go();
        if (barcode != null) {
          await _database
              .into(_database.productBarcodes)
              .insert(
                ProductBarcodesCompanion.insert(
                  id: _uuid.v4(),
                  storeId: storeId,
                  productId: id,
                  barcode: barcode,
                  isPrimary: const Value(true),
                ),
              );
        }
      }

      if (previous == null && draft.initialStockBaseUnits > 0) {
        await _database
            .into(_database.stockBalances)
            .insert(
              StockBalancesCompanion.insert(
                storeId: storeId,
                productId: id,
                quantityBaseUnits: Value(draft.initialStockBaseUnits),
                updatedAt: now,
              ),
            );
        await _database
            .into(_database.stockMovements)
            .insert(
              StockMovementsCompanion.insert(
                id: _uuid.v4(),
                storeId: storeId,
                productId: id,
                kind: 'opening_balance',
                quantityDelta: draft.initialStockBaseUnits,
                sourceType: 'product_creation',
                createdAt: now,
              ),
            );
      }

      final newSnapshot = <String, Object?>{
        'name': draft.name.trim(),
        'sku': _cleanOptional(draft.sku),
        'barcode': barcode,
        'unit': draft.unitCode,
        'selling_price_paise': draft.sellingPricePaise,
        'mrp_paise': draft.mrpPaise,
        'cost_price_paise': draft.costPricePaise,
        'gst_rate_bps': draft.gstRateBps,
      };
      await _database
          .into(_database.auditLog)
          .insert(
            AuditLogCompanion.insert(
              id: _uuid.v4(),
              storeId: storeId,
              actionCode: previous == null
                  ? 'product.created'
                  : 'product.updated',
              entityType: 'product',
              entityId: id,
              beforeJson: Value(
                previous == null
                    ? null
                    : jsonEncode({
                        'name': previous.name,
                        'sku': previous.sku,
                        'selling_price_paise': previous.sellingPricePaise,
                        'mrp_paise': previous.mrpPaise,
                        'cost_price_paise': previous.costPricePaise,
                        'gst_rate_bps': previous.gstRateBps,
                      }),
              ),
              afterJson: Value(jsonEncode(newSnapshot)),
              reason: Value(reason),
              createdAt: now,
            ),
          );
      if (previous != null &&
          (previous.sellingPricePaise != draft.sellingPricePaise ||
              previous.mrpPaise != draft.mrpPaise)) {
        await _database
            .into(_database.auditLog)
            .insert(
              AuditLogCompanion.insert(
                id: _uuid.v4(),
                storeId: storeId,
                actionCode: 'product.price_changed',
                entityType: 'product',
                entityId: id,
                beforeJson: Value(
                  jsonEncode({
                    'selling_price_paise': previous.sellingPricePaise,
                    'mrp_paise': previous.mrpPaise,
                  }),
                ),
                afterJson: Value(
                  jsonEncode({
                    'selling_price_paise': draft.sellingPricePaise,
                    'mrp_paise': draft.mrpPaise,
                  }),
                ),
                reason: const Value(
                  'Selling price updated in product catalogue',
                ),
                createdAt: now,
              ),
            );
      }
    });
  }

  Future<String> ensureBarcode(String storeId, ProductCatalogEntry item) async {
    final existing = item.barcode?.trim();
    if (existing != null && existing.isNotEmpty) return existing;
    return _database.transaction(() async {
      final current =
          await (_database.select(_database.productBarcodes)..where(
                (row) =>
                    row.storeId.equals(storeId) &
                    row.productId.equals(item.product.id),
              ))
              .getSingleOrNull();
      if (current != null) return current.barcode;
      String barcode;
      do {
        barcode =
            'SOX${_uuid.v4().replaceAll('-', '').substring(0, 12).toUpperCase()}';
      } while ((await (_database.select(_database.productBarcodes)..where(
                (row) =>
                    row.storeId.equals(storeId) & row.barcode.equals(barcode),
              ))
              .getSingleOrNull()) !=
          null);
      await _database
          .into(_database.productBarcodes)
          .insert(
            ProductBarcodesCompanion.insert(
              id: _uuid.v4(),
              storeId: storeId,
              productId: item.product.id,
              barcode: barcode,
              isPrimary: const Value(true),
            ),
          );
      return barcode;
    });
  }

  Future<void> deactivate(String storeId, Product product) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await _database.transaction(() async {
      await (_database.update(_database.products)..where(
            (row) => row.id.equals(product.id) & row.storeId.equals(storeId),
          ))
          .write(
            ProductsCompanion(
              isActive: const Value(false),
              updatedAt: Value(now),
            ),
          );
      await _database
          .into(_database.auditLog)
          .insert(
            AuditLogCompanion.insert(
              id: _uuid.v4(),
              storeId: storeId,
              actionCode: 'product.deactivated',
              entityType: 'product',
              entityId: product.id,
              beforeJson: Value(jsonEncode({'is_active': true})),
              afterJson: Value(jsonEncode({'is_active': false})),
              reason: const Value('Product deactivated in catalogue'),
              createdAt: now,
            ),
          );
    });
  }

  Future<void> reactivate(String storeId, Product product) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await _database.transaction(() async {
      await (_database.update(_database.products)..where(
            (row) => row.id.equals(product.id) & row.storeId.equals(storeId),
          ))
          .write(
            ProductsCompanion(
              isActive: const Value(true),
              updatedAt: Value(now),
            ),
          );
      await _database
          .into(_database.auditLog)
          .insert(
            AuditLogCompanion.insert(
              id: _uuid.v4(),
              storeId: storeId,
              actionCode: 'product.reactivated',
              entityType: 'product',
              entityId: product.id,
              beforeJson: Value(jsonEncode({'is_active': false})),
              afterJson: Value(jsonEncode({'is_active': true})),
              reason: const Value('Product reactivated in catalogue'),
              createdAt: now,
            ),
          );
    });
  }

  /// Returns true when history requires the product row to be retained.
  /// Retained products are removed from the active catalogue and their bill
  /// and inventory records remain available for reports and archived bills.
  Future<bool> deleteProduct(String storeId, Product product) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    return _database.transaction(() async {
      final saleReferences =
          await (_database.select(_database.saleItems)..where(
                (row) =>
                    row.storeId.equals(storeId) &
                    row.productId.equals(product.id),
              ))
              .get();
      final movements =
          await (_database.select(_database.stockMovements)..where(
                (row) =>
                    row.storeId.equals(storeId) &
                    row.productId.equals(product.id),
              ))
              .get();
      final hasHistory = saleReferences.isNotEmpty || movements.isNotEmpty;
      if (hasHistory) {
        await (_database.update(_database.products)..where(
              (row) => row.id.equals(product.id) & row.storeId.equals(storeId),
            ))
            .write(
              ProductsCompanion(
                isActive: const Value(false),
                updatedAt: Value(now),
              ),
            );
        await _database
            .into(_database.auditLog)
            .insert(
              AuditLogCompanion.insert(
                id: _uuid.v4(),
                storeId: storeId,
                actionCode: 'product.removed_with_history',
                entityType: 'product',
                entityId: product.id,
                beforeJson: Value(
                  jsonEncode({
                    'name': product.name,
                    'sku': product.sku,
                    'is_active': product.isActive,
                  }),
                ),
                afterJson: const Value(
                  '{"is_active":false,"history_preserved":true}',
                ),
                reason: const Value(
                  'Product removed from active catalogue; history preserved',
                ),
                createdAt: now,
              ),
            );
        return true;
      }
      await (_database.delete(_database.productBarcodes)..where(
            (row) =>
                row.storeId.equals(storeId) & row.productId.equals(product.id),
          ))
          .go();
      await (_database.delete(_database.stockBalances)..where(
            (row) =>
                row.storeId.equals(storeId) & row.productId.equals(product.id),
          ))
          .go();
      await (_database.delete(_database.products)..where(
            (row) => row.id.equals(product.id) & row.storeId.equals(storeId),
          ))
          .go();
      await _database
          .into(_database.auditLog)
          .insert(
            AuditLogCompanion.insert(
              id: _uuid.v4(),
              storeId: storeId,
              actionCode: 'product.deleted',
              entityType: 'product',
              entityId: product.id,
              beforeJson: Value(
                jsonEncode({
                  'name': product.name,
                  'sku': product.sku,
                  'is_active': product.isActive,
                }),
              ),
              reason: const Value('Product deleted from catalogue'),
              createdAt: now,
            ),
          );
      return false;
    });
  }

  static String? _cleanOptional(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }
}
