import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:paranoid_password_manager/config/template_field_types.dart';
import 'package:paranoid_password_manager/import/enpass_importer.dart';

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
}
