import 'dart:typed_data';

import 'package:printing/printing.dart' show Printer, Printing;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

class BarcodeLabel {
  const BarcodeLabel({
    required this.name,
    required this.barcode,
    required this.quantity,
    this.packSize = '',
    this.price = '',
  });

  final String name;
  final String barcode;
  final int quantity;
  final String packSize;
  final String price;
}

class LabelPrintService {
  Future<bool> printLabels({
    required Printer printer,
    required List<BarcodeLabel> labels,
    required int widthMm,
    required int heightMm,
    int offsetXmm = 0,
    int offsetYmm = 0,
  }) async {
    if (labels.isEmpty) throw ArgumentError('Select at least one product.');
    if (widthMm < 25 || widthMm > 108 || heightMm < 10 || heightMm > 150) {
      throw ArgumentError(
        'Label size must be 25–108 mm wide and 10–150 mm high.',
      );
    }
    final format = _format(widthMm, heightMm);
    return Printing.directPrintPdf(
      printer: printer,
      name: 'StoreOX barcode labels',
      format: format,
      dynamicLayout: false,
      usePrinterSettings: false,
      forceCustomPrintPaper: true,
      onLayout: (_) => buildPdf(
        labels: labels,
        widthMm: widthMm,
        heightMm: heightMm,
        offsetXmm: offsetXmm,
        offsetYmm: offsetYmm,
      ),
    );
  }

  Future<Uint8List> buildPdf({
    required List<BarcodeLabel> labels,
    required int widthMm,
    required int heightMm,
    int offsetXmm = 0,
    int offsetYmm = 0,
  }) async {
    if (labels.isEmpty) throw ArgumentError('Select at least one product.');
    if (widthMm < 25 || widthMm > 108 || heightMm < 10 || heightMm > 150) {
      throw ArgumentError(
        'Label size must be 25–108 mm wide and 10–150 mm high.',
      );
    }
    final format = _format(widthMm, heightMm);
    final document = pw.Document();
    for (final label in labels) {
      for (var copy = 0; copy < label.quantity; copy++) {
        document.addPage(
          pw.Page(
            pageFormat: format,
            margin: pw.EdgeInsets.all(1 * PdfPageFormat.mm),
            build: (context) => pw.Transform.translate(
              offset: PdfPoint(
                offsetXmm * PdfPageFormat.mm,
                -offsetYmm * PdfPageFormat.mm,
              ),
              child: _label(label, format),
            ),
          ),
        );
      }
    }
    return document.save();
  }

  PdfPageFormat _format(int widthMm, int heightMm) => PdfPageFormat(
    widthMm * PdfPageFormat.mm,
    heightMm * PdfPageFormat.mm,
    marginAll: 0,
  );

  pw.Widget _label(BarcodeLabel label, PdfPageFormat format) {
    final availableHeight = format.height - 2 * PdfPageFormat.mm;
    return pw.Column(
      mainAxisAlignment: pw.MainAxisAlignment.center,
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        pw.SizedBox(
          width: format.width - 4 * PdfPageFormat.mm,
          child: pw.Text(
            label.name,
            maxLines: 1,
            textAlign: pw.TextAlign.center,
            overflow: pw.TextOverflow.clip,
            style: pw.TextStyle(fontSize: availableHeight < 22 ? 7 : 9),
          ),
        ),
        if (label.packSize.isNotEmpty || label.price.isNotEmpty)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 1),
            child: pw.Text(
              [
                if (label.packSize.isNotEmpty) label.packSize,
                if (label.price.isNotEmpty) label.price,
              ].join('  ·  '),
              maxLines: 1,
              style: pw.TextStyle(fontSize: availableHeight < 22 ? 6 : 7),
            ),
          ),
        pw.SizedBox(height: 1 * PdfPageFormat.mm),
        pw.BarcodeWidget(
          barcode: pw.Barcode.code128(),
          data: label.barcode,
          width: format.width - 4 * PdfPageFormat.mm,
          height: (availableHeight * .60).clamp(
            5 * PdfPageFormat.mm,
            24 * PdfPageFormat.mm,
          ),
          drawText: false,
          padding: pw.EdgeInsets.zero,
        ),
        pw.SizedBox(height: .5 * PdfPageFormat.mm),
        pw.Text(
          label.barcode,
          maxLines: 1,
          style: pw.TextStyle(fontSize: availableHeight < 22 ? 6 : 7),
        ),
      ],
    );
  }
}
