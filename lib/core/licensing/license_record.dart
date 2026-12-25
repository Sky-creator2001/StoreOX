import 'dart:convert';

import 'package:crypto/crypto.dart';

/// What StoreOX remembers about an activation.
///
/// The product key itself is never kept. [keyDigest] identifies which of the
/// issued keys was used, and [deviceHashes] holds one keyed hash per machine
/// identifier, so neither the key nor the machine's identifiers can be read
/// back out of the record.
class LicenseRecord {
  const LicenseRecord({
    required this.keyDigest,
    required this.maskedKey,
    required this.deviceHashes,
    required this.activatedAtUtcMillis,
    required this.revision,
  });

  final String keyDigest;
  final String maskedKey;
  final List<String> deviceHashes;
  final int activatedAtUtcMillis;

  /// Raised every time the record is rewritten, so that when the two copies
  /// of the record disagree the newer one wins.
  final int revision;

  DateTime get activatedAt =>
      DateTime.fromMillisecondsSinceEpoch(activatedAtUtcMillis, isUtc: true);

  LicenseRecord copyWith({List<String>? deviceHashes, int? revision}) =>
      LicenseRecord(
        keyDigest: keyDigest,
        maskedKey: maskedKey,
        deviceHashes: deviceHashes ?? this.deviceHashes,
        activatedAtUtcMillis: activatedAtUtcMillis,
        revision: revision ?? this.revision,
      );

  Map<String, Object?> toJson() => {
    'v': 1,
    'kd': keyDigest,
    'mk': maskedKey,
    'dh': deviceHashes,
    'at': activatedAtUtcMillis,
    'rev': revision,
  };

  static LicenseRecord? fromJson(Map<String, Object?> json) {
    final keyDigest = json['kd'];
    final maskedKey = json['mk'];
    final deviceHashes = json['dh'];
    final activatedAt = json['at'];
    if (keyDigest is! String ||
        maskedKey is! String ||
        deviceHashes is! List ||
        activatedAt is! int) {
      return null;
    }
    return LicenseRecord(
      keyDigest: keyDigest,
      maskedKey: maskedKey,
      deviceHashes: deviceHashes.whereType<String>().toList(growable: false),
      activatedAtUtcMillis: activatedAt,
      revision: json['rev'] is int ? json['rev']! as int : 0,
    );
  }

  /// The keyed hash of one machine identifier, as stored in [deviceHashes].
  /// The key digest is mixed in, so a record taken from a StoreOX activated
  /// with a different product key cannot be made to match this machine.
  static String hashDeviceValue(String keyDigest, String value) =>
      Hmac(sha256, utf8.encode('$_pepper|$keyDigest'))
          .convert(utf8.encode(value))
          .toString();

  static const _pepper =
      'cad8798679b5940af2b189a2c694992f5116d19799d5718efb1108be34faea29';
}
