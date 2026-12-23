import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'store_bootstrap.dart';
import 'storeox_database.dart';

final storeOxDatabaseProvider = Provider<StoreOxDatabase>((ref) {
  final database = StoreOxDatabase();
  ref.onDispose(database.close);
  return database;
});

final storeBootstrapProvider = FutureProvider<String>((ref) async {
  final database = ref.watch(storeOxDatabaseProvider);
  return StoreBootstrap(database).ensureInitialStore();
});
