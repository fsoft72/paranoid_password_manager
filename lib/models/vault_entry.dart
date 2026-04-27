import 'package:get/get.dart';

import '../config/store.dart';
import 'field_description.dart';
import 'form_template.dart';
import '../utils.dart';

class VaultEntry {
  late String id;
  late String idTemplate;
  late String title;
  late Map<String, String> values;
  FormTemplate? _form;
  late List<FieldDescription> customFields;
  String? icon;
  String? iconColor;
  int lastModified = 0;

  /// Workspace IDs this entry belongs to. Empty list = unassigned.
  final RxList<String> workspaceIds = <String>[].obs;

  VaultEntry({required this.title, required this.idTemplate, this.icon, this.iconColor}) {
    id = generateID();
    values = {};
    customFields = [];
    lastModified = DateTime.now().millisecondsSinceEpoch;
  }

  /// Returns the [FormTemplate] for this entry, resolving from [appStore] lazily.
  ///
  /// If the referenced template no longer exists (e.g. it was deleted on
  /// another device and synced down), returns an empty placeholder so the
  /// entry can still render its title/values without crashing the app.
  FormTemplate get form {
    if (_form != null) return _form!;
    _form = appStore.getVault().getTemplate(idTemplate) ??
        FormTemplate(templateName: 'Missing template');
    return _form!;
  }

  /// Allows the controller to override the template (used during template change).
  set form(FormTemplate value) => _form = value;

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
      'workspaceIds': workspaceIds.toList(),
    };
  }

  factory VaultEntry.fromJson(Map<String, dynamic> json) {
    final entry = VaultEntry(
      title: json['title'] as String,
      idTemplate: json['idTemplate'] as String,
      icon: json['icon'] as String?,
      iconColor: json['iconColor'] as String?,
    );
    entry.id = json['id'] as String;
    entry.lastModified = (json['lastModified'] as int?) ?? 0;
    entry.values = Map<String, String>.from(json['values'] ?? {});

    if (json['customFields'] != null) {
      entry.customFields = (json['customFields'] as List)
          .map((field) => FieldDescription.fromJson(field as Map<String, dynamic>))
          .toList();
    }

    final wsList = json['workspaceIds'];
    if (wsList is List) {
      entry.workspaceIds.assignAll(wsList.cast<String>());
    }

    return entry;
  }

  void setFieldDescription(FieldDescription fieldDescription) {
    form.addFieldDescription(fieldDescription);
  }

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
    if (title.toLowerCase().contains(query)) return true;

    for (var field in form.fields) {
      if (field.sensitive) continue;
      if (values[field.id] != null && values[field.id]!.toLowerCase().contains(query)) {
        return true;
      }
    }

    for (var field in customFields) {
      if (field.sensitive) continue;
      if (values[field.id] != null && values[field.id]!.toLowerCase().contains(query)) {
        return true;
      }
    }

    return false;
  }

  void addCustomField(FieldDescription field) {
    field.id = generateID();
    customFields.add(field);
    values[field.id] = '';
  }

  void setIcon(String? iconName, [String? color]) {
    icon = iconName;
    iconColor = color;
  }
}
