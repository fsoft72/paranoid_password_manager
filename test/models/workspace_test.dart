import 'package:flutter_test/flutter_test.dart';
import 'package:paranoid_password_manager/models/workspace.dart';

void main() {
  group('Workspace', () {
    test('constructor assigns id and name', () {
      final ws = Workspace(name: 'Personal');
      expect(ws.id, isNotEmpty);
      expect(ws.name.value, equals('Personal'));
      expect(ws.lastModified, greaterThan(0));
    });

    test('toJson / fromJson round-trip preserves all fields', () {
      final ws = Workspace(name: 'Work');
      final originalId = ws.id;
      final originalLm = ws.lastModified;

      final json = ws.toJson();
      final restored = Workspace.fromJson(json);

      expect(restored.id, equals(originalId));
      expect(restored.name.value, equals('Work'));
      expect(restored.lastModified, equals(originalLm));
    });

    test('fromJson uses provided id (does not regenerate)', () {
      final json = {
        'id': 'fixed-id-123',
        'name': 'Family',
        'lastModified': 1700000000000,
      };
      final ws = Workspace.fromJson(json);
      expect(ws.id, equals('fixed-id-123'));
      expect(ws.name.value, equals('Family'));
    });
  });
}
