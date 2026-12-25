// Issues StoreOX product keys. Run from the project root:
//
//   dart run tool/generate_license_keys.dart --count 5 --out licenses/storeox-keys-v1.txt
//
// It prints the digest constants to paste into
// lib/core/licensing/license_key.dart and writes the keys themselves to the
// output file. The keys must never be committed: `licenses/` is ignored by
// git. The application only ever carries the digests.
import 'dart:io';
import 'dart:math';

import 'package:storeox/core/licensing/license_key.dart';

void main(List<String> arguments) {
  final count = _intOption(arguments, '--count') ?? 5;
  final outputPath = _stringOption(arguments, '--out');

  final random = Random.secure();
  final keys = <String>{};
  while (keys.length < count) {
    final body = String.fromCharCodes([
      for (var index = 0; index < LicenseKey.payloadLength - 1; index++)
        LicenseKey.alphabet.codeUnitAt(
          random.nextInt(LicenseKey.alphabet.length),
        ),
    ]);
    keys.add(LicenseKey.prefix + LicenseKey.completePayload(body));
  }

  final issued = keys.toList(growable: false);
  for (final key in issued) {
    if (LicenseKey.canonicalize(LicenseKey.format(key)) != key) {
      throw StateError('Generated a key that does not validate: $key');
    }
  }

  stdout.writeln('Paste into lib/core/licensing/license_key.dart:\n');
  for (var index = 0; index < issued.length; index++) {
    stdout.writeln(
      "  static const _digest${index + 1} = "
      "'${LicenseKey.digestOf(issued[index])}';",
    );
  }

  if (outputPath == null) {
    stdout.writeln('\nKeys (no --out given, not written to disk):\n');
    for (final key in issued) {
      stdout.writeln('  ${LicenseKey.format(key)}');
    }
    return;
  }

  final file = File(outputPath);
  file.parent.createSync(recursive: true);
  final contents = StringBuffer()
    ..writeln('StoreOX product keys')
    ..writeln('Issued ${DateTime.now().toUtc().toIso8601String()} (UTC)')
    ..writeln('Aventech — CEO Gagandeep Singh — contact 8360717294')
    ..writeln()
    ..writeln('Keep this file off the internet and out of version control.')
    ..writeln('Each key activates StoreOX on one computer.')
    ..writeln();
  for (final key in issued) {
    contents.writeln(LicenseKey.format(key));
  }
  file.writeAsStringSync(contents.toString(), flush: true);
  stdout.writeln('\n${issued.length} keys written to ${file.absolute.path}');
}

String? _stringOption(List<String> arguments, String name) {
  final index = arguments.indexOf(name);
  if (index == -1 || index + 1 >= arguments.length) return null;
  return arguments[index + 1];
}

int? _intOption(List<String> arguments, String name) {
  final value = _stringOption(arguments, name);
  return value == null ? null : int.tryParse(value);
}
