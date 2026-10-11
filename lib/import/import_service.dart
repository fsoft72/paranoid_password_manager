import 'package:get/get.dart';

import '../config/template_field_types.dart';
import '../models/field_description.dart';
import '../models/form_template.dart';
import '../models/vault.dart';
import '../models/vault_entry.dart';
import '../models/workspace_vault.dart';
import '../utils.dart';
import 'import_models.dart';

/// Prefix of the templates created by the importers.
const IMPORT_TEMPLATE_PREFIX = 'Enpass - ';

/// What to do when an imported title already exists in the vault.
enum ImportConflictPolicy { overwrite, skip, ask }

/// Decision for a single duplicate title.
enum ImportConflictDecision { overwrite, skip }

/// Asks the user what to do with a duplicate [item] (used by [ImportConflictPolicy.ask]).
typedef ImportConflictResolver = Future<ImportConflictDecision> Function(ImportItem item);

/// Counters shown to the user after an import.
class ImportSummary {
  int created = 0;
  int overwritten = 0;
  int skippedDuplicates = 0;
  int templatesCreated = 0;
  int workspacesCreated = 0;
}

/// Turns [ImportItem]s into vault entries, templates and workspaces.
class ImportService {
  final Vault vault;
  final WorkspaceVault workspaceVault;

  /// Maps the template key of the current import to the template.
  final Map<String, FormTemplate> _templates = {};

  /// Maps the lower case workspace name to its id.
  final Map<String, String> _workspaceIds = {};

  ImportService({required this.vault, required this.workspaceVault});

  /// Imports [items] applying [policy] to duplicate titles.
  ///
  /// [resolver] is required when [policy] is [ImportConflictPolicy.ask].
  /// Vault saving is debounced by [Vault.addEntry].
  Future<ImportSummary> importItems(
    List<ImportItem> items, {
    required ImportConflictPolicy policy,
    ImportConflictResolver? resolver,
  }) async {
    if (policy == ImportConflictPolicy.ask && resolver == null) {
      throw ArgumentError('A resolver is required with the "ask" policy');
    }

    final summary = ImportSummary();
    final existingByTitle = <String, VaultEntry>{};
    for (final entry in vault.entries) {
      existingByTitle.putIfAbsent(_titleKey(entry.title), () => entry);
    }
    final overwrittenIds = <String>{};

    for (final item in items) {
      final existing = existingByTitle[_titleKey(item.title)];
      final isDuplicate = existing != null && !overwrittenIds.contains(existing.id);

      if (isDuplicate) {
        final decision = await _decide(item, policy, resolver);
        if (decision == ImportConflictDecision.skip) {
          summary.skippedDuplicates++;
          continue;
        }
        final entry = _buildEntry(item, summary);
        entry.id = existing.id;
        vault.addEntry(entry);
        overwrittenIds.add(existing.id);
        summary.overwritten++;
        continue;
      }

      vault.addEntry(_buildEntry(item, summary));
      summary.created++;
    }

    return summary;
  }

  /// Resolves the action for a duplicate according to [policy].
  Future<ImportConflictDecision> _decide(
    ImportItem item,
    ImportConflictPolicy policy,
    ImportConflictResolver? resolver,
  ) async {
    if (policy == ImportConflictPolicy.overwrite) return ImportConflictDecision.overwrite;
    if (policy == ImportConflictPolicy.skip) return ImportConflictDecision.skip;
    return resolver!(item);
  }

  /// Builds a [VaultEntry] (with template, values, attachments, workspaces).
  VaultEntry _buildEntry(ImportItem item, ImportSummary summary) {
    final template = _templateFor(item, summary);
    final entry = VaultEntry(title: item.title, idTemplate: template.id);
    entry.form = template;

    final byKey = _keyIndex(template);
    final used = <String, int>{};
    for (final field in item.fields) {
      final key = _fieldKey(field.name, field.type, used);
      if (field.type == FIELD_TYPE_SECTION) continue;
      entry.values[byKey[key]!.id] = field.value;
    }

    for (final attachment in item.attachments) {
      final description = FieldDescription(
        id: generateID(),
        name: attachment.name,
        type: FIELD_TYPE_FILE,
        sensitive: false,
        url: false,
      );
      entry.customFields.add(description);
      entry.values[description.id] = attachment.dataBase64;
    }

    final workspaceIds = item.folderNames.map((name) => _workspaceFor(name, summary)).whereType<String>();
    entry.workspaceIds.assignAll(workspaceIds.toSet());

    return entry;
  }

  /// Finds or creates the template of [item] and makes sure it has all its fields.
  FormTemplate _templateFor(ImportItem item, ImportSummary summary) {
    final name = '$IMPORT_TEMPLATE_PREFIX${item.categoryName}';
    var template = _templates[name.toLowerCase()];

    template ??= vault.templates.firstWhereOrNull((t) => t.name.value.toLowerCase() == name.toLowerCase());
    if (template == null) {
      template = vault.templateManager.addNewTemplate(name, null);
      summary.templatesCreated++;
    }
    _templates[name.toLowerCase()] = template;

    final known = _keyIndex(template).keys.toSet();
    final used = <String, int>{};
    var changed = false;
    for (final field in item.fields) {
      final key = _fieldKey(field.name, field.type, used);
      if (known.contains(key)) continue;
      template.add(name: field.name, type: field.type, sensitive: field.sensitive, url: field.type == FIELD_TYPE_URL);
      known.add(key);
      changed = true;
    }
    if (changed) {
      template.lastModified = DateTime.now().millisecondsSinceEpoch;
      vault.templateManager.isDirty = true;
    }
    return template;
  }

  /// Returns the id of the workspace called [name], creating it when missing.
  String? _workspaceFor(String name, ImportSummary summary) {
    final key = name.trim().toLowerCase();
    if (key.isEmpty) return null;

    final cached = _workspaceIds[key];
    if (cached != null) return cached;

    final existing = workspaceVault.workspaces.firstWhereOrNull((w) => w.name.value.toLowerCase() == key);
    if (existing != null) return _workspaceIds[key] = existing.id;

    final created = workspaceVault.create(name);
    summary.workspacesCreated++;
    return _workspaceIds[key] = created.id;
  }

  /// Normalized key used to compare titles.
  String _titleKey(String title) => title.trim().toLowerCase();

  /// Key of a field: lower case name, type and occurrence index within the item.
  String _fieldKey(String name, String type, Map<String, int> used) {
    final base = '${name.toLowerCase()}|$type';
    final index = used[base] ?? 0;
    used[base] = index + 1;
    return '$base|$index';
  }

  /// Maps the key of each template field (see [_fieldKey]) to the field.
  Map<String, FieldDescription> _keyIndex(FormTemplate template) {
    final used = <String, int>{};
    final result = <String, FieldDescription>{};
    for (final field in template.fields) {
      result[_fieldKey(field.name, field.type, used)] = field;
    }
    return result;
  }
}
