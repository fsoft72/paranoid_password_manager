/// Data format versions of the `vault` / `templates` payloads and the
/// format 1 -> 2 migration (template-linked entries to self-describing ones).
///
/// The migration is a pure JSON -> JSON step, identical to desktop-rs
/// `paranoid_core::migrate`; the shared fixtures in
/// `desktop-rs/fixtures/migration/` pin its output.
library;

import 'dart:collection';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../config/template_field_types.dart';
import '../utils.dart';
import 'entry_field.dart';
import 'form_template.dart';
import 'tombstone.dart';
import 'vault_entry.dart';

// ignore_for_file: constant_identifier_names

/// Data format written by this version.
const DATA_FORMAT = 2;

/// Shown when local, remote or backup data has a format newer than [DATA_FORMAT].
const FORMAT_TOO_NEW_MESSAGE = 'Synced data was written by a newer version of Paranoid: update the app.';

/// Label prefix of migrated values whose field definition is unknown.
const _ORPHAN_LABEL = 'Field';

/// Raised when data has a format newer than [DATA_FORMAT].
///
/// [toString] returns only [FORMAT_TOO_NEW_MESSAGE] so it can be shown as is.
class DataFormatTooNewException implements Exception {
  /// The user-facing message.
  final String message = FORMAT_TOO_NEW_MESSAGE;

  /// Creates the exception.
  DataFormatTooNewException();

  @override
  String toString() => message;
}

/// Entries and templates decoded from a payload pair, migrated when needed.
class DecodedPayload {
  /// Decoded entries.
  final List<VaultEntry> entries;

  /// Decoded templates.
  final List<FormTemplate> templates;

  /// True when at least one of the payloads was in an older format.
  final bool migrated;

  /// Creates a decoded payload.
  const DecodedPayload({required this.entries, required this.templates, required this.migrated});
}

/// `format` of a decoded payload (`1` when missing).
int payloadFormat(Map<String, dynamic> payload) {
  final f = payload['format'];
  return f is int ? f : 1;
}

/// Parses a payload; an empty (or null) string is an empty payload in the current format.
Map<String, dynamic> _parsePayload(String? jsonText, String listKey) {
  if (jsonText == null || jsonText.trim().isEmpty) return {'format': DATA_FORMAT, listKey: []};
  final decoded = jsonDecode(jsonText);
  if (decoded is! Map<String, dynamic>) throw const FormatException('payload must be a JSON object');
  return decoded;
}

/// The list stored under [key] (missing or null = empty).
List<Map<String, dynamic>> _list(Map<String, dynamic> payload, String key) {
  final v = payload[key];
  if (v == null) return [];
  if (v is! List) throw FormatException('"$key" must be a list');
  return v.map((e) => Map<String, dynamic>.from(e as Map)).toList();
}

/// Decodes the plaintext `vault` and `templates` payloads (local files, remote
/// sync data or backup), migrating format 1 data with the templates of the same
/// payload. Data newer than [DATA_FORMAT] throws [DataFormatTooNewException].
DecodedPayload decodePayload(String? vaultJson, String? templatesJson) {
  var vault = _parsePayload(vaultJson, 'entries');
  var templates = _parsePayload(templatesJson, 'templates');
  final vf = payloadFormat(vault);
  final tf = payloadFormat(templates);
  if (vf > DATA_FORMAT || tf > DATA_FORMAT) throw DataFormatTooNewException();

  final migrated = vf < DATA_FORMAT || tf < DATA_FORMAT;
  if (migrated) {
    final m = migrateV1(vault, templates);
    if (vf < DATA_FORMAT) vault = m.vault;
    if (tf < DATA_FORMAT) templates = m.templates;
  }
  return DecodedPayload(
    entries: _list(vault, 'entries').map(VaultEntry.fromJson).toList(),
    templates: _list(templates, 'templates').map(FormTemplate.fromJson).toList(),
    migrated: migrated,
  );
}

/// Label shown for a format 1 field name: `_` become spaces, first letter
/// upper case, the rest lower case (`imap_port` -> `Imap port`).
String _migratedLabel(String name) {
  final spaced = name.replaceAll('_', ' ');
  if (spaced.isEmpty) return '';
  final runes = spaced.runes;
  final first = String.fromCharCode(runes.first).toUpperCase();
  final rest = String.fromCharCodes(runes.skip(1)).toLowerCase();
  return '$first$rest';
}

/// String value of [key] in [v], null when missing or not a string.
String? _strOf(dynamic v, String key) {
  if (v is! Map) return null;
  final x = v[key];
  return x is String ? x : null;
}

