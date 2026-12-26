import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:storeox/core/database/storeox_database.dart';
import 'package:storeox/features/products/data/product_repository.dart';
import 'package:storeox/features/products/data/product_transfer_service.dart';

Map<String, Object?> _row({
  String name = 'Tata Salt',
  String? sku = 'TS-500',
  String? barcode = '8901234567890',
  String unit = 'g',
  int? scale = 1,
  int pack = 500,
  int price = 2800,
  int? mrp = 3000,
  int? stock = 1200,
  int? gst = 500,
}) => <String, Object?>{
  'name': name,
  'sku': sku,
  'barcode': barcode,
  'unit': unit,
  'quantity_scale': scale,
  'pack_quantity_base_units': pack,
  'selling_price_paise': price,
  'mrp_paise': mrp,
  'gst_rate_bps': gst,
  'stock_base_units': stock,
};

String _file(List<Map<String, Object?>> products, {Object? format, Object? version}) =>
    jsonEncode({
      'format': format ?? productCatalogueFormat,
      'version': version ?? productCatalogueVersion,
      'exported_at_utc': '2026-12-26T10:15:00.000Z',
      'product_count': products.length,
      'products': products,
    });

ProductDraft _draft({
  String name = 'Tata Salt',
  String? sku = 'TS-500',
  String? barcode = '8901234567890',
  String unit = 'g',
  int scale = 1,
  int pack = 500,
}) => ProductDraft(
  name: name,
  sku: sku,
  barcode: barcode,
  unitCode: unit,
  quantityScale: scale,
  packQuantityBaseUnits: pack,
  sellingPricePaise: 2800,
  mrpPaise: 3000,
);

ProductCatalogEntry _entry(ProductDraft draft) => ProductCatalogEntry(
  Product(
    id: 'id-${draft.name}-${draft.packQuantityBaseUnits}',
    storeId: 'store',
    name: draft.name,
    normalizedName: draft.name.toLowerCase(),
    sku: draft.sku,
    unitCode: draft.unitCode,
    quantityScale: draft.quantityScale,
    packQuantityBaseUnits: draft.packQuantityBaseUnits,
    sellingPricePaise: draft.sellingPricePaise,
    mrpPaise: draft.mrpPaise,
    trackStock: true,
    isActive: true,
    createdAt: 0,
    updatedAt: 0,
  ),
  draft.barcode,
  0,
);

