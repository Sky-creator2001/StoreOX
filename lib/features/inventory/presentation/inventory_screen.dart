import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/widgets/app_screen_header.dart';
import '../../../core/database/database_provider.dart';
import '../../products/data/product_providers.dart';
import '../../products/data/product_repository.dart';
import '../data/inventory_repository.dart';

class InventoryScreen extends ConsumerWidget {
  const InventoryScreen({super.key});
  static final _money = NumberFormat.currency(locale: 'en_IN', symbol: '₹');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final storeId = ref.watch(storeBootstrapProvider).asData?.value;
    if (storeId == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final products = ref.watch(
      productCatalogProvider((storeId: storeId, search: '')),
    );
    return Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AppScreenHeader(
            title: 'Inventory',
            subtitle: 'Review stock and record stock received or removed.',
            icon: Icons.warehouse_outlined,
          ),
          const SizedBox(height: 20),
          Expanded(
            child: products.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) =>
                  Center(child: Text('Could not load stock: $error')),
              data: (items) {
                if (items.isEmpty) {
                  return const Center(
                    child: Text('Add products to start tracking stock.'),
                  );
                }
                return Card(
                  child: SingleChildScrollView(
                    child: DataTable(
                      columns: const [
                        DataColumn(label: Text('Product')),
                        DataColumn(label: Text('SKU / barcode')),
                        DataColumn(label: Text('On hand')),
                        DataColumn(label: Text('Value')),
                        DataColumn(label: Text('')),
                      ],
                      rows: [
                        for (final item in items)
                          DataRow(
                            cells: [
                              DataCell(Text(item.product.name)),
                              DataCell(
                                Text(item.barcode ?? item.product.sku ?? '—'),
                              ),
                              DataCell(
                                Text('${_qty(item)} ${item.product.unitCode}'),
                              ),
                              DataCell(
                                Text(
                                  _money.format(
                                    item.stockBaseUnits *
                                        item.product.sellingPricePaise /
                                        item.product.quantityScale /
                                        100,
                                  ),
                                ),
                              ),
                              DataCell(
                                OutlinedButton.icon(
                                  onPressed: () =>
                                      _adjust(context, ref, storeId, item),
                                  icon: const Icon(Icons.tune, size: 16),
                                  label: const Text('Adjust'),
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

  String _qty(ProductCatalogEntry entry) =>
      (entry.stockBaseUnits / entry.product.quantityScale)
          .toStringAsFixed(entry.product.quantityScale == 1 ? 0 : 3)
          .replaceFirst(RegExp(r'\.?0+$'), '');

  Future<void> _adjust(
    BuildContext context,
    WidgetRef ref,
    String storeId,
    ProductCatalogEntry item,
  ) async {
    final qty = TextEditingController();
    final reason = TextEditingController();
    var add = true;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: Text('Adjust ${item.product.name}'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(
                      value: true,
                      label: Text('Stock in'),
                      icon: Icon(Icons.add),
                    ),
                    ButtonSegment(
                      value: false,
                      label: Text('Stock out'),
                      icon: Icon(Icons.remove),
                    ),
                  ],
                  selected: {add},
                  onSelectionChanged: (value) =>
                      setDialog(() => add = value.first),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: qty,
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Quantity (${item.product.unitCode})',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: reason,
                  decoration: const InputDecoration(
                    labelText: 'Reason (optional)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Save adjustment'),
            ),
          ],
        ),
      ),
    );
    if (accepted != true || !context.mounted) {
      qty.dispose();
      reason.dispose();
      return;
    }
    final amount = double.tryParse(qty.text.trim());
    if (amount == null || amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a quantity greater than zero.')),
      );
      qty.dispose();
      reason.dispose();
      return;
    }
    try {
      await ref
          .read(inventoryRepositoryProvider)
          .adjust(
            storeId: storeId,
            productId: item.product.id,
            quantityBaseUnits: (amount * item.product.quantityScale).round(),
            add: add,
            reason: reason.text,
          );
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Bad state: ', '')),
          ),
        );
      }
    } finally {
      qty.dispose();
      reason.dispose();
    }
  }
}
