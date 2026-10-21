import 'package:get/get.dart';

import '../config/template_field_types.dart';
import '../models/entry_field.dart';
import '../models/vault.dart';
import '../models/vault_entry.dart';
import '../models/workspace_vault.dart';
import 'import_models.dart';

// ignore_for_file: constant_identifier_names

/// Label used when a source label is empty or made only of `_`.
const IMPORT_FALLBACK_LABEL = 'Field';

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
  int workspacesCreated = 0;
}

/// A valid entry label for a source label: leading `_` are stripped so it
/// never starts with the metadata prefix; empty becomes [IMPORT_FALLBACK_LABEL].
String _importLabel(String name) {
  final t = name.trim();
  if (validateLabel(t) == null) return t;
  final stripped = t.replaceFirst(RegExp(r'^_+'), '').trim();
  return stripped.isEmpty ? IMPORT_FALLBACK_LABEL : stripped;
}

/// Appends a field to [entry] (key derived from the label, unique in the entry).
void _pushField(VaultEntry entry, String name, String type, bool sensitive, String value) {
  final label = _importLabel(name);
  final f = EntryField(label: label, type: type, value: value);
  f.sensitive = f.sensitive || sensitive;
  entry.fields[entry.freeKey(label)] = f;
}

/// Builds a self-describing [VaultEntry] from [item] (workspaces excluded).
///
/// Fields keep the source order, sensitive source fields become `password`,
/// sections keep an empty value and attachments are appended as `file` fields.
VaultEntry buildImportEntry(ImportItem item) {
  final entry = VaultEntry(title: item.title);
  for (final f in item.fields) {
    final isSection = f.type == FIELD_TYPE_SECTION;
    final sensitive = f.sensitive && !isSection;
    _pushField(entry, f.name, sensitive ? FIELD_TYPE_PASSWORD : f.type, sensitive, isSection ? '' : f.value);
  }
  for (final a in item.attachments) {
    _pushField(entry, a.name, FIELD_TYPE_FILE, false, a.dataBase64);
  }
  return entry;
}

/// Turns [ImportItem]s into self-describing vault entries and workspaces.
class ImportService {
  final Vault vault;
  final WorkspaceVault workspaceVault;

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

  /// Builds a [VaultEntry] with [buildImportEntry] and assigns its workspaces.
  VaultEntry _buildEntry(ImportItem item, ImportSummary summary) {
    final entry = buildImportEntry(item);
    final workspaceIds = item.folderNames.map((name) => _workspaceFor(name, summary)).whereType<String>();
    entry.workspaceIds.assignAll(workspaceIds.toSet());
    return entry;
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
}
