import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import 'device_fingerprint.dart';
import 'license_key.dart';
import 'license_record.dart';
import 'license_store.dart';

/// Why StoreOX is asking for a product key, or that it is not asking.
enum LicenseState {
  /// Activated on this computer; StoreOX opens.
  activated,

  /// No activation record on this computer.
  notActivated,

  /// There is a record, but it belongs to a different computer: the folder,
  /// database or activation record was copied here.
  otherDevice,
}

class LicenseStatus {
  const LicenseStatus({
    required this.state,
    required this.deviceCode,
    this.maskedKey,
    this.activatedAt,
  });

  final LicenseState state;

  /// Short code for this computer, shown on the activation screen so a
  /// customer can read it out to Aventech support.
  final String deviceCode;

  final String? maskedKey;
  final DateTime? activatedAt;

  bool get isActivated => state == LicenseState.activated;
}

/// The result of entering a product key.
enum ActivationResult {
  activated,

  /// The key is not 24 characters of the StoreOX alphabet, or its check
  /// character does not match: a typo, almost always.
  malformed,

  /// A well-formed key that StoreOX did not issue.
  notRecognised,

  /// The key is good but the activation record could not be saved.
  couldNotSave,
}

/// Checks and records StoreOX activation.
class LicenseService {
  LicenseService([this._store = const LicenseStore()]);

  final LicenseStore _store;

  Future<LicenseStatus> status() async {
    final fingerprint = await DeviceFingerprint.read();
    // Debug builds only: tells support how many machine identifiers this
    // computer gave up, and the code that names it.
    assert(() {
      debugPrint(
        'StoreOX activation: ${fingerprint.values.length} machine '
        'identifier(s), computer code ${deviceCodeFor(fingerprint)}',
      );
      return true;
    }());
    final record = await _store.read();
    if (record == null) {
      return LicenseStatus(
        state: LicenseState.notActivated,
        deviceCode: deviceCodeFor(fingerprint),
      );
    }

    final currentHashes = _hashesFor(record.keyDigest, fingerprint);
    final matches = currentHashes
        .where(record.deviceHashes.contains)
        .length;
    if (matches == 0) {
      return LicenseStatus(
        state: LicenseState.otherDevice,
        deviceCode: deviceCodeFor(fingerprint),
        maskedKey: record.maskedKey,
        activatedAt: record.activatedAt,
      );
    }

    // At least one identifier still matches, so this is the same computer.
    // When another identifier has changed — a replaced disk, say — the record
    // is rewritten to the identifiers the machine has now, so that the next
    // change does not lock a customer out of their own till.
    if (matches != record.deviceHashes.length ||
        currentHashes.length != record.deviceHashes.length) {
      await _store.write(
        record.copyWith(
          deviceHashes: currentHashes,
          revision: record.revision + 1,
        ),
      );
    }

    return LicenseStatus(
      state: LicenseState.activated,
      deviceCode: deviceCodeFor(fingerprint),
      maskedKey: record.maskedKey,
      activatedAt: record.activatedAt,
    );
  }

  Future<ActivationResult> activate(String enteredKey) async {
    final canonical = LicenseKey.canonicalize(enteredKey);
    if (canonical == null) return ActivationResult.malformed;
    if (!LicenseKey.isIssued(canonical)) return ActivationResult.notRecognised;

    final keyDigest = LicenseKey.digestOf(canonical);
    final fingerprint = await DeviceFingerprint.read();
    final previous = await _store.read();
    final saved = await _store.write(
      LicenseRecord(
        keyDigest: keyDigest,
        maskedKey: LicenseKey.mask(canonical),
        deviceHashes: _hashesFor(keyDigest, fingerprint),
        activatedAtUtcMillis: DateTime.now().toUtc().millisecondsSinceEpoch,
        revision: (previous?.revision ?? 0) + 1,
      ),
    );
    return saved ? ActivationResult.activated : ActivationResult.couldNotSave;
  }

  /// Clears the activation on this computer. For support use when a licence
  /// is moved to another machine.
  Future<void> deactivate() => _store.clear();

  List<String> _hashesFor(String keyDigest, DeviceFingerprint fingerprint) => [
    for (final value in fingerprint.values)
      LicenseRecord.hashDeviceValue(keyDigest, value),
  ];

  /// A stable, readable code for this computer, such as `7K3Q-D9MW-XR4P`. It
  /// is a hash, so it names the machine without exposing its serial numbers.
  static String deviceCodeFor(DeviceFingerprint fingerprint) {
    final digest = sha256
        .convert(utf8.encode(fingerprint.values.join('|')))
        .toString()
        .toUpperCase();
    final body = digest
        .replaceAll('0', 'W')
        .replaceAll('1', 'X')
        .substring(0, 12);
    return [
      body.substring(0, 4),
      body.substring(4, 8),
      body.substring(8, 12),
    ].join('-');
  }
}
