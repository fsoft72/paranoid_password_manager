import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:paranoid_password_manager/config/env.dart';
import '../models/form_template.dart';
import '../models/field_description.dart';

class TemplateEditScreen extends StatelessWidget {
  FormTemplate template;
  late RxList<FieldDescription> fields;
  RxBool modified = false.obs;

  TemplateEditScreen({super.key, required this.template}) {
    // make a copy of template.fields
    List<FieldDescription> fields = [];
    for (var field in template.fields.obs) {
      fields.add(FieldDescription.fromJson(field.toJson()));
    }

    // assign the copy to the fields variable
    this.fields = fields.obs;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Template Edit'),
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

              // Go back to the previous screen and pass the refresh flag to true
              Get.back(result: true);
              // TODO: Implement OK button functionality
            },
          ),
        ],
      ),
      body: Obx(
        () => ReorderableListView(
          children: [
            for (var i = 0; i < fields.length; i++)
              ListTile(
                key: Key(fields[i].name),
                // leading: const Icon(Icons.drag_handle),
                title: Text(fields[i].name),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.edit),
                      onPressed: () {
                        // TODO: Implement edit functionality
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete),
                      onPressed: () {
                        fields.removeAt(i);
                      },
                    ),
                    LINUX ? const SizedBox(width: 30) : const SizedBox(width: 0),
                  ],
                ),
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
          // fields.add(FieldDescription('New Field'));
        },
      ),
    );
  }
}
