import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import 'windows_registry.dart';

/// Identifies the computer StoreOX is activated on.
///
/// The fingerprint is a short list of values that belong to the machine and
/// not to the StoreOX installation, so copying an installed StoreOX folder,
/// its database or its activation record to another computer produces a
/// different fingerprint there.
///
/// More than one value is collected on purpose. Activation survives one of
/// them changing — a replaced disk on Windows, for example — and only fails
/// when none of the values still matches, which is what moving to a different
/// computer looks like. See [DeviceFingerprint.read].
class DeviceFingerprint {
  const DeviceFingerprint(this.values);

  /// Machine-specific values, strongest first. Never empty: [read] falls back
  /// to the host and account name when nothing better can be read.
  final List<String> values;

  static Future<DeviceFingerprint> read() async {
    final values = <String>[];
    try {
      if (Platform.isWindows) {
        values.addAll(_readWindows());
      } else if (Platform.isMacOS) {
        values.addAll(await _readMacOS());
      }
    } on Object {
      // A machine that refuses to name itself falls through to the weaker
      // values below rather than blocking activation.
    }
    values.removeWhere((value) => value.trim().isEmpty);
    if (values.isEmpty) {
      final environment = Platform.environment;
      final account =
          environment['USERNAME'] ?? environment['USER'] ?? 'unknown';
      values.add('host:${Platform.localHostname}/$account');
    }
    return DeviceFingerprint(List.unmodifiable(values));
  }

  // ---------------------------------------------------------------- Windows

  static List<String> _readWindows() {
    final values = <String>[];
    final machineGuid = WindowsRegistry.readString(
      WindowsRegistry.hkeyLocalMachine,
      r'SOFTWARE\Microsoft\Cryptography',
      'MachineGuid',
    );
    if (machineGuid != null) values.add('win-guid:$machineGuid');
    final volumeSerial = _systemVolumeSerial();
    if (volumeSerial != null) values.add('win-volume:$volumeSerial');
    return values;
  }

  static final DynamicLibrary _kernel32 = DynamicLibrary.open('kernel32.dll');

  static final _getVolumeInformation = _kernel32
      .lookupFunction<
        Int32 Function(
          Pointer<Utf16>,
          Pointer<Utf16>,
          Uint32,
          Pointer<Uint32>,
          Pointer<Uint32>,
          Pointer<Uint32>,
          Pointer<Utf16>,
          Uint32,
        ),
        int Function(
          Pointer<Utf16>,
          Pointer<Utf16>,
          int,
          Pointer<Uint32>,
          Pointer<Uint32>,
          Pointer<Uint32>,
          Pointer<Utf16>,
          int,
        )
      >('GetVolumeInformationW');

  static String? _systemVolumeSerial() {
    final root = (Platform.environment['SystemDrive'] ?? 'C:') + r'\';
    final rootPointer = root.toNativeUtf16();
    final serialPointer = calloc<Uint32>();
    try {
      final ok = _getVolumeInformation(
        rootPointer,
        nullptr,
        0,
        serialPointer,
        nullptr,
        nullptr,
        nullptr,
        0,
      );
      if (ok == 0 || serialPointer.value == 0) return null;
      return serialPointer.value.toRadixString(16);
    } finally {
      calloc.free(serialPointer);
      calloc.free(rootPointer);
    }
  }

  // ------------------------------------------------------------------ macOS

  static Future<List<String>> _readMacOS() async {
    final result = await Process.run('/usr/sbin/ioreg', [
      '-rd1',
      '-c',
      'IOPlatformExpertDevice',
    ]);
    if (result.exitCode != 0) return const [];
    final output = result.stdout.toString();
    final values = <String>[];
    final uuid = _ioregValue(output, 'IOPlatformUUID');
    if (uuid != null) values.add('mac-uuid:$uuid');
    final serial = _ioregValue(output, 'IOPlatformSerialNumber');
    if (serial != null) values.add('mac-serial:$serial');
    return values;
  }

  static String? _ioregValue(String ioregOutput, String name) {
    final match = RegExp(
      '"$name"\\s*=\\s*"([^"]+)"',
    ).firstMatch(ioregOutput);
    return match?.group(1);
  }
}
