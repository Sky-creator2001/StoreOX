import 'dart:typed_data';

import 'package:barcode/barcode.dart' as barcode;
import 'package:flutter/services.dart' show rootBundle;
import 'package:printing/printing.dart' show Printer, PrinterPaper, Printing;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

class BarcodeLabel {
  const BarcodeLabel({
    required this.name,
    required this.barcode,
    required this.quantity,
  });

  final String name;
  final String barcode;
  final int quantity;
}

class LabelPrintService {
  Future<bool> printLabels({
    required Printer printer,
    required List<BarcodeLabel> labels,
    required int widthMm,
    required int heightMm,
    int columns = 1,
    int gapMm = 3,
    int offsetXmm = 0,
    int offsetYmm = 0,
  }) async {
    if (labels.isEmpty) throw ArgumentError('Select at least one product.');
    _validateMedia(widthMm, heightMm, columns, gapMm);
    final format = _format(widthMm, heightMm, columns, gapMm);
    final paper = await _matchingPrinterPaper(printer, format);
    return Printing.directPrintPdf(
      printer: printer,
      name: 'StoreOX barcode labels',
      format: format,
      dynamicLayout: false,
      // On Windows, customPrintPaper is not supported. Use the media defined
      // in the TVS driver, or the exact matching driver paper when available.
      usePrinterSettings: true,
      paper: paper,
      onLayout: (_) => buildPdf(
        labels: labels,
        widthMm: widthMm,
        heightMm: heightMm,
        columns: columns,
        gapMm: gapMm,
        offsetXmm: offsetXmm,
        offsetYmm: offsetYmm,
      ),
    );
  }

  Future<PrinterPaper?> _matchingPrinterPaper(
    Printer printer,
    PdfPageFormat format,
  ) async {
    try {
      final papers = await Printing.listPaperSizes(printer);
      final tolerance = 1.5 * PdfPageFormat.mm;
      for (final paper in papers) {
        final sameOrientation =
            (paper.width - format.width).abs() <= tolerance &&
            (paper.height - format.height).abs() <= tolerance;
        final rotated =
            (paper.width - format.height).abs() <= tolerance &&
            (paper.height - format.width).abs() <= tolerance;
        if (sameOrientation || rotated) return paper;
      }
    } catch (_) {
      // Some printing backends cannot enumerate media sizes. The configured
      // printer settings remain the fallback for those drivers.
    }
    return null;
  }

