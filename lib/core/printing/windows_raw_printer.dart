import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// Sends bytes to a Windows printer unchanged, through the print spooler's
/// RAW data type, so the printer's own command language reaches it without the
/// driver laying out a page.
class WindowsRawPrinter {
  static final _winspool = DynamicLibrary.open('winspool.drv');

  static final _openPrinter = _winspool
      .lookupFunction<
        Int32 Function(Pointer<Utf16>, Pointer<IntPtr>, Pointer<Void>),
        int Function(Pointer<Utf16>, Pointer<IntPtr>, Pointer<Void>)
      >('OpenPrinterW');
  static final _closePrinter = _winspool
      .lookupFunction<Int32 Function(IntPtr), int Function(int)>(
        'ClosePrinter',
      );
  static final _startDocPrinter = _winspool
      .lookupFunction<
        Uint32 Function(IntPtr, Uint32, Pointer<_DocInfo1>),
        int Function(int, int, Pointer<_DocInfo1>)
      >('StartDocPrinterW');
  static final _endDocPrinter = _winspool
      .lookupFunction<Int32 Function(IntPtr), int Function(int)>(
        'EndDocPrinter',
      );
  static final _startPagePrinter = _winspool
      .lookupFunction<Int32 Function(IntPtr), int Function(int)>(
        'StartPagePrinter',
      );
  static final _endPagePrinter = _winspool
      .lookupFunction<Int32 Function(IntPtr), int Function(int)>(
        'EndPagePrinter',
      );
  static final _writePrinter = _winspool
      .lookupFunction<
        Int32 Function(IntPtr, Pointer<Uint8>, Uint32, Pointer<Uint32>),
        int Function(int, Pointer<Uint8>, int, Pointer<Uint32>)
      >('WritePrinter');

  /// Writes [data] to the printer named [printerName] as one spooler job.
  static void send({
    required String printerName,
    required String documentName,
    required Uint8List data,
  }) {
    using((arena) {
      final name = printerName.toNativeUtf16(allocator: arena);
      final handle = arena<IntPtr>();
      if (_openPrinter(name, handle, nullptr) == 0) {
        throw StateError('Unable to open printer $printerName.');
      }
      final printer = handle.value;
      try {
        final docInfo = arena<_DocInfo1>()
          ..ref.docName = documentName.toNativeUtf16(allocator: arena)
          ..ref.outputFile = nullptr
          ..ref.dataType = 'RAW'.toNativeUtf16(allocator: arena);
        if (_startDocPrinter(printer, 1, docInfo) == 0) {
          throw StateError('Unable to start a print job on $printerName.');
        }
        try {
          if (_startPagePrinter(printer) == 0) {
            throw StateError('Unable to start a page on $printerName.');
          }
          final buffer = arena<Uint8>(data.length);
          buffer.asTypedList(data.length).setAll(0, data);
          final written = arena<Uint32>();
          final ok = _writePrinter(printer, buffer, data.length, written);
          _endPagePrinter(printer);
          if (ok == 0 || written.value != data.length) {
            throw StateError('Unable to send the labels to $printerName.');
          }
        } finally {
          _endDocPrinter(printer);
        }
      } finally {
        _closePrinter(printer);
      }
    });
  }
}

final class _DocInfo1 extends Struct {
  external Pointer<Utf16> docName;
  external Pointer<Utf16> outputFile;
  external Pointer<Utf16> dataType;
}
