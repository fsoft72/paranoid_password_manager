import 'dart:collection';

import 'package:get/get.dart';

import '../config/template_field_types.dart';
import '../utils.dart';
import 'entry_field.dart';
import 'form_template.dart';

// ignore_for_file: constant_identifier_names

const _K_ID = '__id';
const _K_TITLE = '__title';
const _K_ICON = '__icon';
const _K_ICON_COLOR = '__iconColor';
const _K_WORKSPACES = '__workspaceIds';
const _K_TAGS = '__tags';
const _K_CREATED = '__created';
const _K_UPDATED = '__updated';
const _K_FIELDS = '__fields';

/// Canonical form of a tag: trimmed and always lower case.
String normalizeTag(String tag) => tag.trim().toLowerCase();

/// A self-describing vault entry (data format 2).
///
/// On disk every metadata key starts with `__` and every other key is a field
/// object; `__fields` holds the field order. Byte compatible with desktop-rs
/// `VaultEntry` (see the design spec for the shape).
class VaultEntry {
  /// Unique id (UUID v4).
  String id;

  /// Entry title.
  String title;

  /// Icon name, null when none.
  String? icon;

  /// Icon color (`#RRGGBB`), null when none.
  String? iconColor;

  /// Workspace IDs this entry belongs to. Empty list = unassigned.
  final RxList<String> workspaceIds = <String>[].obs;

  /// Free-form tags, always normalized by [normalizeTag] and unique.
  final RxList<String> tags = <String>[].obs;

  /// Creation time, ms since epoch UTC.
  int created;

  /// Last modification, ms since epoch UTC (sync merge key).
  int updated;

  /// Fields by key, in display order.
  final LinkedHashMap<String, EntryField> fields = LinkedHashMap<String, EntryField>();

  /// Unknown `__` metadata (and stray non-object keys), preserved on round-trip.
  final Map<String, dynamic> meta = {};

  /// A new entry without fields.
  VaultEntry({required this.title, this.icon, this.iconColor})
      : id = generateID(),
        created = DateTime.now().millisecondsSinceEpoch,
        updated = 0 {
    updated = created;
  }

  /// A new entry with the fields (empty values), icon and icon color of [template].
  factory VaultEntry.fromTemplate(FormTemplate template, String title) {
    final e = VaultEntry(title: title, icon: template.icon.value, iconColor: template.iconColor.value);
    for (final tf in template.fields) {
      e.fields[e.freeKey(tf.label)] = EntryField(
        label: tf.label,
        type: tf.type,
        sensitive: tf.sensitive || tf.type == FIELD_TYPE_PASSWORD,
        required: tf.required,
        extra: Map<String, dynamic>.from(tf.extra),
      );
    }
    return e;
  }

  /// Parses an entry; throws [FormatException] when `__id` is missing (a
  /// format 1 entry can never be mistaken for a format 2 one).
  ///
  /// Field order is `__fields` first (unknown or duplicate keys ignored), then
  /// any other field object in object order.
  factory VaultEntry.fromJson(Map<String, dynamic> json) {
    final id = json[_K_ID];
    if (id is! String) throw const FormatException('entry without __id');

    final title = json[_K_TITLE];
    final icon = json[_K_ICON];
    final iconColor = json[_K_ICON_COLOR];
    final e = VaultEntry(
      title: title is String ? title : '',
      icon: icon is String ? icon : null,
      iconColor: iconColor is String ? iconColor : null,
    );
    e.id = id;
    final created = json[_K_CREATED];
    final updated = json[_K_UPDATED];
    e.created = created is int ? created : 0;
    e.updated = updated is int ? updated : 0;

    final ws = json[_K_WORKSPACES];
    if (ws != null && ws is! List) throw const FormatException('__workspaceIds must be a list');
    if (ws is List) {
      for (final w in ws) {
        if (w is! String) throw const FormatException('__workspaceIds must hold strings');
        e.workspaceIds.add(w);
      }
    }

    final rawTags = json[_K_TAGS];
    if (rawTags != null && rawTags is! List) throw const FormatException('__tags must be a list');
    if (rawTags is List) {
      for (final t in rawTags) {
        if (t is! String) throw const FormatException('__tags must hold strings');
        e.addTag(t);
      }
    }

    final rawOrder = json[_K_FIELDS];
    final order = rawOrder is List ? rawOrder.whereType<String>().toList() : <String>[];

    // Every non-metadata object is a field; anything else is kept verbatim.
    const known = {_K_ID, _K_TITLE, _K_ICON, _K_ICON_COLOR, _K_WORKSPACES, _K_TAGS, _K_CREATED, _K_UPDATED, _K_FIELDS};
    final found = LinkedHashMap<String, EntryField>();
    for (final kv in json.entries) {
      if (known.contains(kv.key)) continue;
      final v = kv.value;
      if (kv.key.startsWith(META_PREFIX) || v is! Map) {
        e.meta[kv.key] = v;
        continue;
      }
      try {
        found[kv.key] = EntryField.fromJson(Map<String, dynamic>.from(v));
      } on FormatException catch (err) {
        throw FormatException('field ${kv.key}: ${err.message}');
      }
    }
    for (final k in order) {
      final f = found.remove(k);
      if (f != null) e.fields[k] = f;
    }
    e.fields.addAll(found);
    return e;
  }

