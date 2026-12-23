import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/database_provider.dart';
import 'store_analytics_repository.dart';

final storeAnalyticsRepositoryProvider = Provider<StoreAnalyticsRepository>(
  (ref) => StoreAnalyticsRepository(ref.watch(storeOxDatabaseProvider)),
);

final storeAnalyticsProvider =
    FutureProvider.family<StoreAnalyticsSnapshot, ({String storeId, int days})>(
      (ref, request) => ref
          .watch(storeAnalyticsRepositoryProvider)
          .load(request.storeId, days: request.days),
    );
