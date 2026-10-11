import 'package:flutter_test/flutter_test.dart';
import 'package:paranoid_password_manager/sync/sync_engine.dart';

void main() {
  group('SyncEngine.canOverwriteStaleRemote', () {
    test('overwrites own remote when no sync password is set', () {
      expect(
        SyncEngine.canOverwriteStaleRemote(hasSyncPassword: false, remoteDeviceId: 'a', localDeviceId: 'a'),
        isTrue,
      );
    });

    test('never overwrites when a sync password is set', () {
      expect(
        SyncEngine.canOverwriteStaleRemote(hasSyncPassword: true, remoteDeviceId: 'a', localDeviceId: 'a'),
        isFalse,
      );
    });

    test('never overwrites a remote written by another device', () {
      expect(
        SyncEngine.canOverwriteStaleRemote(hasSyncPassword: false, remoteDeviceId: 'b', localDeviceId: 'a'),
        isFalse,
      );
    });

    test('never overwrites when the local device id is unknown', () {
      expect(
        SyncEngine.canOverwriteStaleRemote(hasSyncPassword: false, remoteDeviceId: '', localDeviceId: ''),
        isFalse,
      );
    });
  });
}
