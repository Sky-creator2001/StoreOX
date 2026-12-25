import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'license_record.dart';
import 'windows_registry.dart';

/// Keeps the activation record in two places outside the StoreOX database.
///
/// The database is deliberately not used: a StoreOX backup exports every
/// table, so an activation kept there would travel to any machine that
/// imported the backup file.
///
/// The two places are a hidden file in the application support folder and,
/// next to it, a value in the current user's registry on Windows or a second
/// hidden file under `~/Library/Preferences` on macOS. Either one restores
/// the other, so removing one does not clear the activation; removing both
/// leaves StoreOX asking for a product key again on the same computer, where
/// the customer's own key still activates it.
///
/// The record is stored as an opaque envelope: the bytes are masked with a
/// keystream and carry a keyed tag, so the file holds no readable text and an
/// edited file is rejected rather than half-read. This stops a record being
/// hand-written or patched; it is not protection against someone who takes
/// the secret out of the binary, which no client-side scheme can offer.
class LicenseStore {
  const LicenseStore();

  static const _fileName = '.storeox-state';
  static const _windowsSubKey = r'Software\Aventech\StoreOX';
  static const _windowsValueName = 'InstallState';
  static const _macPreferencesFileName = '.in.aventech.storeox.state';

  static const _envelopeSecret =
      '7f5cbe4d2a9148e6b3d0c71f8ae25640bb17d9c3e48af2561d0937bca6e8f214';

  /// Reads the record, preferring whichever copy is newer, and writes it back
  /// to any location that was missing or stale.
  Future<LicenseRecord?> read() async {
    final primary = _decode(await _readPrimary());
    final mirror = _decode(await _readMirror());
    final record = switch ((primary, mirror)) {
      (null, null) => null,
      (final a?, null) => a,
      (null, final b?) => b,
      (final a?, final b?) => a.revision >= b.revision ? a : b,
    };
    if (record == null) return null;
    if (primary?.revision != record.revision ||
        mirror?.revision != record.revision) {
      await write(record);
    }
    return record;
  }

  /// Writes the record to both locations. Succeeds as long as one of them
  /// takes it, so a machine policy that blocks the registry does not stop a
  /// customer activating.
  Future<bool> write(LicenseRecord record) async {
    final envelope = _encode(record);
    final wrotePrimary = await _writePrimary(envelope);
    final wroteMirror = await _writeMirror(envelope);
    return wrotePrimary || wroteMirror;
  }

  /// Removes both copies. Used by support when a licence is moved to another
  /// computer; StoreOX asks for a product key at the next launch.
  Future<void> clear() async {
    try {
      final file = File(await _primaryPath());
      if (file.existsSync()) file.deleteSync();
    } on Object {
      // Nothing to clear.
    }
    try {
      if (Platform.isWindows) {
        WindowsRegistry.deleteValue(
          WindowsRegistry.hkeyCurrentUser,
          _windowsSubKey,
          _windowsValueName,
        );
      } else {
        final file = File(_macMirrorPath());
        if (file.existsSync()) file.deleteSync();
      }
    } on Object {
      // Nothing to clear.
    }
  }

  // ------------------------------------------------------------- locations

  Future<String> _primaryPath() async {
    final support = await getApplicationSupportDirectory();
    final directory = Directory(p.join(support.path, 'StoreOX'));
    await directory.create(recursive: true);
    return p.join(directory.path, _fileName);
  }

  String _macMirrorPath() => p.join(
    Platform.environment['HOME'] ?? Directory.systemTemp.path,
    'Library',
    'Preferences',
    _macPreferencesFileName,
  );

  Future<String?> _readPrimary() async {
    try {
      final file = File(await _primaryPath());
      if (!file.existsSync()) return null;
      return await file.readAsString();
    } on Object {
      return null;
    }
  }

  Future<bool> _writePrimary(String envelope) async {
    try {
      final path = await _primaryPath();
      await File(path).writeAsString(envelope, flush: true);
      if (Platform.isWindows) _hideOnWindows(path);
      return true;
    } on Object {
      return false;
    }
  }

  Future<String?> _readMirror() async {
    try {
      if (Platform.isWindows) {
        return WindowsRegistry.readString(
          WindowsRegistry.hkeyCurrentUser,
          _windowsSubKey,
          _windowsValueName,
        );
      }
      final file = File(_macMirrorPath());
      if (!file.existsSync()) return null;
      return await file.readAsString();
    } on Object {
      return null;
    }
  }

  Future<bool> _writeMirror(String envelope) async {
    try {
      if (Platform.isWindows) {
        return WindowsRegistry.writeString(
          WindowsRegistry.hkeyCurrentUser,
          _windowsSubKey,
          _windowsValueName,
          envelope,
        );
      }
      final file = File(_macMirrorPath());
      await file.parent.create(recursive: true);
      await file.writeAsString(envelope, flush: true);
      return true;
    } on Object {
      return false;
    }
  }

  static const _fileAttributeHidden = 0x2;

  static void _hideOnWindows(String path) {
    final pointer = path.toNativeUtf16();
    try {
      DynamicLibrary.open('kernel32.dll').lookupFunction<
        Int32 Function(Pointer<Utf16>, Uint32),
        int Function(Pointer<Utf16>, int)
      >('SetFileAttributesW')(pointer, _fileAttributeHidden);
    } on Object {
      // The record is still written when it cannot be hidden.
    } finally {
      calloc.free(pointer);
    }
  }

  // -------------------------------------------------------------- envelope

  String _encode(LicenseRecord record) {
    final salt = Uint8List.fromList([
      for (var index = 0; index < 16; index++) _random.nextInt(256),
    ]);
    final plain = Uint8List.fromList(utf8.encode(jsonEncode(record.toJson())));
    final masked = _mask(plain, salt);
    final tag = Hmac(
      sha256,
      utf8.encode(_envelopeSecret),
    ).convert([...salt, ...masked]).bytes;
    return [
      base64Url.encode(salt),
      base64Url.encode(masked),
      base64Url.encode(tag),
    ].join('.');
  }

  LicenseRecord? _decode(String? envelope) {
    if (envelope == null) return null;
    try {
      final parts = envelope.trim().split('.');
      if (parts.length != 3) return null;
      final salt = base64Url.decode(parts[0]);
      final masked = base64Url.decode(parts[1]);
      final tag = base64Url.decode(parts[2]);
      final expected = Hmac(
        sha256,
        utf8.encode(_envelopeSecret),
      ).convert([...salt, ...masked]).bytes;
      if (!_constantTimeEquals(tag, expected)) return null;
      final plain = _mask(masked, salt);
      final decoded = jsonDecode(utf8.decode(plain));
      if (decoded is! Map<String, Object?>) return null;
      return LicenseRecord.fromJson(decoded);
    } on Object {
      return null;
    }
  }

  /// Masks bytes with a keystream derived from the envelope secret and the
  /// record's own salt. Applying it twice returns the original bytes.
  static Uint8List _mask(List<int> bytes, List<int> salt) {
    final output = Uint8List(bytes.length);
    var block = <int>[];
    var counter = 0;
    for (var index = 0; index < bytes.length; index++) {
      if (index % 32 == 0) {
        block = sha256
            .convert([...utf8.encode(_envelopeSecret), ...salt, counter++])
            .bytes;
      }
      output[index] = bytes[index] ^ block[index % 32];
    }
    return output;
  }

  static bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var difference = 0;
    for (var index = 0; index < a.length; index++) {
      difference |= a[index] ^ b[index];
    }
    return difference == 0;
  }

  static final _random = Random.secure();
}
