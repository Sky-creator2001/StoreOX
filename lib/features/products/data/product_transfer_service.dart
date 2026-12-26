import 'dart:convert';
import 'dart:io';

import '../../../core/database/storeox_database.dart';
import '../../../core/format/product_units.dart';
import 'product_repository.dart';

const productCatalogueFormat = 'storeox-product-catalogue';
const productCatalogueVersion = 1;

class ProductExportResult {
  const ProductExportResult({required this.filePath, required this.productCount});

  final String filePath;
  final int productCount;
}

/// Why a row in the file was left out.
enum ProductImportSkipReason {
  matchingSku('a product with this SKU is already in the catalogue'),
  matchingBarcode('a product with this barcode is already in the catalogue'),
  matchingNameAndPackSize('this name and pack size are already in the catalogue'),
  repeatedInFile('the same product appears earlier in this file');

  const ProductImportSkipReason(this.description);

  final String description;
}

class ProductImportSkip {
  const ProductImportSkip({
    required this.rowNumber,
    required this.name,
    required this.reason,
  });

  final int rowNumber;
  final String name;
  final ProductImportSkipReason reason;
}

/// What an import would do, worked out before anything is written.
class ProductImportPlan {
  const ProductImportPlan({
    required this.filePath,
    required this.additions,
    required this.skipped,
  });

  final String filePath;
  final List<ProductDraft> additions;
  final List<ProductImportSkip> skipped;

  int get rowCount => additions.length + skipped.length;
  bool get hasNothingToAdd => additions.isEmpty;
}

class ProductImportResult {
  const ProductImportResult({
    required this.importedCount,
    required this.skippedCount,
  });

  final int importedCount;
  final int skippedCount;
}

/// Moves the product catalogue in and out of a file, so a shop can carry its
/// items to a second till without retyping them.
///
/// This is not a backup. StoreBackupService copies the whole database,
/// history and all, and restoring it replaces everything. A catalogue file
/// holds products only, and importing one adds to the catalogue it finds
/// rather than replacing it.
class ProductTransferService {
  ProductTransferService(this._database, this._repository);

  final StoreOxDatabase _database;
  final ProductRepository _repository;

  /// Writes every active product to [path].
  Future<ProductExportResult> exportTo({
    required String storeId,
    required String path,
  }) async {
    final items = await _repository.listProducts(storeId);
    final products = [
      for (final item in items)
        <String, Object?>{
          'name': item.product.name,
          'sku': item.product.sku,
          'barcode': item.barcode,
          'unit': item.product.unitCode,
          'quantity_scale': item.product.quantityScale,
          'pack_quantity_base_units': item.packQuantityBaseUnits,
          'selling_price_paise': item.product.sellingPricePaise,
          'mrp_paise': item.mrpPaise,
          'cost_price_paise': item.product.costPricePaise,
          'gst_rate_bps': item.product.gstRateBps,
          'stock_base_units': item.stockBaseUnits,
        },
    ];
    await File(path).writeAsString(
      const JsonEncoder.withIndent('  ').convert({
        'format': productCatalogueFormat,
        'version': productCatalogueVersion,
        'exported_at_utc': DateTime.now().toUtc().toIso8601String(),
        'product_count': products.length,
        'products': products,
      }),
      flush: true,
    );
    return ProductExportResult(filePath: path, productCount: products.length);
  }

  /// Reads [path] and works out which of its rows are new to this store.
  ///
  /// Nothing is written: hand the result to [apply] to carry it out.
  Future<ProductImportPlan> prepare({
    required String storeId,
    required String path,
  }) async {
    final rows = decodeProductCatalogue(await File(path).readAsString());
    final existing = await _repository.listProducts(
      storeId,
      includeInactive: true,
    );
    return planProductImport(filePath: path, rows: rows, existing: existing);
  }

  /// Adds the products [plan] found to be new, all in one transaction.
  Future<ProductImportResult> apply({
    required String storeId,
    required ProductImportPlan plan,
  }) async {
    await _database.transaction(() async {
      for (final draft in plan.additions) {
        await _repository.save(
          storeId,
          draft,
          reason: 'Imported from a product catalogue file',
        );
      }
    });
    return ProductImportResult(
      importedCount: plan.additions.length,
      skippedCount: plan.skipped.length,
    );
  }
}

/// Reads the products out of a catalogue file's text.
///
/// Throws a [FormatException], worded for the shopkeeper, when the file is
/// not a StoreOX catalogue or when any row cannot be used. A single bad row
/// stops the whole file: half a catalogue is worse than none, and the file
/// can be corrected and imported again.
List<ProductDraft> decodeProductCatalogue(String contents) {
  final Object? decoded;
  try {
    decoded = jsonDecode(contents);
  } on FormatException {
    throw const FormatException('This file is not readable as JSON.');
  }
  if (decoded is! Map<String, dynamic> ||
      decoded['format'] != productCatalogueFormat) {
    throw const FormatException(
      'This is not a StoreOX product catalogue file.',
    );
  }
  if (decoded['version'] != productCatalogueVersion) {
    throw FormatException(
      'This catalogue was written by a different version of StoreOX '
      '(version ${decoded['version']}).',
    );
  }
  final products = decoded['products'];
  if (products is! List) {
    throw const FormatException('This catalogue has no list of products.');
  }

  final drafts = <ProductDraft>[];
  for (var index = 0; index < products.length; index++) {
    final row = products[index];
    final rowNumber = index + 1;
    if (row is! Map<String, dynamic>) {
      throw FormatException('Row $rowNumber is not a product.');
    }
    try {
      drafts.add(_draftFromRow(row));
    } on FormatException catch (error) {
      throw FormatException('Row $rowNumber: ${error.message}');
    }
  }
  return drafts;
}

