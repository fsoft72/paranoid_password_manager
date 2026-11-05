import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:paranoid_password_manager/config/template_field_types.dart';
import 'package:paranoid_password_manager/models/entry_field.dart';
import 'package:paranoid_password_manager/models/form_template.dart';
import 'package:paranoid_password_manager/models/vault_entry.dart';

/// Self-describing entry and template models (data format 2), mirroring
/// `desktop-rs/crates/paranoid-core/tests/entry_format.rs`.
VaultEntry _loginEntry() {
  final e = VaultEntry(title: 'Example');
  final login = e.addField('Login', FIELD_TYPE_TEXT);
  final pw = e.addField('Password', FIELD_TYPE_PASSWORD);
  final url = e.addField('Site URL', FIELD_TYPE_URL);
  e.fields[login]!.value = 'info@example.com';
  e.fields[pw]!.value = 'abc123';
  e.fields[url]!.value = 'https://www.example.com';
  return e;
}

List<String> _keys(VaultEntry e) => e.fields.keys.toList();

/// Decodes [source] like a payload read from disk.
Map<String, dynamic> _obj(String source) => jsonDecode(source) as Map<String, dynamic>;

void main() {
  test('serializes spec shape', () {
    final e = _loginEntry();
    e.id = '11111111-1111-4111-8111-111111111111';
    final j = _obj(jsonEncode(e.toJson()));
    expect(j['__id'], '11111111-1111-4111-8111-111111111111');
    expect(j['__title'], 'Example');
    expect(j['__fields'], ['login', 'password', 'site_url']);
    expect(j['password']['type'], 'password');
    expect(j['password']['sensitive'], true);
    expect(j['password']['required'], false);
    expect(j['login']['sensitive'], false);
    expect(j['site_url']['label'], 'Site URL');
    expect(j['__created'], isA<int>());
    expect(j['__updated'], isA<int>());
    for (final gone in ['values', 'idTemplate', 'customFields', 'id', 'title', 'lastModified']) {
      expect(j.containsKey(gone), isFalse, reason: '$gone must not be written');
    }
  });

  test('roundtrip preserves unknown meta and field props', () {
    final e = VaultEntry.fromJson(_obj(
      '{"__id":"x","__title":"t","__created":1,"__updated":2,"__future":1,"__fields":["a"],'
      '"a":{"label":"A","type":"text","value":"v","sensitive":false,"required":false,"hint":"x"}}',
    ));
    expect(e.meta['__future'], 1);
    final back = _obj(jsonEncode(e.toJson()));
    expect(back['__future'], 1);
    expect(back['a']['hint'], 'x');
    expect(back['a']['value'], 'v');
    expect([e.created, e.updated], [1, 2]);
  });

  test('fields order follows __fields', () {
    final e = VaultEntry.fromJson(_obj(
      '{"__id":"x","__title":"t","b":{"label":"B","type":"text","value":""},'
      '"a":{"label":"A","type":"text","value":""},"__fields":["a","b"]}',
    ));
    expect(_keys(e), ['a', 'b']);
  });

  test('tolerant fields list', () {
    final e = VaultEntry.fromJson(_obj(
      '{"__id":"x","__title":"t","__fields":["a","ghost","a"],'
      '"a":{"label":"A","type":"text","value":"1"},"b":{"label":"B","type":"text","value":"2"}}',
    ));
    expect(_keys(e), ['a', 'b']);
    final back = e.toJson();
    expect(back['__fields'], ['a', 'b']);
    expect(back.containsKey('ghost'), isFalse);
  });

  test('missing field props default', () {
    final e = VaultEntry.fromJson(_obj('{"__id":"x","__fields":["a"],"a":{"label":"A"}}'));
    final a = e.fields['a']!;
    expect([a.type, a.value], ['text', '']);
    expect(a.sensitive || a.required, isFalse);
    expect(e.workspaceIds, isEmpty);
    expect(e.icon, isNull);
  });

  test('tags are lower case, unique and searchable', () {
    final e = VaultEntry(title: 'Example');
    expect(e.addTag(' Work '), isTrue);
    expect(e.addTag('WORK'), isFalse);
    expect(e.addTag('   '), isFalse);
    expect(e.tags, ['work']);
    expect(e.hasTag('WoRk'), isTrue);
    expect(e.match('WOR'), isTrue);
    expect(e.match('home'), isFalse);
  });

  test('tags round trip and are omitted when empty', () {
    final e = VaultEntry(title: 'Example');
    expect(e.toJson().containsKey('__tags'), isFalse);
    e.addTag('work');
    final json = e.toJson();
    expect(json['__tags'], ['work']);
    final back = VaultEntry.fromJson(json);
    expect(back.tags, ['work']);
    expect(back.meta, isEmpty);
  });

  test('tags are normalized when read and must be a list of strings', () {
    final e = VaultEntry.fromJson(_obj('{"__id":"a","__tags":["Work","work"," HOME "]}'));
    expect(e.tags, ['work', 'home']);
    expect(() => VaultEntry.fromJson(_obj('{"__id":"a","__tags":"work"}')), throwsFormatException);
    expect(() => VaultEntry.fromJson(_obj('{"__id":"a","__tags":[1]}')), throwsFormatException);
  });

  test('entry without id is rejected', () {
    expect(() => VaultEntry.fromJson(_obj('{"id":"x","title":"v1"}')), throwsFormatException);
  });

  test('make key cases', () {
    expect(makeKey('Site URL', []), 'site_url');
    expect(makeKey('!!!', []), 'field');
    expect(makeKey('Pässwort', []), 'p_sswort');
    expect(makeKey('__x', []), 'x');
    expect(makeKey('  IMAP  port 2 ', []), 'imap_port_2');
    expect(makeKey('Name', ['name']), 'name1');
    expect(makeKey('Name', ['name', 'name1']), 'name2');
    expect(makeKey('☕', ['field']), 'field1');
  });

  test('validate label cases', () {
    expect(validateLabel(''), isNotNull);
    expect(validateLabel('  '), isNotNull);
    expect(validateLabel('__a'), 'Labels cannot start with __');
    expect(validateLabel(' '), 'Label is required');
    expect(validateLabel('Login'), isNull);
  });

  test('rename keeps key', () {
    final e = _loginEntry();
    e.renameField('login', 'E-mail');
    expect(e.fields['login']!.label, 'E-mail');
    expect(_keys(e), ['login', 'password', 'site_url']);
    expect(() => e.renameField('login', '__bad'), throwsArgumentError);
    expect(() => e.renameField('login', ' '), throwsArgumentError);
    expect(e.fields['login']!.label, 'E-mail');
  });

  test('set type password sets sensitive', () {
    final e = _loginEntry();
    e.setFieldType('login', FIELD_TYPE_PASSWORD);
    expect(e.fields['login']!.type, 'password');
    expect(e.fields['login']!.sensitive, isTrue);
    expect(e.fields['login']!.value, 'info@example.com');
  });

  test('set type from password keeps sensitive', () {
    final e = _loginEntry();
    e.setFieldType('password', FIELD_TYPE_TEXT);
    expect(e.fields['password']!.type, 'text');
    expect(e.fields['password']!.sensitive, isTrue);
  });

  test('move field reorders', () {
    final e = _loginEntry();
    e.moveField('site_url', 0);
    expect(_keys(e), ['site_url', 'login', 'password']);
    e.moveField('site_url', 99);
    expect(_keys(e), ['login', 'password', 'site_url']);
    e.moveField('ghost', 0);
    expect(_keys(e), ['login', 'password', 'site_url']);
    e.removeField('login');
    expect(_keys(e), ['password', 'site_url']);
  });

  test('add field rejects dunder', () {
    final e = VaultEntry(title: 't');
    expect(() => e.addField('__fields', FIELD_TYPE_TEXT), throwsArgumentError);
    expect(() => e.addField('', FIELD_TYPE_TEXT), throwsArgumentError);
    expect(e.fields, isEmpty);
    expect(e.addField('Name', FIELD_TYPE_TEXT), 'name');
    expect(e.addField('name', FIELD_TYPE_TEXT), 'name1');
    expect(e.addField(' Name ', FIELD_TYPE_TEXT), 'name2');
    expect(e.fields['name2']!.label, 'Name');
  });

  test('add field error carries the validation message', () {
    final e = VaultEntry(title: 't');
    expect(
      () => e.addField('__x', FIELD_TYPE_TEXT),
      throwsA(isA<ArgumentError>().having((err) => err.message, 'message', 'Labels cannot start with __')),
    );
  });

  test('missing required lists labels', () {
    final e = _loginEntry();
    expect(e.missingRequired(), isEmpty);
    e.fields['password']!.required = true;
    e.fields['password']!.value = '  ';
    final s = e.addField('Head', FIELD_TYPE_SECTION);
    e.fields[s]!.required = true;
    expect(e.missingRequired(), ['Password']);
  });

  test('from template copies fields and icon', () {
    final web = FormTemplate.defaults().first;
    web.setIcon('web', '#3E6AE6');
    final e = VaultEntry.fromTemplate(web, 'My site');
    expect(e.title, 'My site');
    expect(_keys(e), ['name', 'url', 'username', 'password']);
    expect(e.fields.values.every((f) => f.value.isEmpty), isTrue);
    expect(e.fields['password']!.type, 'password');
    expect(e.fields['password']!.sensitive, isTrue);
    expect(e.fields['url']!.label, 'URL');
    expect(e.icon, web.icon.value);
    expect(e.iconColor, web.iconColor.value);
    expect(e.id, isNotEmpty);

    final dup = FormTemplate(templateName: 'dup');
    dup.add(label: 'Name');
    dup.add(label: 'Name');
    dup.add(label: '!!!', type: FIELD_TYPE_SECTION);
    expect(_keys(VaultEntry.fromTemplate(dup, 'x')), ['name', 'name1', 'field']);
  });

  test('from entry drops values', () {
    final e = _loginEntry();
    e.fields['password']!.required = true;
    e.icon = 'web';
    final t = FormTemplate.fromEntry(e, 'Login');
    expect(t.name.value, 'Login');
    expect(t.icon.value, 'web');
    expect(t.fields.map((f) => f.label), ['Login', 'Password', 'Site URL']);
    expect(t.fields[1].type, 'password');
    expect(t.fields[1].sensitive && t.fields[1].required, isTrue);
    final j = t.toJson();
    expect(jsonEncode(j).contains('abc123'), isFalse);
    final first = (j['fields'] as List).first as Map<String, dynamic>;
    expect(first.containsKey('value'), isFalse);
    expect(first.containsKey('id'), isFalse);
    expect(t.id, isNot(e.id));
  });

  test('template field defaults', () {
    final p = TemplateField(label: 'Pin', type: FIELD_TYPE_PASSWORD);
    expect(p.sensitive && !p.required, isTrue);
    expect(TemplateField(label: 'Name', type: FIELD_TYPE_TEXT).sensitive, isFalse);
    expect(templateFieldTypes.length, 8);
    expect(
      templateFieldTypes.map((t) => '${t['name']}:${t['type']}'),
      [
        'Section Title:section',
        'Text:text',
        'Text Area:textarea',
        'Password:password',
        'URL:url',
        'Date:date',
        'Number:number',
        'File:file',
      ],
    );
  });

  test('default templates new shape', () {
    final d = FormTemplate.defaults();
    expect(d.map((t) => t.id), ['website', 'email']);
    final j = _obj(jsonEncode(d[0].toJson()));
    expect(
      (j['fields'] as List)[3],
      {'label': 'Password', 'type': 'password', 'sensitive': true, 'required': false},
    );
    expect(d[0].fields.map((f) => f.label), ['Name', 'URL', 'Username', 'Password']);
    expect(d[0].fields[1].type, 'url');
    expect(d[1].fields.map((f) => f.label), ['Email', 'Password', 'IMAP', 'SMTP', 'IMAP port', 'SMTP port']);
    expect(d[1].fields[4].type, 'number');
  });

  test('template roundtrip keeps unknown keys', () {
    final t = FormTemplate.fromJson(_obj(
      '{"id":"s","name":"server","fields":[{"label":"Host","type":"url","sensitive":false,"required":true,"hint":1}],'
      '"icon":null,"iconColor":null,"preferred":false,"lastModified":5,"futureKey":{"kept":true}}',
    ));
    final back = _obj(jsonEncode(t.toJson()));
    expect(back['futureKey'], {'kept': true});
    expect((back['fields'] as List).first, {'label': 'Host', 'type': 'url', 'sensitive': false, 'required': true, 'hint': 1});
    expect(back['lastModified'], 5);
  });

  test('matches skips sensitive values but matches labels', () {
    final e = _loginEntry();
    e.addField('Recovery phrase', FIELD_TYPE_TEXT);
    expect(e.match('EXAMPLE'), isTrue);
    expect(e.match('info@'), isTrue);
    expect(e.match('abc123'), isFalse);
    expect(e.match('passw'), isTrue);
    expect(e.match('recovery'), isFalse);
    // a password value never matches, even with sensitive unticked
    final pin = e.addField('PIN', FIELD_TYPE_PASSWORD);
    e.fields[pin]!.value = '9876';
    e.fields[pin]!.sensitive = false;
    expect(e.match('9876'), isFalse);
    expect(e.match('pin'), isTrue);
  });

  test('touch updates timestamp', () {
    final e = VaultEntry(title: 't');
    e.updated = 1;
    e.touch();
    expect(e.updated, greaterThan(1));
  });

  test('copy is independent', () {
    final e = _loginEntry();
    final c = e.copy();
    c.fields['login']!.value = 'changed';
    c.workspaceIds.add('w');
    expect(e.fields['login']!.value, 'info@example.com');
    expect(e.workspaceIds, isEmpty);
    expect(c.id, e.id);
  });
}
