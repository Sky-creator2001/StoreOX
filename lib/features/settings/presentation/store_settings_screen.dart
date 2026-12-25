import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';

import '../../../core/database/database_provider.dart';
import '../../../app/widgets/app_screen_header.dart';
import '../../../app/widgets/aventech_contact_card.dart';
import '../../../core/licensing/license_providers.dart';
import '../../../core/printing/receipt_printer_provider.dart';
import '../../../core/printing/label_print_service.dart';
import '../../auth/data/auth_session_provider.dart';
import '../data/store_profile_providers.dart';
import '../data/store_profile_repository.dart';

class StoreSettingsScreen extends ConsumerWidget {
  const StoreSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final storeId = ref.watch(storeBootstrapProvider).asData?.value;
    if (storeId == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final profile = ref.watch(storeProfileProvider(storeId));
    return profile.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) =>
          Center(child: Text('Could not load store settings: $error')),
      data: (value) => value == null
          ? const Center(child: Text('Store profile not found.'))
          : _SettingsForm(profile: value),
    );
  }
}

class _SettingsForm extends ConsumerStatefulWidget {
  const _SettingsForm({required this.profile});
  final StoreProfile profile;

  @override
  ConsumerState<_SettingsForm> createState() => _SettingsFormState();
}

class _SettingsFormState extends ConsumerState<_SettingsForm> {
  late final TextEditingController _name;
  late final TextEditingController _gstin;
  late final TextEditingController _footer;
  late final TextEditingController _prefix;
  late final TextEditingController _iconPath;
  late final TextEditingController _labelWidthController;
  late final TextEditingController _labelHeightController;
  late final TextEditingController _labelGapController;
  late String _iconData;
  late bool _showReceiptLogo;
  String _selectedPrinterUrl = '';
  String _selectedLabelPrinterUrl = '';
  int _labelWidthMm = 50;
  int _labelHeightMm = 30;
  int _labelColumns = 1;
  int _labelGapMm = 3;
  int _labelOffsetXmm = 0;
  int _labelOffsetYmm = 0;
  List<Printer> _printers = const [];
  bool _loadingPrinters = true;
  String? _printerError;
  late String _gstMode;
  late String _taxPriceMode;
  late int _paperWidth;
  late int _receiptCopies;
  late bool _autoPrint;
  late bool _showGstin;
  late bool _showInvoiceDate;
  late bool _showPayment;
  late bool _showPoweredBy;
  late String _headerAlignment;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.profile.name);
    _gstin = TextEditingController(text: widget.profile.gstin ?? '');
    _footer = TextEditingController(text: widget.profile.receiptFooter);
    _prefix = TextEditingController(text: widget.profile.invoicePrefix);
    _iconPath = TextEditingController(text: widget.profile.receiptIconPath);
    _iconData = widget.profile.receiptIconData;
    _showReceiptLogo = widget.profile.showReceiptLogo;
    _selectedPrinterUrl = widget.profile.printerUrl;
    _selectedLabelPrinterUrl = widget.profile.labelPrinterUrl;
    _labelWidthMm = widget.profile.labelWidthMm;
    _labelHeightMm = widget.profile.labelHeightMm;
    _labelColumns = widget.profile.labelColumns;
    _labelGapMm = widget.profile.labelGapMm;
    _labelWidthController = TextEditingController(text: '$_labelWidthMm');
    _labelHeightController = TextEditingController(text: '$_labelHeightMm');
    _labelGapController = TextEditingController(text: '$_labelGapMm');
    _labelOffsetXmm = widget.profile.labelOffsetXmm;
    _labelOffsetYmm = widget.profile.labelOffsetYmm;
    _loadPrinters();
    _gstMode = widget.profile.gstMode;
    _taxPriceMode = widget.profile.taxPriceMode;
    _paperWidth = widget.profile.paperWidthMm;
    _receiptCopies = widget.profile.receiptCopies;
    _autoPrint = widget.profile.autoPrint;
    _showGstin = widget.profile.showGstinOnReceipt;
    _showInvoiceDate = widget.profile.showInvoiceDateOnReceipt;
    _showPayment = widget.profile.showPaymentOnReceipt;
    _showPoweredBy = widget.profile.showPoweredByOnReceipt;
    _headerAlignment = widget.profile.receiptHeaderAlignment;
  }

  @override
  void dispose() {
    _name.dispose();
    _gstin.dispose();
    _footer.dispose();
    _prefix.dispose();
    _iconPath.dispose();
    _labelWidthController.dispose();
    _labelHeightController.dispose();
    _labelGapController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _SettingsForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = oldWidget.profile;
    final updated = widget.profile;
    if (previous.receiptIconPath != updated.receiptIconPath ||
        previous.receiptIconData != updated.receiptIconData ||
        previous.showReceiptLogo != updated.showReceiptLogo) {
      _iconPath.text = updated.receiptIconPath;
      _iconData = updated.receiptIconData;
      _showReceiptLogo = updated.showReceiptLogo;
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(32),
    children: [
      const AppScreenHeader(
        title: 'Settings',
        subtitle: 'Configure your shop identity and receipt defaults.',
        icon: Icons.settings_outlined,
      ),
      const SizedBox(height: 24),
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 760,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _section(
                'Shop profile',
                children: [
                  TextField(
                    controller: _name,
                    decoration: const InputDecoration(
                      labelText: 'Shop name',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: _gstMode,
                    decoration: const InputDecoration(
                      labelText: 'Billing mode',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'non_gst',
                        child: Text('Non-GST billing'),
                      ),
                      DropdownMenuItem(
                        value: 'gst',
                        child: Text('GST billing'),
                      ),
                    ],
                    onChanged: (value) =>
                        setState(() => _gstMode = value ?? 'non_gst'),
                  ),
                  if (_gstMode == 'gst') ...[
                    const SizedBox(height: 16),
                    TextField(
                      controller: _gstin,
                      textCapitalization: TextCapitalization.characters,
                      maxLength: 15,
                      decoration: const InputDecoration(
                        labelText: 'GSTIN',
                        border: OutlineInputBorder(),
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: _taxPriceMode,
                      decoration: const InputDecoration(
                        labelText: 'Product selling prices',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'inclusive',
                          child: Text('GST included in the entered price'),
                        ),
                        DropdownMenuItem(
                          value: 'exclusive',
                          child: Text('Add GST to the entered price'),
                        ),
                      ],
                      onChanged: (value) =>
                          setState(() => _taxPriceMode = value ?? 'inclusive'),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 20),
              _section(
                'Receipt layout',
                children: [
                  DropdownButtonFormField<int>(
                    initialValue: _paperWidth,
                    decoration: const InputDecoration(
                      labelText: 'Thermal paper width',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: 58, child: Text('58 mm')),
                      DropdownMenuItem(value: 80, child: Text('80 mm')),
                    ],
                    onChanged: (value) =>
                        setState(() => _paperWidth = value ?? 80),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _prefix,
                    maxLength: 8,
                    decoration: const InputDecoration(
                      labelText: 'Invoice prefix',
                      border: OutlineInputBorder(),
                      counterText: '',
                    ),
                  ),
                  const SizedBox(height: 16),
                  InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Shop icon',
                      helperText: 'Choose a PNG or JPEG image to print at the top of each bill.',
                      border: OutlineInputBorder(),
                    ),
                    child: Row(
                      children: [
                        if (_iconPath.text.isNotEmpty) ...[
                          Image.file(
                            File(_iconPath.text),
                            width: 52,
                            height: 52,
                            fit: BoxFit.contain,
                            errorBuilder: (_, _, _) => const Icon(
                              Icons.broken_image_outlined,
                              size: 40,
                            ),
                          ),
                          const SizedBox(width: 12),
                        ],
                        Expanded(
                          child: Text(
                            _iconPath.text.isEmpty
                                ? 'No shop icon selected'
                                : p.basename(_iconPath.text),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: _saving ? null : _chooseShopIcon,
                          icon: const Icon(Icons.image_outlined),
                          label: Text(
                            _iconPath.text.isEmpty
                                ? 'Choose image'
                                : 'Change image',
                          ),
                        ),
                        if (_iconPath.text.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          IconButton(
                            tooltip: 'Remove shop icon',
                            onPressed: () => setState(() {
                              _iconPath.clear();
                              _iconData = '';
                              _showReceiptLogo = false;
                            }),
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Show logo on bills'),
                    subtitle: const Text(
                      'Uses your shop icon, or the Aventech logo when no shop icon is selected.',
                    ),
                    value: _showReceiptLogo,
                    onChanged: (value) =>
                        setState(() => _showReceiptLogo = value),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: _headerAlignment,
                    decoration: const InputDecoration(
                      labelText: 'Shop header alignment',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'left', child: Text('Left')),
                      DropdownMenuItem(value: 'center', child: Text('Center')),
                      DropdownMenuItem(value: 'right', child: Text('Right')),
                    ],
                    onChanged: (value) =>
                        setState(() => _headerAlignment = value ?? 'center'),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Show GSTIN'),
                    value: _showGstin,
                    onChanged: (value) => setState(() => _showGstin = value),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Show invoice date and time'),
                    subtitle: const Text('Time prints in 12-hour format.'),
                    value: _showInvoiceDate,
                    onChanged: (value) =>
                        setState(() => _showInvoiceDate = value),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Show payment details'),
                    value: _showPayment,
                    onChanged: (value) => setState(() => _showPayment = value),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Show “Powered by Aventech” on bills'),
                    value: _showPoweredBy,
                    onChanged: (value) =>
                        setState(() => _showPoweredBy = value),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _footer,
                    maxLines: 2,
                    maxLength: 120,
                    decoration: const InputDecoration(
                      labelText: 'Receipt footer',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              _section(
                'USB printer',
                children: [
                  DropdownButtonFormField<String>(
                    key: ValueKey(
                      'printer-$_selectedPrinterUrl-${_printers.length}',
                    ),
                    initialValue:
                        _printers.any(
                          (printer) => printer.url == _selectedPrinterUrl,
                        )
                        ? _selectedPrinterUrl
                        : '',
                    decoration: InputDecoration(
                      labelText: 'Connected USB printer',
                      border: const OutlineInputBorder(),
                      helperText:
                          _printerError ??
                          (_loadingPrinters
                              ? 'Searching installed printers…'
                              : 'Choose the USB printer installed in macOS or Windows.'),
                      suffixIcon: IconButton(
                        tooltip: 'Refresh printers',
                        onPressed: _loadingPrinters ? null : _loadPrinters,
                        icon: const Icon(Icons.refresh),
                      ),
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('Select a printer'),
                      ),
                      for (final printer in _printers)
                        DropdownMenuItem(
                          value: printer.url,
                          enabled: printer.isAvailable,
                          child: Text(
                            '${printer.name}${printer.isDefault ? ' · Default' : ''}${printer.isAvailable ? '' : ' · Offline'}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) =>
                        setState(() => _selectedPrinterUrl = value ?? ''),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Print automatically after checkout'),
                    subtitle: const Text(
                      'Print the receipt after completing checkout, unless you choose not to print.',
                    ),
                    value: _autoPrint,
                    onChanged: (value) => setState(() => _autoPrint = value),
                  ),
                  DropdownButtonFormField<int>(
                    initialValue: _receiptCopies,
                    decoration: const InputDecoration(
                      labelText: 'Receipt copies',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: 1, child: Text('1 copy')),
                      DropdownMenuItem(value: 2, child: Text('2 copies')),
                      DropdownMenuItem(value: 3, child: Text('3 copies')),
                    ],
                    onChanged: (value) =>
                        setState(() => _receiptCopies = value ?? 1),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: _selectedPrinter == null || _loadingPrinters
                            ? null
                            : _testPrint,
                        icon: const Icon(Icons.print_outlined),
                        label: const Text('Test print'),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text(
                          'The bill prints directly to the selected printer. Use this to check alignment and paper width.',
                          style: TextStyle(fontSize: 12, color: Colors.black54),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 20),
              _section(
                'Thermal label printer · TVS LP 46 Dlite',
                children: [
                  DropdownButtonFormField<String>(
                    key: ValueKey(
                      'label-printer-$_selectedLabelPrinterUrl-${_printers.length}',
                    ),
                    initialValue:
                        _printers.any(
                          (printer) => printer.url == _selectedLabelPrinterUrl,
                        )
                        ? _selectedLabelPrinterUrl
                        : '',
                    decoration: InputDecoration(
                      labelText: 'Connected label printer',
                      border: const OutlineInputBorder(),
                      helperText: _loadingPrinters
                          ? 'Searching installed printers…'
                          : 'Select the installed TVS LP 46 Dlite Windows printer.',
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('Select a printer'),
                      ),
                      for (final printer in _printers)
                        DropdownMenuItem(
                          value: printer.url,
                          enabled: printer.isAvailable,
                          child: Text(
                            '${printer.name}${printer.isAvailable ? '' : ' · Offline'}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) =>
                        setState(() => _selectedLabelPrinterUrl = value ?? ''),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _labelWidthController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Sticker width',
                            suffixText: 'mm',
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (value) {
                            final parsed = int.tryParse(value);
                            if (parsed != null) {
                              setState(() => _labelWidthMm = parsed);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _labelHeightController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Sticker height',
                            suffixText: 'mm',
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (value) {
                            final parsed = int.tryParse(value);
                            if (parsed != null) {
                              setState(() => _labelHeightMm = parsed);
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          initialValue: _labelColumns,
                          decoration: const InputDecoration(
                            labelText: 'Labels across the roll',
                            border: OutlineInputBorder(),
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 1,
                              child: Text('1 · Single lane'),
                            ),
                            DropdownMenuItem(
                              value: 2,
                              child: Text('2 · Left and right'),
                            ),
                          ],
                          onChanged: (value) =>
                              setState(() => _labelColumns = value ?? 1),
                        ),
                      ),
                      if (_labelColumns == 2) ...[
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _labelGapController,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Gap between stickers',
                              suffixText: 'mm',
                              border: OutlineInputBorder(),
                            ),
                            onChanged: (value) {
                              final parsed = int.tryParse(value);
                              if (parsed != null) {
                                setState(() => _labelGapMm = parsed);
                              }
                            },
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _labelColumns == 2
                        ? 'Enter the exact width of one sticker and the gap. Full media width: ${_labelWidthMm * 2 + _labelGapMm} mm (maximum 108 mm). Set this full width in the TVS driver.'
                        : 'Enter the exact sticker dimensions and match them in the TVS driver.',
                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          initialValue: _labelOffsetXmm,
                          decoration: const InputDecoration(
                            labelText: 'Horizontal print offset',
                            suffixText: 'mm',
                            border: OutlineInputBorder(),
                          ),
                          items: [
                            for (var offset = -5; offset <= 5; offset++)
                              DropdownMenuItem(
                                value: offset,
                                child: Text(
                                  offset == 0
                                      ? '0 mm'
                                      : '${offset > 0 ? '+' : ''}$offset mm',
                                ),
                              ),
                          ],
                          onChanged: (value) =>
                              setState(() => _labelOffsetXmm = value ?? 0),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          initialValue: _labelOffsetYmm,
                          decoration: const InputDecoration(
                            labelText: 'Vertical print offset',
                            suffixText: 'mm',
                            border: OutlineInputBorder(),
                          ),
                          items: [
                            for (var offset = -5; offset <= 5; offset++)
                              DropdownMenuItem(
                                value: offset,
                                child: Text(
                                  offset == 0
                                      ? '0 mm'
                                      : '${offset > 0 ? '+' : ''}$offset mm',
                                ),
                              ),
                          ],
                          onChanged: (value) =>
                              setState(() => _labelOffsetYmm = value ?? 0),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Positive offsets move the print right and down. Use the test label to adjust feed alignment.',
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _selectedLabelPrinter == null || _saving
                        ? null
                        : _testLabelPrint,
                    icon: const Icon(Icons.qr_code_2_outlined),
                    label: const Text('Print test label'),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Set the same label dimensions in the TVS Windows driver. The LP 46 Dlite supports media up to 108 mm print width.',
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: _saving
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save_outlined),
                  label: Text(_saving ? 'Saving…' : 'Save settings'),
                ),
              ),
              const SizedBox(height: 20),
              const _LicenseSection(),
              const SizedBox(height: 20),
              _section(
                'Account',
                children: [
                  const Text('Sign out of this StoreOX session.'),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          ref.read(authSessionProvider.notifier).signOut(),
                      icon: const Icon(Icons.logout),
                      label: const Text('Log out'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ],
  );

  Widget _section(String title, {required List<Widget> children}) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 16),
          ...children,
        ],
      ),
    ),
  );

  Printer? get _selectedPrinter {
    for (final printer in _printers) {
      if (printer.url == _selectedPrinterUrl && printer.isAvailable) {
        return printer;
      }
    }
    return null;
  }

  Printer? get _selectedLabelPrinter {
    for (final printer in _printers) {
      if (printer.url == _selectedLabelPrinterUrl && printer.isAvailable) {
        return printer;
      }
    }
    return null;
  }

  Future<void> _loadPrinters() async {
    setState(() {
      _loadingPrinters = true;
      _printerError = null;
    });
    try {
      final printInfo = await Printing.info();
      if (!printInfo.canListPrinters) {
        throw StateError('Printer discovery is unavailable on this device.');
      }
      final printers = await ref
          .read(receiptPrintServiceProvider)
          .listPrinters();
      var selectedUrl = _selectedPrinterUrl;
      final saved = widget.profile.printerUrl;
      if (saved.isNotEmpty &&
          !printers.any((printer) => printer.url == saved)) {
        for (final printer in printers) {
          if (printer.name == saved) {
            selectedUrl = printer.url;
            break;
          }
        }
      }
      if (mounted) {
        setState(() {
          _printers = printers;
          _selectedPrinterUrl =
              printers.any((printer) => printer.url == selectedUrl)
              ? selectedUrl
              : '';
          _loadingPrinters = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _printerError = 'Could not list printers: $error';
          _loadingPrinters = false;
        });
      }
    }
  }

  Future<void> _testPrint() async {
    final printer = _selectedPrinter;
    if (printer == null) return;
    setState(() => _saving = true);
    try {
      final printed = await ref
          .read(receiptPrintServiceProvider)
          .printTest(
            printer: printer,
            paperWidthMm: _paperWidth,
            copies: _receiptCopies,
          );
      if (mounted) {
        _showMessage(
          printed
              ? 'Test receipt sent to ${printer.name}.'
              : 'The test print did not complete.',
        );
      }
    } catch (error) {
      if (mounted) _showMessage('Could not print test receipt: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _testLabelPrint() async {
    if (!_syncLabelDimensions()) return;
    final printer = _selectedLabelPrinter;
    if (printer == null) return;
    setState(() => _saving = true);
    try {
      final printed = await ref
          .read(labelPrintServiceProvider)
          .printLabels(
            printer: printer,
            widthMm: _labelWidthMm,
            heightMm: _labelHeightMm,
            columns: _labelColumns,
            gapMm: _labelGapMm,
            offsetXmm: _labelOffsetXmm,
            offsetYmm: _labelOffsetYmm,
            labels: [
              const BarcodeLabel(
                name: 'StoreOX test left',
                barcode: 'SOX-TEST-0001',
                quantity: 1,
              ),
              if (_labelColumns == 2)
                const BarcodeLabel(
                  name: 'StoreOX test right',
                  barcode: 'SOX-TEST-0002',
                  quantity: 1,
                ),
            ],
          );
      if (mounted) {
        _showMessage(
          printed
              ? 'Test label sent to ${printer.name}.'
              : 'The test label did not complete.',
        );
      }
    } catch (error) {
      if (mounted) _showMessage('Could not print test label: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _chooseShopIcon() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: 'Shop icon image',
          extensions: ['png', 'jpg', 'jpeg'],
        ),
      ],
    );
    if (file == null || !mounted) return;
    try {
      final extension = p.extension(file.path).toLowerCase();
      final support = await getApplicationSupportDirectory();
      final iconDirectory = Directory(p.join(support.path, 'StoreOX'));
      await iconDirectory.create(recursive: true);
      final destination = File(
        p.join(iconDirectory.path, 'receipt-icon$extension'),
      );
      await File(file.path).copy(destination.path);
      final imageData = base64Encode(await file.readAsBytes());
      if (mounted) {
        setState(() {
          _iconPath.text = destination.path;
          _iconData = imageData;
          _showReceiptLogo = true;
        });
      }
    } catch (error) {
      if (mounted) _showMessage('Could not add shop icon: $error');
    }
  }

  Future<void> _save() async {
    final storeId = widget.profile.id;
    final name = _name.text.trim();
    final prefix = _prefix.text.trim();
    if (name.isEmpty || prefix.isEmpty) {
      _showMessage('Shop name and invoice prefix are required.');
      return;
    }
    if (_gstMode == 'gst' &&
        _gstin.text.trim().isNotEmpty &&
        _gstin.text.trim().length != 15) {
      _showMessage('GSTIN must contain 15 characters.');
      return;
    }
    if (!_syncLabelDimensions()) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(storeProfileRepositoryProvider)
          .save(
            storeId,
            StoreProfileDraft(
              name: name,
              gstMode: _gstMode,
              gstin: _gstMode == 'gst' ? _gstin.text : null,
              paperWidthMm: _paperWidth,
              receiptFooter: _footer.text,
              invoicePrefix: prefix,
              taxPriceMode: _taxPriceMode,
              printerUrl: _selectedPrinterUrl,
              autoPrint: _autoPrint,
              receiptCopies: _receiptCopies,
              receiptIconPath: _iconPath.text,
              receiptIconData: _iconData,
              showReceiptLogo: _showReceiptLogo,
              showGstinOnReceipt: _showGstin,
              showInvoiceDateOnReceipt: _showInvoiceDate,
              showPaymentOnReceipt: _showPayment,
              showPoweredByOnReceipt: _showPoweredBy,
              receiptHeaderAlignment: _headerAlignment,
              labelPrinterUrl: _selectedLabelPrinterUrl,
              labelWidthMm: _labelWidthMm,
              labelHeightMm: _labelHeightMm,
              labelColumns: _labelColumns,
              labelGapMm: _labelGapMm,
              labelOffsetXmm: _labelOffsetXmm,
              labelOffsetYmm: _labelOffsetYmm,
            ),
          );
      ref.invalidate(storeProfileProvider(storeId));
      if (mounted) _showMessage('Store settings saved.');
    } catch (error) {
      if (mounted) _showMessage('Could not save settings: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  bool _syncLabelDimensions() {
    final width = int.tryParse(_labelWidthController.text.trim());
    final height = int.tryParse(_labelHeightController.text.trim());
    final gap = _labelColumns == 2
        ? int.tryParse(_labelGapController.text.trim())
        : _labelGapMm;
    if (width == null || width < 25 || width > 108) {
      _showMessage('Sticker width must be between 25 and 108 mm.');
      return false;
    }
    if (height == null || height < 10 || height > 150) {
      _showMessage('Sticker height must be between 10 and 150 mm.');
      return false;
    }
    if (gap == null || gap < 0 || gap > 10) {
      _showMessage('The gap between stickers must be between 0 and 10 mm.');
      return false;
    }
    final mediaWidth = width * _labelColumns + gap * (_labelColumns - 1);
    if (mediaWidth > 108) {
      _showMessage(
        'The combined label width is $mediaWidth mm. TVS LP 46 Dlite supports up to 108 mm print width.',
      );
      return false;
    }
    _labelWidthMm = width;
    _labelHeightMm = height;
    _labelGapMm = gap;
    return true;
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

/// What this installation is licensed with: the product key with all but its
/// last group hidden, when it was activated, the code of this computer, and
/// how to reach Aventech.
class _LicenseSection extends ConsumerWidget {
  const _LicenseSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(licenseStatusProvider);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Licence', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 16),
            status.when(
              data: (license) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _LicenseRow(
                    icon: Icons.vpn_key_outlined,
                    label: 'Product key',
                    value: license.maskedKey ?? 'Not activated',
                  ),
                  const SizedBox(height: 10),
                  _LicenseRow(
                    icon: Icons.event_available_outlined,
                    label: 'Activated on',
                    value: license.activatedAt == null
                        ? '\u2014'
                        : DateFormat(
                            'd MMM yyyy, h:mm a',
                          ).format(license.activatedAt!.toLocal()),
                  ),
                  const SizedBox(height: 10),
                  _LicenseRow(
                    icon: Icons.desktop_windows_outlined,
                    label: 'This computer',
                    value: license.deviceCode,
                    onCopy: () async {
                      await Clipboard.setData(
                        ClipboardData(text: license.deviceCode),
                      );
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Computer code copied.'),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Quote the computer code when you ask Aventech to move '
                    'this licence to another computer.',
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ],
              ),
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
              error: (error, _) => Text('Licence details unavailable.\n$error'),
            ),
            const SizedBox(height: 18),
            const Divider(height: 1),
            const SizedBox(height: 18),
            const AventechContactCard(),
          ],
        ),
      ),
    );
  }
}

class _LicenseRow extends StatelessWidget {
  const _LicenseRow({
    required this.icon,
    required this.label,
    required this.value,
    this.onCopy,
  });

  final IconData icon;
  final String label;
  final String value;
  final Future<void> Function()? onCopy;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 17, color: Colors.black45),
      const SizedBox(width: 10),
      SizedBox(
        width: 130,
        child: Text(
          label,
          style: const TextStyle(fontSize: 13, color: Colors.black54),
        ),
      ),
      Expanded(
        child: SelectableText(
          value,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            letterSpacing: .8,
          ),
        ),
      ),
      if (onCopy != null)
        IconButton(
          tooltip: 'Copy',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.copy_all_outlined, size: 18),
          onPressed: onCopy,
        ),
    ],
  );
}
