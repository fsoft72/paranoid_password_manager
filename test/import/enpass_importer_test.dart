import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:paranoid_password_manager/config/template_field_types.dart';
import 'package:paranoid_password_manager/import/enpass_importer.dart';
import 'package:paranoid_password_manager/import/import_service.dart';
import 'package:paranoid_password_manager/models/entry_field.dart';

Map<String, dynamic> _field(String label, String type, String value, {int order = 1, int sensitive = 0, int deleted = 0}) =>
    {'label': label, 'type': type, 'value': value, 'order': order, 'sensitive': sensitive, 'deleted': deleted};

String _export(List<Map<String, dynamic>> items) => jsonEncode({
      'folders': [
        {'uuid': 'f1', 'title': 'Work'}
      ],
      'items': items,
    });

void main() {
  const importer = EnpassImporter();

  test('parses fields, folders, note and skips empty values', () {
    final result = importer.parse(_export([
      {
        'title': ' Mail ',
        'category_name': 'Login',
        'folders': ['f1'],
        'note': 'hello',
        'fields': [
          _field('Password', 'password', 'secret', order: 2, sensitive: 1),
          _field('User', 'email', 'a@b.c', order: 1),
          _field('Empty', 'text', '', order: 3),
          _field('Gone', 'text', 'x', order: 4, deleted: 1),
        ],
      }
    ]));

    final item = result.items.single;
    expect(item.title, 'Mail');
    expect(item.categoryName, 'Login');
    expect(item.folderNames, ['Work']);
    expect(item.fields.map((f) => f.name), ['User', 'Password', ENPASS_NOTE_LABEL]);
    expect(item.fields[1].sensitive, isTrue);
  });

  test('keeps a section only when followed by a value', () {
    final result = importer.parse(_export([
      {
        'title': 'T',
        'fields': [
          _field('S1', 'section', '', order: 1),
          _field('A', 'text', '', order: 2),
          _field('S2', 'section', '', order: 3),
          _field('B', 'url', 'http://x', order: 4),
        ],
      }
    ]));

    final fields = result.items.single.fields;
    expect(fields.map((f) => f.name), ['S2', 'B']);
    expect(fields.first.type, FIELD_TYPE_SECTION);
    expect(fields.last.type, FIELD_TYPE_URL);
  });

  test('skips trashed and archived items', () {
    final result = importer.parse(_export([
      {'title': 'a', 'trashed': 1},
      {'title': 'b', 'archived': 1},
      {'title': 'c'},
    ]));

    expect(result.items.map((i) => i.title), ['c']);
    expect(result.skippedTrashed, 1);
    expect(result.skippedArchived, 1);
    expect(result.items.single.categoryName, ENPASS_DEFAULT_CATEGORY);
  });

  test('imports attachments', () {
    final result = importer.parse(_export([
      {
        'title': 'a',
        'attachments': [
          {'name': 'k.jks', 'data': 'AAAA'},
          {'name': 'empty', 'data': ''},
        ],
      }
    ]));

    expect(result.items.single.attachments.single.name, 'k.jks');
  });

  test('rejects invalid input', () {
    expect(() => importer.parse('nope'), throwsFormatException);
    expect(() => importer.parse('{"a":1}'), throwsFormatException);
  });

  test('maps the Enpass password type to password', () {
    final result = importer.parse(_export([
      {
        'title': 'T',
        'fields': [_field('Pin', 'password', '1234')],
      }
    ]));
    expect(result.items.single.fields.single.type, FIELD_TYPE_PASSWORD);
  });

  test('builds self-describing entries without templates', () {
    final result = importer.parse(_export([
      {
        'title': ' Mail ',
        'category_name': 'Login',
        'folders': ['f1'],
        'note': 'hi',
        'fields': [
          _field('Password', 'password', 'pw', order: 2),
          _field('User', 'email', 'a@b.c', order: 1),
          _field('Empty', 'text', '', order: 3),
          _field('Secret', 'text', 's3', order: 4, sensitive: 1),
        ],
        'attachments': [
          {'name': 'Key.jks', 'data': 'AAAA'},
        ],
      }
    ]));

    final e = buildImportEntry(result.items.single);
    expect(e.title, 'Mail');
    final labels = e.fields.values.map((f) => f.label).toList();
    expect(labels, ['User', 'Password', 'Secret', ENPASS_NOTE_LABEL, 'Key.jks']);
    EntryField byLabel(String l) => e.fields.values.firstWhere((f) => f.label == l);
    expect(byLabel('User').value, 'a@b.c');
    expect(byLabel('User').type, FIELD_TYPE_TEXT);
    expect(byLabel('Password').type, FIELD_TYPE_PASSWORD);
    expect(byLabel('Password').sensitive, isTrue);
    expect(byLabel('Secret').type, FIELD_TYPE_PASSWORD);
    expect(byLabel('Secret').sensitive, isTrue);
    expect(byLabel('Key.jks').type, FIELD_TYPE_FILE);
    expect(byLabel('Key.jks').value, 'AAAA');
    expect(labels.contains('Empty'), isFalse);
    expect(e.fields.keys.every((k) => !k.startsWith('__')), isTrue);
  });

  test('keeps imported sections with an empty value', () {
    final result = importer.parse(_export([
      {
        'title': 'T',
        'fields': [
          _field('Head', 'section', '', order: 1),
          _field('B', 'url', 'http://x', order: 2),
        ],
      }
    ]));
    final e = buildImportEntry(result.items.single);
    expect(e.fields.values.map((f) => '${f.label}:${f.type}:${f.value}'), ['Head:section:', 'B:url:http://x']);
  });

  test('sanitizes reserved and duplicate labels', () {
    final result = importer.parse(_export([
      {
        'title': 'X',
        'fields': [
          _field('__id', 'text', 'a', order: 1),
          _field('Name', 'text', 'b', order: 2),
          _field('name', 'text', 'c', order: 3),
          _field('__', 'text', 'd', order: 4),
        ],
      }
    ]));
    final e = buildImportEntry(result.items.single);
    expect(e.fields.keys, ['id', 'name', 'name1', 'field']);
    expect(e.fields.values.every((f) => validateLabel(f.label) == null), isTrue);
    expect(e.fields.values.map((f) => f.value), ['a', 'b', 'c', 'd']);
  });
}
