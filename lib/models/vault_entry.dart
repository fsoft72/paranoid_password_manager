import '../config/store.dart';
import 'field_description.dart';
import 'form_template.dart';
import '../utils.dart';

class VaultEntry {
  late String id;
  late String idTemplate;
  late String title;
  late Map<String, String> values;

  late FormTemplate form;

  VaultEntry({required this.title, required this.idTemplate}) {
    id = generateID();
    values = {};

    form = appStore.getVault().getTemplate(idTemplate)!;
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'values': values,
      'idTemplate': idTemplate,
    };
  }

  factory VaultEntry.fromJson(Map<String, dynamic> json) {
    final VaultEntry entry = VaultEntry(
      title: json['title'],
      idTemplate: json['idTemplate'],
    );
    entry.id = json['id'];
    entry.title = json['title'];
    entry.idTemplate = json['idTemplate'];

    for (var key in json['values'].keys) {
      entry.values[key] = json['values'][key];
    }

    return entry;
  }

  // add a new FieldDescription object to the dataDescription list
  void setFieldDescription(FieldDescription fieldDescription) {
    form.addFieldDescription(fieldDescription);
  }

  // add a new value to the values map
  void addValue(String idFormField, dynamic value) {
    values[idFormField] = value;
  }

  void addValueByName(String fieldName, dynamic value) {
    final fd = form.getByName(fieldName);
    if (fd != null) {
      values[fd.id] = value;
    }
  }

  bool match(String query) {
    query = query.trim().toLowerCase();
    if (title.toLowerCase().contains(query)) {
      return true;
    }

    // pass all fields in the form
    for (var field in form.fields) {
      // if field is sensitive, skip it
      if (field.sensitive) continue;

      if (values[field.id] != null) {
        if (values[field.id]!.toLowerCase().contains(query)) {
          return true;
        }
      }
    }

    return false;
  }
}
