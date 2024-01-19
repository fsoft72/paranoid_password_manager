// create the FormTemplate class
import 'package:get/get_rx/src/rx_types/rx_types.dart';

import '../config/template_field_types.dart';
import 'field_description.dart';
import '../utils.dart';

class FormTemplate {
  final RxList<FieldDescription> _fields;
  String id = generateID();
  RxString name = ''.obs;

  // create an empty FormTemplate object
  FormTemplate({String? templateName}) : _fields = <FieldDescription>[].obs {
    name = (templateName ?? 'New template').obs;
  }
  // return the fields list
  List<FieldDescription> get fields => _fields;

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name.toLowerCase(),
      'fields': _fields.map((e) => e.toJson()).toList(),
    };
  }

  // create a FormTemplate object from a JSON string
  FormTemplate.fromJson(Map<String, dynamic> map) : _fields = <FieldDescription>[].obs {
    id = map['id'];
    name.value = map['name'];

    for (var element in map['fields']) {
      _fields.add(FieldDescription.fromJson(element));
    }
  }

  // return the FieldDescription object with the given id
  FieldDescription getByID(String id) {
    return _fields.firstWhere((element) => element.id == id);
  }

  // return the FieldDescription object with the given name
  FieldDescription? getByName(String name) {
    name = name.toLowerCase();
    return _fields.firstWhere((element) => element.name == name);
  }

  // return the FieldDescription object with the given index
  FieldDescription getByPos(int index) {
    return _fields[index];
  }

  // create a new FieldDescription object and add it to the list
  FieldDescription add({
    required String name,
    String type = FIELD_TYPE_TEXT,
    bool sensitive = false,
    bool url = false,
    bool required = false,
  }) {
    final String id = generateID();
    final field = FieldDescription(
      id: id,
      name: name.toLowerCase(),
      type: type,
      sensitive: sensitive,
      required: required,
      url: url,
    );
    _fields.add(field);

    return field;
  }

  // add a toString() method to the FormTemplate class
  @override
  String toString() {
    return 'FormTemplate{id: $id, name: $name, fields: $_fields}';
  }

  void addFieldDescription(FieldDescription fieldDescription) {
    _fields.add(fieldDescription);
  }
}