void main() {
  // Each test opens its own in-memory database, which is exactly what drift
  // warns about; here the executors are separate, so there is no race to warn
  // about and the warning only buries the test output.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('reading a catalogue file', () {
    test('a well-formed file decodes to drafts', () {
      final drafts = decodeProductCatalogue(_file([_row()]));
      expect(drafts, hasLength(1));
      final draft = drafts.single;
      expect(draft.name, 'Tata Salt');
      expect(draft.sku, 'TS-500');
      expect(draft.barcode, '8901234567890');
      expect(draft.unitCode, 'g');
      expect(draft.quantityScale, 1);
      // The number the shopkeeper typed, not a tenth of it.
      expect(draft.packQuantityBaseUnits, 500);
      expect(draft.sellingPricePaise, 2800);
      expect(draft.mrpPaise, 3000);
      expect(draft.gstRateBps, 500);
      expect(draft.initialStockBaseUnits, 1200);
      // Ids belong to the store that holds the product, not to the file.
      expect(draft.id, isNull);
    });

    test('optional fields may be left out', () {
      final drafts = decodeProductCatalogue(
        _file([
          <String, Object?>{
            'name': 'Loose Sugar',
            'unit': 'kg',
            'selling_price_paise': 5000,
          },
        ]),
      );
      final draft = drafts.single;
      expect(draft.sku, isNull);
      expect(draft.barcode, isNull);
      expect(draft.gstRateBps, isNull);
      expect(draft.initialStockBaseUnits, 0);
      // One whole unit when no pack size is given.
      expect(draft.packQuantityBaseUnits, 1000);
      // MRP falls back to the selling price, as it does elsewhere in StoreOX.
      expect(draft.mrpPaise, 5000);
    });

    test('a file that is not JSON is refused', () {
      expect(
        () => decodeProductCatalogue('not json at all'),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('not readable as JSON'),
          ),
        ),
      );
    });

    test('another kind of StoreOX file is refused', () {
      expect(
        () => decodeProductCatalogue(_file([_row()], format: 'storeox-backup')),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('not a StoreOX product catalogue'),
          ),
        ),
      );
    });

    test('a newer version is refused by name', () {
      expect(
        () => decodeProductCatalogue(_file([_row()], version: 2)),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('version 2'),
          ),
        ),
      );
    });

    test('a missing product list is refused', () {
      expect(
        () => decodeProductCatalogue(
          jsonEncode({
            'format': productCatalogueFormat,
            'version': productCatalogueVersion,
          }),
        ),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => decodeProductCatalogue(
          jsonEncode({
            'format': productCatalogueFormat,
            'version': productCatalogueVersion,
            'products': 'nope',
          }),
        ),
        throwsA(isA<FormatException>()),
      );
    });

    group('a bad row stops the whole file and names its position', () {
      void expectsRowError(Map<String, Object?> bad, Matcher message) {
        expect(
          () => decodeProductCatalogue(_file([_row(), _row(sku: 'B'), bad])),
          throwsA(
            isA<FormatException>()
                .having((error) => error.message, 'message', startsWith('Row 3:'))
                .having((error) => error.message, 'message', message),
          ),
        );
      }

      test('MRP below the selling price', () {
        expectsRowError(
          _row(sku: 'C', price: 3000, mrp: 2800),
          contains('MRP must be equal to or higher'),
        );
      });

      test('an unknown unit', () {
        expectsRowError(
          _row(sku: 'C', unit: 'dozen', scale: null),
          contains('not a unit StoreOX sells in'),
        );
      });

      test('a scale that disagrees with the unit', () {
        expectsRowError(
          _row(sku: 'C', unit: 'kg', scale: 1),
          contains('quantity_scale is 1'),
        );
      });

      test('a pack quantity of zero', () {
        expectsRowError(
          _row(sku: 'C', pack: 0),
          contains('Pack quantity must be greater than zero'),
        );
      });

      test('a missing name', () {
        expectsRowError(_row(sku: 'C', name: ''), contains('name is empty'));
      });

      test('a missing price', () {
        final bad = _row(sku: 'C')..remove('selling_price_paise');
        expectsRowError(bad, contains('selling_price_paise is missing'));
      });

      test('a price that is not a number', () {
        final bad = _row(sku: 'C');
        bad['selling_price_paise'] = '2800';
        expectsRowError(bad, contains('must be a whole number'));
      });

      test('negative stock', () {
        expectsRowError(
          _row(sku: 'C', stock: -5),
          contains('Stock quantity cannot be negative'),
        );
      });
    });
  });

  group('deciding what to import', () {
    test('everything is added when the catalogue is empty', () {
      final plan = planProductImport(
        filePath: 'a.json',
        rows: [_draft(), _draft(name: 'Sugar', sku: 'SG', barcode: '222')],
        existing: const [],
      );
      expect(plan.additions, hasLength(2));
      expect(plan.skipped, isEmpty);
      expect(plan.rowCount, 2);
      expect(plan.hasNothingToAdd, isFalse);
    });

    test('a matching SKU is skipped, whatever its case or padding', () {
      final plan = planProductImport(
        filePath: 'a.json',
        rows: [_draft(sku: '  ts-500  ', barcode: null, name: 'Other name')],
        existing: [_entry(_draft())],
      );
      expect(plan.additions, isEmpty);
      expect(plan.skipped.single.reason, ProductImportSkipReason.matchingSku);
      expect(plan.skipped.single.rowNumber, 1);
      expect(plan.hasNothingToAdd, isTrue);
    });

    test('a matching barcode is skipped', () {
      final plan = planProductImport(
        filePath: 'a.json',
        rows: [_draft(sku: null, name: 'Other name')],
        existing: [_entry(_draft())],
      );
      expect(
        plan.skipped.single.reason,
        ProductImportSkipReason.matchingBarcode,
      );
    });

    test('an unlabelled product is matched on name and pack size', () {
      final plan = planProductImport(
        filePath: 'a.json',
        rows: [_draft(sku: null, barcode: null)],
        existing: [_entry(_draft(sku: null, barcode: null))],
      );
      expect(
        plan.skipped.single.reason,
        ProductImportSkipReason.matchingNameAndPackSize,
      );
    });

    test('the same name in a different pack size is a different product', () {
      final plan = planProductImport(
        filePath: 'a.json',
        rows: [_draft(sku: null, barcode: null, pack: 1000)],
        existing: [_entry(_draft(sku: null, barcode: null, pack: 500))],
      );
      expect(plan.additions, hasLength(1));
      expect(plan.skipped, isEmpty);
    });

    test('a row repeated inside the file is only added once', () {
      final plan = planProductImport(
        filePath: 'a.json',
        rows: [_draft(), _draft(name: 'Written twice')],
        existing: const [],
      );
      expect(plan.additions, hasLength(1));
      expect(
        plan.skipped.single.reason,
        ProductImportSkipReason.repeatedInFile,
      );
      expect(plan.skipped.single.rowNumber, 2);
    });

    test('an inactive product still counts as already in the catalogue', () {
      // listProducts is called with includeInactive, so a deactivated product
      // must still block a re-import that would clash with its barcode.
      final plan = planProductImport(
        filePath: 'a.json',
        rows: [_draft()],
        existing: [_entry(_draft())],
      );
      expect(plan.additions, isEmpty);
    });
  });

  group('end to end, against a real database', () {
    late StoreOxDatabase source;
    late StoreOxDatabase destination;
    late Directory workspace;

    Future<String> seedStore(StoreOxDatabase database) async {
      const storeId = 'store-1';
      await database
          .into(database.stores)
          .insert(
            StoresCompanion.insert(
              id: storeId,
              name: 'Test Shop',
              createdAt: 0,
              updatedAt: 0,
            ),
          );
      return storeId;
    }

    setUp(() async {
      source = StoreOxDatabase.forTesting(NativeDatabase.memory());
      destination = StoreOxDatabase.forTesting(NativeDatabase.memory());
      workspace = await Directory.systemTemp.createTemp('storeox-transfer');
    });

    tearDown(() async {
      await source.close();
      await destination.close();
      await workspace.delete(recursive: true);
    });

    test('a catalogue survives the trip to another store', () async {
      final sourceStore = await seedStore(source);
      final sourceRepository = ProductRepository(source);
      await sourceRepository.save(
        sourceStore,
        _draft(),
        // 500 g, the quantity that used to lose its zeros.
      );
      await sourceRepository.save(
        sourceStore,
        _draft(name: 'Amul Milk', sku: 'AM-1L', barcode: '555', unit: 'litre',
            scale: 1000, pack: 1000),
      );

      final path = '${workspace.path}/catalogue.json';
      final exported = await ProductTransferService(
        source,
        sourceRepository,
      ).exportTo(storeId: sourceStore, path: path);
      expect(exported.productCount, 2);

      // The file carries base units, so the pack size is exact.
      final written = jsonDecode(await File(path).readAsString()) as Map<String, dynamic>;
      final salt = (written['products'] as List).firstWhere(
        (row) => (row as Map<String, dynamic>)['name'] == 'Tata Salt',
      ) as Map<String, dynamic>;
      expect(salt['pack_quantity_base_units'], 500);
      expect(salt.containsKey('id'), isFalse);
      expect(salt.containsKey('store_id'), isFalse);

      final destinationStore = await seedStore(destination);
      final destinationRepository = ProductRepository(destination);
      final transfer = ProductTransferService(
        destination,
        destinationRepository,
      );

      final plan = await transfer.prepare(
        storeId: destinationStore,
        path: path,
      );
      expect(plan.additions, hasLength(2));
      final result = await transfer.apply(
        storeId: destinationStore,
        plan: plan,
      );
      expect(result.importedCount, 2);
      expect(result.skippedCount, 0);

      final landed = await destinationRepository.listProducts(destinationStore);
      expect(landed, hasLength(2));
      final imported = landed.firstWhere(
        (item) => item.product.name == 'Tata Salt',
      );
      expect(imported.packQuantityBaseUnits, 500);
      expect(imported.packSizeLabel, '500 g');
      expect(imported.barcode, '8901234567890');
      // The source products were saved with no stock, so none came across.
      // Stock that is present is covered by its own test below.
      expect(imported.stockBaseUnits, 0);
    });

    test('importing the same file twice adds nothing the second time', () async {
      final storeId = await seedStore(source);
      final repository = ProductRepository(source);
      final transfer = ProductTransferService(source, repository);
      await File('${workspace.path}/catalogue.json').writeAsString(
        _file([_row(), _row(name: 'Sugar', sku: 'SG', barcode: '222')]),
      );
      final path = '${workspace.path}/catalogue.json';

      final first = await transfer.prepare(storeId: storeId, path: path);
      expect((await transfer.apply(storeId: storeId, plan: first)).importedCount, 2);

      final second = await transfer.prepare(storeId: storeId, path: path);
      expect(second.additions, isEmpty);
      expect(second.skipped, hasLength(2));
      final result = await transfer.apply(storeId: storeId, plan: second);
      expect(result.importedCount, 0);
      expect(result.skippedCount, 2);
      expect(await repository.listProducts(storeId), hasLength(2));
    });

    test('stock in the file becomes the opening balance of a new product', () async {
      final storeId = await seedStore(source);
      final repository = ProductRepository(source);
      final transfer = ProductTransferService(source, repository);
      final path = '${workspace.path}/catalogue.json';
      await File(path).writeAsString(_file([_row(stock: 1200)]));

      final plan = await transfer.prepare(storeId: storeId, path: path);
      await transfer.apply(storeId: storeId, plan: plan);

      final item = (await repository.listProducts(storeId)).single;
      expect(item.stockBaseUnits, 1200);
      final movements = await source.select(source.stockMovements).get();
      expect(movements.single.kind, 'opening_balance');
      expect(movements.single.quantityDelta, 1200);
    });

    test('a file with one bad row leaves the catalogue untouched', () async {
      final storeId = await seedStore(source);
      final repository = ProductRepository(source);
      final transfer = ProductTransferService(source, repository);
      final path = '${workspace.path}/catalogue.json';
      await File(path).writeAsString(
        _file([_row(), _row(sku: 'BAD', price: 3000, mrp: 2800)]),
      );

      await expectLater(
        transfer.prepare(storeId: storeId, path: path),
        throwsA(isA<FormatException>()),
      );
      expect(await repository.listProducts(storeId), isEmpty);
    });
  });
}
