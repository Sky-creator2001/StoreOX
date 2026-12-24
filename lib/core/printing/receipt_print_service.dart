import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../database/storeox_database.dart';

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
    final bill = await buildSalePdf(
      saleId: saleId,
      paperWidthMm: paperWidthMm,
      copies: copies,
      cashTenderedPaise: cashTenderedPaise,
      changePaise: changePaise,
    );
    final paper = await _printerPaper(printer, paperWidthMm);
    return Printing.directPrintPdf(
      printer: printer,
      name: 'StoreOX ${bill.invoiceNumber}',
      format: bill.format,
      paper: paper,
      onLayout: (_) async => bill.bytes,
    );
  }

  /// The bill of [saleId] as a PDF, one page per copy.
  Future<({Uint8List bytes, PdfPageFormat format, String invoiceNumber})>
  buildSalePdf({
    required String saleId,
    required int paperWidthMm,
    int copies = 1,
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
    final settingRows = await (_database.select(
      _database.storeSettings,
    )..where((row) => row.storeId.equals(sale.storeId))).get();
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
    final iconData = readText('receipt.icon_data', '');
    var shopIcon = await _loadConfiguredShopIcon(
      iconPath: iconPath,
      iconData: iconData,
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
          final unit = _unitLabel(item.unitCodeSnapshot);
          final quantityLabel = packSize == unitScale
              ? '${_quantity(item.quantityBaseUnits, item.unitCodeSnapshot)} $unit'
              : '${item.quantityBaseUnits ~/ packSize} × ${_quantity(packSize, item.unitCodeSnapshot)} $unit';
          final mrpPaise = item.mrpPaiseSnapshot ?? item.unitPricePaise;
          // Prices are per pack (or per kg/litre for loose items), so scale
          // them by the quantity bought, which can be a fraction of a pack.
          final spAmount = _scaled(
            item.unitPricePaise,
            item.quantityBaseUnits,
            packSize,
          );
          final mrpAmount = _scaled(mrpPaise, item.quantityBaseUnits, packSize);
          return _ReceiptLine(
            name: item.productNameSnapshot,
            quantityLabel: quantityLabel,
            mrpPaise: mrpPaise,
            unitPricePaise: item.unitPricePaise,
            totalPaise: item.lineTotalPaise,
            mrpAmountPaise: mrpAmount < spAmount ? spAmount : mrpAmount,
            discountPaise: mrpAmount > spAmount ? mrpAmount - spAmount : 0,
          );
        })
        .toList(growable: false);
    final fallbackFont = pw.Font.ttf(
      await rootBundle.load('assets/fonts/Roboto-Regular.ttf'),
    );
    // The printed page is exactly as tall as the bill (see _salePage). This
    // estimate only sizes the job the printer driver is given.
    final estimatedHeightMm =
        90 +
        (shopIcon == null ? 0 : 20) +
        lines.length * 12 +
        (footer.length / 24).ceil() * 5;
    final pageFormat = _pageFormat(paperWidthMm, estimatedHeightMm.toDouble());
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
          compact: paperWidthMm == 58,
          fallbackFont: fallbackFont,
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
        ),
      );
    }
    return (
      bytes: await document.save(),
      format: pageFormat,
      invoiceNumber: sale.invoiceNumber,
    );
  }

  pw.Page _salePage({
    required PdfPageFormat pageFormat,
    required String storeName,
    required String gstin,
    required String invoiceNumber,
    required DateTime date,
    required List<_ReceiptLine> lines,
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
    required pw.Font fallbackFont,
  }) {
    final itemSize = compact ? 8.0 : 9.0;
    final detailSize = compact ? 7.0 : 8.0;
    final amountWidth = (compact ? 17 : 20) * PdfPageFormat.mm;
    final mrpTotal = lines.fold<int>(0, (sum, l) => sum + l.mrpAmountPaise);
    final discount = lines.fold<int>(0, (sum, l) => sum + l.discountPaise);
    final hasGst = cgstPaise + sgstPaise > 0;
    final detail = pw.TextStyle(fontSize: detailSize);
    final bold = pw.TextStyle(
      fontSize: itemSize,
      fontWeight: pw.FontWeight.bold,
    );

    // Text on the left, then a label right next to its amount, with every
    // amount right-aligned in one column.
    pw.Widget amountRow(
      String label,
      String amount, {
      pw.TextStyle? style,
      String leading = '',
    }) {
      final textStyle = style ?? pw.TextStyle(fontSize: itemSize);
      return pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 1),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            pw.Expanded(child: pw.Text(leading, style: textStyle)),
            if (label.isNotEmpty)
              pw.Padding(
                padding: const pw.EdgeInsets.only(left: 4),
                child: pw.Text(label, style: textStyle),
              ),
            pw.SizedBox(
              width: amountWidth,
              child: pw.Text(
                amount,
                textAlign: pw.TextAlign.right,
                style: textStyle,
              ),
            ),
          ],
        ),
      );
    }

    return pw.Page(
      // Infinite height: the page is exactly as tall as the bill, so no blank
      // paper is fed after it and long bills are never cut off.
      pageFormat: pageFormat.copyWith(height: double.infinity),
      theme: pw.ThemeData.withFont(
        base: pw.Font.helvetica(),
        bold: pw.Font.helveticaBold(),
        fontFallback: [fallbackFont],
      ),
      build: (_) => pw.Column(
        mainAxisSize: pw.MainAxisSize.min,
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          if (shopIcon != null)
            pw.Center(
              child: pw.Image(
                shopIcon,
                width: 18 * PdfPageFormat.mm,
                height: 18 * PdfPageFormat.mm,
                fit: pw.BoxFit.contain,
              ),
            ),
          pw.Text(
            storeName,
            textAlign: _pdfAlignment(headerAlignment),
            style: pw.TextStyle(
              fontSize: compact ? 14 : 16,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          if (showGstin && gstin.isNotEmpty)
            pw.Text(
              'GSTIN $gstin',
              textAlign: _pdfAlignment(headerAlignment),
              style: detail,
            ),
          pw.SizedBox(height: 4),
          _dottedLine(),
          pw.SizedBox(height: 2),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text('Bill: $invoiceNumber', style: detail),
              if (showInvoiceDate) pw.Text(_formatDate(date), style: detail),
            ],
          ),
          pw.SizedBox(height: 2),
          _dottedLine(),
          pw.SizedBox(height: 3),
          for (final line in lines) ...[
            pw.Text(line.name, style: bold),
            amountRow(
              '',
              _money(line.totalPaise),
              leading: '${line.quantityLabel} @ ${_money(line.unitPricePaise)}',
            ),
            if (line.discountPaise > 0)
              amountRow(
                'Discount ',
                _money(line.discountPaise),
                leading: compact
                    ? 'MRP ${_shortMoney(line.mrpPaise)}  SP ${_shortMoney(line.unitPricePaise)}'
                    : 'MRP ${_money(line.mrpPaise)}  SP ${_money(line.unitPricePaise)}',
                style: detail,
              ),
            pw.SizedBox(height: 3),
          ],
          _dottedLine(),
          pw.SizedBox(height: 2),
          amountRow(
            'MRP total ',
            _money(mrpTotal),
            leading: 'Items: ${lines.length}',
          ),
          if (discount > 0) amountRow('Discount ', '-${_money(discount)}'),
          if (hasGst) ...[
            amountRow('Taxable value ', _money(taxablePaise), style: detail),
            amountRow('CGST ', _money(cgstPaise), style: detail),
            amountRow('SGST ', _money(sgstPaise), style: detail),
          ],
          pw.SizedBox(height: 2),
          amountRow(
            'TOTAL ',
            _money(totalPaise),
            style: pw.TextStyle(
              fontSize: compact ? 12 : 14,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          if (discount > 0)
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 2),
              child: pw.Text(
                'You saved ${_money(discount)} on MRP',
                textAlign: pw.TextAlign.right,
                style: bold,
              ),
            ),
          pw.SizedBox(height: 2),
          _dottedLine(),
          if (showPayment) ...[
            pw.SizedBox(height: 2),
            amountRow(
              'Paid by $paymentMethod ',
              _money(totalPaise),
              style: detail,
            ),
            if (paymentMethod == 'UPI' &&
                upiReference != null &&
                upiReference.isNotEmpty)
              pw.Text(
                'UPI ref: $upiReference',
                textAlign: pw.TextAlign.right,
                style: detail,
              ),
            if (cashTenderedPaise > 0)
              amountRow(
                'Cash received ',
                _money(cashTenderedPaise),
                style: detail,
              ),
            if (changePaise > 0)
              amountRow('Change ', _money(changePaise), style: detail),
          ],
          pw.SizedBox(height: 6),
          pw.Text(footer, textAlign: pw.TextAlign.center, style: detail),
          if (showPoweredBy) ...[
            pw.SizedBox(height: 3),
            pw.Text(
              'Powered by Aventech',
              textAlign: pw.TextAlign.right,
              style: pw.TextStyle(fontSize: compact ? 6 : 7),
            ),
          ],
        ],
      ),
    );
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

  String _quantity(int baseUnits, String unit) {
    final scale = _unitScale(unit);
    final value = baseUnits / scale;
    return value
        .toStringAsFixed(scale == 1 ? 0 : 3)
        .replaceFirst(RegExp(r'\.?0+$'), '');
  }

  int _unitScale(String unit) => unit == 'kg' || unit == 'litre' ? 1000 : 1;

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

  String _money(int paise) => '₹${(paise / 100).toStringAsFixed(2)}';

  /// Like [_money], without paise when the amount is whole rupees, so the
  /// MRP and SP fit on one line on 58 mm paper.
  String _shortMoney(int paise) =>
      paise % 100 == 0 ? '₹${paise ~/ 100}' : _money(paise);

  /// [pricePaise] for [quantityBaseUnits] when the price is per [perBaseUnits].
  static int _scaled(int pricePaise, int quantityBaseUnits, int perBaseUnits) =>
      (pricePaise * quantityBaseUnits + perBaseUnits ~/ 2) ~/ perBaseUnits;

  String _unitLabel(String unit) => switch (unit) {
    'piece' => 'pc',
    'litre' => 'L',
    _ => unit,
  };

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

  Future<pw.MemoryImage?> _loadConfiguredShopIcon({
    required String iconPath,
    required String iconData,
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
    required this.mrpAmountPaise,
    required this.discountPaise,
  });
  final String name;
  final String quantityLabel;
  final int mrpPaise;
  final int unitPricePaise;
  final int totalPaise;

  /// MRP for the quantity bought.
  final int mrpAmountPaise;

  /// MRP − SP for the quantity bought.
  final int discountPaise;
}
