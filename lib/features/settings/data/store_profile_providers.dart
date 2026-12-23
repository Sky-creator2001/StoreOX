import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/database_provider.dart';
import 'store_profile_repository.dart';

final storeProfileRepositoryProvider = Provider<StoreProfileRepository>(
  (ref) => StoreProfileRepository(ref.watch(storeOxDatabaseProvider)),
);

final storeProfileProvider = FutureProvider.family<StoreProfile?, String>(
  (ref, storeId) => ref.watch(storeProfileRepositoryProvider).load(storeId),
);
