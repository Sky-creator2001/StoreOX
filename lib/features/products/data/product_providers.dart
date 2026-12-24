import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/database_provider.dart';
import 'product_repository.dart';

final productRepositoryProvider = Provider<ProductRepository>(
  (ref) => ProductRepository(ref.watch(storeOxDatabaseProvider)),
);

final productCatalogProvider =
    StreamProvider.family<
      List<ProductCatalogEntry>,
      ({String storeId, String search})
    >((ref, request) {
      return ref
          .watch(productRepositoryProvider)
          .watchProducts(request.storeId, request.search);
    });

final allProductCatalogProvider =
    StreamProvider.family<
      List<ProductCatalogEntry>,
      ({String storeId, String search})
    >((ref, request) {
      return ref
          .watch(productRepositoryProvider)
          .watchProducts(
            request.storeId,
            request.search,
            includeInactive: true,
          );
    });
