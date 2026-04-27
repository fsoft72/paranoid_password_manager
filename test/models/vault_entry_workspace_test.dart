import 'package:flutter_test/flutter_test.dart';
import 'package:paranoid_password_manager/models/vault_entry.dart';

void main() {
  group('VaultEntry workspaceIds', () {
    test('legacy JSON without workspaceIds defaults to empty list', () {
      final json = {
        'id': 'e1',
        'title': 'GitHub',
        'idTemplate': 'tpl-website',
        'values': <String, String>{},
        'customFields': <dynamic>[],
        'icon': null,
        'iconColor': null,
        'lastModified': 1700000000000,
      };
      final entry = VaultEntry.fromJson(json);
      expect(entry.workspaceIds, isEmpty);
    });

    test('round-trip preserves workspaceIds via JSON', () {
      final json = {
        'id': 'e2',
        'title': 'Email',
        'idTemplate': 'tpl-email',
        'values': <String, String>{},
        'customFields': <dynamic>[],
        'icon': null,
        'iconColor': null,
        'lastModified': 1700000000000,
        'workspaceIds': ['ws-personal', 'ws-work'],
      };
      final entry = VaultEntry.fromJson(json);
      expect(entry.workspaceIds, equals(['ws-personal', 'ws-work']));

      final out = entry.toJson();
      expect(out['workspaceIds'], equals(['ws-personal', 'ws-work']));
    });
  });
}
