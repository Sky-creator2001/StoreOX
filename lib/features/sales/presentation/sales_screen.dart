import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../../../app/widgets/app_screen_header.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/printing/receipt_printer_provider.dart';
import '../../settings/data/store_profile_providers.dart';
import '../data/sales_repository.dart';

class SalesScreen extends ConsumerStatefulWidget {
  const SalesScreen({super.key});
  @override
  ConsumerState<SalesScreen> createState() => _SalesScreenState();
}

class _SalesScreenState extends ConsumerState<SalesScreen> {
  final _search = TextEditingController();
  String _term = '';
  static final _money = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final storeId = ref.watch(storeBootstrapProvider).asData?.value;
    if (storeId == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final rows = ref.watch(
      salesListProvider((storeId: storeId, search: _term)),
    );
    return Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AppScreenHeader(
            title: 'Sales',
            subtitle:
                'Completed bills and payment records stored on this device.',
            icon: Icons.receipt_long_outlined,
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: 420,
            child: TextField(
              controller: _search,
              onChanged: (value) => setState(() => _term = value),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: 'Search invoice number',
                border: const OutlineInputBorder(),
                isDense: true,
                suffixIcon: _term.isEmpty
                    ? null
                    : IconButton(
                        onPressed: () {
                          _search.clear();
                          setState(() => _term = '');
                        },
                        icon: const Icon(Icons.close),
                      ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: rows.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) =>
                  Center(child: Text('Could not load sales: $error')),
              data: (sales) {
                if (sales.isEmpty) {
                  return Center(
                    child: Text(
                      _term.isEmpty
                          ? 'Completed bills will appear here after checkout.'
                          : 'No invoices match “$_term”.',
                    ),
                  );
                }
                return Card(
                  child: SingleChildScrollView(
                    child: DataTable(
                      columns: const [
                        DataColumn(label: Text('Invoice')),
                        DataColumn(label: Text('Date and time')),
                        DataColumn(label: Text('Items')),
                        DataColumn(label: Text('Payment')),
                        DataColumn(label: Text('Total')),
                        DataColumn(label: Text('')),
                      ],
                      rows: [
                        for (final item in sales)
                          DataRow(
                            cells: [
                              DataCell(
                                Text(
                                  item.sale.invoiceNumber,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              DataCell(
                                Text(
                                  DateFormat('d MMM yyyy · h:mm a').format(
                                    DateTime.fromMillisecondsSinceEpoch(
                                      item.sale.createdAt,
                                    ).toLocal(),
                                  ),
                                ),
                              ),
                              DataCell(Text('${item.itemCount}')),
                              DataCell(
                                Text(
                                  item.paymentMethod.isEmpty
                                      ? '—'
                                      : item.paymentMethod.toUpperCase(),
                                ),
                              ),
                              DataCell(
                                Text(_money.format(item.sale.totalPaise / 100)),
                              ),
                              DataCell(
                                IconButton(
                                  tooltip: 'Print bill',
                                  icon: const Icon(Icons.print_outlined),
                                  onPressed: item.sale.status == 'completed'
                                      ? () => _print(
                                          context,
                                          storeId,
                                          item.sale.id,
                                        )
                                      : null,
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _print(
    BuildContext context,
    String storeId,
    String saleId,
  ) async {
    try {
      final profile = await ref
          .read(storeProfileRepositoryProvider)
          .load(storeId);
      if (profile == null || profile.printerUrl.isEmpty) {
        throw StateError('Choose a USB printer in Settings first.');
      }
      final printers = await ref
          .read(receiptPrintServiceProvider)
          .listPrinters();
      Printer? printer;
      for (final item in printers) {
        if (item.url == profile.printerUrl && item.isAvailable) printer = item;
      }
      if (printer == null) {
        throw StateError(
          'The saved printer is unavailable. Check the USB connection and printer settings.',
        );
      }
      final ok = await ref
          .read(receiptPrintServiceProvider)
          .printSale(
            saleId: saleId,
            printer: printer,
            paperWidthMm: profile.paperWidthMm,
            copies: profile.receiptCopies,
          );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              ok
                  ? 'Bill sent to ${printer.name}.'
                  : 'Printer did not accept the bill.',
            ),
          ),
        );
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Bad state: ', '')),
          ),
        );
      }
    }
  }
}
