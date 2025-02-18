// ignore_for_file: no_leading_underscores_for_local_identifiers

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:liwe3/components/tag_input.dart';
import 'package:paranoid_password_manager/screens/home.dart';
import 'package:paranoid_password_manager/screens/template_field_edit.dart';
import '../components/text_edit.dart';
import '../config/store.dart';
import '../config/template_field_types.dart';
import '../screens/template_edit.dart';
import '../models/field_description.dart';
import '../models/form_template.dart';
import '../models/vault_entry.dart';

class EntryEditScreen extends StatelessWidget {
  final VaultEntry vaultEntry;

  const EntryEditScreen({super.key, required this.vaultEntry});

  void saveData() {
    // Ensure both template and custom fields are saved before saving the entry
    appStore.getVault().addEntry(vaultEntry);

    Get.offAll(() => HomeScreen());
  }

  @override
  Widget build(BuildContext context) {
    FormTemplate template = vaultEntry.form;

    Widget _buildField(FieldDescription field, String value,
        {bool isCustom = false}) {
      if (field.type == FIELD_TYPE_SECTION) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 16.0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  value.isEmpty ? field.name : value,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (isCustom)
                IconButton(
                  icon: const Icon(Icons.delete_outline, size: 20),
                  onPressed: () {
                    vaultEntry.customFields.remove(field);
                    vaultEntry.values.remove(field.id);
                    // Force rebuild
                    (context as Element).markNeedsBuild();
                  },
                ),
            ],
          ),
        );
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                field.name,
                style: const TextStyle(
                  color: Colors.blue,
                  fontSize: 12,
                ),
              ),
              if (isCustom) ...[
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.delete_outline, size: 20),
                  onPressed: () {
                    vaultEntry.customFields.remove(field);
                    vaultEntry.values.remove(field.id);
                    // Force rebuild
                    (context as Element).markNeedsBuild();
                  },
                ),
              ],
            ],
          ),
          TextEdit(
              value: value,
              onChanged: (value) {
                vaultEntry.values[field.id] = value;
                // Force a save whenever a value changes
                appStore.getVault().saveVault();
              }),
          const SizedBox(height: 16),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: TextEdit(
          value: vaultEntry.title,
          onChanged: (newTitle) {
            vaultEntry.title = newTitle;
          },
        ),
        actions: [
          ElevatedButton(
            // icon: const Icon(Icons.edit),
            onPressed: () {
              // use GetX to navigate to TemplateEditScreen and pass the template object
              Get.to(() => TemplateEditScreen(template: template));
            },
            child: const Text('Template'),
          ),
          IconButton(
            icon: const Icon(Icons.check),
            onPressed: () {
              saveData();
            },
            // child: const Text('Save'),
          ),
          // _menu(),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: ListView(
                children: [
                  ...template.fields.map((field) {
                    final value = vaultEntry.values[field.id] ?? '';
                    return _buildField(field, value);
                  }),
                  if (vaultEntry.customFields.isNotEmpty) ...[
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8.0),
                      child: Text(
                        'Custom Fields',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    ...vaultEntry.customFields.map((field) {
                      final value = vaultEntry.values[field.id] ?? '';
                      return _buildField(field, value, isCustom: true);
                    }),
                  ],
                ],
              ),
            ),
          ),
          TagInput()
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () async {
          final FieldDescription? newField = await Get.to(
            () => TemplateFieldEditScreen(field: null),
          );
          if (newField != null) {
            vaultEntry.addCustomField(newField);
            // Force rebuild
            (context as Element).markNeedsBuild();
          }
        },
        child: const Icon(Icons.add),
      ),
    );
  }
}
