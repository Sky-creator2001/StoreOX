import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../../../core/database/database_provider.dart';
import '../../../core/printing/receipt_printer_provider.dart';
import '../../../app/widgets/app_screen_header.dart';
import '../../analytics/data/store_analytics_providers.dart';
import '../../products/data/product_providers.dart';
import '../../products/data/product_repository.dart';
import '../../settings/data/store_profile_providers.dart';
import '../../settings/data/store_profile_repository.dart';
import '../data/checkout_providers.dart';
import '../domain/tax_calculator.dart';

class PosScreen extends ConsumerStatefulWidget {
  const PosScreen({super.key});

  @override
  ConsumerState<PosScreen> createState() => _PosScreenState();
}

/// Typing waits this long after the last key before searching, so a search
/// runs once per pause instead of once per letter.
const _searchDelay = Duration(milliseconds: 250);

class _PosScreenState extends ConsumerState<PosScreen> {
  Timer? _searchTimer;
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  final _money = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
  final _calculator = const TaxCalculator();
  String _search = '';
  String _scanStatus =
      'Scanner ready · Scan a barcode to add the product instantly';
  int _scanRequest = 0;
  bool _checkingOut = false;
  final Map<String, ProductCatalogEntry> _cartProducts = {};
  final Map<String, int> _quantities = {};

