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
  late List<FieldDescription> customFields;
  String? icon; // Optional icon field
  String? iconColor; // New field for icon color
  int lastModified = 0; // Timestamp in ms since epoch for sync merge

  VaultEntry({required this.title, required this.idTemplate, this.icon, this.iconColor}) {
    id = generateID();
    values = {};
    form = appStore.getVault().getTemplate(idTemplate)!;
    customFields = [];
    lastModified = DateTime.now().millisecondsSinceEpoch;
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'values': values,
      'idTemplate': idTemplate,
      'customFields': customFields.map((field) => field.toJson()).toList(),
      'icon': icon,
      'iconColor': iconColor,
      'lastModified': lastModified,
    };
  }

  factory VaultEntry.fromJson(Map<String, dynamic> json) {
    final VaultEntry entry = VaultEntry(
      title: json['title'],
      idTemplate: json['idTemplate'],
      icon: json['icon'], // Load icon from JSON
      iconColor: json['iconColor'], // Load iconColor from JSON
    );
    entry.id = json['id'];
    entry.title = json['title'];
    entry.idTemplate = json['idTemplate'];
    entry.lastModified = json['lastModified'] ?? 0;

    // Initialize values map first
    entry.values = Map<String, String>.from(json['values'] ?? {});

    // Then load custom fields
    if (json['customFields'] != null) {
      entry.customFields = (json['customFields'] as List).map((field) => FieldDescription.fromJson(field)).toList();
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

    // Check template fields
    for (var field in form.fields) {
      if (field.sensitive) continue;
      if (values[field.id] != null) {
        if (values[field.id]!.toLowerCase().contains(query)) {
          return true;
        }
      }
    }

    // Also check custom fields
    for (var field in customFields) {
      if (field.sensitive) continue;
      if (values[field.id] != null) {
        if (values[field.id]!.toLowerCase().contains(query)) {
          return true;
        }
      }
    }

    return false;
  }

  void addCustomField(FieldDescription field) {
    field.id = generateID();
    customFields.add(field);
    // Initialize the value for this custom field
    values[field.id] = '';
  }

  // Method to change the icon
  void setIcon(String? iconName, [String? color]) {
    icon = iconName;
    iconColor = color;
  }
}
