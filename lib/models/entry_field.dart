import '../config/template_field_types.dart';

// ignore_for_file: constant_identifier_names

/// Prefix of the metadata keys of an entry; a field key or label never starts with it.
const META_PREFIX = '__';

/// Key used when a label has no `[a-z0-9]` character at all.
const FALLBACK_KEY = 'field';

/// Error for an empty label.
const LABEL_REQUIRED_MESSAGE = 'Label is required';

/// Error for a label starting with [META_PREFIX].
const LABEL_RESERVED_MESSAGE = 'Labels cannot start with __';

/// Keys written by [EntryField.toJson]; any other key is kept in `extra`.
const _FIELD_KEYS = {'label', 'type', 'value', 'sensitive', 'required'};

/// Keys written by [TemplateField.toJson]; any other key is kept in `extra`.
const _TEMPLATE_FIELD_KEYS = {'label', 'type', 'sensitive', 'required'};

/// Reads [key] of [json] as a string, [fallback] when missing or null.
///
/// Throws [FormatException] when the value has another type.
String _str(Map<String, dynamic> json, String key, String fallback) {
  final v = json[key];
  if (v == null) return fallback;
  if (v is! String) throw FormatException('field property "$key" must be a string');
  return v;
}

/// Reads [key] of [json] as a bool, false when missing or null.
///
/// Throws [FormatException] when the value has another type.
bool _bool(Map<String, dynamic> json, String key) {
  final v = json[key];
  if (v == null) return false;
  if (v is! bool) throw FormatException('field property "$key" must be a boolean');
  return v;
}

/// Properties of [json] not listed in [known], preserved on round-trip.
Map<String, dynamic> _extraOf(Map<String, dynamic> json, Set<String> known) {
  return {
    for (final e in json.entries)
      if (!known.contains(e.key)) e.key: e.value,
  };
}

/// One field of a vault entry: definition and value together.
class EntryField {
  /// Label shown to the user.
  String label;

  /// One of the `FIELD_TYPE_*` constants.
  String type;

  /// Value; empty for sections, base64 content for files.
  String value;

  /// Hidden by default and excluded from search.
  bool sensitive;

  /// Saving is blocked while the field is empty.
  bool required;

  /// Unknown properties, preserved on round-trip.
  Map<String, dynamic> extra;

  /// Creates a field; `password` fields are always sensitive when [sensitive] is omitted.
  EntryField({
    required this.label,
    this.type = FIELD_TYPE_TEXT,
    this.value = '',
    bool? sensitive,
    this.required = false,
    Map<String, dynamic>? extra,
  })  : sensitive = sensitive ?? type == FIELD_TYPE_PASSWORD,
        extra = extra ?? {};

  /// Parses a field object; missing properties get their defaults.
  factory EntryField.fromJson(Map<String, dynamic> json) {
    return EntryField(
      label: _str(json, 'label', ''),
      type: _str(json, 'type', FIELD_TYPE_TEXT),
      value: _str(json, 'value', ''),
      sensitive: _bool(json, 'sensitive'),
      required: _bool(json, 'required'),
      extra: _extraOf(json, _FIELD_KEYS),
    );
  }

  /// Serializes the field; `sensitive` and `required` are always written.
  Map<String, dynamic> toJson() {
    return {
      'label': label,
      'type': type,
      'value': value,
      'sensitive': sensitive,
      'required': required,
      ...extra,
    };
  }
}

/// One field of a template: an entry field without value.
class TemplateField {
  /// Label copied to the entry field.
  String label;

  /// One of the `FIELD_TYPE_*` constants.
  String type;

  /// Hidden by default and excluded from search.
  bool sensitive;

  /// Saving is blocked while the field is empty.
  bool required;

  /// Unknown properties, preserved on round-trip.
  Map<String, dynamic> extra;

  /// Creates a template field; `password` fields are sensitive when [sensitive] is omitted.
  TemplateField({
    required this.label,
    this.type = FIELD_TYPE_TEXT,
    bool? sensitive,
    this.required = false,
    Map<String, dynamic>? extra,
  })  : sensitive = sensitive ?? type == FIELD_TYPE_PASSWORD,
        extra = extra ?? {};

  /// Parses a template field object; missing properties get their defaults.
  factory TemplateField.fromJson(Map<String, dynamic> json) {
    return TemplateField(
      label: _str(json, 'label', ''),
      type: _str(json, 'type', FIELD_TYPE_TEXT),
      sensitive: _bool(json, 'sensitive'),
      required: _bool(json, 'required'),
      extra: _extraOf(json, _TEMPLATE_FIELD_KEYS),
    );
  }

  /// Serializes the template field (never a value or an id).
  Map<String, dynamic> toJson() {
    return {
      'label': label,
      'type': type,
      'sensitive': sensitive,
      'required': required,
      ...extra,
    };
  }

  /// Deep copy.
  TemplateField copy() => TemplateField.fromJson(toJson());
}

/// True for `a-z` and `0-9`.
bool _isKeyChar(int c) => (c >= 0x61 && c <= 0x7a) || (c >= 0x30 && c <= 0x39);

/// Derives a field key from [label], unique among [existing].
///
/// Lowercase, every run of characters outside `[a-z0-9]` becomes `_`, leading
/// and trailing `_` trimmed, empty becomes `field`; a taken key gets the first
/// free numeric suffix (`name`, `name1`, `name2`, ...).
String makeKey(String label, Iterable<String> existing) {
  final taken = existing.toSet();
  final base = StringBuffer();
  var gap = false;
  for (final c in label.toLowerCase().runes) {
    if (!_isKeyChar(c)) {
      gap = true;
      continue;
    }
    if (gap && base.isNotEmpty) base.write('_');
    gap = false;
    base.writeCharCode(c);
  }
  final key = base.isEmpty ? FALLBACK_KEY : base.toString();
  if (!taken.contains(key)) return key;
  var n = 1;
  while (taken.contains('$key$n')) {
    n++;
  }
  return '$key$n';
}

/// Checks a field label typed by the user: null when valid, else the error message.
String? validateLabel(String label) {
  final t = label.trim();
  if (t.isEmpty) return LABEL_REQUIRED_MESSAGE;
  if (t.startsWith(META_PREFIX)) return LABEL_RESERVED_MESSAGE;
  return null;
}
