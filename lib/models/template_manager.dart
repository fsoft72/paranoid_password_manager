import 'package:get/get.dart';

import 'form_template.dart';
import '../utils.dart';

/// The TemplateManager class handles the FormTemplates, it contains the following fields:
/// - templates: a Map of FormTemplates, the key is the id of the FormTemplate.
///
/// It is also responsible for saving and loading the templates from the disk in encrypted form and for decrypting them.
class TemplateManager {
  final RxMap<String, FormTemplate> _templates = <String, FormTemplate>{}.obs;

  TemplateManager();

  // return the list of all the FormTempbjects
  RxList<FormTemplate> get templates => _templates.values.toList().obs;

  FormTemplate addNewTemplate(String name, String? id) {
    final FormTemplate template = FormTemplate();
    if (id != null) {
      template.id = id;
    }

    template.name.value = name;

    return addTemplate(template);
  }

  // add a new FormTemplate object to the _templates map
  FormTemplate addTemplate(FormTemplate template) {
    if (template.id == '') {
      template.id = generateID();
    }

    _templates[template.id] = template;

    // force update of the list
    templates.refresh();
    return template;
  }

  // duplicate a FormTemplate and changes all the ids
  FormTemplate duplicateTemplate(FormTemplate template) {
    final FormTemplate newTemplate = FormTemplate.fromJson(template.toJson());
    newTemplate.id = generateID();
    newTemplate.name.value = '${template.name} (copy)';

    for (var field in newTemplate.fields) {
      field.id = generateID();
    }

    _templates[newTemplate.id] = newTemplate;
    // force update of the list
    templates.refresh();

    return newTemplate;
  }

  // remove a FormTemplate from the _templates map
  void removeTemplate(FormTemplate template) {
    _templates.remove(template.id);
    // force update of the list
    templates.refresh();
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

  // create the templates starting from a JSON string
  void fromJson(List<dynamic> map) {
    _templates.clear();

    for (var element in map) {
      final template = FormTemplate.fromJson(element);
      _templates[template.id] = template;
    }
  }
}
