import 'package:flutter_test/flutter_test.dart';
import 'package:paranoid_password_manager/models/workspace.dart';
import 'package:paranoid_password_manager/models/workspace_exceptions.dart';
import 'package:paranoid_password_manager/models/workspace_vault.dart';

void main() {
  late WorkspaceVault vault;

  setUp(() {
    vault = WorkspaceVault();
  });

  group('WorkspaceVault.create', () {
    test('creates a workspace with the given name', () {
      final ws = vault.create('Personal');
      expect(ws.name.value, equals('Personal'));
      expect(vault.workspaces.length, equals(1));
    });

    test('trims surrounding whitespace before storing', () {
      final ws = vault.create('  Work  ');
      expect(ws.name.value, equals('Work'));
    });

    test('rejects empty name', () {
      expect(() => vault.create(''), throwsA(isA<WorkspaceNameInvalidException>()));
    });

    test('rejects whitespace-only name', () {
      expect(() => vault.create('   '), throwsA(isA<WorkspaceNameInvalidException>()));
    });

    test('rejects duplicate name (case-insensitive)', () {
      vault.create('Work');
      expect(() => vault.create('work'), throwsA(isA<WorkspaceNameDuplicateException>()));
      expect(() => vault.create('WORK'), throwsA(isA<WorkspaceNameDuplicateException>()));
    });

    test('keeps workspaces sorted alphabetically (case-insensitive)', () {
      vault.create('Work');
      vault.create('archive');
      vault.create('Personal');
      expect(vault.workspaces.map((w) => w.name.value).toList(),
          equals(['archive', 'Personal', 'Work']));
    });
  });

  group('WorkspaceVault.rename', () {
    test('renames an existing workspace', () {
      final ws = vault.create('Work');
      vault.rename(ws.id, 'Office');
      expect(ws.name.value, equals('Office'));
    });

    test('rejects rename to empty', () {
      final ws = vault.create('Work');
      expect(() => vault.rename(ws.id, '   '),
          throwsA(isA<WorkspaceNameInvalidException>()));
    });

    test('rejects rename collision with another workspace', () {
      final a = vault.create('Work');
      vault.create('Personal');
      expect(() => vault.rename(a.id, 'personal'),
          throwsA(isA<WorkspaceNameDuplicateException>()));
    });

    test('allows renaming to same name (case-only change)', () {
      final ws = vault.create('Work');
      vault.rename(ws.id, 'WORK');
      expect(ws.name.value, equals('WORK'));
    });

    test('throws StateError if id not found', () {
      expect(() => vault.rename('missing-id', 'X'), throwsStateError);
    });
  });

  group('WorkspaceVault.byId / nameExists', () {
    test('byId returns workspace or null', () {
      final ws = vault.create('Work');
      expect(vault.byId(ws.id), same(ws));
      expect(vault.byId('nope'), isNull);
    });

    test('nameExists is case-insensitive and supports excludeId', () {
      final ws = vault.create('Work');
      expect(vault.nameExists('work'), isTrue);
      expect(vault.nameExists('WORK', excludeId: ws.id), isFalse);
      expect(vault.nameExists('other'), isFalse);
    });
  });

  group('WorkspaceVault toJson / fromJson', () {
    test('round-trips workspaces and version', () {
      vault.create('Work');
      vault.create('Personal');
      final json = vault.toJson();

      final restored = WorkspaceVault();
      restored.fromJson(json);

      expect(restored.workspaces.length, equals(2));
      expect(restored.workspaces.map((w) => w.name.value).toList(),
          equals(['Personal', 'Work'])); // alphabetical
    });

    test('fromJson with empty / missing workspaces yields empty list', () {
      final restored = WorkspaceVault();
      restored.fromJson('{"version":1,"workspaces":[]}');
      expect(restored.workspaces, isEmpty);
    });
  });
}