  Future<Uint8List> buildPdf({
    required List<BarcodeLabel> labels,
    required int widthMm,
    required int heightMm,
    int columns = 1,
    int gapMm = 3,
    int offsetXmm = 0,
    int offsetYmm = 0,
  }) async {
    if (labels.isEmpty) throw ArgumentError('Select at least one product.');
    _validateMedia(widthMm, heightMm, columns, gapMm);
    final format = _format(widthMm, heightMm, columns, gapMm);
    final labelsToPrint = [
      for (final label in labels)
        for (var copy = 0; copy < label.quantity; copy++) label,
    ];
    final unicodeFallback = pw.Font.ttf(
      await rootBundle.load('assets/fonts/Roboto-Regular.ttf'),
    );
    final barcodeModules = <String, List<bool>>{};
    for (final label in labelsToPrint) {
      barcodeModules.putIfAbsent(label.barcode, () => _modules(label.barcode));
    }
    final document = pw.Document();
    for (var start = 0; start < labelsToPrint.length; start += columns) {
      final row = labelsToPrint.skip(start).take(columns).toList();
      document.addPage(
        pw.Page(
          pageFormat: format,
          margin: pw.EdgeInsets.zero,
          build: (context) => pw.Transform.translate(
            offset: PdfPoint(
              offsetXmm * PdfPageFormat.mm,
              -offsetYmm * PdfPageFormat.mm,
            ),
            child: pw.Row(
              mainAxisSize: pw.MainAxisSize.max,
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                for (var column = 0; column < columns; column++) ...[
                  if (column > 0) pw.SizedBox(width: gapMm * PdfPageFormat.mm),
                  if (column < row.length)
                    _label(
                      row[column],
                      widthMm,
                      heightMm,
                      unicodeFallback,
                      barcodeModules[row[column].barcode]!,
                    )
                  else
                    pw.SizedBox(
                      width: widthMm * PdfPageFormat.mm,
                      height: heightMm * PdfPageFormat.mm,
                    ),
                ],
              ],
            ),
          ),
        ),
      );
    }
    return document.save();
  }

  void _validateMedia(int widthMm, int heightMm, int columns, int gapMm) {
    if (widthMm < 25 || heightMm < 10 || heightMm > 150) {
      throw ArgumentError(
        'Each label must be 25–108 mm wide and 10–150 mm high.',
      );
    }
    if (columns != 1 && columns != 2) {
      throw ArgumentError('Labels across must be 1 or 2.');
    }
    if (columns == 2 && (gapMm < 0 || gapMm > 10)) {
      throw ArgumentError('The label gap must be between 0 and 10 mm.');
    }
    final mediaWidthMm = widthMm * columns + gapMm * (columns - 1);
    if (mediaWidthMm > 108) {
      throw ArgumentError(
        'Sticker width and gap make the media $mediaWidthMm mm wide; the TVS printer supports up to 108 mm print width.',
      );
    }
  }

  PdfPageFormat _format(int widthMm, int heightMm, int columns, int gapMm) =>
      PdfPageFormat(
        (widthMm * columns + gapMm * (columns - 1)) * PdfPageFormat.mm,
        heightMm * PdfPageFormat.mm,
        marginAll: 0,
      );

  pw.Widget _label(
    BarcodeLabel label,
    int widthMm,
    int heightMm,
    pw.Font unicodeFallback,
    List<bool> barcodeModules,
  ) {
    final width = widthMm * PdfPageFormat.mm;
    final height = heightMm * PdfPageFormat.mm;
    final availableHeight = height - 2 * PdfPageFormat.mm;
    return pw.SizedBox(
      width: width,
      height: height,
      child: pw.Padding(
        padding: pw.EdgeInsets.all(1 * PdfPageFormat.mm),
        child: pw.Column(
          mainAxisAlignment: pw.MainAxisAlignment.center,
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.SizedBox(
              width: width - 4 * PdfPageFormat.mm,
              child: pw.Text(
                label.name,
                maxLines: 1,
                textAlign: pw.TextAlign.center,
                overflow: pw.TextOverflow.clip,
                style: pw.TextStyle(
                  fontSize: availableHeight < 22 ? 7 : 9,
                  fontFallback: [unicodeFallback],
                ),
              ),
            ),
            pw.SizedBox(height: 1 * PdfPageFormat.mm),
            _barcodeBars(
              barcodeModules,
              width - 4 * PdfPageFormat.mm,
              _barcodeBoxHeight(heightMm),
            ),
            pw.SizedBox(height: .5 * PdfPageFormat.mm),
            pw.Text(
              label.barcode,
              maxLines: 1,
              style: pw.TextStyle(
                fontSize: availableHeight < 22 ? 6 : 7,
                fontFallback: [unicodeFallback],
              ),
            ),
          ],
        ),
      ),
    );
  }

  double _barcodeBoxHeight(int heightMm) {
    final availableHeight = heightMm * PdfPageFormat.mm - 2 * PdfPageFormat.mm;
    return (availableHeight * .60).clamp(
      5 * PdfPageFormat.mm,
      24 * PdfPageFormat.mm,
    );
  }

  /// Code 128 modules (true = black) for [value], without quiet zones.
  List<bool> _modules(String value) {
    final bars = barcode.Barcode.code128()
        .make(value, width: 1, height: 1, drawText: false)
        .whereType<barcode.BarcodeBar>()
        .toList(growable: false);
    // Every Code 128 symbol has a one-module run, so the narrowest run is the
    // module width and each run's length is a whole multiple of it.
    final moduleWidth = bars
        .map((bar) => bar.width)
        .reduce((a, b) => a < b ? a : b);
    return [
      for (final bar in bars)
        for (var i = 0; i < (bar.width / moduleWidth).round(); i++) bar.black,
    ];
  }

  /// Draws the bars as vector rectangles whose widths are whole printer dots.
  ///
  /// Windows prints through PDFium straight onto the driver's device context.
  /// Thermal label drivers reliably render vector fills and text there, but
  /// often drop or wash out embedded bitmaps, which left labels with only the
  /// product name and number. Snapping each module to whole dots also keeps
  /// every bar the same width on the 203 dpi head, so scanners can read it.
  pw.Widget _barcodeBars(List<bool> modules, double boxWidth, double height) {
    const dot = PdfPageFormat.inch / _printerDpi;
    const quietModules = 10;
    final boxDots = (boxWidth / dot).floor();
    final moduleDots = (boxDots ~/ (modules.length + 2 * quietModules)).clamp(
      1,
      1 << 20,
    );
    final moduleWidth = moduleDots * dot;
    final barsWidth = modules.length * moduleWidth;
    // Start on a whole dot so every bar edge falls on the printer's grid.
    final startX = (((boxWidth - barsWidth) / 2) / dot).floor() * dot;
    return pw.CustomPaint(
      size: PdfPoint(boxWidth, height),
      painter: (canvas, size) {
        canvas.setFillColor(PdfColors.black);
        var index = 0;
        while (index < modules.length) {
          if (!modules[index]) {
            index++;
            continue;
          }
          final runStart = index;
          while (index < modules.length && modules[index]) {
            index++;
          }
          canvas.drawRect(
            startX + runStart * moduleWidth,
            0,
            (index - runStart) * moduleWidth,
            size.y,
          );
        }
        canvas.fillPath();
      },
    );
  }

  static const _printerDpi = 203;
}
