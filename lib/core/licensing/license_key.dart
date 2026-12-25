import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Product key format, checksum and verification for StoreOX.
///
/// A key reads `STOX-ABCDE-FGHJK-LMNPQ-RSTUV`: the fixed prefix `STOX` and
/// twenty characters from an alphabet that leaves out `I`, `O`, `0` and `1`,
/// so a key can be read out over the phone without being misheard. The last
/// character is a check character over the other nineteen, which catches a
/// mistyped key before the key is compared with anything.
///
/// The application never carries the keys themselves. It carries only the
/// HMAC-SHA256 digest of each issued key, in [issuedKeyDigests]. A digest
/// cannot be turned back into a key, so reading the strings of the installed
/// binary gives nobody a working product key.
class LicenseKey {
  const LicenseKey._();

  /// Crockford-style base32 without the characters that are misread aloud.
  static const alphabet = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';

  static const prefix = 'STOX';

  /// Characters after the prefix, the check character included.
  static const payloadLength = 20;

  static const groupLength = 5;

  /// Secret mixed into every digest. Its only job is to make the digests in
  /// this file useless to anyone who computes hashes of guessed keys without
  /// it; it is not a secret kept from the machine the app runs on.
  static const _pepper =
      'f13afd1cc54117fd80b727c7665697f5b597ee456cca8055e15fee6a5b7f828d';

  /// Digests of the five keys issued for StoreOX v1.
  ///
  /// Produced by `dart run tool/generate_license_keys.dart`. The keys that
  /// match them are kept outside this repository; see `docs/ACTIVATION.md`.
  static const issuedKeyDigests = <String>[
    _digest1,
    _digest2,
    _digest3,
    _digest4,
    _digest5,
  ];

  static const _digest1 = 'c658b511ae26971451518323e042933af3ba9f4d9b3b97d862c823be74171b17';
  static const _digest2 = '1c86b55e7fea7dc8129c6e6cceb09ce6e9492a8fb19a21588fe34ae771922940';
  static const _digest3 = 'a05c1036648627e70b8724c00ab6f811eb4329aa610d67f922cc1219747bc3f1';
  static const _digest4 = '9d346e54cdea7aef2d263dc044b3ff03bfa0b210eb7f0448b3444061c5565209';
  static const _digest5 = 'c785dd986ca721265744225449017b690da49b511cfc1faa7e6ad42aa12382d2';

  /// Strips spaces, dashes and case from [input] and returns the canonical
  /// 24-character key, or null when it cannot be one: wrong length, a
  /// character outside the alphabet, the wrong prefix, or a failed checksum.
  static String? canonicalize(String input) {
    final cleaned = input.toUpperCase().replaceAll(RegExp(r'[\s\-_]'), '');
    if (cleaned.length != prefix.length + payloadLength) return null;
    if (!cleaned.startsWith(prefix)) return null;
    final payload = cleaned.substring(prefix.length);
    for (final unit in payload.codeUnits) {
      if (!alphabet.contains(String.fromCharCode(unit))) return null;
    }
    if (payload[payloadLength - 1] != _checkCharacter(payload)) return null;
    return cleaned;
  }

  /// The check character for a payload whose first 19 characters are set.
  static String _checkCharacter(String payload) {
    var sum = 0;
    for (var index = 0; index < payloadLength - 1; index++) {
      sum += (index + 1) * alphabet.indexOf(payload[index]);
    }
    return alphabet[sum % alphabet.length];
  }

  /// Completes a 19-character payload with its check character.
  static String completePayload(String nineteenCharacters) =>
      nineteenCharacters + _checkCharacter(nineteenCharacters);

  /// The digest stored and compared in place of the key itself.
  static String digestOf(String canonicalKey) => Hmac(
    sha256,
    utf8.encode(_pepper),
  ).convert(utf8.encode(canonicalKey)).toString();

  /// True when [canonicalKey] is one of the five keys issued for StoreOX.
  static bool isIssued(String canonicalKey) =>
      containsDigest(digestOf(canonicalKey));

  static bool containsDigest(String digest) {
    // Compared with every digest rather than stopping at the first match, so
    // the time taken says nothing about which key was entered.
    var matched = false;
    for (final issued in issuedKeyDigests) {
      if (_constantTimeEquals(issued, digest)) matched = true;
    }
    return matched;
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var difference = 0;
    for (var index = 0; index < a.length; index++) {
      difference |= a.codeUnitAt(index) ^ b.codeUnitAt(index);
    }
    return difference == 0;
  }

  /// The canonical 24 characters written back with their dashes, as
  /// `STOX-ABCDE-FGHJK-LMNPQ-RSTUV`.
  static String format(String canonicalKey) {
    final payload = canonicalKey.substring(prefix.length);
    final groups = <String>[prefix];
    for (var start = 0; start < payload.length; start += groupLength) {
      groups.add(payload.substring(start, start + groupLength));
    }
    return groups.join('-');
  }

  /// The key as it is shown back to the user once activated: only the last
  /// group is legible, so a screenshot of Settings cannot be reused.
  static String mask(String canonicalKey) {
    final payload = canonicalKey.substring(prefix.length);
    final hidden = '\u2022' * groupLength;
    final tail = payload.substring(payload.length - groupLength);
    return [prefix, hidden, hidden, hidden, tail].join('-');
  }
}
