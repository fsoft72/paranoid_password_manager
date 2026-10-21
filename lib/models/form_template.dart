import 'package:get/get_rx/src/rx_types/rx_types.dart';

import '../config/template_field_types.dart';
import '../utils.dart';
import 'entry_field.dart';
import 'vault_entry.dart';

/// Keys written by [FormTemplate.toJson]; any other key is kept in `extra`.
const _TEMPLATE_KEYS = {'id', 'name', 'fields', 'icon', 'iconColor', 'preferred', 'lastModified'};

/// A template: the fields suggested to a new entry (copied, never linked).
class FormTemplate {
  /// Suggested fields, in order.
  final RxList<TemplateField> fields = <TemplateField>[].obs;

  /// Unique id.
  String id = generateID();

  /// Display name (persisted lowercased, like desktop-rs).
  RxString name = ''.obs;

  /// Icon name copied to new entries.
  Rx<String?> icon = Rx<String?>(null);

  /// Icon color copied to new entries.
  Rx<String?> iconColor = Rx<String?>(null);

  /// Preferred templates are listed first in the chooser.
  RxBool preferred = false.obs;

  /// Timestamp in ms since epoch for sync merge.
  int lastModified = 0;

  /// Unknown keys, preserved on round-trip.
  Map<String, dynamic> extra = {};

  /// Creates an empty template.
  FormTemplate({String? templateName}) {
    name = (templateName ?? 'New template').obs;
    lastModified = DateTime.now().millisecondsSinceEpoch;
  }

  /// A new template with the fields (label, type, sensitive, required) and
  /// icon of [entry], without values ("Save as template").
  factory FormTemplate.fromEntry(VaultEntry entry, String name) {
    final t = FormTemplate(templateName: name);
    t.setIcon(entry.icon, entry.iconColor);
    for (final f in entry.fields.values) {
      t.fields.add(TemplateField(
        label: f.label,
        type: f.type,
        sensitive: f.sensitive,
        required: f.required,
        extra: Map<String, dynamic>.from(f.extra),
      ));
    }
    return t;
  }

  /// The default `website` and `email` templates (same as desktop-rs `FormTemplate::defaults`).
  static List<FormTemplate> defaults() {
    final web = FormTemplate(templateName: 'website')..id = 'website';
    web.add(label: 'Name');
    web.add(label: 'URL', type: FIELD_TYPE_URL);
    web.add(label: 'Username');
    web.add(label: 'Password', type: FIELD_TYPE_PASSWORD);

    final email = FormTemplate(templateName: 'email')..id = 'email';
    email.add(label: 'Email');
    email.add(label: 'Password', type: FIELD_TYPE_PASSWORD);
    email.add(label: 'IMAP');
    email.add(label: 'SMTP');
    email.add(label: 'IMAP port', type: FIELD_TYPE_NUMBER);
    email.add(label: 'SMTP port', type: FIELD_TYPE_NUMBER);
    return [web, email];
  }

  /// Serializes the template (format 2 field shape).
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name.toLowerCase(),
      'fields': fields.map((e) => e.toJson()).toList(),
      'icon': icon.value,
      'iconColor': iconColor.value,
      'preferred': preferred.value,
      'lastModified': lastModified,
      ...extra,
    };
  }

  /// Parses a format 2 template.
  FormTemplate.fromJson(Map<String, dynamic> map) {
    final rawId = map['id'];
    if (rawId is! String) throw const FormatException('template without id');
    id = rawId;
    final rawName = map['name'];
    name.value = rawName is String ? rawName : '';

    final rawFields = map['fields'];
    if (rawFields is List) {
      for (final element in rawFields) {
        fields.add(TemplateField.fromJson(Map<String, dynamic>.from(element as Map)));
      }
    }
    icon.value = map['icon'] as String?;
    iconColor.value = map['iconColor'] as String?;
    preferred.value = map['preferred'] as bool? ?? false;
    lastModified = map['lastModified'] as int? ?? 0;
    extra = {
      for (final e in map.entries)
        if (!_TEMPLATE_KEYS.contains(e.key)) e.key: e.value,
    };
  }

  /// Appends a new field and returns it; `password` fields start sensitive.
  TemplateField add({required String label, String type = FIELD_TYPE_TEXT}) {
    final field = TemplateField(label: label, type: type);
    fields.add(field);
    return field;
  }

  @override
  String toString() {
    return 'FormTemplate{id: $id, name: $name, fields: ${fields.length}, icon: ${icon.value}, iconColor: ${iconColor.value}, preferred: ${preferred.value}}';
  }

  /// Sets the icon name and color.
  void setIcon(String? iconName, [String? color]) {
    icon.value = iconName;
    iconColor.value = color;
  }

  /// Toggles the preferred status.
  void togglePreferred() {
    preferred.value = !preferred.value;
  }

  /// Sets the preferred status.
  void setPreferred(bool value) {
    preferred.value = value;
  }
}
