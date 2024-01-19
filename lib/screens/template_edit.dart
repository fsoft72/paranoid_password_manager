// ignore_for_file: must_be_immutable

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:paranoid_password_manager/config/env.dart';
import '../components/text_edit.dart';
import '../models/form_template.dart';
import '../models/field_description.dart';
import '../utils.dart';
import 'template_field_edit.dart';

class TemplateEditScreen extends StatelessWidget {
  FormTemplate template;
  late RxList<FieldDescription> fields;
  RxBool modified = false.obs;
  RxString name = ''.obs;

  TemplateEditScreen({super.key, required this.template}) {
    // make a copy of template.fields
    List<FieldDescription> fields = [];
    for (var field in template.fields.obs) {
      fields.add(FieldDescription.fromJson(field.toJson()));
    }

    // assign the copy to the fields variable
    this.fields = fields.obs;
    name = template.name;
  }

  Widget _field(List<FieldDescription> fields, int i) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          icon: const Icon(Icons.edit),
          onPressed: () async {
            FieldDescription? result = await Get.to(() => TemplateFieldEditScreen(field: fields[i]));
            if (result != null) {
              fields[i] = result;
            }
          },
        ),
        IconButton(
          icon: const Icon(Icons.delete),
          onPressed: () {
            fields.removeAt(i);
          },
        ),
        IS_DESKTOP ? const SizedBox(width: 30) : const SizedBox(width: 0),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: TextEdit(
          value: template.name.value,
          onChanged: (newTitle) {
            name.value = newTitle;
          },
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.check),
            onPressed: () {
              // Go back to the previous screen
              // Copy the fields list to the template.fields list
              template.fields.clear();
              for (var field in fields) {
                template.fields.add(FieldDescription.fromJson(field.toJson()));
              }

              template.name = name;

              // Go back to the previous screen and pass the refresh flag to true
              Get.back(result: true);
            },
          ),
        ],
      ),
      body: Obx(
        () => ReorderableListView(
          children: [
            for (var i = 0; i < fields.length; i++)
              ListTile(
                key: Key(fields[i].id),
                // leading: const Icon(Icons.drag_handle),
                title: Text(fields[i].name),
                trailing: _field(fields, i),
              ),
          ],
          onReorder: (oldIndex, newIndex) {
            if (newIndex > oldIndex) {
              newIndex -= 1;
            }
            final field = fields[oldIndex];
            fields.removeAt(oldIndex);
            fields.insert(newIndex, field);
          },
        ),
      ),
      floatingActionButton: FloatingActionButton(
        child: const Icon(Icons.add),
        onPressed: () {
          FieldDescription field = FieldDescription.fromJson({
            "id": generateID(),
            "name": "New Field",
            "type": "text",
            "sensitive": false,
            "required": false,
            "url": false,
          });
          fields.add(field);
        },
      ),
    );
  }
}
