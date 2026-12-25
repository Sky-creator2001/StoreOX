import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:storeox/core/licensing/device_fingerprint.dart';
import 'package:storeox/core/licensing/license_key.dart';
import 'package:storeox/core/licensing/license_record.dart';
import 'package:storeox/core/licensing/license_service.dart';
import 'package:storeox/core/licensing/license_store.dart';

/// Stands in for the two on-disk copies of the activation record.
class _MemoryStore extends LicenseStore {
  _MemoryStore();

  LicenseRecord? record;
  int writes = 0;

  @override
  Future<LicenseRecord?> read() async => record;

  @override
  Future<bool> write(LicenseRecord record) async {
    this.record = record;
    writes++;
    return true;
  }

  @override
  Future<void> clear() async => record = null;
}

String? _issuedKey() {
  final file = File('licenses/storeox-keys-v1.txt');
  if (!file.existsSync()) return null;
  for (final line in file.readAsLinesSync()) {
    final key = LicenseKey.canonicalize(line.trim());
    if (key != null && LicenseKey.isIssued(key)) return key;
  }
  return null;
}

void main() {
  test('this computer can be identified', () async {
    final fingerprint = await DeviceFingerprint.read();
    expect(fingerprint.values, isNotEmpty);
    expect(fingerprint.values.every((value) => value.trim().isNotEmpty), isTrue);
    // The same machine identifies itself the same way every time.
    final again = await DeviceFingerprint.read();
    expect(again.values, fingerprint.values);
    expect(
      LicenseService.deviceCodeFor(again),
      LicenseService.deviceCodeFor(fingerprint),
    );
    expect(
      LicenseService.deviceCodeFor(fingerprint),
      matches(RegExp(r'^[A-Z2-9]{4}-[A-Z2-9]{4}-[A-Z2-9]{4}$')),
    );
  });

  test('a fresh installation is not activated', () async {
    final status = await LicenseService(_MemoryStore()).status();
    expect(status.state, LicenseState.notActivated);
    expect(status.isActivated, isFalse);
    expect(status.maskedKey, isNull);
    expect(status.deviceCode, isNotEmpty);
  });

  test('a mistyped or unissued key does not activate', () async {
    final store = _MemoryStore();
    final service = LicenseService(store);
    expect(
      await service.activate('STOX-AAAAA-AAAAA-AAAAA-AAAAA'),
      ActivationResult.malformed,
    );
    expect(await service.activate('nonsense'), ActivationResult.malformed);
    expect(
      await service.activate(
        LicenseKey.format(
          LicenseKey.prefix + LicenseKey.completePayload('A' * 19),
        ),
      ),
      ActivationResult.notRecognised,
    );
    expect(store.record, isNull);
    expect((await service.status()).isActivated, isFalse);
  });

  group('with an issued key', () {
    final key = _issuedKey();

    test('activating binds the licence to this computer', () async {
      if (key == null) {
        markTestSkipped('licenses/storeox-keys-v1.txt is not on this machine.');
        return;
      }
      final store = _MemoryStore();
      final service = LicenseService(store);

      expect(
        await service.activate(LicenseKey.format(key)),
        ActivationResult.activated,
      );
      final record = store.record;
      expect(record, isNotNull);
      expect(record!.deviceHashes, isNotEmpty);
      expect(record.maskedKey, LicenseKey.mask(key));
      // Neither the key nor the machine's identifiers are in the record.
      final stored = record.toJson().toString();
      expect(stored.contains(key), isFalse);
      for (final value in (await DeviceFingerprint.read()).values) {
        expect(stored.contains(value), isFalse);
      }

      final status = await service.status();
      expect(status.isActivated, isTrue);
      expect(status.maskedKey, LicenseKey.mask(key));
      expect(status.activatedAt, isNotNull);
    });

    test('a record copied from another computer does not activate', () async {
      if (key == null) {
        markTestSkipped('licenses/storeox-keys-v1.txt is not on this machine.');
        return;
      }
      final digest = LicenseKey.digestOf(key);
      final store = _MemoryStore()
        ..record = LicenseRecord(
          keyDigest: digest,
          maskedKey: LicenseKey.mask(key),
          deviceHashes: [
            LicenseRecord.hashDeviceValue(digest, 'some-other-computer'),
            LicenseRecord.hashDeviceValue(digest, 'its-other-disk'),
          ],
          activatedAtUtcMillis: DateTime.now().millisecondsSinceEpoch,
          revision: 1,
        );

      final status = await LicenseService(store).status();
      expect(status.state, LicenseState.otherDevice);
      expect(status.isActivated, isFalse);
      // The copied record is left alone; this computer needs its own key.
      expect(store.writes, 0);
    });

    test('one changed identifier re-binds instead of locking the till',
        () async {
      if (key == null) {
        markTestSkipped('licenses/storeox-keys-v1.txt is not on this machine.');
        return;
      }
      final fingerprint = await DeviceFingerprint.read();
      if (fingerprint.values.length < 2) {
        markTestSkipped('This computer reports only one identifier.');
        return;
      }
      final digest = LicenseKey.digestOf(key);
      final store = _MemoryStore()
        ..record = LicenseRecord(
          keyDigest: digest,
          maskedKey: LicenseKey.mask(key),
          deviceHashes: [
            // The first identifier still matches; the second has changed,
            // as a replaced disk would look.
            LicenseRecord.hashDeviceValue(digest, fingerprint.values.first),
            LicenseRecord.hashDeviceValue(digest, 'replaced-part'),
          ],
          activatedAtUtcMillis: DateTime.now().millisecondsSinceEpoch,
          revision: 3,
        );

      final status = await LicenseService(store).status();
      expect(status.isActivated, isTrue);
      expect(store.writes, 1);
      expect(store.record!.revision, 4);
      expect(
        store.record!.deviceHashes,
        [
          for (final value in fingerprint.values)
            LicenseRecord.hashDeviceValue(digest, value),
        ],
      );
    });
  });

  test('deactivating clears the licence', () async {
    final store = _MemoryStore()
      ..record = LicenseRecord(
        keyDigest: 'digest',
        maskedKey: 'STOX-xxxxx',
        deviceHashes: const ['hash'],
        activatedAtUtcMillis: 0,
        revision: 1,
      );
    await LicenseService(store).deactivate();
    expect(store.record, isNull);
  });
}
