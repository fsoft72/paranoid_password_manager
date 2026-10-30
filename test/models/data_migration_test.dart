import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paranoid_password_manager/config/template_field_types.dart';
import 'package:paranoid_password_manager/models/data_migration.dart';
import 'package:paranoid_password_manager/models/tombstone.dart';
import 'package:paranoid_password_manager/models/vault_entry.dart';

/// Data format 1 -> 2 migration against the fixtures shared with desktop-rs
/// (`desktop-rs/fixtures/migration/`, also checked by `tests/migration.rs`).
const _FIXTURE_DIR = 'desktop-rs/fixtures/migration';

String _raw(String name) => File('$_FIXTURE_DIR/$name').readAsStringSync();

Map<String, dynamic> _json(String name) => jsonDecode(_raw(name)) as Map<String, dynamic>;

/// Round-trips [value] through the JSON encoder (normalizes map types).
dynamic _norm(dynamic value) => jsonDecode(jsonEncode(value));

VaultEntry _tied(String title) {
  final e = VaultEntry(title: title);
  e.id = 'same';
  e.updated = 5;
  return e;
}

void main() {
  test('fixture v1 migrates to v2', () {
    final out = migrateV1(_json('v1_vault.json'), _json('v1_templates.json'));
    expect(_norm(out.vault), _json('v2_vault.json'));
    expect(_norm(out.templates), _json('v2_templates.json'));
    // Same key order as the Rust output, not only the same maps.
    expect(jsonEncode(out.vault), jsonEncode(_json('v2_vault.json')));
    expect(jsonEncode(out.templates), jsonEncode(_json('v2_templates.json')));
  });

  test('migrated fixture keeps every non-empty value', () {
    final v1 = _json('v1_vault.json');
    final v2 = migrateV1(v1, _json('v1_templates.json')).vault;
    final oldEntries = v1['entries'] as List;
    final newEntries = v2['entries'] as List;
    for (var i = 0; i < oldEntries.length; i++) {
      final want = ((oldEntries[i]['values'] as Map).values.whereType<String>().where((s) => s.isNotEmpty).toList())
        ..sort();
      final e = VaultEntry.fromJson(_norm(newEntries[i]) as Map<String, dynamic>);
      final got = e.fields.values.map((f) => f.value).where((s) => s.isNotEmpty).toList()..sort();
      expect(got, want, reason: '${oldEntries[i]['id']}');
    }
  });

  test('payload format defaults to one', () {
    expect(payloadFormat({'entries': []}), 1);
    expect(payloadFormat({'format': 2, 'entries': []}), 2);
    expect(DATA_FORMAT, 2);
  });

  test('decodePayload marks migrated', () {
    final d = decodePayload(_raw('v1_vault.json'), _raw('v1_templates.json'));
    expect(d.migrated, isTrue);
    expect(d.entries.length, 4);
    expect(d.templates.length, 2);
    expect(d.entries[0].fields['password']!.type, FIELD_TYPE_PASSWORD);
    expect(d.templates[1].fields[1].type, FIELD_TYPE_URL);
    expect(d.templates[1].extra['futureKey'], {'kept': true});
  });

  test('decodePayload v2 not migrated', () {
    var d = decodePayload(_raw('v2_vault.json'), _raw('v2_templates.json'));
    expect(d.migrated, isFalse);
    expect(d.entries.length, 4);
    expect(d.entries[1].title, 'Server');
    d = decodePayload(_raw('v2_vault.json'), '');
    expect(d.migrated || d.templates.isNotEmpty, isFalse);
    d = decodePayload(_raw('v2_vault.json'), null);
    expect(d.migrated || d.templates.isNotEmpty, isFalse);
    d = decodePayload('', '');
    expect(d.entries.isEmpty && !d.migrated, isTrue);
  });

  test('decodePayload v2 round-trips byte compatible JSON', () {
    final d = decodePayload(_raw('v2_vault.json'), _raw('v2_templates.json'));
    expect(_norm({'format': DATA_FORMAT, 'entries': d.entries.map((e) => e.toJson()).toList()}), _json('v2_vault.json'));
    expect(
      _norm({'format': DATA_FORMAT, 'templates': d.templates.map((t) => t.toJson()).toList()}),
      _json('v2_templates.json'),
    );
  });

  test('decodePayload v2 vault with v1 templates', () {
    // The only intermediate state an interrupted write or upload can leave:
    // the entries are kept and the templates are migrated on their own.
    final d = decodePayload(_raw('v2_vault.json'), _raw('v1_templates.json'));
    expect(d.migrated, isTrue);
    expect(_norm(d.entries.map((e) => e.toJson()).toList()), _json('v2_vault.json')['entries']);
    expect(_norm(d.templates.map((t) => t.toJson()).toList()), _json('v2_templates.json')['templates']);
  });

  test('refuses format 3', () {
    final v3 = jsonEncode({'format': 3, 'entries': []});
    final t2 = jsonEncode({'format': 2, 'templates': []});
    final t3 = jsonEncode({'format': 3, 'templates': []});
    for (final pair in [
      [v3, t2],
      [_raw('v2_vault.json'), t3],
    ]) {
      expect(
        () => decodePayload(pair[0], pair[1]),
        throwsA(isA<DataFormatTooNewException>().having((e) => e.toString(), 'message', FORMAT_TOO_NEW_MESSAGE)),
      );
    }
    expect(FORMAT_TOO_NEW_MESSAGE, 'Synced data was written by a newer version of Paranoid: update the app.');
  });

  test('orphans become sensitive text fields', () {
    final vault = {
      'entries': [
        {
          'id': 'o',
          'title': 't',
          'idTemplate': 'gone',
          'lastModified': 7,
          'values': {'k1': 'one', 'k2': '', 'k3': 'three'},
          'customFields': [
            {'id': 'k3', 'name': 'known', 'type': 'text', 'sensitive': false},
          ],
        }
      ],
    };
    final v2 = migrateV1(vault, {'templates': []}).vault;
    final e = VaultEntry.fromJson(_norm((v2['entries'] as List).first) as Map<String, dynamic>);
    expect(e.fields.values.map((f) => f.label), ['Known', 'Field 1']);
    final orphan = e.fields['field_1']!;
    expect([orphan.type, orphan.value], ['text', 'one']);
    expect(orphan.sensitive && !orphan.required, isTrue);
    expect([e.created, e.updated], [7, 7]);
  });

  test('mergeEntries tie-break symmetric', () {
    final a = _tied('alpha');
    final b = _tied('beta');
    final ab = mergeEntries([a], [b], []);
    final ba = mergeEntries([b], [a], []);
    expect(ab.single, same(ba.single));
    final want = tieBreakHash(a).compareTo(tieBreakHash(b)) > 0 ? 'alpha' : 'beta';
    expect(ab.single.title, want);

    // a newer timestamp still wins regardless of the hash
    final newer = _tied('loser-by-hash')..updated = 6;
    expect(mergeEntries([a], [newer], []).single.updated, 6);
    expect(mergeEntries([newer], [b], []).single.updated, 6);
  });

  test('mergeEntries applies entry tombstones', () {
    final a = _tied('alpha');
    final dead = Tombstone(id: 'same', type: TOMBSTONE_TYPE_ENTRY, deletedAt: 5);
    expect(mergeEntries([a], [], [dead]), isEmpty);
    final alive = Tombstone(id: 'same', type: TOMBSTONE_TYPE_ENTRY, deletedAt: 4);
    expect(mergeEntries([a], [], [alive]).single, same(a));
    final otherType = Tombstone(id: 'same', type: TOMBSTONE_TYPE_TEMPLATE, deletedAt: 9);
    expect(mergeEntries([a], [], [otherType]).single, same(a));
  });

  test('tie break hash uses the canonical string', () {
    final e = VaultEntry.fromJson(_json('tiebreak.json')['a'] as Map<String, dynamic>);
    const canonical = 'Tie ☕\nweb\n\nw1,w2\n'
        'login\tLogin\ttext\tme@x.ch\t0\t0\n'
        'password\tPassword\tpassword\tp\tw\n€\t1\t1\n';
    expect(tieBreakHash(e), sha256.convert(utf8.encode(canonical)).toString());
    expect(tieBreakHash(e), 'e82bf47c25d2cd0d8cb72f5167101d17346e4a9788e496c285c1eb2d71a75ec2');
  });

  test('tie break hash ignores missing tags and sorts present ones', () {
    final e = VaultEntry.fromJson(_json('tiebreak.json')['a'] as Map<String, dynamic>);
    final base = tieBreakHash(e);
    e.addTag('work');
    e.addTag('home');
    const canonical = 'Tie ☕\nweb\n\nw1,w2\nhome,work\n'
        'login\tLogin\ttext\tme@x.ch\t0\t0\n'
        'password\tPassword\tpassword\tp\tw\n€\t1\t1\n';
    expect(tieBreakHash(e), isNot(base));
    expect(tieBreakHash(e), sha256.convert(utf8.encode(canonical)).toString());
  });

  test('tiebreak fixture picks the same winner as Rust', () {
    final f = _json('tiebreak.json');
    final a = VaultEntry.fromJson(f['a'] as Map<String, dynamic>);
    final b = VaultEntry.fromJson(f['b'] as Map<String, dynamic>);
    expect([a.id, a.updated], [b.id, b.updated]);
    expect(f['winner'], anyOf('a', 'b'));
    final winner = f['winner'] == 'a' ? a : b;
    expect(mergeEntries([a], [b], []).single, same(winner));
    expect(mergeEntries([b], [a], []).single, same(winner));
  });
}
