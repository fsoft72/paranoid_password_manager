// ignore_for_file: no_leading_underscores_for_local_identifiers

import 'dart:convert'; // Added for base64Encode
import 'package:file_selector/file_selector.dart'; // Added for file selection
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:liwe3/components/tag_input.dart';
import '../components/icon_dialog.dart';
import '../icons.dart';
import '../screens/home.dart';
import '../screens/template_field_edit.dart';
import '../components/text_edit.dart';
import '../config/store.dart';
import '../config/template_field_types.dart';
import '../screens/template_edit.dart';
import '../models/field_description.dart';
import '../models/form_template.dart';
import '../models/vault_entry.dart';
import '../controllers/entry_edit_controller.dart';

class EntryEditScreen extends StatelessWidget {
  final VaultEntry vaultEntry;
  late final EntryEditController controller;

  EntryEditScreen({super.key, required this.vaultEntry}) {
    controller = Get.put(EntryEditController(vaultEntry: vaultEntry));
  }

  void saveData() {
    appStore.getVault().addEntry(vaultEntry);
    Get.offAll(() => const HomeScreen());
  }

  @override
  Widget build(BuildContext context) {
    FormTemplate template = vaultEntry.form;

    return Scaffold(
      appBar: AppBar(
        leading: GetBuilder<EntryEditController>(
          builder: (controller) => IconButton(
            icon: AppIcons.getColoredIcon(
              vaultEntry.icon,
              vaultEntry.iconColor,
              24,
            ),
            onPressed: () => showIconDialog(
              context: context,
              currentIcon: vaultEntry.icon,
              currentColor: controller.currentIconColor,
              onIconSelected: controller.setIcon,
            ),
            tooltip: 'Change icon',
          ),
        ),
        title: TextEdit(
          value: vaultEntry.title,
          onChanged: (newTitle) {
            vaultEntry.title = newTitle;
          },
        ),
        actions: [
          ElevatedButton(
            onPressed: () {
              Get.to(() => TemplateEditScreen(template: template));
            },
            child: const Text('Template'),
          ),
          IconButton(
            icon: const Icon(Icons.check),
            onPressed: saveData,
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: GetBuilder<EntryEditController>(
                builder: (controller) => ListView(
                  children: [
                    ...template.fields.map((field) {
                      final value = vaultEntry.values[field.id] ?? '';
                      return _buildField(field, value);
                    }),
                    if (vaultEntry.customFields.isNotEmpty) ...[
                      /*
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
                      */
                      ...vaultEntry.customFields.map((field) {
                        final value = vaultEntry.values[field.id] ?? '';
                        return _buildField(field, value, isCustom: true);
                      }),
                    ],
                  ],
                ),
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
            controller.update();
          }
        },
        child: const Icon(Icons.add),
      ),
    );
  }

  Widget _buildField(FieldDescription field, String value, {bool isCustom = false}) {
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
                  controller.update();
                },
              ),
          ],
        ),
      );
    }

    if (field.type == FIELD_TYPE_FILE) {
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
                    controller.update();
                  },
                ),
              ],
            ],
          ),
          ElevatedButton.icon(
            icon: const Icon(Icons.attach_file),
            label: Text(value.isNotEmpty ? "File selected" : "Select File"),
            onPressed: () async {
              const typeGroup = XTypeGroup(label: 'files', extensions: ['*']);
              final XFile? file = await openFile(acceptedTypeGroups: [typeGroup]);
              if (file != null) {
                final bytes = await file.readAsBytes();
                final base64String = base64Encode(bytes);
                vaultEntry.values[field.id] = base64String;
                controller.update();
              }
            },
          ),
          if (value.isNotEmpty)
            TextButton(
              child: const Text("Clear selected file"),
              onPressed: () {
                vaultEntry.values[field.id] = "";
                controller.update();
              },
            ),
          const SizedBox(height: 16),
        ],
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
                  controller.update();
                },
              ),
            ],
          ],
        ),
        TextEdit(
            value: value,
            onChanged: (value) {
              vaultEntry.values[field.id] = value;
              // appStore.getVault().saveVault();
            }),
        const SizedBox(height: 16),
      ],
    );
  }
}
