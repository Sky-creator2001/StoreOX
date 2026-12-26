import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../database/storeox_database.dart';
import '../format/product_units.dart';
import '../format/quantity_format.dart';

class ReceiptPrintService {
  ReceiptPrintService(this._database);
  final StoreOxDatabase _database;

  Future<List<Printer>> listPrinters() => Printing.listPrinters();

  Future<bool> printTest({
    required Printer printer,
    required int paperWidthMm,
    required int copies,
  }) async {
    final logo = await _loadAventechLogo();
    final pageFormat = _pageFormat(paperWidthMm, 155);
    final paper = await _printerPaper(printer, paperWidthMm);
    final document = pw.Document();
    for (var copy = 0; copy < copies.clamp(1, 3); copy++) {
      document.addPage(
        pw.Page(
          pageFormat: pageFormat,
          build: (_) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Image(
                logo,
                width: 42 * PdfPageFormat.mm,
                height: 42 * PdfPageFormat.mm,
                fit: pw.BoxFit.contain,
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                'StoreOX',
                style: pw.TextStyle(
                  fontSize: 18,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                'Powered by Aventech',
                style: const pw.TextStyle(fontSize: 9),
              ),
              pw.SizedBox(height: 8),
              pw.Text(
                'USB PRINTER TEST',
                style: pw.TextStyle(
                  fontSize: 12,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              _dottedLine(),
              pw.Text(
                '58 / 80 mm receipt alignment check',
                textAlign: pw.TextAlign.center,
                style: const pw.TextStyle(fontSize: 10),
              ),
              pw.SizedBox(height: 10),
              pw.Text(
                'If this text is readable, the printer is ready.',
                style: const pw.TextStyle(fontSize: 10),
              ),
              pw.SizedBox(height: 18),
              _dottedLine(),
              pw.Text('StoreOX POS', style: const pw.TextStyle(fontSize: 10)),
            ],
          ),
        ),
      );
    }
    return Printing.directPrintPdf(
      printer: printer,
      name: 'StoreOX printer test',
      format: pageFormat,
      paper: paper,
      onLayout: (_) async => document.save(),
    );
  }

  Future<bool> printSale({
    required String saleId,
    required Printer printer,
    required int paperWidthMm,
    required int copies,
    int cashTenderedPaise = 0,
    int changePaise = 0,
  }) async {
    final sale = await (_database.select(
      _database.sales,
    )..where((row) => row.id.equals(saleId))).getSingleOrNull();
    if (sale == null) throw StateError('The saved sale could not be found.');
    final items =
        await (_database.select(_database.saleItems)
              ..where((row) => row.saleId.equals(saleId))
              ..orderBy([(row) => OrderingTerm.asc(row.productNameSnapshot)]))
            .get();
    final payments = await (_database.select(
      _database.salePayments,
    )..where((row) => row.saleId.equals(saleId))).get();
    final snapshot = _decodeMap(sale.shopSnapshotJson);
    // The shop logo's base64 copy is large, so it is read separately and only
    // when the logo file itself cannot be used.
    final settingRows =
        await (_database.select(_database.storeSettings)..where(
              (row) =>
                  row.storeId.equals(sale.storeId) &
                  row.key.equals(_logoDataKey).not(),
            ))
            .get();
    final settings = <String, String>{
      for (final setting in settingRows) setting.key: setting.valueJson,
    };
    String readText(String key, String fallback) {
      final raw = settings[key];
      if (raw == null) return fallback;
      try {
        final value = jsonDecode(raw);
        return value is String ? value : fallback;
      } on FormatException {
        return fallback;
      }
    }

    bool readBool(String key, bool fallback) {
      final raw = settings[key];
      if (raw == null) return fallback;
      try {
        final value = jsonDecode(raw);
        return value is bool ? value : fallback;
      } on FormatException {
        return fallback;
      }
    }

    final footer = readText(
      'receipt.footer_text',
      'Thank you for shopping with us!',
    );
    final showLogo = readBool('receipt.show_logo', true);
    final iconPath = readText('receipt.icon_path', '');
    var shopIcon = await _loadConfiguredShopIcon(
      iconPath: iconPath,
      loadIconData: () => _readLogoData(sale.storeId),
      showLogo: showLogo,
    );
    if (showLogo && shopIcon == null) {
      shopIcon = await _loadAventechLogo();
    }
    final date = DateTime.fromMillisecondsSinceEpoch(sale.createdAt).toLocal();
    final lines = items
        .map((item) {
          final unitScale = _unitScale(item.unitCodeSnapshot);
          final packSize = item.packQuantityBaseUnitsSnapshot ?? unitScale;
          final quantityLabel = packSize == unitScale
              ? '${_quantity(item.quantityBaseUnits, item.unitCodeSnapshot)} ${item.unitCodeSnapshot}'
              : '${item.quantityBaseUnits ~/ packSize} × ${_quantity(packSize, item.unitCodeSnapshot)} ${item.unitCodeSnapshot} pack';
          return _ReceiptLine(
            name: item.productNameSnapshot,
            quantityLabel: quantityLabel,
            mrpPaise: item.mrpPaiseSnapshot ?? item.unitPricePaise,
            unitPricePaise: item.unitPricePaise,
            totalPaise: item.lineTotalPaise,
            // MRP − SP for the quantity bought, which can be a fraction of a
            // pack for loose kg/litre items.
            discountPaise: _lineDiscount(
              mrpPaise: item.mrpPaiseSnapshot ?? item.unitPricePaise,
              sellingPaise: item.unitPricePaise,
              quantityBaseUnits: item.quantityBaseUnits,
              packSize: packSize,
            ),
          );
        })
        .toList(growable: false);
    final estimatedHeightMm =
        148 +
        (shopIcon == null ? 0 : 30) +
        lines.length * 16 +
        (footer.length / 24).ceil() * 5;
    final pageFormat = _pageFormat(paperWidthMm, estimatedHeightMm.toDouble());
    final paper = await _printerPaper(printer, paperWidthMm);
    final document = pw.Document();
    for (var copy = 0; copy < copies.clamp(1, 3); copy++) {
      document.addPage(
        _salePage(
          pageFormat: pageFormat,
          storeName: _decodeString(snapshot['name'], 'StoreOX'),
          gstin: _decodeString(snapshot['gstin'], ''),
          invoiceNumber: sale.invoiceNumber,
          date: date,
          lines: lines,
          discountPaise: lines.fold<int>(
            0,
            (sum, line) => sum + line.discountPaise,
          ),
          taxablePaise: sale.taxablePaise,
          cgstPaise: sale.cgstPaise,
          sgstPaise: sale.sgstPaise,
          totalPaise: sale.totalPaise,
          paymentMethod: payments.isEmpty
              ? '—'
              : payments.first.method.toUpperCase(),
          upiReference: payments.isEmpty ? null : payments.first.upiReference,
          cashTenderedPaise: cashTenderedPaise,
          changePaise: changePaise,
          footer: footer,
          shopIcon: shopIcon,
          showGstin: readBool('receipt.show_gstin', true),
          showInvoiceDate: readBool('receipt.show_invoice_date', true),
          showPayment: readBool('receipt.show_payment', true),
          showPoweredBy: readBool('receipt.show_powered_by', true),
          headerAlignment: readText('receipt.header_alignment', 'center'),
          compact: paperWidthMm == 58,
        ),
      );
    }
    return Printing.directPrintPdf(
      printer: printer,
      name: 'StoreOX ${sale.invoiceNumber}',
      format: pageFormat,
      paper: paper,
      onLayout: (_) async => document.save(),
    );
  }

  pw.Page _salePage({
    required PdfPageFormat pageFormat,
    required String storeName,
    required String gstin,
    required String invoiceNumber,
    required DateTime date,
    required List<_ReceiptLine> lines,
    required int discountPaise,
    required int taxablePaise,
    required int cgstPaise,
    required int sgstPaise,
    required int totalPaise,
    required String paymentMethod,
    required String? upiReference,
    required int cashTenderedPaise,
    required int changePaise,
    required String footer,
    required pw.MemoryImage? shopIcon,
    required bool showGstin,
    required bool showInvoiceDate,
    required bool showPayment,
    required bool showPoweredBy,
    required String headerAlignment,
    required bool compact,
  }) => pw.Page(
    pageFormat: pageFormat,
    build: (_) => pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        if (shopIcon != null)
          pw.Center(
            child: pw.Image(
              shopIcon,
              width: 30 * PdfPageFormat.mm,
              height: 30 * PdfPageFormat.mm,
              fit: pw.BoxFit.contain,
            ),
          ),
        pw.Text(
          storeName,
          textAlign: _pdfAlignment(headerAlignment),
          style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
        ),
        if (showGstin && gstin.isNotEmpty)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 3),
            child: pw.Text(
              'GSTIN $gstin',
              textAlign: _pdfAlignment(headerAlignment),
              style: const pw.TextStyle(fontSize: 9),
            ),
          ),
        pw.SizedBox(height: 8),
        _dottedLine(),
        pw.Text(
          'Bill: $invoiceNumber',
          style: const pw.TextStyle(fontSize: 10),
        ),
        if (showInvoiceDate)
          pw.Text(
            'Date: ${_formatDate(date)}',
            style: const pw.TextStyle(fontSize: 10),
          ),
        pw.SizedBox(height: 7),
        _dottedLine(),
        for (final line in lines) ...[
          pw.Text(
            line.name,
            style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
          ),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Expanded(
                child: pw.Text(
                  'Qty ${line.quantityLabel}',
                  style: const pw.TextStyle(fontSize: 9),
                ),
              ),
              pw.Text(
                _money(line.totalPaise),
                style: const pw.TextStyle(fontSize: 9),
              ),
            ],
          ),
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 1),
            child: compact
                ? pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [_mrpText(line), _spText(line)],
                  )
                // Fixed columns, so MRP, SP and Discount line up on every
                // item: MRP from the left, SP from a third of the way across,
                // and Discount ending under the item amount.
                : pw.Row(
                    children: [
                      pw.Expanded(flex: 33, child: _cell(_mrpText(line))),
                      pw.Expanded(flex: 27, child: _cell(_spText(line))),
                      pw.Expanded(
                        flex: 40,
                        child: line.discountPaise > 0
                            ? _cell(
                                _itemDiscountText(line),
                                alignment: pw.Alignment.centerRight,
                              )
                            : pw.SizedBox(),
                      ),
                    ],
                  ),
          ),
          // 58 mm paper is too narrow for MRP, SP and the discount on one line.
          if (line.discountPaise > 0 && compact)
            pw.Align(
              alignment: pw.Alignment.centerRight,
              child: _itemDiscountText(line),
            ),
          pw.SizedBox(height: 4),
        ],
        _dottedLine(),
        _discountRow(discountPaise),
        if (cgstPaise + sgstPaise > 0) ...[
          _receiptRow('Taxable value', taxablePaise),
          _receiptRow('CGST', cgstPaise),
          _receiptRow('SGST', sgstPaise),
        ],
        pw.SizedBox(height: 4),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'TOTAL',
              style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
            ),
            pw.Text(
              _money(totalPaise),
              style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
            ),
          ],
        ),
        _dottedLine(),
        if (showPayment)
          pw.Text(
            'Payment: $paymentMethod',
            style: const pw.TextStyle(fontSize: 10),
          ),
        if (showPayment &&
            paymentMethod == 'UPI' &&
            upiReference != null &&
            upiReference.isNotEmpty)
          pw.Text(
            'UPI ref: $upiReference',
            style: const pw.TextStyle(fontSize: 9),
          ),
        if (showPayment && cashTenderedPaise > 0)
          _receiptRow('Cash received', cashTenderedPaise),
        if (showPayment && changePaise > 0) _receiptRow('Change', changePaise),
        pw.SizedBox(height: 10),
        pw.Text(
          footer,
          textAlign: pw.TextAlign.center,
          style: const pw.TextStyle(fontSize: 9),
        ),
        if (showPoweredBy) ...[
          pw.SizedBox(height: 5),
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Text(
              'Powered by Aventech',
              style: const pw.TextStyle(fontSize: 8),
            ),
          ),
        ],
      ],
    ),
  );

  pw.Widget _receiptRow(String label, int amountPaise) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 2),
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(label, style: const pw.TextStyle(fontSize: 9)),
        pw.Text(_money(amountPaise), style: const pw.TextStyle(fontSize: 9)),
      ],
    ),
  );

  pw.Widget _mrpText(_ReceiptLine line) => pw.Text(
    'MRP ${_money(line.mrpPaise)}',
    style: const pw.TextStyle(fontSize: 8),
  );

  pw.Widget _spText(_ReceiptLine line) => pw.Text(
    'SP ${_money(line.unitPricePaise)}',
    style: const pw.TextStyle(fontSize: 8),
  );

  /// One column of the MRP / SP / Discount line. Large amounts shrink to fit
  /// their column instead of wrapping onto a second line.
  pw.Widget _cell(
    pw.Widget child, {
    pw.Alignment alignment = pw.Alignment.centerLeft,
  }) => pw.Align(
    alignment: alignment,
    child: pw.FittedBox(fit: pw.BoxFit.scaleDown, child: child),
  );

  pw.Widget _itemDiscountText(_ReceiptLine line) => pw.Text(
    'Discount ${_money(line.discountPaise)}',
    style: const pw.TextStyle(fontSize: 8),
  );

  /// The bill discount, with its label on the right next to the amount.
  pw.Widget _discountRow(int amountPaise) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 2),
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.end,
      children: [
        pw.Text('Discount', style: const pw.TextStyle(fontSize: 9)),
        pw.SizedBox(width: 8),
        pw.Text(_money(amountPaise), style: const pw.TextStyle(fontSize: 9)),
      ],
    ),
  );

  static int _lineDiscount({
    required int mrpPaise,
    required int sellingPaise,
    required int quantityBaseUnits,
    required int packSize,
  }) {
    if (mrpPaise <= sellingPaise) return 0;
    return ((mrpPaise - sellingPaise) * quantityBaseUnits + packSize ~/ 2) ~/
        packSize;
  }

  pw.Widget _dottedLine() => pw.Container(
    height: 2,
    decoration: const pw.BoxDecoration(
      border: pw.Border(
        bottom: pw.BorderSide(width: 0.6, style: pw.BorderStyle.dotted),
      ),
    ),
  );

  PdfPageFormat _pageFormat(int widthMm, double heightMm) {
    final width = (widthMm == 58 ? 58 : 80) * PdfPageFormat.mm;
    return PdfPageFormat(
      width,
      heightMm * PdfPageFormat.mm,
      marginLeft: 0,
      marginRight: 25,
      marginTop: 3 * PdfPageFormat.mm,
      marginBottom: 3 * PdfPageFormat.mm,
    );
  }

  Future<pw.MemoryImage> _loadAventechLogo() async {
    final data = await rootBundle.load('assets/brand/aventech-logo.png');
    return pw.MemoryImage(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
  }

  Future<PrinterPaper?> _printerPaper(Printer printer, int widthMm) async {
    try {
      if (!(await Printing.info()).canListPaperSizes) return null;
      final targetWidth = (widthMm == 58 ? 58 : 80) * PdfPageFormat.mm;
      final papers = await Printing.listPaperSizes(printer);
      final matching = papers
          .where(
            (paper) =>
                (paper.width - targetWidth).abs() <= 4 * PdfPageFormat.mm,
          )
          .toList();
      if (matching.isEmpty) return null;
      matching.sort((a, b) => b.height.compareTo(a.height));
      return matching.first;
    } catch (_) {
      return null;
    }
  }

  String _quantity(int baseUnits, String unit) =>
      formatQuantity(baseUnits, _unitScale(unit));

  // A bill must print whatever was saved, so an unknown unit falls back to
  // whole units instead of failing.
  int _unitScale(String unit) => scaleForUnitOrDefault(unit);

  String _formatDate(DateTime date) {
    final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
    final period = date.hour < 12 ? 'AM' : 'PM';
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year} ${hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')} $period';
  }

  pw.TextAlign _pdfAlignment(String alignment) => switch (alignment) {
    'left' => pw.TextAlign.left,
    'right' => pw.TextAlign.right,
    _ => pw.TextAlign.center,
  };

  String _money(int paise) => 'Rs. ${(paise / 100).toStringAsFixed(2)}';

  Map<String, Object?> _decodeMap(String source) {
    try {
      final result = jsonDecode(source);
      return result is Map<String, Object?> ? result : const {};
    } on FormatException {
      return const {};
    }
  }

  String _decodeString(Object? source, String fallback) =>
      source is String ? source : fallback;

  static const _logoDataKey = 'receipt.icon_data';

  /// The saved base64 copy of the shop logo, or '' when there is none.
  Future<String> _readLogoData(String storeId) async {
    final row =
        await (_database.select(_database.storeSettings)..where(
              (row) =>
                  row.storeId.equals(storeId) & row.key.equals(_logoDataKey),
            ))
            .getSingleOrNull();
    if (row == null) return '';
    try {
      final value = jsonDecode(row.valueJson);
      return value is String ? value : '';
    } on FormatException {
      return '';
    }
  }

  Future<pw.MemoryImage?> _loadConfiguredShopIcon({
    required String iconPath,
    required Future<String> Function() loadIconData,
    required bool showLogo,
  }) async {
    if (!showLogo) return null;
    if (iconPath.isNotEmpty) {
      try {
        final imageFile = File(iconPath);
        if (await imageFile.exists()) {
          return pw.MemoryImage(await imageFile.readAsBytes());
        }
      } on FileSystemException {
        // The saved image data below can still recover a missing file.
      }
    }
    final iconData = await loadIconData();
    if (iconData.isNotEmpty) {
      try {
        return pw.MemoryImage(base64Decode(iconData));
      } on FormatException {
        return null;
      }
    }
    return null;
  }
}

class _ReceiptLine {
  const _ReceiptLine({
    required this.name,
    required this.quantityLabel,
    required this.mrpPaise,
    required this.unitPricePaise,
    required this.totalPaise,
    required this.discountPaise,
  });
  final String name;
  final String quantityLabel;
  final int mrpPaise;
  final int unitPricePaise;
  final int totalPaise;
  final int discountPaise;
}
