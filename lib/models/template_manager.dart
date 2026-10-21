import 'dart:convert';
import 'dart:io';

import 'package:get/get.dart';

import '../config/store.dart';
import 'data_migration.dart';
import 'form_template.dart';
import '../utils.dart';

/// The TemplateManager class handles the FormTemplates, it contains the following fields:
/// - templates: a Map of FormTemplates, the key is the id of the FormTemplate.
///
/// It is also responsible for saving and loading the templates from the disk in encrypted form and for decrypting them.
class TemplateManager {
  final Map<String, FormTemplate> _templates = <String, FormTemplate>{};
  final RxList<FormTemplate> _templatesList = <FormTemplate>[].obs;
  bool isDirty = false;

  TemplateManager();

  /// Stable reactive list of templates. Mutations go through the manager,
  /// which keeps this list in sync with the underlying map.
  RxList<FormTemplate> get templates => _templatesList;

  void _syncList() {
    _templatesList
      ..clear()
      ..addAll(_templates.values);
  }

  FormTemplate addNewTemplate(String name, String? id) {
    final FormTemplate template = FormTemplate();
    if (id != null) {
      template.id = id;
    }

    template.name.value = name;
    isDirty = true;

    return addTemplate(template);
  }

  // add a new FormTemplate object to the _templates map
  FormTemplate addTemplate(FormTemplate template) {
    if (template.id == '') {
      template.id = generateID();
    }

    template.lastModified = DateTime.now().millisecondsSinceEpoch;
    _templates[template.id] = template;

    _syncList();
    isDirty = true;
    return template;
  }

  // duplicate a FormTemplate and changes all the ids
  FormTemplate duplicateTemplate(FormTemplate template) {
    final FormTemplate newTemplate = FormTemplate.fromJson(template.toJson());
    newTemplate.id = generateID();
    newTemplate.name.value = '${template.name} (copy)';
    newTemplate.lastModified = DateTime.now().millisecondsSinceEpoch;

    _templates[newTemplate.id] = newTemplate;
    _syncList();
    isDirty = true;

    return newTemplate;
  }

  // remove a FormTemplate from the _templates map
  void removeTemplate(FormTemplate template) {
    _templates.remove(template.id);
    _syncList();
    isDirty = true;
  }

  /// Clears all templates and replaces them with the given list.
  /// Used by the sync engine after a merge.
  void clearAndReplace(List<FormTemplate> merged) {
    _templates.clear();
    for (final tpl in merged) {
      _templates[tpl.id] = tpl;
    }
    _syncList();
    isDirty = true;
  }

  FormTemplate? getTemplate(String id) {
    FormTemplate? template = _templates[id];

    return template;
  }

  /// The templates as a list of JSON objects.
  List<dynamic> toJson() {
    return _templates.values.map((t) => t.toJson()).toList();
  }

  /// The `templates` payload (local file, sync and backup) in [DATA_FORMAT].
  String toPayloadJson() {
    return jsonEncode({'format': DATA_FORMAT, 'templates': toJson()});
  }

  /// Adds [templates] (replacing those with the same id); [clear] drops the current ones first.
  void appendTemplates(List<FormTemplate> templates, {bool clear = false}) {
    if (clear) _templates.clear();
    for (final template in templates) {
      _templates[template.id] = template;
    }

    _syncList();
    isDirty = true;
  }

  /// Parses a `templates` payload in [DATA_FORMAT] and adds its templates.
  ///
  /// Older payloads must go through [decodePayload] (they need the migration):
  /// they throw [FormatException]; newer ones throw [DataFormatTooNewException].
  void fromJSONAppend(String json, bool clear) {
    final map = jsonDecode(json) as Map<String, dynamic>;
    final format = payloadFormat(map);
    if (format > DATA_FORMAT) throw DataFormatTooNewException();
    if (format < DATA_FORMAT) throw FormatException('templates payload in format $format must be migrated');

    final list = map['templates'] as List<dynamic>? ?? [];
    appendTemplates(
      list.map((e) => FormTemplate.fromJson(e as Map<String, dynamic>)).toList(),
      clear: clear,
    );
  }

  Future<bool> save(bool force) async {
    final directory = appStore.appDirectory.value;

    if (!isDirty && !force) return true;

    final json = toPayloadJson();

    // Save the templates in an encrypted file (atomic via .tmp + rename).
    final encrypted = appStore.getVault().enc3(json, appStore.getDerivedKeyBytes());
    final tmpFile = File('${directory.path}/Paranoid/templates.enc.tmp');
    await tmpFile.writeAsString(encrypted);
    await tmpFile.rename('${directory.path}/Paranoid/templates.enc');

    // Drop any legacy plaintext templates.json left over from older versions.
    final legacy = File('${directory.path}/Paranoid/templates.json');
    if (await legacy.exists()) await legacy.delete();

    isDirty = false;

    return true;
  }

  /// Reads the decrypted `templates` payload from disk (`templates.enc`, or
  /// the legacy plaintext `templates.json`). Returns null when neither exists.
  ///
  /// A legacy plaintext file marks the manager dirty so the next [save]
  /// re-writes it encrypted and deletes the plaintext copy.
  Future<String?> readRaw() async {
    final directory = appStore.appDirectory.value;
    final encFile = File('${directory.path}/Paranoid/templates.enc');
    final legacyFile = File('${directory.path}/Paranoid/templates.json');

    if (await encFile.exists()) {
      final encrypted = await encFile.readAsString();
      return appStore.getVault().dec3(encrypted, appStore.getDerivedKeyBytes());
    }
    if (!await legacyFile.exists()) return null;
    return legacyFile.readAsString();
  }

  /// Replaces the templates with [templates] read from disk by [readRaw].
  ///
  /// [fromLegacyFile] keeps the manager dirty so the next [save] drops the plaintext file.
  void loadDecoded(List<FormTemplate> templates, {required bool fromLegacyFile}) {
    appendTemplates(templates, clear: true);
    isDirty = fromLegacyFile;
  }

  /// True when only the legacy plaintext `templates.json` exists.
  Future<bool> hasOnlyLegacyFile() async {
    final directory = appStore.appDirectory.value;
    final encFile = File('${directory.path}/Paranoid/templates.enc');
    final legacyFile = File('${directory.path}/Paranoid/templates.json');
    return !await encFile.exists() && await legacyFile.exists();
  }
}
