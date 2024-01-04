import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../models/form_template.dart';
import '../models/field_description.dart';

class TemplateEditScreen extends StatelessWidget {
  FormTemplate template;
  late RxList<FieldDescription> fields;

  TemplateEditScreen({super.key, required this.template}) {
    fields = template.fields.obs;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Template Edit'),
      ),
      body: ReorderableListView(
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
                  const SizedBox(width: 30),
                ],
              ),
            ),
        ],
        onReorder: (oldIndex, newIndex) {
          if (newIndex > oldIndex) {
            newIndex -= 1;
          }
          final field = fields.removeAt(oldIndex);
          fields.insert(newIndex, field);
        },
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