/// Bool value of [key] in [v], false when missing or not a bool.
bool _boolOf(dynamic v, String key) {
  if (v is! Map) return false;
  return v[key] == true;
}

/// Format 2 `(type, sensitive)` of a format 1 field definition.
({String type, bool sensitive}) _migratedType(dynamic def) {
  var t = _strOf(def, 'type') ?? FIELD_TYPE_TEXT;
  final sensitive = _boolOf(def, 'sensitive');
  if (t == FIELD_TYPE_TEXT && sensitive) {
    t = FIELD_TYPE_PASSWORD;
  } else if (t != FIELD_TYPE_URL && _boolOf(def, 'url')) {
    t = FIELD_TYPE_URL;
  }
  return (type: t, sensitive: sensitive || t == FIELD_TYPE_PASSWORD);
}

/// Format 2 template field of a format 1 field definition (field id dropped).
Map<String, dynamic> _migrateTemplateField(dynamic def) {
  final t = _migratedType(def);
  return {
    'label': _migratedLabel(_strOf(def, 'name') ?? ''),
    'type': t.type,
    'sensitive': t.sensitive,
    'required': _boolOf(def, 'required'),
  };
}

/// Format 2 template: every key kept, only the field shape changes.
dynamic _migrateTemplate(dynamic t) {
  if (t is! Map) return t;
  final out = Map<String, dynamic>.from(t);
  final fields = t['fields'];
  out['fields'] = fields is List ? fields.map(_migrateTemplateField).toList() : <dynamic>[];
  return out;
}

/// Inserts [f] with a key derived from its label.
void _push(LinkedHashMap<String, EntryField> fields, EntryField f) {
  fields[makeKey(f.label, fields.keys)] = f;
}

/// Entry field of a format 1 definition holding [value].
EntryField _fieldFromDef(dynamic def, String value) {
  final t = _migratedType(def);
  return EntryField(
    label: _migratedLabel(_strOf(def, 'name') ?? ''),
    type: t.type,
    value: value,
    sensitive: t.sensitive,
    required: _boolOf(def, 'required'),
  );
}

/// List value of [key] in [v], empty when missing or not a list.
List<dynamic> _listOf(dynamic v, String key) {
  if (v is! Map) return const [];
  final x = v[key];
  return x is List ? x : const [];
}

/// Format 2 entry of a format 1 entry; [template] is the linked one, if any.
VaultEntry _migrateEntry(Map<String, dynamic> e, Map? template) {
  final rawValues = e['values'];
  final values = rawValues is Map ? rawValues : const {};
  String? valueOf(String id) {
    final v = values[id];
    return v is String && v.isNotEmpty ? v : null;
  }

  final defs = [..._listOf(template, 'fields'), ..._listOf(e, 'customFields')];

  // Defined fields: template order, then custom fields. A section is kept
  // only when a copied field follows it before the next section.
  final fields = LinkedHashMap<String, EntryField>();
  final consumed = <String>{};
  dynamic pendingSection;
  for (final def in defs) {
    final id = _strOf(def, 'id') ?? '';
    if (_strOf(def, 'type') == FIELD_TYPE_SECTION) {
      pendingSection = def;
      continue;
    }
    if (consumed.contains(id)) continue;
    final value = valueOf(id);
    if (value == null) continue;
    if (pendingSection != null) {
      _push(fields, _fieldFromDef(pendingSection, ''));
      pendingSection = null;
    }
    _push(fields, _fieldFromDef(def, value));
    consumed.add(id);
  }

  // Orphans: every other non-empty value, hidden by default.
  var n = 0;
  for (final kv in values.entries) {
    final v = kv.value;
    if (v is! String || v.isEmpty) continue;
    if (consumed.contains(kv.key)) continue;
    n++;
    _push(fields, EntryField(label: '$_ORPHAN_LABEL $n', type: FIELD_TYPE_TEXT, value: v, sensitive: true));
  }

  final updatedRaw = e['lastModified'];
  final updated = updatedRaw is int ? updatedRaw : 0;
  final entry = VaultEntry(
    title: _strOf(e, 'title') ?? '',
    icon: _strOf(e, 'icon') ?? _strOf(template, 'icon'),
    iconColor: _strOf(e, 'iconColor') ?? _strOf(template, 'iconColor'),
  );
  entry.id = _strOf(e, 'id') ?? generateID();
  entry.created = updated;
  entry.updated = updated;
  entry.workspaceIds.addAll(_listOf(e, 'workspaceIds').whereType<String>());
  entry.fields.addAll(fields);
  return entry;
}

