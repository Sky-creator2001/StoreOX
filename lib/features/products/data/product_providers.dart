import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/database_provider.dart';
import 'product_repository.dart';
import 'product_transfer_service.dart';

final productRepositoryProvider = Provider<ProductRepository>(
  (ref) => ProductRepository(ref.watch(storeOxDatabaseProvider)),
);

final productTransferServiceProvider = Provider<ProductTransferService>(
  (ref) => ProductTransferService(
    ref.watch(storeOxDatabaseProvider),
    ref.watch(productRepositoryProvider),
  ),
);

// Search providers are autoDispose: each search text gets its own live
// query, which is closed once no screen shows it any more.
final productCatalogProvider = StreamProvider.autoDispose
    .family<List<ProductCatalogEntry>, ({String storeId, String search})>((
      ref,
      request,
    ) {
      return ref
          .watch(productRepositoryProvider)
          .watchProducts(request.storeId, request.search);
    });

final allProductCatalogProvider = StreamProvider.autoDispose
    .family<List<ProductCatalogEntry>, ({String storeId, String search})>((
      ref,
      request,
    ) {
      return ref
          .watch(productRepositoryProvider)
          .watchProducts(
            request.storeId,
            request.search,
            includeInactive: true,
          );
    });
