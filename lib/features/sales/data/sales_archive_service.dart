import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../../../core/database/storeox_database.dart';

class SalesArchiveResult {
  const SalesArchiveResult({required this.filePath, required this.billCount});

  final String filePath;
  final int billCount;
}

class SalesArchiveImportResult {
  const SalesArchiveImportResult({
    required this.importedCount,
    required this.skippedDuplicateCount,
  });

  final int importedCount;
  final int skippedDuplicateCount;
}

class SalesArchiveService {
  SalesArchiveService(this._database);

  final StoreOxDatabase _database;
  static const _format = 'storeox-bill-archive';
  static const _version = 1;

  Future<SalesArchiveResult> archiveRange({
    required String storeId,
    required DateTime startDate,
    required DateTime endDate,
    required String directoryPath,
  }) async {
    final start = DateTime(
      startDate.year,
      startDate.month,
      startDate.day,
    ).toUtc().millisecondsSinceEpoch;
    final endExclusive = DateTime(
      endDate.year,
      endDate.month,
      endDate.day + 1,
    ).toUtc().millisecondsSinceEpoch;
    final snapshot = await _database.transaction(() async {
      final sales =
          await (_database.select(_database.sales)
                ..where(
                  (row) =>
                      row.storeId.equals(storeId) &
                      row.status.equals('completed') &
                      row.createdAt.isBiggerOrEqualValue(start) &
                      row.createdAt.isSmallerThanValue(endExclusive),
                )
                ..orderBy([(row) => OrderingTerm.asc(row.createdAt)]))
              .get();
      final ids = sales.map((sale) => sale.id).toList(growable: false);
      if (ids.isEmpty) {
        return const <String, List<Map<String, Object?>>>{
          'sales': [],
          'sale_items': [],
          'sale_payments': [],
          'stock_movements': [],
          'audit_log': [],
        };
      }
      final items =
          await (_database.select(_database.saleItems)..where(
                (row) => row.storeId.equals(storeId) & row.saleId.isIn(ids),
              ))
              .get();
      final payments =
          await (_database.select(_database.salePayments)..where(
                (row) => row.storeId.equals(storeId) & row.saleId.isIn(ids),
              ))
              .get();
      final movements =
          await (_database.select(_database.stockMovements)..where(
                (row) =>
                    row.storeId.equals(storeId) &
                    row.sourceType.equals('sale') &
                    row.sourceId.isIn(ids),
              ))
              .get();
      final audits =
          await (_database.select(_database.auditLog)..where(
                (row) =>
                    row.storeId.equals(storeId) &
                    row.entityType.equals('sale') &
                    row.entityId.isIn(ids),
              ))
              .get();
      return {
        'sales': sales
            .map((row) => _toSqlRow(row.toJson()))
            .toList(growable: false),
        'sale_items': items
            .map((row) => _toSqlRow(row.toJson()))
            .toList(growable: false),
        'sale_payments': payments
            .map((row) => _toSqlRow(row.toJson()))
            .toList(growable: false),
        'stock_movements': movements
            .map((row) => _toSqlRow(row.toJson()))
            .toList(growable: false),
        'audit_log': audits
            .map((row) => _toSqlRow(row.toJson()))
            .toList(growable: false),
      };
    });
    final sales = snapshot['sales']!;
    if (sales.isEmpty) {
      return SalesArchiveResult(filePath: '', billCount: 0);
    }

    final fileName =
        'storeox-bills-${_dateKey(startDate)}-to-${_dateKey(endDate)}-${DateTime.now().millisecondsSinceEpoch}.json';
    final file = File(p.join(directoryPath, fileName));
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert({
        'format': _format,
        'version': _version,
        'store_id': storeId,
        'range_start': _dateKey(startDate),
        'range_end': _dateKey(endDate),
        'exported_at_utc': DateTime.now().toUtc().toIso8601String(),
        'tables': snapshot,
      }),
      flush: true,
    );
    final verified = jsonDecode(await file.readAsString());
    if (verified is! Map<String, dynamic> ||
        verified['format'] != _format ||
        (verified['tables'] as Map<String, dynamic>?)?['sales'] is! List ||
        ((verified['tables'] as Map<String, dynamic>)['sales'] as List)
                .length !=
            sales.length) {
      throw const FormatException('The archive file could not be verified.');
    }