/// Migrates format 1 `{"entries": [...]}` and `{"templates": [...]}` payloads
/// to format 2. Entries are migrated with the (format 1) [templates] given.
({Map<String, dynamic> vault, Map<String, dynamic> templates}) migrateV1(
  Map<String, dynamic> vault,
  Map<String, dynamic> templates,
) {
  final oldTemplates = _listOf(templates, 'templates');
  Map? templateOf(String id) {
    for (final t in oldTemplates) {
      if (_strOf(t, 'id') == id) return t as Map;
    }
    return null;
  }

  final entries = <Map<String, dynamic>>[];
  for (final e in _listOf(vault, 'entries')) {
    final entry = Map<String, dynamic>.from(e as Map);
    final idTemplate = _strOf(entry, 'idTemplate');
    final t = idTemplate == null ? null : templateOf(idTemplate);
    entries.add(_migrateEntry(entry, t).toJson());
  }
  return (
    vault: {'format': DATA_FORMAT, 'entries': entries},
    templates: {'format': DATA_FORMAT, 'templates': oldTemplates.map(_migrateTemplate).toList()},
  );
}

/// Compares two strings by Unicode code point (the byte order of Rust `str`).
int _compareCodePoints(String a, String b) {
  final ra = a.runes.toList();
  final rb = b.runes.toList();
  final n = ra.length < rb.length ? ra.length : rb.length;
  for (var i = 0; i < n; i++) {
    if (ra[i] != rb[i]) return ra[i] - rb[i];
  }
  return ra.length - rb.length;
}

/// Hex SHA-256 of the canonical form of [e], used to break ties between two
/// versions of an entry with the same `__updated` (the greater hash wins).
///
/// Canonical form (UTF-8): title, icon, icon color and the sorted workspace ids
/// joined by `,`, one per line; then, only when the entry has tags, the sorted
/// tags joined by `,` on their own line; then one line per field in `__fields` order:
/// key, label, type, value, sensitive (`1`/`0`), required (`1`/`0`) separated by tabs.
String tieBreakHash(VaultEntry e) {
  final ws = e.workspaceIds.toList()..sort(_compareCodePoints);
  String flag(bool b) => b ? '1' : '0';
  final s = StringBuffer('${e.title}\n${e.icon ?? ''}\n${e.iconColor ?? ''}\n${ws.join(',')}\n');
  if (e.tags.isNotEmpty) {
    final tags = e.tags.toList()..sort(_compareCodePoints);
    s.write('${tags.join(',')}\n');
  }
  for (final kv in e.fields.entries) {
    final f = kv.value;
    s.write('${kv.key}\t${f.label}\t${f.type}\t${f.value}\t${flag(f.sensitive)}\t${flag(f.required)}\n');
  }
  return sha256.convert(utf8.encode(s.toString())).toString();
}

/// Merges local and remote entries by id (same as desktop-rs `merge_entries`).
///
/// The newer `updated` wins; on equal `updated` the greater [tieBreakHash]
/// wins (local on equal hashes), so both apps pick the same version. An entry
/// with an entry tombstone is kept only when modified after its deletion.
List<VaultEntry> mergeEntries(List<VaultEntry> local, List<VaultEntry> remote, List<Tombstone> tombstones) {
  final dead = <String, Tombstone>{};
  for (final t in tombstones) {
    if (t.type != TOMBSTONE_TYPE_ENTRY) continue;
    final prev = dead[t.id];
    if (prev == null || t.deletedAt > prev.deletedAt) dead[t.id] = t;
  }

  final localById = <String, VaultEntry>{};
  for (final e in local) {
    localById.putIfAbsent(e.id, () => e);
  }
  final remoteById = <String, VaultEntry>{};
  for (final e in remote) {
    remoteById.putIfAbsent(e.id, () => e);
  }
  final ids = <String>{...local.map((e) => e.id), ...remote.map((e) => e.id)};

  final out = <VaultEntry>[];
  for (final id in ids) {
    final l = localById[id];
    final r = remoteById[id];
    final VaultEntry best;
    if (l != null && r != null) {
      if (l.updated == r.updated) {
        best = tieBreakHash(l).compareTo(tieBreakHash(r)) >= 0 ? l : r;
      } else {
        best = l.updated > r.updated ? l : r;
      }
    } else {
      best = (l ?? r)!;
    }
    final t = dead[id];
    if (t != null && best.updated <= t.deletedAt) continue;
    out.add(best);
  }
  return out;
}
