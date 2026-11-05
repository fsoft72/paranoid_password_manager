// ignore_for_file: constant_identifier_names

/// Field type names, identical in desktop-rs (`FieldType`).
const FIELD_TYPE_TEXT = "text";
const FIELD_TYPE_PASSWORD = "password";
const FIELD_TYPE_DATE = "date";
const FIELD_TYPE_NUMBER = "number";
const FIELD_TYPE_URL = "url";
const FIELD_TYPE_SECTION = "section";
const FIELD_TYPE_FILE = "file";

/// Multi-line free text (text area).
const FIELD_TYPE_TEXTAREA = "textarea";

/// `{name: UI name, type: field type}` of every type, in the order shown by the type pickers.
const templateFieldTypes = [
  {"name": "Section Title", "type": FIELD_TYPE_SECTION},
  {"name": "Text", "type": FIELD_TYPE_TEXT},
  {"name": "Text Area", "type": FIELD_TYPE_TEXTAREA},
  {"name": "Password", "type": FIELD_TYPE_PASSWORD},
  {"name": "URL", "type": FIELD_TYPE_URL},
  {"name": "Date", "type": FIELD_TYPE_DATE},
  {"name": "Number", "type": FIELD_TYPE_NUMBER},
  {"name": "File", "type": FIELD_TYPE_FILE},
];

/// UI name of [type] (the raw type for unknown ones).
String fieldTypeLabel(String type) {
  for (final t in templateFieldTypes) {
    if (t["type"] == type) return t["name"]!;
  }
  return type;
}
