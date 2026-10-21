/// Source-neutral data model produced by the importers (Enpass, ...).
///
/// Importers only parse a foreign export into these classes. Turning them into
/// vault entries is done by `ImportService`, so parsing stays pure and testable.
library;

/// A single field of an imported item.
class ImportField {
  /// Display label of the field.
  final String name;

  /// One of the `FIELD_TYPE_*` constants (text, password, url, number, section).
  final String type;

  /// True when the value must be masked in the UI (passwords, PINs, ...).
  final bool sensitive;

  /// Raw field value. Empty for section headers.
  final String value;

  const ImportField({
    required this.name,
    required this.type,
    required this.sensitive,
    required this.value,
  });
}

/// A file attached to an imported item.
class ImportAttachment {
  /// File name, used as label of the file field.
  final String name;

  /// Base64 encoded file content, same encoding used by file fields.
  final String dataBase64;

  const ImportAttachment({required this.name, required this.dataBase64});
}

/// One imported item (a future vault entry).
class ImportItem {
  /// Entry title. Also used to detect duplicates in the vault.
  final String title;

  /// Source category name (informational: imports no longer create templates).
  final String categoryName;

  /// Ordered fields. Section headers are included as type `section`.
  final List<ImportField> fields;

  /// Names of the source folders this item belongs to (mapped to workspaces).
  final List<String> folderNames;

  /// Files attached to the item.
  final List<ImportAttachment> attachments;

  const ImportItem({
    required this.title,
    required this.categoryName,
    required this.fields,
    required this.folderNames,
    required this.attachments,
  });
}

/// Result of parsing an export file.
class ImportParseResult {
  /// Items that should be imported.
  final List<ImportItem> items;

  /// Number of items skipped because they were in the trash.
  final int skippedTrashed;

  /// Number of items skipped because they were archived.
  final int skippedArchived;

  const ImportParseResult({
    required this.items,
    required this.skippedTrashed,
    required this.skippedArchived,
  });
}