  @override
  void dispose() {
    _searchTimer?.cancel();
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final storeId = ref.watch(storeBootstrapProvider).asData?.value;
    if (storeId == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final catalog = ref.watch(
      productCatalogProvider((storeId: storeId, search: _search)),
    );
    final profile = ref.watch(storeProfileProvider(storeId));
    final storeProfile = profile.asData?.value;
    final gstEnabled = storeProfile?.gstMode == 'gst';
    final pricesIncludeGst = storeProfile?.taxPriceMode != 'exclusive';
    final calculations = <String, SaleLineCalculation>{};
    var totalPaise = 0;
    var subtotalPaise = 0;
    var taxPaise = 0;
    for (final entry in _cartProducts.entries) {
      final product = entry.value.product;
      final calculation = _calculator.calculateLine(
        sellingPricePaise: product.sellingPricePaise,
        quantityBaseUnits: _quantities[entry.key] ?? 0,
        quantityScale: product.packQuantityBaseUnits ?? product.quantityScale,
        gstRateBps: product.gstRateBps,
        gstEnabled: gstEnabled,
        priceIncludesGst: pricesIncludeGst,
      );
      calculations[entry.key] = calculation;
      totalPaise += calculation.totalPaise;
      subtotalPaise += calculation.subtotalPaise;
      taxPaise +=
          calculation.cgstPaise + calculation.sgstPaise + calculation.igstPaise;
    }

    final compactLayout = MediaQuery.sizeOf(context).width < 1080;

    return Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppScreenHeader(
            title: 'Point of sale',
            subtitle:
                'Scan an item or search the catalogue to add it to the bill.',
            icon: Icons.point_of_sale_outlined,
            trailing: gstEnabled
                ? const Chip(
                    avatar: Icon(Icons.receipt_outlined, size: 18),
                    label: Text('GST billing'),
                  )
                : null,
          ),
          const SizedBox(height: 20),
          Expanded(
            child: Flex(
              direction: compactLayout ? Axis.vertical : Axis.horizontal,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: compactLayout ? 5 : 6,
                  child: Card(
                    clipBehavior: Clip.antiAlias,
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Product catalogue',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _searchController,
                            focusNode: _searchFocus,
                            autofocus: true,
                            onChanged: (value) {
                              _searchTimer?.cancel();
                              _searchTimer = Timer(_searchDelay, () {
                                if (mounted) setState(() => _search = value);
                              });
                            },
                            onSubmitted: (value) => _scan(value, storeId),
                            decoration: const InputDecoration(
                              hintText: 'Scan barcode here or search products',
                              prefixIcon: Icon(Icons.qr_code_scanner),
                              border: OutlineInputBorder(),
                              filled: true,
                              fillColor: Color(0xFFF7F9FC),
                            ),
                          ),
                          const SizedBox(height: 9),
                          Row(
                            children: [
                              const Icon(
                                Icons.circle,
                                size: 9,
                                color: Color(0xFF15966A),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _scanStatus,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(color: Colors.black54),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Expanded(
                            child: catalog.when(
                              loading: () => const Center(
                                child: CircularProgressIndicator(),
                              ),
                              error: (error, _) => Center(
                                child: Text('Could not load catalogue: $error'),
                              ),
                              data: (items) => items.isEmpty
                                  ? Center(
                                      child: Text(
                                        _search.isEmpty
                                            ? 'Add products in the Products section first.'
                                            : 'No matching products.',
                                      ),
                                    )
                                  : ListView.separated(
                                      itemCount: items.length,
                                      separatorBuilder: (_, _) =>
                                          const Divider(height: 1),
                                      itemBuilder: (context, index) {
                                        final item = items[index];
                                        return ListTile(
                                          contentPadding: EdgeInsets.zero,
                                          title: Text(item.displayName),
                                          subtitle: Text(
                                            [
                                              if (item.barcode != null)
                                                item.barcode!,
                                              if (item.product.sku != null)
                                                'SKU ${item.product.sku}',
                                              item.product.unitCode,
                                            ].join(' · '),
                                          ),
                                          trailing: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                _money.format(
                                                  item
                                                          .product
                                                          .sellingPricePaise /
                                                      100,
                                                ),
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .titleSmall,
                                              ),
                                              const SizedBox(width: 8),
                                              const SizedBox(width: 12),
                                              IconButton.filledTonal(
                                                tooltip: 'Add to bill',
                                                onPressed: () => _add(item),
                                                icon: const Icon(Icons.add),
                                              ),
                                            ],
                                          ),
                                          onTap: () => _add(item),
                                        );
                                      },
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: compactLayout ? 0 : 18,
                  height: compactLayout ? 14 : 0,
                ),
                Expanded(
                  flex: compactLayout ? 6 : 5,
                  child: Card(
                    clipBehavior: Clip.antiAlias,
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEAF1FF),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Icon(
                                  Icons.shopping_bag_outlined,
                                  color: Color(0xFF3B82F6),
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Current bill',
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                              ),
                              if (_cartProducts.isNotEmpty)
                                TextButton.icon(
                                  onPressed: () => setState(() {
                                    _cartProducts.clear();
                                    _quantities.clear();
                                  }),
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    size: 17,
                                  ),
                                  label: const Text('Clear'),
                                ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF1F4F8),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  '${_quantities.values.fold<int>(0, (sum, value) => sum + value)} units',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const Divider(height: 24),
                          Expanded(
                            child: _cartProducts.isEmpty
                                ? Center(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 64,
                                          height: 64,
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFF1F5FB),
                                            borderRadius: BorderRadius.circular(
                                              20,
                                            ),
                                          ),
                                          child: const Icon(
                                            Icons.shopping_cart_outlined,
                                            color: Color(0xFF8190A5),
                                            size: 30,
                                          ),
                                        ),
                                        const SizedBox(height: 14),
                                        Text(
                                          'Your bill is empty',
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleMedium
                                              ?.copyWith(
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                        const SizedBox(height: 5),
                                        const Text(
                                          'Scan a barcode or add a product from the catalogue.',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            color: Colors.black54,
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                : ListView.separated(
                                    itemCount: _cartProducts.length,
                                    separatorBuilder: (_, _) =>
                                        const Divider(height: 1),
                                    itemBuilder: (context, index) {
                                      final id = _cartProducts.keys.elementAt(
                                        index,
                                      );
                                      final item = _cartProducts[id]!;
                                      final quantity = _quantities[id]!;
                                      final packs =
                                          quantity / item.packQuantityBaseUnits;
                                      final lineTotal =
                                          calculations[id]?.totalPaise ?? 0;
                                      return Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 8,
                                        ),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    item.displayName,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                  Text(
                                                    '${_money.format(item.product.sellingPricePaise / 100)} × ${_formatQuantity(packs)} pack${packs == 1 ? '' : 's'}',
                                                    style: Theme.of(context)
                                                        .textTheme
                                                        .bodySmall,
                                                  ),
                                                ],
                                              ),
                                            ),
                                            IconButton(
                                              tooltip: 'Decrease quantity',
                                              visualDensity:
                                                  VisualDensity.compact,
                                              onPressed: () => _decrease(id),
                                              icon: const Icon(
                                                Icons.remove_circle_outline,
                                              ),
                                            ),
                                            Text(
                                              _formatQuantity(packs),
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            IconButton(
                                              tooltip: 'Increase quantity',
                                              visualDensity:
                                                  VisualDensity.compact,
                                              onPressed: () => _add(item),
                                              icon: const Icon(
                                                Icons.add_circle_outline,
                                              ),
                                            ),
                                            SizedBox(
                                              width: 88,
                                              child: Text(
                                                _money.format(lineTotal / 100),
                                                textAlign: TextAlign.right,
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                          ),
                          const Divider(height: 24),
                          _SummaryRow(
                            label: 'Subtotal',
                            amount: subtotalPaise,
                            money: _money,
                          ),
                          if (gstEnabled) ...[
                            const SizedBox(height: 8),
                            _SummaryRow(
                              label: 'GST included',
                              amount: taxPaise,
                              money: _money,
                            ),
                          ],
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF1F5FF),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'TOTAL DUE',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                ),
                                Text(
                                  _money.format(totalPaise / 100),
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineSmall
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          SizedBox(
                            height: 48,
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: _cartProducts.isEmpty || _checkingOut
                                  ? null
                                  : () => _checkout(
                                      storeId,
                                      totalPaise,
                                      storeProfile,
                                    ),
                              icon: _checkingOut
                                  ? const SizedBox.square(
                                      dimension: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.print_outlined),
                              label: Text(
                                _checkingOut
                                    ? 'Saving and printing…'
                                    : 'Print bill',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _add(ProductCatalogEntry item) {
    setState(() {
      final id = item.product.id;
      _cartProducts[id] = item;
      _quantities[id] = (_quantities[id] ?? 0) + item.packQuantityBaseUnits;
    });
  }

  void _decrease(String id) {
    setState(() {
      final next =
          (_quantities[id] ?? 0) - _cartProducts[id]!.packQuantityBaseUnits;
      if (next <= 0) {
        _quantities.remove(id);
        _cartProducts.remove(id);
      } else {
        _quantities[id] = next;
      }
    });
  }

  Future<void> _scan(String raw, String storeId) async {
    final value = raw.trim();
    if (value.isEmpty) {
      _searchFocus.requestFocus();
      return;
    }

    // Clear immediately so a fast scanner can start the next item while this
    // local database lookup finishes.
    final request = ++_scanRequest;
    // A scan replaces any search still waiting for its delay.
    _searchTimer?.cancel();
    _searchController.clear();
    setState(() {
      _search = '';
      _scanStatus = 'Looking up barcode…';
    });
    _searchFocus.requestFocus();

    try {
      final match = await ref
          .read(checkoutRepositoryProvider)
          .findByBarcode(storeId, value);
      if (!mounted) return;
      if (match != null) {
        _add(match);
        setState(() => _scanStatus = 'Added ${match.displayName}');
      } else if (request == _scanRequest && _searchController.text.isEmpty) {
        _searchTimer?.cancel();
        _searchController.text = value;
        setState(() {
          _search = value;
          _scanStatus = 'No exact barcode found · Showing catalogue matches';
        });
        _searchController.selection = TextSelection.collapsed(
          offset: _searchController.text.length,
        );
        _searchFocus.requestFocus();
      }
    } catch (error) {
      if (mounted && request == _scanRequest) {
        setState(() => _scanStatus = 'Barcode lookup failed');
        _showMessage('Could not read barcode: $error');
      }
    }
  }

  Future<void> _checkout(
    String storeId,
    int totalPaise,
    StoreProfile? profile,
  ) async {
    Printer? printer;
    final printerUrl = profile?.printerUrl ?? '';
    if (printerUrl.isNotEmpty) {
      try {
        final printers = await ref
            .read(receiptPrintServiceProvider)
            .listPrinters();
        for (final candidate in printers) {
          if (candidate.url == printerUrl && candidate.isAvailable) {
            printer = candidate;
            break;
          }
        }
      } catch (_) {
        printer = null;
      }
    }

    if (!mounted) return;
    final tender = await showDialog<_TenderSelection>(
      context: context,
      builder: (_) => _TenderDialog(
        totalPaise: totalPaise,
        money: _money,
        canPrint: printer != null,
        autoPrint: profile?.autoPrint ?? false,
      ),
    );
    if (tender == null || !mounted) return;
    setState(() => _checkingOut = true);
    try {
      final result = await ref
          .read(checkoutRepositoryProvider)
          .completeSale(
            storeId: storeId,
            products: _cartProducts.values.toList(growable: false),
            quantitiesBaseUnits: Map.of(_quantities),
            paymentMethod: tender.method,
            cashTenderedPaise: tender.cashTenderedPaise,
            upiReference: tender.upiReference,
          );
      for (final days in [7, 30, 365]) {
        ref.invalidate(storeAnalyticsProvider((storeId: storeId, days: days)));
      }
      var printed = false;
      var printMessage = 'Sale saved without printing.';
      if (tender.printBill && printer != null) {
        try {
          printed = await ref
              .read(receiptPrintServiceProvider)
              .printSale(
                saleId: result.saleId,
                printer: printer,
                paperWidthMm: profile?.paperWidthMm ?? 80,
                copies: profile?.receiptCopies ?? 1,
                cashTenderedPaise: tender.cashTenderedPaise ?? 0,
                changePaise: result.changePaise,
              );
          printMessage = printed
              ? 'Bill sent to ${printer.name}.'
              : 'Sale saved, but the printer did not confirm the bill.';
        } catch (error) {
          printMessage = 'Sale saved, but printing failed: $error';
        }

        if (!printed && mounted) {
          final retry = await showDialog<bool>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              icon: const Icon(
                Icons.print_disabled_outlined,
                color: Color(0xFFB26A18),
              ),
              title: const Text('Sale saved, bill not printed'),
              content: Text(printMessage),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('Done'),
                ),
                FilledButton.icon(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry print'),
                ),
              ],
            ),
          );
          if (retry == true && mounted) {
            try {
              printed = await ref
                  .read(receiptPrintServiceProvider)
                  .printSale(
                    saleId: result.saleId,
                    printer: printer,
                    paperWidthMm: profile?.paperWidthMm ?? 80,
                    copies: profile?.receiptCopies ?? 1,
                    cashTenderedPaise: tender.cashTenderedPaise ?? 0,
                    changePaise: result.changePaise,
                  );
              printMessage = printed
                  ? 'Bill sent to ${printer.name}.'
                  : 'The printer did not confirm the retry.';
            } catch (error) {
              printMessage = 'Retry failed: $error';
            }
          }
        }
      } else if (tender.printBill) {
        printMessage = 'Sale saved, but the selected printer is not available. Check Printer Settings.';
      }

      if (!mounted) return;
      _searchTimer?.cancel();
      setState(() {
        _cartProducts.clear();
        _quantities.clear();
        _search = '';
        _searchController.clear();
      });
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          icon: Icon(
            printed ? Icons.check_circle_outline : Icons.receipt_long_outlined,
            color: printed
                ? Colors.green
                : Theme.of(context).colorScheme.primary,
            size: 40,
          ),
          title: const Text('Sale complete'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                result.invoiceNumber,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              Text(
                _money.format(result.totalPaise / 100),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(printMessage, textAlign: TextAlign.center),
              if (result.changePaise > 0) ...[
                const SizedBox(height: 8),
                Text('Change due: ${_money.format(result.changePaise / 100)}'),
              ],
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Done'),
            ),
          ],
        ),
      );
      _searchFocus.requestFocus();
    } catch (error) {
      if (mounted) _showMessage('Checkout could not be completed: $error');
    } finally {
      if (mounted) setState(() => _checkingOut = false);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  static String _formatQuantity(double value) => value
      .toStringAsFixed(value.truncateToDouble() == value ? 0 : 3)
      .replaceFirst(RegExp(r'\.?0+$'), '');
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.label,
    required this.amount,
    required this.money,
  });
  final String label;
  final int amount;
  final NumberFormat money;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(label)),
      Text(money.format(amount / 100)),
    ],
  );
}

