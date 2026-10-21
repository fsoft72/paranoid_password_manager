import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:paranoid_password_manager/models/data_migration.dart';
import 'package:paranoid_password_manager/models/form_template.dart';
import 'package:paranoid_password_manager/models/sync_manifest.dart';
import 'package:paranoid_password_manager/models/template_manager.dart';
import 'package:paranoid_password_manager/models/vault.dart';
import 'package:paranoid_password_manager/models/vault_entry.dart';
import 'package:paranoid_password_manager/sync/sync_engine.dart';

/// Data format 2 in persistence and sync (pure helpers only, no disk or network).
const _FIXTURE_DIR = 'desktop-rs/fixtures/migration';

String _raw(String name) => File('$_FIXTURE_DIR/$name').readAsStringSync();

void main() {
  group('SyncManifest.format', () {
    test('missing format means 1', () {
      final m = SyncManifest.fromJson({'version': 3, 'lastModified': 1, 'deviceId': 'd'});
      expect(m.format, 1);
      expect(SyncManifest().format, 1);
    });

    test('round-trips format', () {
      final m = SyncManifest(version: 2, format: DATA_FORMAT);
      final back = SyncManifest.fromJsonString(m.toJsonString());
      expect(back.format, DATA_FORMAT);
      expect(jsonDecode(m.toJsonString())['format'], 2);
    });

    test('isFormatTooNew', () {
      expect(isFormatTooNew(SyncManifest(format: 1)), isFalse);
      expect(isFormatTooNew(SyncManifest(format: DATA_FORMAT)), isFalse);
      expect(isFormatTooNew(SyncManifest(format: DATA_FORMAT + 1)), isTrue);
    });
  });

  group('decodeRemote', () {
    test('refuses format 3 with the exact message', () {
      final v3 = jsonEncode({'format': 3, 'entries': []});
      final t3 = jsonEncode({'format': 3, 'templates': []});
      for (final pair in [
        [v3, _raw('v2_templates.json')],
        [_raw('v2_vault.json'), t3],
      ]) {
        expect(
          () => decodeRemote(pair[0], pair[1]),
          throwsA(isA<SyncException>().having((e) => e.message, 'message', FORMAT_TOO_NEW_MESSAGE)),
        );
      }
    });

    test('migrates a format 1 remote', () {
      final d = decodeRemote(_raw('v1_vault.json'), _raw('v1_templates.json'));
      expect(d.migrated, isTrue);
      expect(d.entries.length, 4);
      expect(d.templates.length, 2);
    });

    test('format 2 remote is not migrated', () {
      final d = decodeRemote(_raw('v2_vault.json'), _raw('v2_templates.json'));
      expect(d.migrated, isFalse);
      expect(d.entries.first.title, 'Zürich Bank ☕');
    });
  });

  group('payload writers', () {
    test('Vault.entriesToJSON writes format 2', () {
      final vault = Vault();
      vault.entries.add(VaultEntry(title: 'x'));
      final j = jsonDecode(vault.entriesToJSON()) as Map<String, dynamic>;
      expect(j['format'], DATA_FORMAT);
      expect((j['entries'] as List).single['__title'], 'x');
      final d = decodePayload(vault.entriesToJSON(), null);
      expect(d.migrated, isFalse);
      expect(d.entries.single.title, 'x');
    });

    test('TemplateManager payload writes format 2 and reads it back', () {
      final tm = TemplateManager();
      for (final t in FormTemplate.defaults()) {
        tm.addTemplate(t);
      }
      final j = jsonDecode(tm.toPayloadJson()) as Map<String, dynamic>;
      expect(j['format'], DATA_FORMAT);
      expect((j['templates'] as List).length, 2);

      final other = TemplateManager();
      other.fromJSONAppend(tm.toPayloadJson(), true);
      expect(other.templates.map((t) => t.id), containsAll(['website', 'email']));
    });

    test('TemplateManager.fromJSONAppend refuses format 1 and newer formats', () {
      final tm = TemplateManager();
      expect(() => tm.fromJSONAppend(_raw('v1_templates.json'), true), throwsFormatException);
      expect(
        () => tm.fromJSONAppend(jsonEncode({'format': 3, 'templates': []}), true),
        throwsA(isA<DataFormatTooNewException>()),
      );
      expect(tm.templates, isEmpty);
    });
  });
}
