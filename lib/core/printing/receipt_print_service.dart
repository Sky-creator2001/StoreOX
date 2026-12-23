import 'dart:convert';

import 'package:drift/drift.dart';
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
    final pageFormat = _pageFormat(paperWidthMm, 110);
    final document = pw.Document();
    for (var copy = 0; copy < copies.clamp(1, 3); copy++) {
      document.addPage(
        pw.Page(
          pageFormat: pageFormat,
          build: (_) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Text(
                'StoreOX',
                style: pw.TextStyle(
                  fontSize: 18,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 8),
              pw.Text(
                'USB PRINTER TEST',
                style: pw.TextStyle(
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.Divider(),
              pw.Text(
                '58 / 80 mm receipt alignment check',
                textAlign: pw.TextAlign.center,
              ),
              pw.SizedBox(height: 10),
              pw.Text('If this text is readable, the printer is ready.'),
              pw.SizedBox(height: 18),
              pw.Text('--------------------------------'),
              pw.Text('StoreOX POS'),
            ],
          ),
        ),
      );
    }
    return Printing.directPrintPdf(
      printer: printer,
      name: 'StoreOX printer test',
      format: pageFormat,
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
    final storeSettings =
        await (_database.select(_database.storeSettings)..where(
              (row) =>
                  row.storeId.equals(sale.storeId) &
                  row.key.equals('receipt.footer_text'),
            ))
            .getSingleOrNull();
    final footer = storeSettings == null
        ? 'Thank you for shopping with us!'
        : _decodeString(
            storeSettings.valueJson,
            'Thank you for shopping with us!',
          );
    final date = DateTime.fromMillisecondsSinceEpoch(sale.createdAt).toLocal();
    final lines = items
        .map(
          (item) => _ReceiptLine(
            name: item.productNameSnapshot,
            quantity: _quantity(item.quantityBaseUnits, item.unitCodeSnapshot),
            unit: item.unitCodeSnapshot,
            unitPricePaise: item.unitPricePaise,
            totalPaise: item.lineTotalPaise,
          ),
        )
        .toList(growable: false);
    final estimatedHeightMm =
        105 + lines.length * 16 + (footer.length / 24).ceil() * 5;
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
          subtotalPaise: sale.subtotalPaise,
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
        ),
      );
    }
    return Printing.directPrintPdf(
      printer: printer,
      name: 'StoreOX ${sale.invoiceNumber}',
      format: pageFormat,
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
    required int subtotalPaise,
    required int taxablePaise,
    required int cgstPaise,
    required int sgstPaise,
    required int totalPaise,
    required String paymentMethod,
    required String? upiReference,
    required int cashTenderedPaise,
    required int changePaise,
    required String footer,
  }) => pw.Page(
    pageFormat: pageFormat,
    build: (_) => pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Text(
          storeName,
          textAlign: pw.TextAlign.center,
          style: pw.TextStyle(fontSize: 17, fontWeight: pw.FontWeight.bold),
        ),
        if (gstin.isNotEmpty)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 3),
            child: pw.Text(
              'GSTIN $gstin',
              textAlign: pw.TextAlign.center,
              style: const pw.TextStyle(fontSize: 8),
            ),
          ),
        pw.SizedBox(height: 8),
        pw.Text(
          'TAX INVOICE',
          textAlign: pw.TextAlign.center,
          style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
        ),
        pw.Divider(),
        pw.Text('Bill: $invoiceNumber', style: const pw.TextStyle(fontSize: 9)),
        pw.Text(
          'Date: ${_formatDate(date)}',
          style: const pw.TextStyle(fontSize: 9),
        ),
        pw.SizedBox(height: 7),
        pw.Divider(),
        for (final line in lines) ...[
          pw.Text(
            line.name,
            style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
          ),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Expanded(
                child: pw.Text(
                  '${line.quantity} ${line.unit} × ${_money(line.unitPricePaise)}',
                  style: const pw.TextStyle(fontSize: 8),
                ),
              ),
              pw.Text(
                _money(line.totalPaise),
                style: const pw.TextStyle(fontSize: 8),
              ),
            ],
          ),
          pw.SizedBox(height: 4),
        ],
        pw.Divider(),
        _receiptRow('Subtotal', subtotalPaise),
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
              style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
            ),
            pw.Text(
              _money(totalPaise),
              style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
            ),
          ],
        ),
        pw.Divider(),
        pw.Text(
          'Payment: $paymentMethod',
          style: const pw.TextStyle(fontSize: 9),
        ),
        if (paymentMethod == 'UPI' &&
            upiReference != null &&
            upiReference.isNotEmpty)
          pw.Text(
            'UPI ref: $upiReference',
            style: const pw.TextStyle(fontSize: 8),
          ),
        if (cashTenderedPaise > 0)
          _receiptRow('Cash received', cashTenderedPaise),
        if (changePaise > 0) _receiptRow('Change', changePaise),
        pw.SizedBox(height: 10),
        pw.Text(
          footer,
          textAlign: pw.TextAlign.center,
          style: const pw.TextStyle(fontSize: 8),
        ),
      ],
    ),
  );

  pw.Widget _receiptRow(String label, int amountPaise) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 2),
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(label, style: const pw.TextStyle(fontSize: 8)),
        pw.Text(_money(amountPaise), style: const pw.TextStyle(fontSize: 8)),
      ],
    ),
  );

  PdfPageFormat _pageFormat(int widthMm, double heightMm) {
    final width = (widthMm == 58 ? 58 : 80) * PdfPageFormat.mm;
    return PdfPageFormat(
      width,
      heightMm * PdfPageFormat.mm,
      marginAll: 3 * PdfPageFormat.mm,
    );
  }

  String _quantity(int baseUnits, String unit) {
    final scale = unit == 'kg' || unit == 'litre' ? 1000 : 1;
    final value = baseUnits / scale;
    return value
        .toStringAsFixed(scale == 1 ? 0 : 3)
        .replaceFirst(RegExp(r'\.?0+$'), '');
  }

  String _formatDate(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';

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
}

class _ReceiptLine {
  const _ReceiptLine({
    required this.name,
    required this.quantity,
    required this.unit,
    required this.unitPricePaise,
    required this.totalPaise,
  });
  final String name;
  final String quantity;
  final String unit;
  final int unitPricePaise;
  final int totalPaise;
}
