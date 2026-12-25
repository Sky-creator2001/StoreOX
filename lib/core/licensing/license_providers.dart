import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'license_service.dart';

final licenseServiceProvider = Provider<LicenseService>(
  (ref) => LicenseService(),
);

/// Activation state for this computer, read once at launch and re-read after
/// a product key is entered.
final licenseStatusProvider = FutureProvider<LicenseStatus>(
  (ref) => ref.watch(licenseServiceProvider).status(),
);
