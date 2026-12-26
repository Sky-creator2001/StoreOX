import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/database_provider.dart';
import '../../../core/format/product_units.dart';
import '../../../core/format/quantity_format.dart';
import '../../../app/widgets/app_screen_header.dart';
import '../data/product_providers.dart';
import '../data/product_repository.dart';
import '../data/product_transfer_service.dart';
import 'product_import_dialog.dart';

class ProductsScreen extends ConsumerStatefulWidget {
  const ProductsScreen({super.key});

  @override
  ConsumerState<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends ConsumerState<ProductsScreen> {
  final _searchController = TextEditingController();
  String _search = '';
  Timer? _searchTimer;
  bool _showInactive = false;
  static final _money = NumberFormat.currency(locale: 'en_IN', symbol: '₹');

  @override
  void dispose() {
    _searchTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final storeId = ref.watch(storeBootstrapProvider).asData?.value;
    if (storeId == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final request = (storeId: storeId, search: _search);
    final products = _showInactive
        ? ref.watch(allProductCatalogProvider(request))
        : ref.watch(productCatalogProvider(request));

    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppScreenHeader(
            title: 'Products',
            subtitle: 'Manage items, barcodes, and selling prices.',
            icon: Icons.inventory_2_outlined,
            // Wrap, not Row: on a narrow window the buttons stack instead
            // of overflowing.
            trailing: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _importProducts(storeId),
                  icon: const Icon(Icons.file_upload_outlined),
                  label: const Text('Import'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _exportProducts(storeId),
                  icon: const Icon(Icons.file_download_outlined),
                  label: const Text('Export'),
                ),
                FilledButton.icon(
                  onPressed: () => _editProduct(storeId),
                  icon: const Icon(Icons.add),
                  label: const Text('Add product'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 440,
                child: TextField(
                  controller: _searchController,
                  onChanged: (value) {
                    // Search once typing pauses, not on every letter.
                    _searchTimer?.cancel();
                    _searchTimer = Timer(const Duration(milliseconds: 250), () {
                      if (mounted) setState(() => _search = value);
                    });
                  },
                  decoration: InputDecoration(
                    hintText: 'Search name, SKU, or barcode',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _search.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            onPressed: () {
                              _searchTimer?.cancel();
                              _searchController.clear();
                              setState(() => _search = '');
                            },
                            icon: const Icon(Icons.close),
                          ),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              FilterChip(
                label: const Text('Show inactive products'),
                selected: _showInactive,
                onSelected: (value) => setState(() => _showInactive = value),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: products.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) =>
                  _ErrorPanel(message: 'Could not load products: $error'),
              data: (items) => items.isEmpty
                  ? _EmptyProducts(
                      searching: _search.isNotEmpty,
                      onAdd: () => _editProduct(storeId),
                    )
                  : _ProductTable(
                      items: items,
                      money: _money,
                      onEdit: (item) => _editProduct(storeId, item),
                      onDeactivate: (item) => _deactivate(storeId, item),
                      onReactivate: (item) => _reactivate(storeId, item),
                      onDelete: (item) => _deleteProduct(storeId, item),
                      onPrintBarcode: _printBarcode,
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _editProduct(String storeId, [ProductCatalogEntry? item]) async {
    final draft = await showDialog<ProductDraft>(
      context: context,
      useRootNavigator: false,
      builder: (_) => ProductEditorDialog(item: item),
    );
    if (draft == null || !mounted) return;
    try {
      await ref.read(productRepositoryProvider).save(storeId, draft);
      if (mounted) {
        _showMessage(item == null ? 'Product added.' : 'Product updated.');
      }
    } catch (error) {
      if (mounted) _showMessage('Could not save product: $error');
    }
  }

  Future<void> _deactivate(String storeId, ProductCatalogEntry item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Deactivate product?'),
        content: Text(
          '${item.product.name} will stop appearing in product search and checkout.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Deactivate'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await ref
          .read(productRepositoryProvider)
          .deactivate(storeId, item.product);
      if (mounted) _showMessage('Product deactivated.');
    } catch (error) {
      if (mounted) _showMessage('Could not deactivate product: $error');
    }
  }

  Future<void> _reactivate(String storeId, ProductCatalogEntry item) async {
    try {
      await ref
          .read(productRepositoryProvider)
          .reactivate(storeId, item.product);
      if (mounted) _showMessage('Product reactivated.');
    } catch (error) {
      if (mounted) _showMessage('Could not reactivate product: $error');
    }
  }

  /// Opens the Barcode Generator with this product selected for one label.
  void _printBarcode(ProductCatalogEntry item) {
    final barcode = item.barcode;
    context.go(
      Uri(
        path: '/barcode-generator',
        queryParameters: {
          'product': item.product.id,
          // The barcode finds exactly this product; without one, its name.
          'q': barcode != null && barcode.isNotEmpty
              ? barcode
              : item.product.name,
        },
      ).toString(),
    );
  }

  Future<void> _deleteProduct(String storeId, ProductCatalogEntry item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete product?'),
        content: Text(
          '${item.product.name} will be removed from the active catalogue. Bill and inventory history will be preserved. Products without history will be permanently deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete product'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final historyPreserved = await ref
          .read(productRepositoryProvider)
          .deleteProduct(storeId, item.product);
      final request = (storeId: storeId, search: _search);
      ref.invalidate(productCatalogProvider(request));
      ref.invalidate(allProductCatalogProvider(request));
      if (mounted) {
        _showMessage(
          historyPreserved
              ? 'Product removed from active catalogue. Bill and inventory history were preserved.'
              : 'Product deleted.',
        );
      }
    } catch (error) {
      if (mounted) _showMessage('Could not delete product: $error');
    }
  }

  Future<void> _exportProducts(String storeId) async {
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final location = await getSaveLocation(
      suggestedName: 'storeox-products-$today.json',
      acceptedTypeGroups: const [
        XTypeGroup(label: 'StoreOX product catalogue', extensions: ['json']),
      ],
    );
    if (location == null || !mounted) return;
    try {
      final result = await ref
          .read(productTransferServiceProvider)
          .exportTo(storeId: storeId, path: location.path);
      if (!mounted) return;
      _showMessage(
        result.productCount == 0
            ? 'There are no products to export.'
            : 'Exported ${result.productCount} '
                  '${result.productCount == 1 ? 'product' : 'products'}.',
      );
    } catch (error) {
      if (mounted) _showMessage('Could not export products: $error');
    }
  }

  Future<void> _importProducts(String storeId) async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'StoreOX product catalogue', extensions: ['json']),
      ],
    );
    if (file == null || !mounted) return;

    final ProductImportPlan plan;
    try {
      plan = await ref
          .read(productTransferServiceProvider)
          .prepare(storeId: storeId, path: file.path);
    } on FormatException catch (error) {
      // Worded for the shopkeeper by the transfer service.
      if (mounted) _showMessage(error.message);
      return;
    } catch (error) {
      if (mounted) _showMessage('Could not read that file: $error');
      return;
    }
    if (!mounted) return;

    if (plan.rowCount == 0) {
      _showMessage('That file holds no products.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (_) => ProductImportDialog(plan: plan),
    );
    if (confirmed != true || !mounted) return;

    try {
      final result = await ref
          .read(productTransferServiceProvider)
          .apply(storeId: storeId, plan: plan);
      if (!mounted) return;
      final added = result.importedCount == 1
          ? 'Added 1 product'
          : 'Added ${result.importedCount} products';
      _showMessage(
        result.skippedCount == 0
            ? '$added.'
            : '$added. ${result.skippedCount} already in the catalogue were '
                  'left unchanged.',
      );
    } catch (error) {
      if (mounted) _showMessage('Could not import products: $error');
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

class _ProductTable extends StatelessWidget {
  const _ProductTable({
    required this.items,
    required this.money,
    required this.onEdit,
    required this.onDeactivate,
    required this.onReactivate,
    required this.onDelete,
    required this.onPrintBarcode,
  });

  final List<ProductCatalogEntry> items;
  final NumberFormat money;
  final ValueChanged<ProductCatalogEntry> onEdit;
  final ValueChanged<ProductCatalogEntry> onDeactivate;
  final ValueChanged<ProductCatalogEntry> onReactivate;
  final ValueChanged<ProductCatalogEntry> onDelete;
  final ValueChanged<ProductCatalogEntry> onPrintBarcode;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: SingleChildScrollView(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columns: const [
            DataColumn(label: Text('PRODUCT')),
            DataColumn(label: Text('BARCODE / SKU')),
            DataColumn(label: Text('UNIT')),
            DataColumn(label: Text('PACK SIZE')),
            DataColumn(label: Text('IN STOCK'), numeric: true),
            DataColumn(label: Text('SELLING PRICE'), numeric: true),
            DataColumn(label: Text('MRP'), numeric: true),
            DataColumn(label: Text('STATUS')),
            DataColumn(label: Text('GST'), numeric: true),
            DataColumn(label: Text('')),
          ],
          rows: [
            for (final item in items)
              DataRow(
                cells: [
                  DataCell(
                    SizedBox(
                      width: 220,
                      child: Hero(
                        tag: 'storeox.product.${item.product.id}',
                        child: Material(
                          color: Colors.transparent,
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  item.displayName,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  DataCell(Text(item.barcode ?? item.product.sku ?? '—')),
                  DataCell(Text(item.product.unitCode)),
                  DataCell(Text(item.packSizeLabel)),
                  DataCell(
                    Text(
                      _formatQuantity(
                        item.stockBaseUnits,
                        item.product.quantityScale,
                      ),
                    ),
                  ),
                  DataCell(
                    Text(money.format(item.product.sellingPricePaise / 100)),
                  ),
                  DataCell(Text(money.format(item.mrpPaise / 100))),
                  DataCell(Text(item.product.isActive ? 'Active' : 'Inactive')),
                  DataCell(
                    Text(
                      item.product.gstRateBps == null
                          ? '—'
                          : '${_formatRate(item.product.gstRateBps!)}%',
                    ),
                  ),
                  DataCell(
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Edit product',
                          onPressed: () => onEdit(item),
                          icon: const Icon(Icons.edit_outlined),
                        ),
                        // Only active products are listed for label printing.
                        if (item.product.isActive)
                          IconButton(
                            tooltip: 'Print barcode label',
                            onPressed: () => onPrintBarcode(item),
                            icon: const Icon(Icons.qr_code_2_outlined),
                          ),
                        if (item.product.isActive)
                          IconButton(
                            tooltip: 'Deactivate product',
                            onPressed: () => onDeactivate(item),
                            icon: const Icon(Icons.archive_outlined),
                          )
                        else
                          IconButton(
                            tooltip: 'Activate product',
                            onPressed: () => onReactivate(item),
                            icon: const Icon(Icons.unarchive_outlined),
                          ),
                        IconButton(
                          tooltip: 'Delete product',
                          onPressed: () => onDelete(item),
                          icon: const Icon(Icons.delete_outline),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    ),
  );

  static String _formatQuantity(int baseUnits, int scale) =>
      formatQuantity(baseUnits, scale);

  static String _formatRate(int bps) =>
      (bps / 100).toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
}

class _EmptyProducts extends StatelessWidget {
  const _EmptyProducts({required this.searching, required this.onAdd});
  final bool searching;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          searching ? Icons.search_off : Icons.inventory_2_outlined,
          size: 48,
          color: Colors.grey,
        ),
        const SizedBox(height: 12),
        Text(
          searching ? 'No matching products' : 'Your catalogue is empty',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        Text(
          searching
              ? 'Try another name, SKU, or barcode.'
              : 'Add your first product to start building the catalogue.',
        ),
        if (!searching) ...[
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: onAdd,
            icon: const Icon(Icons.add),
            label: const Text('Add product'),
          ),
        ],
      ],
    ),
  );
}

class _ErrorPanel extends StatelessWidget {
  const _ErrorPanel({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) =>
      Center(child: Text(message, textAlign: TextAlign.center));
}

class _EditorSection extends StatelessWidget {
  const _EditorSection({
    required this.icon,
    required this.title,
    required this.helper,
    required this.child,
  });
  final IconData icon;
  final String title;
  final String helper;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: const Color(0xFFE6EAF0)),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                icon,
                size: 17,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Text(
          helper,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Colors.black54),
        ),
        const SizedBox(height: 15),
        child,
      ],
    ),
  );
}

class ProductEditorDialog extends StatefulWidget {
  const ProductEditorDialog({super.key, this.item});
  final ProductCatalogEntry? item;

  @override
  State<ProductEditorDialog> createState() => _ProductEditorDialogState();
}

class _ProductEditorDialogState extends State<ProductEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _sku;
  late final TextEditingController _barcode;
  late final TextEditingController _price;
  late final TextEditingController _mrp;
  late final TextEditingController _gst;
  late final TextEditingController _stock;
  late final TextEditingController _packQuantity;
  String _unit = 'piece';
  String? _formError;

  @override
  void initState() {
    super.initState();
    final product = widget.item?.product;
    _name = TextEditingController(text: product?.name ?? '');
    _sku = TextEditingController(text: product?.sku ?? '');
    _barcode = TextEditingController(text: widget.item?.barcode ?? '');
    _price = TextEditingController(
      text: product == null ? '' : _formatPaise(product.sellingPricePaise),
    );
    _mrp = TextEditingController(
      text: product == null
          ? ''
          : _formatPaise(
              product.mrpPaise > 0
                  ? product.mrpPaise
                  : product.sellingPricePaise,
            ),
    );
    _gst = TextEditingController(
      text: product?.gstRateBps == null
          ? ''
          : (product!.gstRateBps! / 100).toString(),
    );
    _stock = TextEditingController();
    _unit = product?.unitCode ?? 'piece';
    final quantityScale = product?.quantityScale ?? 1;
    final packQuantity = product?.packQuantityBaseUnits ?? quantityScale;
    _packQuantity = TextEditingController(
      text: formatQuantity(packQuantity, quantityScale),
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _sku.dispose();
    _barcode.dispose();
    _price.dispose();
    _mrp.dispose();
    _gst.dispose();
    _stock.dispose();
    _packQuantity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.all(24),
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: 700,
        maxHeight: MediaQuery.sizeOf(context).height * .88,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 22, 18, 18),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    widget.item == null
                        ? Icons.add_box_outlined
                        : Icons.edit_outlined,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.item == null ? 'Add a product' : 'Edit product',
                        style: Theme.of(context).textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        widget.item == null
                            ? 'Add the details you need for checkout and stock.'
                            : 'Update the catalogue details for this item.',
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: Colors.black54),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
                children: [
                  _EditorSection(
                    icon: Icons.inventory_2_outlined,
                    title: 'Product details',
                    helper: 'Create one entry for each pack size, such as rice 1 kg and rice 5 kg.',
                    child: Column(
                      children: [
                        _field(
                          _name,
                          'Product name',
                          required: true,
                          autofocus: true,
                        ),
                        const SizedBox(height: 14),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final vertical = constraints.maxWidth < 480;
                            final sku = _field(_sku, 'SKU (optional)');
                            final barcode = _field(
                              _barcode,
                              'Barcode (optional)',
                              suffixIcon: const Icon(
                                Icons.qr_code_scanner_outlined,
                              ),
                            );
                            return vertical
                                ? Column(
                                    children: [
                                      sku,
                                      const SizedBox(height: 12),
                                      barcode,
                                    ],
                                  )
                                : Row(
                                    children: [
                                      Expanded(child: sku),
                                      const SizedBox(width: 12),
                                      Expanded(child: barcode),
                                    ],
                                  );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  _EditorSection(
                    icon: Icons.sell_outlined,
                    title: 'Price and tax',
                    helper:
                        'Set a pack quantity and enter the price for one pack.',
                    child: Column(
                      children: [
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final vertical = constraints.maxWidth < 700;
                            final unit = DropdownButtonFormField<String>(
                              initialValue: productUnitScales.containsKey(_unit)
                                  ? _unit
                                  : 'piece',
                              decoration: const InputDecoration(
                                labelText: 'Selling unit',
                              ),
                              items: [
                                for (final unit in productUnitScales.keys)
                                  DropdownMenuItem(
                                    value: unit,
                                    child: Text(unit),
                                  ),
                              ],
                              onChanged: (value) =>
                                  setState(() => _unit = value ?? 'piece'),
                            );
                            final price = _field(
                              _price,
                              'Selling price (₹)',
                              required: true,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              prefixText: '₹ ',
                            );
                            final mrp = _field(
                              _mrp,
                              'MRP (₹)',
                              required: true,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              prefixText: '₹ ',
                            );
                            final packSize = _field(
                              _packQuantity,
                              'Pack quantity',
                              required: true,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              suffixText: _unit,
                            );
                            return vertical
                                ? Column(
                                    children: [
                                      unit,
                                      const SizedBox(height: 12),
                                      packSize,
                                      const SizedBox(height: 12),
                                      price,
                                      const SizedBox(height: 12),
                                      mrp,
                                    ],
                                  )
                                : Row(
                                    children: [
                                      Expanded(child: unit),
                                      const SizedBox(width: 12),
                                      Expanded(child: packSize),
                                      const SizedBox(width: 12),
                                      Expanded(child: price),
                                      const SizedBox(width: 12),
                                      Expanded(child: mrp),
                                    ],
                                  );
                          },
                        ),
                        const SizedBox(height: 14),
                        _field(
                          _gst,
                          'GST rate % (optional)',
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          suffixText: '%',
                        ),
                      ],
                    ),
                  ),
                  if (widget.item == null) ...[
                    const SizedBox(height: 14),
                    _EditorSection(
                      icon: Icons.inventory_outlined,
                      title: 'Opening stock',
                      helper: 'Optional. You can update stock later from Inventory.',
                      child: _field(
                        _stock,
                        'Quantity in $_unit',
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                    ),
                  ],
                  if (_formError != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.errorContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.error_outline,
                            size: 18,
                            color: Theme.of(context).colorScheme.error,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _formError!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 14, 24, 18),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 10),
                FilledButton.icon(
                  onPressed: _save,
                  icon: const Icon(Icons.check, size: 18),
                  label: Text(
                    widget.item == null ? 'Save product' : 'Save changes',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _field(
    TextEditingController controller,
    String label, {
    bool required = false,
    bool autofocus = false,
    TextInputType? keyboardType,
    Widget? suffixIcon,
    String? prefixText,
    String? suffixText,
  }) => TextFormField(
    controller: controller,
    autofocus: autofocus,
    keyboardType: keyboardType,
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
      prefixText: prefixText,
      suffixText: suffixText,
      suffixIcon: suffixIcon,
    ),
    validator: required
        ? (value) => value == null || value.trim().isEmpty ? 'Required' : null
        : null,
  );

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    try {
      final price = _parsePaise(_price.text, required: true)!;
      final mrp = _parsePaise(_mrp.text, required: true)!;
      final gst = _parseBasisPoints(_gst.text);
      final scale = productUnitScales[_unit]!;
      final packQuantityBaseUnits = _parseQuantity(_packQuantity.text, scale);
      final stock = widget.item == null
          ? _parseQuantity(_stock.text, scale)
          : 0;
      final draft = ProductDraft(
        id: widget.item?.product.id,
        name: _name.text.trim(),
        sku: _sku.text,
        barcode: _barcode.text,
        unitCode: _unit,
        quantityScale: scale,
        packQuantityBaseUnits: packQuantityBaseUnits,
        sellingPricePaise: price,
        mrpPaise: mrp,
        // Cost price is no longer entered; keep any value already saved.
        costPricePaise: widget.item?.product.costPricePaise,
        gstRateBps: gst,
        initialStockBaseUnits: stock,
      );
      // The same checks a catalogue file is held to.
      draft.validate();
      Navigator.pop(context, draft);
    } on FormatException catch (error) {
      setState(() => _formError = error.message);
    }
  }

  static int? _parsePaise(String raw, {bool required = false}) {
    final value = raw.trim();
    if (value.isEmpty) {
      if (required) throw const FormatException('Enter a selling price.');
      return null;
    }
    final match = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(value);
    if (match == null) {
      throw const FormatException(
        'Use a non-negative amount with up to two decimal places.',
      );
    }
    final whole = int.parse(match.group(1)!);
    final fraction = (match.group(2) ?? '').padRight(2, '0');
    return whole * 100 + (fraction.isEmpty ? 0 : int.parse(fraction));
  }

  static int? _parseBasisPoints(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return null;
    final match = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(value);
    if (match == null) {
      throw const FormatException(
        'Enter a GST rate with up to two decimal places.',
      );
    }
    return int.parse(match.group(1)!) * 100 +
        int.parse((match.group(2) ?? '').padRight(2, '0'));
  }

  static int _parseQuantity(String raw, int scale) {
    final value = raw.trim();
    if (value.isEmpty) return 0;
    final match = RegExp(r'^(\d+)(?:\.(\d{1,3}))?$').firstMatch(value);
    if (match == null) {
      throw const FormatException('Enter a valid non-negative stock quantity.');
    }
    final whole = int.parse(match.group(1)!);
    final fractionText = match.group(2) ?? '';
    final denominator = fractionText.isEmpty
        ? 1
        : _powerOfTen(fractionText.length);
    final fractionalBase = fractionText.isEmpty
        ? 0
        : int.parse(fractionText) * scale;
    if (fractionalBase % denominator != 0) {
      throw FormatException(
        '${_unitLabel(scale)} stock cannot be entered at that precision.',
      );
    }
    return whole * scale + fractionalBase ~/ denominator;
  }

  static String _unitLabel(int scale) => scale == 1 ? 'Piece' : 'Unit';
  static int _powerOfTen(int exponent) => exponent == 1
      ? 10
      : exponent == 2
      ? 100
      : 1000;
  static String _formatPaise(int paise) =>
      '${paise ~/ 100}.${(paise % 100).toString().padLeft(2, '0')}';
}
