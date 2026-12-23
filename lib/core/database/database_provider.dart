import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'store_bootstrap.dart';
import 'store_backup_service.dart';
import 'storeox_database.dart';
import '../../features/sales/data/sales_archive_service.dart';

final storeOxDatabaseProvider = Provider<StoreOxDatabase>((ref) {
  final database = StoreOxDatabase();
  ref.onDispose(database.close);
  return database;
});

final storeBackupServiceProvider = Provider<StoreBackupService>(
  (ref) => StoreBackupService(ref.watch(storeOxDatabaseProvider)),
);

final salesArchiveServiceProvider = Provider<SalesArchiveService>(
  (ref) => SalesArchiveService(ref.watch(storeOxDatabaseProvider)),
);

final storeBootstrapProvider = FutureProvider<String>((ref) async {
  final database = ref.watch(storeOxDatabaseProvider);
  return StoreBootstrap(database).ensureInitialStore();
});
