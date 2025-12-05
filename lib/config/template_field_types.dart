// ignore_for_file: constant_identifier_names

const FIELD_TYPE_TEXT = "text";
const FIELD_TYPE_DATE = "date";
const FIELD_TYPE_NUMBER = "number";
const FIELD_TYPE_URL = "url";
const FIELD_TYPE_SECTION = "section";
const FIELD_TYPE_FILE = "file"; // Added new field type

final templateFieldTypes = [
  {"name": "Section Title", "type": FIELD_TYPE_SECTION},
  {"name": "date", "type": FIELD_TYPE_DATE},
  {"name": "number", "type": FIELD_TYPE_NUMBER},
  {"name": "text", "type": FIELD_TYPE_TEXT},
  {"name": "url", "type": FIELD_TYPE_URL},
  {"name": "File", "type": FIELD_TYPE_FILE}, // Added to the list for UI
];
