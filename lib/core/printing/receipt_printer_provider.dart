import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/database_provider.dart';
import 'receipt_print_service.dart';
import 'label_print_service.dart';

final receiptPrintServiceProvider = Provider<ReceiptPrintService>(
  (ref) => ReceiptPrintService(ref.watch(storeOxDatabaseProvider)),
);

final labelPrintServiceProvider = Provider<LabelPrintService>(
  (ref) => LabelPrintService(),
);
