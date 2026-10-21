import 'package:flutter_test/flutter_test.dart';
import 'package:paranoid_password_manager/models/vault_entry.dart';

void main() {
  group('VaultEntry workspaceIds', () {
    test('JSON without __workspaceIds defaults to empty list', () {
      final json = {
        '__id': 'e1',
        '__title': 'GitHub',
        '__icon': null,
        '__iconColor': null,
        '__created': 1700000000000,
        '__updated': 1700000000000,
        '__fields': <dynamic>[],
      };
      final entry = VaultEntry.fromJson(json);
      expect(entry.workspaceIds, isEmpty);
    });

    test('round-trip preserves workspaceIds via JSON', () {
      final json = {
        '__id': 'e2',
        '__title': 'Email',
        '__icon': null,
        '__iconColor': null,
        '__workspaceIds': ['ws-personal', 'ws-work'],
        '__created': 1700000000000,
        '__updated': 1700000000000,
        '__fields': <dynamic>[],
      };
      final entry = VaultEntry.fromJson(json);
      expect(entry.workspaceIds, equals(['ws-personal', 'ws-work']));

      final out = entry.toJson();
      expect(out['__workspaceIds'], equals(['ws-personal', 'ws-work']));
    });
  });
}
