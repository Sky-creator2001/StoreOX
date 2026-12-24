import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../../../app/widgets/app_screen_header.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/printing/label_print_service.dart';
import '../../../core/printing/receipt_printer_provider.dart';
import '../../products/data/product_providers.dart';
import '../../settings/data/store_profile_providers.dart';

class BarcodeGeneratorScreen extends ConsumerStatefulWidget {
  const BarcodeGeneratorScreen({
    super.key,
    this.initialProductId,
    this.initialSearch,
  });

  /// A product to select with one label, such as when opened from the
  /// product list to print that product's barcode.
  final String? initialProductId;

  /// Search text to show that product at the top of the list.
  final String? initialSearch;

  @override
  ConsumerState<BarcodeGeneratorScreen> createState() =>
      _BarcodeGeneratorScreenState();
}

class _BarcodeGeneratorScreenState
    extends ConsumerState<BarcodeGeneratorScreen> {
  final _search = TextEditingController();
  final _counts = <String, int>{};
  String _term = '';
  Timer? _searchTimer;
  bool _working = false;

  @override
  void initState() {
    super.initState();
    final productId = widget.initialProductId;
    if (productId != null && productId.isNotEmpty) {
      _counts[productId] = 1;
    }
    final search = widget.initialSearch?.trim() ?? '';
    if (search.isNotEmpty) {
      _search.text = search;
      _term = search;
    }
  }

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
    final products = ref.watch(
      productCatalogProvider((storeId: storeId, search: _term)),
    );
    final profile = ref.watch(storeProfileProvider(storeId));
    return Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppScreenHeader(
            title: 'Barcode Generator',
            subtitle: 'Create product labels for the TVS LP 46 Dlite thermal printer.',
            icon: Icons.qr_code_2_outlined,
            trailing: FilledButton.icon(
              onPressed: _working ? null : () => _prepareLabels(storeId),
              icon: _working
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.print_outlined),
              label: Text(_working ? 'Preparing…' : 'Preview and print'),
            ),
          ),
          const SizedBox(height: 12),
          profile.when(
            loading: () => const LinearProgressIndicator(),
            error: (error, _) =>
                _info('Could not load printer settings: $error'),
            data: (value) {
              if (value == null || value.labelPrinterUrl.isEmpty) {
                return _info(
                  'Choose the TVS label printer in Settings before printing.',
                );
              }
              final mediaWidth =
                  value.labelWidthMm * value.labelColumns +
                  value.labelGapMm * (value.labelColumns - 1);
              return _info(
                'Sticker: ${value.labelWidthMm} × ${value.labelHeightMm} mm · ${value.labelColumns} across · Media width $mediaWidth mm · Offset ${value.labelOffsetXmm} mm horizontally, ${value.labelOffsetYmm} mm vertically.',
              );
            },
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: 440,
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
                hintText: 'Search products by name, SKU, or barcode',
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
          const SizedBox(height: 12),
          Expanded(
            child: products.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) =>
                  Center(child: Text('Could not load products: $error')),
              data: (items) => items.isEmpty
                  ? const Center(child: Text('No products found.'))
                  : Card(
                      child: ListView.separated(
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final item = items[index];
                          final count = _counts[item.product.id] ?? 0;
                          return ListTile(
                            leading: Checkbox(
                              value: count > 0,
                              onChanged: (selected) => setState(() {
                                if (selected == true) {
                                  _counts[item.product.id] = 1;
                                } else {
                                  _counts.remove(item.product.id);
                                }
                              }),
                            ),
                            title: Text(item.displayName),
                            subtitle: Text(
                              item.barcode == null || item.barcode!.isEmpty
                                  ? 'Barcode will be created when you print'
                                  : 'Barcode: ${item.barcode}',
                            ),
                            trailing: count == 0
                                ? null
                                : SizedBox(
                                    width: 138,
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.end,
                                      children: [
                                        IconButton(
                                          tooltip: 'Fewer labels',
                                          onPressed: () => setState(() {
                                            if (count <= 1) {
                                              _counts.remove(item.product.id);
                                            } else {
                                              _counts[item.product.id] =
                                                  count - 1;
                                            }
                                          }),
                                          icon: const Icon(
                                            Icons.remove_circle_outline,
                                          ),
                                        ),
                                        Text('$count'),
                                        IconButton(
                                          tooltip: 'More labels',
                                          onPressed: () => setState(
                                            () => _counts[item.product.id] =
                                                count + 1,
                                          ),
                                          icon: const Icon(
                                            Icons.add_circle_outline,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                          );
                        },
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _info(String text) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(text),
  );

  Future<void> _prepareLabels(String storeId) async {
    if (_counts.isEmpty) {
      _message('Select at least one product and label count.');
      return;
    }
    setState(() => _working = true);
    try {
      final profile = await ref.read(storeProfileProvider(storeId).future);
      if (profile == null || profile.labelPrinterUrl.isEmpty) {
        throw StateError('Select the TVS label printer in Settings first.');
      }
      final printers = await Printing.listPrinters();
      Printer? printer;
      for (final candidate in printers) {
        if (candidate.url == profile.labelPrinterUrl && candidate.isAvailable) {
          printer = candidate;
          break;
        }
      }
      if (printer == null) {
        throw StateError(
          'The selected label printer is unavailable. Check the USB cable and refresh printer settings.',
        );
      }
      // A one-off read of the whole catalogue, straight from the repository:
      // the catalogue provider for an empty search may not be on screen.
      final allProducts = await ref
          .read(productRepositoryProvider)
          .watchProducts(storeId, '')
          .first;
      final selected = <BarcodeLabel>[];
      for (final item in allProducts.where(
        (item) => _counts.containsKey(item.product.id),
      )) {
        final barcode = await ref
            .read(productRepositoryProvider)
            .ensureBarcode(storeId, item);
        selected.add(
          BarcodeLabel(
            name: item.product.name,
            barcode: barcode,
            quantity: _counts[item.product.id]!,
          ),
        );
      }
      if (!mounted) return;
      ref.invalidate(productCatalogProvider((storeId: storeId, search: '')));
      await _showPreview(
        printer,
        selected,
        profile.labelWidthMm,
        profile.labelHeightMm,
        profile.labelColumns,
        profile.labelGapMm,
        profile.labelOffsetXmm,
        profile.labelOffsetYmm,
      );
    } catch (error) {
      if (mounted) _message('Could not prepare labels: $error');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _showPreview(
    Printer printer,
    List<BarcodeLabel> labels,
    int widthMm,
    int heightMm,
    int columns,
    int gapMm,
    int offsetXmm,
    int offsetYmm,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Preview barcode labels'),
        content: SizedBox(
          width: 760,
          height: 540,
          child: PdfPreview(
            build: (_) => ref
                .read(labelPrintServiceProvider)
                .buildPdf(
                  labels: labels,
                  widthMm: widthMm,
                  heightMm: heightMm,
                  columns: columns,
                  gapMm: gapMm,
                  offsetXmm: offsetXmm,
                  offsetYmm: offsetYmm,
                ),
            allowPrinting: false,
            allowSharing: false,
            canChangePageFormat: false,
            useActions: false,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.print_outlined),
            label: const Text('Print labels'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _working = true);
    try {
      final printed = await ref
          .read(labelPrintServiceProvider)
          .printLabels(
            printer: printer,
            labels: labels,
            widthMm: widthMm,
            heightMm: heightMm,
            columns: columns,
            gapMm: gapMm,
            offsetXmm: offsetXmm,
            offsetYmm: offsetYmm,
          );
      if (mounted) {
        _message(
          printed
              ? 'Sent ${labels.fold<int>(0, (sum, label) => sum + label.quantity)} labels to ${printer.name}.'
              : 'The label print did not complete.',
        );
      }
    } catch (error) {
      if (mounted) _message('Could not print labels: $error');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }
}
