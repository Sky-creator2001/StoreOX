import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:storeox/core/licensing/license_key.dart';

/// A well-formed key that StoreOX did not issue.
String _wellFormedKey([int seed = 7]) {
  final random = Random(seed);
  final body = String.fromCharCodes([
    for (var index = 0; index < LicenseKey.payloadLength - 1; index++)
      LicenseKey.alphabet.codeUnitAt(random.nextInt(LicenseKey.alphabet.length)),
  ]);
  return LicenseKey.prefix + LicenseKey.completePayload(body);
}

void main() {
  group('product key format', () {
    test('accepts a well-formed key, dashed or bare, in any case', () {
      final key = _wellFormedKey();
      expect(LicenseKey.canonicalize(key), key);
      expect(LicenseKey.canonicalize(LicenseKey.format(key)), key);
      expect(LicenseKey.canonicalize(LicenseKey.format(key).toLowerCase()), key);
      expect(LicenseKey.canonicalize('  ${LicenseKey.format(key)}  '), key);
    });

    test('rejects a key with one character mistyped', () {
      final key = _wellFormedKey();
      final wrongCharacter = key[8] == 'A' ? 'B' : 'A';
      final mistyped = key.replaceRange(8, 9, wrongCharacter);
      expect(LicenseKey.canonicalize(mistyped), isNull);
    });

    test('rejects the wrong length, the wrong prefix and stray characters', () {
      final key = _wellFormedKey();
      expect(LicenseKey.canonicalize(key.substring(0, key.length - 1)), isNull);
      expect(LicenseKey.canonicalize('$key${LicenseKey.alphabet[0]}'), isNull);
      expect(LicenseKey.canonicalize('ABCD${key.substring(4)}'), isNull);
      // I, O, 0 and 1 are outside the alphabet, so a key read out over the
      // phone and typed with one of them is rejected, not guessed at.
      expect(LicenseKey.canonicalize(key.replaceRange(8, 9, 'O')), isNull);
      expect(LicenseKey.canonicalize(key.replaceRange(8, 9, '1')), isNull);
    });

    test('formats and masks a key', () {
      final key = _wellFormedKey();
      final formatted = LicenseKey.format(key);
      expect(formatted.split('-'), hasLength(5));
      expect(formatted.split('-').first, LicenseKey.prefix);
      expect(formatted.split('-').skip(1).map((g) => g.length), everyElement(5));

      final masked = LicenseKey.mask(key);
      expect(masked, startsWith('${LicenseKey.prefix}-\u2022\u2022'));
      expect(masked, endsWith(key.substring(key.length - 5)));
      expect(masked.contains(key.substring(4, 9)), isFalse);
    });
  });

  group('issued keys', () {
    test('StoreOX ships five key digests and no keys', () {
      expect(LicenseKey.issuedKeyDigests, hasLength(5));
      expect(LicenseKey.issuedKeyDigests.toSet(), hasLength(5));
      for (final digest in LicenseKey.issuedKeyDigests) {
        expect(digest, matches(RegExp(r'^[0-9a-f]{64}$')));
      }
      // The source carries digests only: no 24-character key appears in it.
      final source = File(
        'lib/core/licensing/license_key.dart',
      ).readAsStringSync();
      expect(
        RegExp('${LicenseKey.prefix}[${LicenseKey.alphabet}]{20}')
            .hasMatch(source),
        isFalse,
      );
    });

    test('a well-formed key StoreOX did not issue is not accepted', () {
      for (var seed = 1; seed <= 20; seed++) {
        expect(LicenseKey.isIssued(_wellFormedKey(seed)), isFalse);
      }
    });

    test('the issued keys match their digests', () {
      // Reads the key list that is kept out of version control. The test is
      // skipped on a machine that does not hold it.
      final file = File('licenses/storeox-keys-v1.txt');
      if (!file.existsSync()) {
        markTestSkipped('licenses/storeox-keys-v1.txt is not on this machine.');
        return;
      }
      final keys = file
          .readAsLinesSync()
          .map((line) => line.trim())
          .where((line) => line.startsWith('${LicenseKey.prefix}-'))
          .map(LicenseKey.canonicalize)
          .toList(growable: false);
      expect(keys, hasLength(5));
      for (final key in keys) {
        expect(key, isNotNull);
        expect(LicenseKey.isIssued(key!), isTrue);
      }
    });
  });
}