ProductDraft _draftFromRow(Map<String, dynamic> row) {
  final unit = _readText(row, 'unit', fallback: 'piece')!;
  final scale = scaleForUnit(unit);
  if (scale == null) {
    throw FormatException('"$unit" is not a unit StoreOX sells in.');
  }
  // The file carries the scale too; a disagreement means the file was edited
  // by hand and one of the two is wrong, so neither is trusted.
  final statedScale = _readInt(row, 'quantity_scale', required: false);
  if (statedScale != null && statedScale != scale) {
    throw FormatException(
      'quantity_scale is $statedScale, but $unit is counted in $scale.',
    );
  }
  final draft = ProductDraft(
    name: _readText(row, 'name')!,
    sku: _readText(row, 'sku', required: false),
    barcode: _readText(row, 'barcode', required: false),
    unitCode: unit,
    quantityScale: scale,
    packQuantityBaseUnits:
        _readInt(row, 'pack_quantity_base_units', required: false) ?? scale,
    sellingPricePaise: _readInt(row, 'selling_price_paise')!,
    mrpPaise: _readInt(row, 'mrp_paise', required: false) ??
        _readInt(row, 'selling_price_paise')!,
    costPricePaise: _readInt(row, 'cost_price_paise', required: false),
    gstRateBps: _readInt(row, 'gst_rate_bps', required: false),
    initialStockBaseUnits: _readInt(row, 'stock_base_units', required: false) ?? 0,
  );
  draft.validate();
  return draft;
}

String? _readText(
  Map<String, dynamic> row,
  String key, {
  bool required = true,
  String? fallback,
}) {
  final value = row[key];
  if (value == null) {
    if (fallback != null) return fallback;
    if (required) throw FormatException('$key is missing.');
    return null;
  }
  if (value is! String) throw FormatException('$key must be text.');
  final trimmed = value.trim();
  if (trimmed.isEmpty) {
    if (fallback != null) return fallback;
    if (required) throw FormatException('$key is empty.');
    return null;
  }
  return trimmed;
}

int? _readInt(Map<String, dynamic> row, String key, {bool required = true}) {
  final value = row[key];
  if (value == null) {
    if (required) throw FormatException('$key is missing.');
    return null;
  }
  if (value is int) return value;
  if (value is double && value == value.truncateToDouble()) {
    return value.toInt();
  }
  throw FormatException('$key must be a whole number.');
}

/// Sorts [rows] into the ones this store does not have yet and the ones it
/// already does.
///
/// A row counts as one the store already has when its SKU, its barcode, or
/// its name together with its pack size matches. The last rule is what makes
/// importing the same file twice harmless: SKU and barcode are both optional,
/// so without it every unlabelled product would be added again.
ProductImportPlan planProductImport({
  required String filePath,
  required List<ProductDraft> rows,
  required List<ProductCatalogEntry> existing,
}) {
  final knownSkus = <String>{};
  final knownBarcodes = <String>{};
  final knownNames = <String>{};
  for (final item in existing) {
    if (_skuKey(item.product.sku) case final key?) knownSkus.add(key);
    if (_barcodeKey(item.barcode) case final key?) knownBarcodes.add(key);
    knownNames.add(
      _nameKey(
        item.product.name,
        item.packQuantityBaseUnits,
        item.product.unitCode,
      ),
    );
  }

  final seenSkus = <String>{};
  final seenBarcodes = <String>{};
  final seenNames = <String>{};
  final additions = <ProductDraft>[];
  final skipped = <ProductImportSkip>[];

  for (var index = 0; index < rows.length; index++) {
    final draft = rows[index];
    final skuKey = _skuKey(draft.sku);
    final barcodeKey = _barcodeKey(draft.barcode);
    final nameKey = _nameKey(
      draft.name,
      draft.packQuantityBaseUnits,
      draft.unitCode,
    );

    ProductImportSkipReason? reason;
    if (skuKey != null && seenSkus.contains(skuKey)) {
      reason = ProductImportSkipReason.repeatedInFile;
    } else if (barcodeKey != null && seenBarcodes.contains(barcodeKey)) {
      reason = ProductImportSkipReason.repeatedInFile;
    } else if (seenNames.contains(nameKey)) {
      reason = ProductImportSkipReason.repeatedInFile;
    } else if (skuKey != null && knownSkus.contains(skuKey)) {
      reason = ProductImportSkipReason.matchingSku;
    } else if (barcodeKey != null && knownBarcodes.contains(barcodeKey)) {
      reason = ProductImportSkipReason.matchingBarcode;
    } else if (knownNames.contains(nameKey)) {
      reason = ProductImportSkipReason.matchingNameAndPackSize;
    }

    if (reason != null) {
      skipped.add(
        ProductImportSkip(
          rowNumber: index + 1,
          name: draft.name,
          reason: reason,
        ),
      );
      continue;
    }
    additions.add(draft);
    if (skuKey != null) seenSkus.add(skuKey);
    if (barcodeKey != null) seenBarcodes.add(barcodeKey);
    seenNames.add(nameKey);
  }

  return ProductImportPlan(
    filePath: filePath,
    additions: additions,
    skipped: skipped,
  );
}

String? _skuKey(String? sku) {
  final trimmed = sku?.trim().toLowerCase();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

String? _barcodeKey(String? barcode) {
  final trimmed = barcode?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

String _nameKey(String name, int packQuantityBaseUnits, String unitCode) =>
    '${name.trim().toLowerCase()}|$packQuantityBaseUnits|$unitCode';
