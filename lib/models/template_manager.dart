import 'form_template.dart';
import '../utils.dart';

/// The TemplateManager class handles the FormTemplates, it contains the following fields:
/// - templates: a Map of FormTemplates, the key is the id of the FormTemplate.
///
/// It is also responsible for saving and loading the templates from the disk in encrypted form and for decrypting them.
class TemplateManager {
  final Map<String, FormTemplate> _templates = {};

  TemplateManager();

  // return the list of all the FormTemplate objects
  List<FormTemplate> get templates => _templates.values.toList();

  FormTemplate addNewTemplate(String name, String? id) {
    final FormTemplate template = FormTemplate();
    if (id != null) {
      template.id = id;
    }

    template.name = name;

    return addTemplate(template);
  }

  // add a new FormTemplate object to the _templates map
  FormTemplate addTemplate(FormTemplate template) {
    if (template.id == '') {
      template.id = generateID();
    }

    _templates[template.id] = template;

    return template;
  }

  FormTemplate? getTemplate(String id) {
    print("=== GET: " + _templates.toString());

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
      print("=== TEMPL: " + template.id + " " + element.toString());
      _templates[template.id] = template;

      print("=== TEMPL2: " + _templates.toString());
    }
  }
}
