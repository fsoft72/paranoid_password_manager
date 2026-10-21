import 'dart:convert';

import '../config/template_field_types.dart';
import 'import_models.dart';

/// Label used for the field that holds the Enpass item note.
const ENPASS_NOTE_LABEL = 'Notes';

/// Fallback label for fields without a label.
const ENPASS_UNNAMED_FIELD_LABEL = 'Field';

/// Fallback category name for items without a category.
const ENPASS_DEFAULT_CATEGORY = 'Uncategorized';

/// Parses the unencrypted JSON export of Enpass.
class EnpassImporter {
  const EnpassImporter();

  /// Parses [source] (Enpass JSON export) into neutral import items.
  ///
  /// Trashed and archived items are skipped and counted.
  /// Throws [FormatException] when [source] is not a valid Enpass export.
  ImportParseResult parse(String source) {
    final dynamic root;
    try {
      root = jsonDecode(source);
    } on FormatException catch (e) {
      throw FormatException('Not a valid JSON file: ${e.message}');
    }
    if (root is! Map<String, dynamic>) throw const FormatException('Not an Enpass export: root is not an object');
    final rawItems = root['items'];
    if (rawItems is! List) throw const FormatException('Not an Enpass export: "items" list is missing');

    final folderTitles = _folderTitles(root['folders']);
    final items = <ImportItem>[];
    var skippedTrashed = 0;
    var skippedArchived = 0;

    for (final raw in rawItems) {
      if (raw is! Map<String, dynamic>) continue;
      if (_isSet(raw['trashed'])) {
        skippedTrashed++;
        continue;
      }
      if (_isSet(raw['archived'])) {
        skippedArchived++;
        continue;
      }
      items.add(_parseItem(raw, folderTitles));
    }

    return ImportParseResult(items: items, skippedTrashed: skippedTrashed, skippedArchived: skippedArchived);
  }

  /// Builds the folder uuid -> title map.
  Map<String, String> _folderTitles(dynamic rawFolders) {
    final result = <String, String>{};
    if (rawFolders is! List) return result;
    for (final folder in rawFolders) {
      if (folder is! Map<String, dynamic>) continue;
      final uuid = folder['uuid'];
      final title = folder['title'];
      if (uuid is String && title is String && title.trim().isNotEmpty) result[uuid] = title.trim();
    }
    return result;
  }

  /// Converts a single raw Enpass item.
  ImportItem _parseItem(Map<String, dynamic> raw, Map<String, String> folderTitles) {
    final fields = _parseFields(raw['fields']);

    final note = (raw['note'] as String?) ?? '';
    if (note.trim().isNotEmpty) {
      fields.add(ImportField(name: ENPASS_NOTE_LABEL, type: FIELD_TYPE_TEXT, sensitive: false, value: note));
    }

    final folderNames = <String>[];
    final rawFolders = raw['folders'];
    if (rawFolders is List) {
      for (final uuid in rawFolders) {
        final title = folderTitles[uuid];
        if (title != null) folderNames.add(title);
      }
    }

    return ImportItem(
      title: ((raw['title'] as String?) ?? '').trim(),
      categoryName: _categoryName(raw),
      fields: fields,
      folderNames: folderNames,
      attachments: _parseAttachments(raw['attachments']),
    );
  }

  /// Returns the category display name of [raw].
  String _categoryName(Map<String, dynamic> raw) {
    final name = (raw['category_name'] as String?)?.trim() ?? '';
    if (name.isNotEmpty) return name;
    final category = (raw['category'] as String?)?.trim() ?? '';
    return category.isNotEmpty ? category : ENPASS_DEFAULT_CATEGORY;
  }

  /// Converts the Enpass field list, dropping deleted and empty fields.
  ///
  /// A section header is kept only when at least one non-empty field follows
  /// it before the next section.
  List<ImportField> _parseFields(dynamic rawFields) {
    final result = <ImportField>[];
    if (rawFields is! List) return result;

    final sorted = rawFields.whereType<Map<String, dynamic>>().where((f) => !_isSet(f['deleted'])).toList()
      ..sort((a, b) => _order(a).compareTo(_order(b)));

    ImportField? pendingSection;
    for (final raw in sorted) {
      final type = _fieldType(raw['type'] as String?);
      final label = ((raw['label'] as String?) ?? '').trim();
      final name = label.isEmpty ? ENPASS_UNNAMED_FIELD_LABEL : label;

      if (type == FIELD_TYPE_SECTION) {
        pendingSection = ImportField(name: name, type: type, sensitive: false, value: '');
        continue;
      }

      final value = (raw['value'] as String?) ?? '';
      if (value.isEmpty) continue;

      if (pendingSection != null) {
        result.add(pendingSection);
        pendingSection = null;
      }
      result.add(ImportField(name: name, type: type, sensitive: _isSet(raw['sensitive']), value: value));
    }
    return result;
  }

  /// Converts the Enpass attachment list, ignoring entries without data.
  List<ImportAttachment> _parseAttachments(dynamic rawAttachments) {
    final result = <ImportAttachment>[];
    if (rawAttachments is! List) return result;
    for (final raw in rawAttachments) {
      if (raw is! Map<String, dynamic>) continue;
      final data = raw['data'];
      if (data is! String || data.isEmpty) continue;
      final name = (raw['name'] as String?)?.trim() ?? '';
      result.add(ImportAttachment(name: name.isEmpty ? 'Attachment' : name, dataBase64: data));
    }
    return result;
  }

  /// Maps an Enpass field type to a vault field type.
  ///
  /// Enpass dates are not reliably dates (free text is common), so they map to text.
  String _fieldType(String? enpassType) {
    switch (enpassType) {
      case 'section':
        return FIELD_TYPE_SECTION;
      case 'password':
        return FIELD_TYPE_PASSWORD;
      case 'url':
        return FIELD_TYPE_URL;
      case 'numeric':
      case 'number':
        return FIELD_TYPE_NUMBER;
      default:
        return FIELD_TYPE_TEXT;
    }
  }

  /// Returns the sort position of a raw field.
  int _order(Map<String, dynamic> field) => (field['order'] as num?)?.toInt() ?? 0;

  /// True when an Enpass 0/1 flag is set.
  bool _isSet(dynamic flag) => flag == 1 || flag == true;
}
