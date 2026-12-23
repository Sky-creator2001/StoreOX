import 'dart:convert';

import 'package:uuid/uuid.dart';

import 'demo_data_cleanup.dart';
import 'storeox_database.dart';

class StoreBootstrap {
  StoreBootstrap(this._database);

  final StoreOxDatabase _database;
  static const _uuid = Uuid();

  Future<String> ensureInitialStore({String name = 'My Store'}) async {
    return _database.transaction(() async {
      final existing =
          await (_database.select(_database.stores)
                ..where((store) => store.isActive.equals(true))
                ..limit(1))
              .getSingleOrNull();
      if (existing != null) {
        await DemoDataCleanup(_database).removeLegacyDemoData(existing.id);
        return existing.id;
      }

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final storeId = _uuid.v4();
      await _database
          .into(_database.stores)
          .insert(
            StoresCompanion.insert(
              id: storeId,
              name: name,
              createdAt: now,
              updatedAt: now,
            ),
          );
      await _database.batch((batch) {
        batch.insertAll(_database.storeSettings, [
          StoreSettingsCompanion.insert(
            storeId: storeId,
            key: 'receipt.paper_width_mm',
            valueJson: jsonEncode(80),
            updatedAt: now,
          ),
          StoreSettingsCompanion.insert(
            storeId: storeId,
            key: 'receipt.footer_text',
            valueJson: jsonEncode('Thank you for shopping with us!'),
            updatedAt: now,
          ),
          StoreSettingsCompanion.insert(
            storeId: storeId,
            key: 'invoice.prefix',
            valueJson: jsonEncode('SO'),
            updatedAt: now,
          ),
        ]);
      });
      await DemoDataCleanup(_database).removeLegacyDemoData(storeId);
      return storeId;
    });
  }
}