class _TenderSelection {
  const _TenderSelection(
    this.method, {
    this.cashTenderedPaise,
    this.upiReference,
    this.printBill = false,
  });
  final String method;
  final int? cashTenderedPaise;
  final String? upiReference;
  final bool printBill;
}

class _TenderDialog extends StatefulWidget {
  const _TenderDialog({
    required this.totalPaise,
    required this.money,
    required this.canPrint,
    required this.autoPrint,
  });
  final int totalPaise;
  final NumberFormat money;
  final bool canPrint;
  final bool autoPrint;

  @override
  State<_TenderDialog> createState() => _TenderDialogState();
}

class _TenderDialogState extends State<_TenderDialog> {
  late final TextEditingController _cash;
  late final TextEditingController _upiReference;
  String _method = 'cash';
  String? _error;

  @override
  void initState() {
    super.initState();
    _cash = TextEditingController(text: _formatPaise(widget.totalPaise));
    _upiReference = TextEditingController();
  }

  @override
  void dispose() {
    _cash.dispose();
    _upiReference.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Payment and bill'),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Amount due', style: Theme.of(context).textTheme.bodyMedium),
          Text(
            widget.money.format(widget.totalPaise / 100),
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 20),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(
                value: 'cash',
                icon: Icon(Icons.payments_outlined),
                label: Text('Cash'),
              ),
              ButtonSegment(
                value: 'upi',
                icon: Icon(Icons.qr_code_2),
                label: Text('UPI'),
              ),
            ],
            selected: {_method},
            onSelectionChanged: (value) =>
                setState(() => _method = value.first),
          ),
          const SizedBox(height: 16),
          if (_method == 'cash')
            TextField(
              controller: _cash,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Cash received (₹)',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() => _error = null),
            )
          else
            TextField(
              controller: _upiReference,
              decoration: const InputDecoration(
                labelText: 'UPI transaction reference (optional)',
                border: OutlineInputBorder(),
              ),
            ),
          if (!widget.canPrint) ...[
            const SizedBox(height: 10),
            const Text(
              'No available printer is selected. You can complete this sale without printing, or choose a USB printer in Settings.',
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      TextButton(
        onPressed: () =>
            _submit(printBill: widget.canPrint && widget.autoPrint),
        child: Text(
          widget.autoPrint && widget.canPrint
              ? 'Complete and print'
              : 'Complete without printing',
        ),
      ),
      FilledButton.icon(
        onPressed: widget.canPrint ? () => _submit(printBill: true) : null,
        icon: const Icon(Icons.print_outlined),
        label: const Text('Print bill'),
      ),
    ],
  );

  void _submit({required bool printBill}) {
    if (_method == 'upi') {
      Navigator.pop(
        context,
        _TenderSelection(
          'upi',
          upiReference: _upiReference.text.trim(),
          printBill: printBill,
        ),
      );
      return;
    }
    final amount = _parsePaise(_cash.text);
    if (amount == null || amount < widget.totalPaise) {
      setState(
        () => _error = 'Enter cash received equal to or above the amount due.',
      );
      return;
    }
    Navigator.pop(
      context,
      _TenderSelection('cash', cashTenderedPaise: amount, printBill: printBill),
    );
  }

  static int? _parsePaise(String value) {
    final match = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(value.trim());
    if (match == null) return null;
    return int.parse(match.group(1)!) * 100 +
        int.parse((match.group(2) ?? '').padRight(2, '0'));
  }

  static String _formatPaise(int paise) =>
      '${paise ~/ 100}.${(paise % 100).toString().padLeft(2, '0')}';
}
