import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../../../app/widgets/app_screen_header.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/printing/receipt_printer_provider.dart';
import '../../analytics/data/store_analytics_providers.dart';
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
  Timer? _searchTimer;
  static final _money = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
  @override
  void dispose() {
    _searchTimer?.cancel();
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
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 360,
                child: TextField(
                  controller: _search,
                  onChanged: (value) {
                    // Search once typing pauses, not on every letter.
                    _searchTimer?.cancel();
                    _searchTimer = Timer(const Duration(milliseconds: 250), () {
                      if (mounted) setState(() => _term = value);
                    });
                  },
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: 'Search invoice number',
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: _term.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () {
                              _searchTimer?.cancel();
                              _search.clear();
                              setState(() => _term = '');
                            },
                            icon: const Icon(Icons.close),
                          ),
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: _exportBackup,
                icon: const Icon(Icons.download_outlined),
                label: const Text('Export backup'),
              ),
              OutlinedButton.icon(
                onPressed: () => _importBackup(storeId),
                icon: const Icon(Icons.upload_outlined),
                label: const Text('Import backup'),
              ),
              OutlinedButton.icon(
                onPressed: () => _archiveBills(storeId),
                icon: const Icon(Icons.archive_outlined),
                label: const Text('Archive bills'),
              ),
              OutlinedButton.icon(
                onPressed: () => _importArchivedBills(storeId),
                icon: const Icon(Icons.unarchive_outlined),
                label: const Text('Import archived bills'),
              ),
            ],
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
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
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
                                    PopupMenuButton<String>(
                                      tooltip: 'Bill actions',
                                      onSelected: (action) {
                                        if (action == 'export_delete') {
                                          _exportAndDeleteBill(
                                            storeId,
                                            item.sale.id,
                                            item.sale.invoiceNumber,
                                          );
                                        } else if (action == 'delete') {
                                          _confirmDeleteBill(
                                            storeId,
                                            item.sale.id,
                                            item.sale.invoiceNumber,
                                          );
                                        }
                                      },
                                      itemBuilder: (context) => const [
                                        PopupMenuItem(
                                          value: 'export_delete',
                                          child: Text('Export bill and delete'),
                                        ),
                                        PopupMenuItem(
                                          value: 'delete',
                                          child: Text('Delete bill'),
                                        ),
                                      ],
                                    ),
                                  ],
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

  Future<void> _exportBackup() async {
    final location = await getSaveLocation(
      suggestedName:
          'storeox-backup-${DateTime.now().toIso8601String().substring(0, 10)}.json',
      acceptedTypeGroups: const [
        XTypeGroup(label: 'StoreOX backup', extensions: ['json']),
      ],
    );
    if (location == null || !mounted) return;
    try {
      await ref.read(storeBackupServiceProvider).exportTo(location.path);
      _message('Backup exported successfully.');
    } catch (error) {
      _message('Could not export backup: $error');
    }
  }

  Future<void> _importBackup(String storeId) async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'StoreOX backup', extensions: ['json']),
      ],
    );
    if (file == null || !mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Replace local store data?'),
        content: const Text(
          'Importing this backup replaces all StoreOX data currently stored on this device. Export a backup of the current data first if you may need it later.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Replace data'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final count = await ref
          .read(storeBackupServiceProvider)
          .importFrom(file.path);
      ref.invalidate(storeOxDatabaseProvider);
      ref.invalidate(storeBootstrapProvider);
      if (mounted) _message('Backup imported. Restored $count bills.');
    } catch (error) {
      if (mounted) _message('Could not import backup: $error');
    }
  }

  Future<void> _archiveBills(String storeId) async {
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: DateTimeRange(
        start: DateTime(
          now.year,
          now.month,
          now.day,
        ).subtract(const Duration(days: 29)),
        end: DateTime(now.year, now.month, now.day),
      ),
      helpText: 'Choose bills to archive',
      saveText: 'Continue',
    );
    if (range == null || !mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Archive selected bills?'),
        content: Text(
          'Bills from ${DateFormat.yMMMd().format(range.start)} through ${DateFormat.yMMMd().format(range.end)} will be saved as a bill archive. They will be removed from this device only after the archive file is written and verified.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Choose folder'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final directory = await getDirectoryPath(
      confirmButtonText: 'Save archive here',
    );
    if (directory == null || !mounted) return;
    try {
      final result = await ref
          .read(salesArchiveServiceProvider)
          .archiveRange(
            storeId: storeId,
            startDate: range.start,
            endDate: range.end,
            directoryPath: directory,
          );
      if (result.billCount == 0) {
        _message('No completed bills were found in that date range.');
      } else {
        _refreshSalesData(storeId);
        _message('Archived ${result.billCount} bills to ${result.filePath}');
      }
    } catch (error) {
      if (mounted) _message('Could not archive bills: $error');
    }
  }

  Future<void> _importArchivedBills(String storeId) async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'StoreOX bill archive', extensions: ['json']),
      ],
    );
    if (file == null || !mounted) return;
    try {
      final result = await ref
          .read(salesArchiveServiceProvider)
          .importArchive(storeId: storeId, filePath: file.path);
      _refreshSalesData(storeId);
      _message(
        'Imported ${result.importedCount} bills; skipped ${result.skippedDuplicateCount} duplicate invoice numbers.',
      );
    } catch (error) {
      if (mounted) _message('Could not import bill archive: $error');
    }
  }

  void _refreshSalesData(String storeId) {
    ref.invalidate(salesListProvider((storeId: storeId, search: _term)));
    for (final days in [7, 30, 365]) {
      ref.invalidate(storeAnalyticsProvider((storeId: storeId, days: days)));
    }
  }

  Future<void> _confirmDeleteBill(
    String storeId,
    String saleId,
    String invoiceNumber,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this bill?'),
        content: Text(
          'Bill $invoiceNumber and its items and payment records will be permanently deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete bill'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(salesRepositoryProvider).deleteBill(storeId, saleId);
      ref.invalidate(salesListProvider((storeId: storeId, search: _term)));
      if (mounted) _message('Bill $invoiceNumber deleted.');
    } catch (error) {
      if (mounted) _message('Could not delete bill: $error');
    }
  }

  Future<void> _exportAndDeleteBill(
    String storeId,
    String saleId,
    String invoiceNumber,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Export and delete bill?'),
        content: Text(
          'Bill $invoiceNumber will be saved as a JSON file. The local bill and its items and payments will be deleted only after export succeeds.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.download_outlined),
            label: const Text('Export and delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final location = await getSaveLocation(
      suggestedName: 'StoreOX-$invoiceNumber.json',
      acceptedTypeGroups: const [
        XTypeGroup(label: 'StoreOX bill export', extensions: ['json']),
      ],
    );
    if (location == null || !mounted) return;
    try {
      await ref
          .read(storeBackupServiceProvider)
          .exportSaleTo(saleId, location.path);
      await ref.read(salesRepositoryProvider).deleteBill(storeId, saleId);
      ref.invalidate(salesListProvider((storeId: storeId, search: _term)));
      if (mounted) _message('Bill exported and removed from this device.');
    } catch (error) {
      if (mounted) _message('Export or delete failed: $error');
    }
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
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