  /// Serializes the entry in the format 2 shape (metadata first, then
  /// `__fields`, then the field objects).
  Map<String, dynamic> toJson() {
    return {
      _K_ID: id,
      _K_TITLE: title,
      _K_ICON: icon,
      _K_ICON_COLOR: iconColor,
      _K_WORKSPACES: workspaceIds.toList(),
      // Written only when present, so entries without tags keep their shape.
      if (tags.isNotEmpty) _K_TAGS: tags.toList(),
      _K_CREATED: created,
      _K_UPDATED: updated,
      for (final m in meta.entries)
        if (!fields.containsKey(m.key)) m.key: m.value,
      _K_FIELDS: fields.keys.toList(),
      for (final f in fields.entries) f.key: f.value.toJson(),
    };
  }

  /// Deep copy (same id), used as the working copy of the entry editor.
  VaultEntry copy() => VaultEntry.fromJson(toJson());

  /// A key derived from [label] that no field of this entry uses yet.
  String freeKey(String label) => makeKey(label, fields.keys);

  /// Value of the field [key] (empty when missing).
  String value(String key) => fields[key]?.value ?? '';

  /// Appends an empty field and returns its key.
  ///
  /// Throws [ArgumentError] with the [validateLabel] message when the label is invalid.
  String addField(String label, String type) {
    final error = validateLabel(label);
    if (error != null) throw ArgumentError(error);
    final trimmed = label.trim();
    final key = freeKey(trimmed);
    fields[key] = EntryField(label: trimmed, type: type);
    return key;
  }

  /// Changes the label of [key]; the key itself never changes.
  ///
  /// Throws [ArgumentError] when the label is invalid or the field unknown.
  void renameField(String key, String label) {
    final error = validateLabel(label);
    if (error != null) throw ArgumentError(error);
    final f = fields[key];
    if (f == null) throw ArgumentError('Unknown field $key');
    f.label = label.trim();
  }

  /// Changes the type of [key], keeping its value. Switching to `password`
  /// makes the field sensitive; switching away leaves `sensitive` as it was.
  void setFieldType(String key, String type) {
    final f = fields[key];
    if (f == null) return;
    f.type = type;
    if (type == FIELD_TYPE_PASSWORD) f.sensitive = true;
  }

  /// Deletes the field [key] and its value.
  void removeField(String key) {
    fields.remove(key);
  }

  /// Moves the field [key] to [newIndex] (clamped to the valid range).
  void moveField(String key, int newIndex) {
    if (!fields.containsKey(key)) return;
    final keys = fields.keys.toList()..remove(key);
    keys.insert(newIndex.clamp(0, keys.length), key);
    final reordered = {for (final k in keys) k: fields[k]!};
    fields
      ..clear()
      ..addAll(reordered);
  }

  /// Labels of the required fields that are still empty (sections excluded).
  List<String> missingRequired() {
    return fields.values
        .where((f) => f.required && f.type != FIELD_TYPE_SECTION && f.value.trim().isEmpty)
        .map((f) => f.label)
        .toList();
  }

  /// Adds [tag] in its normalized form. Returns false when it is empty or
  /// already present.
  bool addTag(String tag) {
    final t = normalizeTag(tag);
    if (t.isEmpty || tags.contains(t)) return false;
    tags.add(t);
    return true;
  }

  /// True when the entry has [tag] (compared in its normalized form).
  bool hasTag(String tag) => tags.contains(normalizeTag(tag));

  /// Case-insensitive match on title, tags, non-sensitive field values and the
  /// labels of fields that hold a value (a label is never secret, so the
  /// labels of sensitive fields match too). A `password` field is never
  /// matched by value, even with `sensitive` unticked.
  bool match(String query) {
    final q = query.trim().toLowerCase();
    if (title.toLowerCase().contains(q)) return true;
    if (tags.any((t) => t.contains(q))) return true;
    for (final f in fields.values) {
      if (f.value.isEmpty) continue;
      if (f.label.toLowerCase().contains(q)) return true;
      if (f.sensitive || f.type == FIELD_TYPE_PASSWORD) continue;
      if (f.value.toLowerCase().contains(q)) return true;
    }
    return false;
  }

  /// Marks the entry as modified now.
  void touch() {
    updated = DateTime.now().millisecondsSinceEpoch;
  }

  /// Sets the icon name and color.
  void setIcon(String? iconName, [String? color]) {
    icon = iconName;
    iconColor = color;
  }
}
