import 'package:flutter_test/flutter_test.dart';
import 'package:paranoid_password_manager/models/tombstone.dart';

void main() {
  group('Tombstone constants', () {
    test('TOMBSTONE_TYPE_WORKSPACE equals "workspace"', () {
      expect(TOMBSTONE_TYPE_WORKSPACE, equals('workspace'));
    });
  });

  group('Tombstone', () {
    test('round-trips workspace tombstone via JSON', () {
      const t = Tombstone(
        id: 'abc',
        type: TOMBSTONE_TYPE_WORKSPACE,
        deletedAt: 1700000000000,
      );
      final json = t.toJson();
      final restored = Tombstone.fromJson(json);
      expect(restored.id, equals('abc'));
      expect(restored.type, equals('workspace'));
      expect(restored.deletedAt, equals(1700000000000));
    });
  });
}
