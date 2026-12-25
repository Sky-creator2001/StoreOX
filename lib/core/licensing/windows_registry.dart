import 'dart:ffi';

import 'package:ffi/ffi.dart';

/// The few registry calls StoreOX needs on Windows: reading the machine's own
/// identifiers, and keeping the second copy of the activation record outside
/// the application folder.
class WindowsRegistry {
  const WindowsRegistry._();

  static const hkeyCurrentUser = 0x80000001;
  static const hkeyLocalMachine = 0x80000002;

  static const _regSz = 1;
  static const _rrfRtRegSz = 0x00000002;

  static final DynamicLibrary _advapi32 = DynamicLibrary.open('advapi32.dll');

  static final _regGetValue = _advapi32
      .lookupFunction<
        Int32 Function(
          IntPtr,
          Pointer<Utf16>,
          Pointer<Utf16>,
          Uint32,
          Pointer<Uint32>,
          Pointer<Void>,
          Pointer<Uint32>,
        ),
        int Function(
          int,
          Pointer<Utf16>,
          Pointer<Utf16>,
          int,
          Pointer<Uint32>,
          Pointer<Void>,
          Pointer<Uint32>,
        )
      >('RegGetValueW');

  static final _regSetKeyValue = _advapi32
      .lookupFunction<
        Int32 Function(
          IntPtr,
          Pointer<Utf16>,
          Pointer<Utf16>,
          Uint32,
          Pointer<Void>,
          Uint32,
        ),
        int Function(
          int,
          Pointer<Utf16>,
          Pointer<Utf16>,
          int,
          Pointer<Void>,
          int,
        )
      >('RegSetKeyValueW');

  static final _regDeleteKeyValue = _advapi32
      .lookupFunction<
        Int32 Function(IntPtr, Pointer<Utf16>, Pointer<Utf16>),
        int Function(int, Pointer<Utf16>, Pointer<Utf16>)
      >('RegDeleteKeyValueW');

  /// The string at [subKey]\\[valueName], or null when it is not there.
  static String? readString(int root, String subKey, String valueName) {
    final subKeyPointer = subKey.toNativeUtf16();
    final valuePointer = valueName.toNativeUtf16();
    final sizePointer = calloc<Uint32>();
    Pointer<Uint8> buffer = nullptr;
    try {
      sizePointer.value = 0;
      var status = _regGetValue(
        root,
        subKeyPointer,
        valuePointer,
        _rrfRtRegSz,
        nullptr,
        nullptr,
        sizePointer,
      );
      if (status != 0 || sizePointer.value == 0) return null;
      buffer = calloc<Uint8>(sizePointer.value);
      status = _regGetValue(
        root,
        subKeyPointer,
        valuePointer,
        _rrfRtRegSz,
        nullptr,
        buffer.cast<Void>(),
        sizePointer,
      );
      if (status != 0) return null;
      return buffer.cast<Utf16>().toDartString();
    } finally {
      if (buffer != nullptr) calloc.free(buffer);
      calloc.free(sizePointer);
      calloc.free(valuePointer);
      calloc.free(subKeyPointer);
    }
  }

  /// Writes a string, creating [subKey] if it is not there yet. Returns true
  /// when the write succeeded.
  static bool writeString(
    int root,
    String subKey,
    String valueName,
    String value,
  ) {
    final subKeyPointer = subKey.toNativeUtf16();
    final valuePointer = valueName.toNativeUtf16();
    final dataPointer = value.toNativeUtf16();
    try {
      // Length in bytes, the terminating null included, as RegSetKeyValueW
      // expects for a REG_SZ value.
      final byteLength = (value.length + 1) * 2;
      final status = _regSetKeyValue(
        root,
        subKeyPointer,
        valuePointer,
        _regSz,
        dataPointer.cast<Void>(),
        byteLength,
      );
      return status == 0;
    } finally {
      calloc.free(dataPointer);
      calloc.free(valuePointer);
      calloc.free(subKeyPointer);
    }
  }

  static void deleteValue(int root, String subKey, String valueName) {
    final subKeyPointer = subKey.toNativeUtf16();
    final valuePointer = valueName.toNativeUtf16();
    try {
      _regDeleteKeyValue(root, subKeyPointer, valuePointer);
    } finally {
      calloc.free(valuePointer);
      calloc.free(subKeyPointer);
    }
  }
}
