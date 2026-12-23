import 'dart:convert';
import 'dart:io';

import 'storeox_database.dart';

class StoreBackupService {
  StoreBackupService(this._database);

  final StoreOxDatabase _database;

  static const _tableNames = [
    'stores',
    'staff_users',
    'roles',
    'permissions',
    'staff_role_assignments',
    'role_permissions',
    'categories',
    'products',
    'product_barcodes',
    'stock_balances',
    'stock_movements',
    'sales',
    'sale_items',
    'sale_payments',
    'audit_log',
    'store_settings',
  ];

  Future<String> exportTo(String path) async {
    final tables = await _database.transaction(() async {
      final snapshot = <String, List<Map<String, Object?>>>{};
      for (final table in _tableNames) {
        final rows = await _database
            .customSelect('SELECT * FROM "$table"')
            .get();
        snapshot[table] = rows.map((row) => row.data).toList(growable: false);
      }
      return snapshot;
    });
    final file = File(path);
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert({
        'format': 'storeox-backup',
        'version': 1,
        'exported_at_utc': DateTime.now().toUtc().toIso8601String(),
        'tables': tables,
      }),
      flush: true,
    );
    return path;
  }

  Future<String> exportSaleTo(String saleId, String path) async {
    final sale = await (_database.select(
      _database.sales,
    )..where((row) => row.id.equals(saleId))).getSingleOrNull();
    if (sale == null) throw StateError('The bill could not be found.');
    final items = await (_database.select(
      _database.saleItems,
    )..where((row) => row.saleId.equals(saleId))).get();
    final payments = await (_database.select(
      _database.salePayments,
    )..where((row) => row.saleId.equals(saleId))).get();
    await File(path).writeAsString(
      const JsonEncoder.withIndent('  ').convert({
        'format': 'storeox-sale-export',
        'version': 1,
        'exported_at_utc': DateTime.now().toUtc().toIso8601String(),
        'sale': sale.toJson(),
        'items': items.map((item) => item.toJson()).toList(),
        'payments': payments.map((payment) => payment.toJson()).toList(),
      }),
      flush: true,
    );
    return path;
  }

  Future<int> importFrom(String path) async {
    final decoded = jsonDecode(await File(path).readAsString());
    if (decoded is! Map<String, dynamic> ||
        decoded['format'] != 'storeox-backup' ||
        decoded['version'] != 1 ||
        decoded['tables'] is! Map<String, dynamic>) {
      throw const FormatException('This is not a supported StoreOX backup.');
    }
    final tables = decoded['tables'] as Map<String, dynamic>;
    for (final table in _tableNames) {
      if (tables[table] is! List) {
        throw FormatException('The backup is missing the $table table.');
      }
    }
    if ((tables['stores'] as List).isEmpty) {
      throw const FormatException('The backup does not contain a store.');
    }

    var importedSales = 0;
    await _database.transaction(() async {
      for (final table in _tableNames.reversed) {
        await _database.customStatement('DELETE FROM "$table"');
      }
      for (final table in _tableNames) {
        final rows = tables[table] as List;
        if (table == 'sales') importedSales = rows.length;
        for (final value in rows) {
          if (value is! Map<String, dynamic> || value.isEmpty) {
            throw FormatException('The backup contains an invalid $table row.');
          }
          final columns = value.keys.toList(growable: false);
          if (columns.any((column) => !RegExp(r'^[a-z_]+$').hasMatch(column))) {
            throw FormatException(
              'The backup contains an invalid $table column.',
            );
          }
          final placeholders = List.filled(columns.length, '?').join(', ');
          final names = columns.map((column) => '"$column"').join(', ');
          await _database.customStatement(
            'INSERT INTO "$table" ($names) VALUES ($placeholders)',
            columns.map((column) => value[column]).toList(growable: false),
          );
        }
      }
    });
    return importedSales;
  }
}