    final saleIds = sales.map((sale) => sale['id'] as String).toList();
    await _database.transaction(() async {
      await (_database.delete(_database.saleItems)..where(
            (row) => row.storeId.equals(storeId) & row.saleId.isIn(saleIds),
          ))
          .go();
      await (_database.delete(_database.salePayments)..where(
            (row) => row.storeId.equals(storeId) & row.saleId.isIn(saleIds),
          ))
          .go();
      await (_database.delete(_database.stockMovements)..where(
            (row) =>
                row.storeId.equals(storeId) &
                row.sourceType.equals('sale') &
                row.sourceId.isIn(saleIds),
          ))
          .go();
      await (_database.delete(_database.auditLog)..where(
            (row) =>
                row.storeId.equals(storeId) &
                row.entityType.equals('sale') &
                row.entityId.isIn(saleIds),
          ))
          .go();
      await (_database.delete(
            _database.sales,
          )..where((row) => row.storeId.equals(storeId) & row.id.isIn(saleIds)))
          .go();
    });
    await _database.customStatement('VACUUM');
    return SalesArchiveResult(filePath: file.path, billCount: sales.length);
  }

  Future<SalesArchiveImportResult> importArchive({
    required String storeId,
    required String filePath,
  }) async {
    final decoded = jsonDecode(await File(filePath).readAsString());
    if (decoded is! Map<String, dynamic> ||
        decoded['format'] != _format ||
        decoded['version'] != _version ||
        decoded['store_id'] != storeId ||
        decoded['tables'] is! Map<String, dynamic>) {
      throw const FormatException(
        'This archive is invalid or belongs to a different store.',
      );
    }
    final tables = decoded['tables'] as Map<String, dynamic>;
    final tableNames = [
      'sales',
      'sale_items',
      'sale_payments',
      'stock_movements',
      'audit_log',
    ];
    for (final table in tableNames) {
      if (tables[table] is! List) {
        throw FormatException('The archive is missing $table data.');
      }
    }
    final sales = _rows(tables, 'sales');
    final items = _rows(tables, 'sale_items');
    final payments = _rows(tables, 'sale_payments');
    final movements = _rows(tables, 'stock_movements');
    final audits = _rows(tables, 'audit_log');
    final store = await (_database.select(
      _database.stores,
    )..where((row) => row.id.equals(storeId))).getSingleOrNull();
    if (store == null) throw StateError('The archive store is not available.');

    var importedCount = 0;
    var skippedCount = 0;
    await _database.transaction(() async {
      final knownInvoices =
          (await (_database.select(
                _database.sales,
              )..where((row) => row.storeId.equals(storeId))).get())
              .map((sale) => sale.invoiceNumber)
              .toSet();
      final acceptedIds = <String, String>{};
      final acceptedRows = <Map<String, Object?>>[];
      for (final sale in sales) {
        if (sale['store_id'] != storeId ||
            sale['id'] is! String ||
            sale['invoice_number'] is! String) {
          throw const FormatException('The archive contains an invalid bill.');
        }
        final invoice = sale['invoice_number'] as String;
        if (!knownInvoices.add(invoice)) {
          skippedCount++;
          continue;
        }
        final id = sale['id'] as String;
        acceptedIds[id] = id;
        acceptedRows.add(sale);
      }
      final selectedIds = acceptedIds.keys.toSet();
      for (final sale in acceptedRows) {
        await _insertRow('sales', sale);
      }
      for (final item in items.where(
        (row) =>
            row['store_id'] == storeId && selectedIds.contains(row['sale_id']),
      )) {
        await _insertRow('sale_items', item);
      }
      for (final payment in payments.where(
        (row) =>
            row['store_id'] == storeId && selectedIds.contains(row['sale_id']),
      )) {
        await _insertRow('sale_payments', payment);
      }
      for (final movement in movements.where(
        (row) =>
            row['store_id'] == storeId &&
            selectedIds.contains(row['source_id']) &&
            row['source_type'] == 'sale',
      )) {
        await _insertRow('stock_movements', movement);
      }
      for (final audit in audits.where(
        (row) =>
            row['store_id'] == storeId &&
            selectedIds.contains(row['entity_id']) &&
            row['entity_type'] == 'sale',
      )) {
        await _insertRow('audit_log', audit);
      }
      importedCount = acceptedRows.length;
    });
    return SalesArchiveImportResult(
      importedCount: importedCount,
      skippedDuplicateCount: skippedCount,
    );
  }

  Future<void> _insertRow(String table, Map<String, Object?> row) async {
    if (row.isEmpty ||
        row.keys.any((key) => !RegExp(r'^[a-z_]+$').hasMatch(key))) {
      throw FormatException('The archive contains an invalid $table row.');
    }
    final columns = row.keys.toList(growable: false);
    final names = columns.map((column) => '"$column"').join(', ');
    final placeholders = List.filled(columns.length, '?').join(', ');
    await _database.customStatement(
      'INSERT INTO "$table" ($names) VALUES ($placeholders)',
      columns.map((column) => row[column]).toList(growable: false),
    );
  }

  List<Map<String, Object?>> _rows(Map<String, dynamic> tables, String table) =>
      (tables[table] as List)
          .map((value) {
            if (value is! Map<String, dynamic>) {
              throw FormatException(
                'The archive contains invalid $table data.',
              );
            }
            return Map<String, Object?>.from(value);
          })
          .toList(growable: false);

  Map<String, Object?> _toSqlRow(Map<String, dynamic> json) => {
    for (final entry in json.entries)
      entry.key.replaceAllMapped(
        RegExp(r'[A-Z]'),
        (match) => '_${match.group(0)!.toLowerCase()}',
      ): entry.value,
  };

  String _dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}${date.month.toString().padLeft(2, '0')}${date.day.toString().padLeft(2, '0')}';
}
