import 'dart:convert';
import 'dart:io';

import 'package:get/get.dart';

import '../config/store.dart';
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

    for (var field in newTemplate.fields) {
      field.id = generateID();
    }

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

  List<dynamic> toJson() {
    List<dynamic> map = [];

    for (var key in _templates.keys) {
      map.add(_templates[key]!.toJson());
    }

    return map;
  }

  void fromJSONAppend(String json, bool clear) {
    Map<String, dynamic> map = jsonDecode(json);

    if (clear) _templates.clear();

    if (map['templates'] == null || map['templates'].length == 0) {
      map['templates'] = [];
    }

    for (var element in map['templates']) {
      final template = FormTemplate.fromJson(element);
      _templates[template.id] = template;
    }

    _syncList();
    isDirty = true;
  }

  Future<bool> save(bool force) async {
    final directory = appStore.appDirectory.value;

    if (!isDirty && !force) return true;

    String json = jsonEncode({
      "templates": toJson(),
    });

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

  Future<bool> load() async {
    final directory = appStore.appDirectory.value;
    final encFile = File('${directory.path}/Paranoid/templates.enc');
    final legacyFile = File('${directory.path}/Paranoid/templates.json');

    String json;
    bool migratingFromPlaintext = false;
    if (await encFile.exists()) {
      final encrypted = await encFile.readAsString();
      json = appStore.getVault().dec3(encrypted, appStore.getDerivedKeyBytes());
    } else if (await legacyFile.exists()) {
      json = await legacyFile.readAsString();
      migratingFromPlaintext = true;
    } else {
      return false;
    }

    fromJSONAppend(json, true);

    // Force re-save in encrypted form on the next save() to drop the legacy
    // plaintext file; otherwise reset the dirty flag set by fromJSONAppend.
    isDirty = migratingFromPlaintext;

    return true;
  }
}
