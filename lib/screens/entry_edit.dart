// ignore_for_file: no_leading_underscores_for_local_identifiers

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:liwe3/components/tag_input.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:paranoid_password_manager/screens/home.dart';
import 'package:paranoid_password_manager/screens/template_field_edit.dart';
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
    Get.offAll(() => HomeScreen());
  }

  void _showIconSelector(BuildContext context) {
    final List<MapEntry<String, IconData>> icons = controller.iconMap.entries.toList();

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Select Icon'),
          content: SizedBox(
            width: double.maxFinite,
            child: GridView.builder(
              shrinkWrap: true,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 6,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
              ),
              itemCount: icons.length,
              itemBuilder: (context, index) {
                final entry = icons[index];
                return InkWell(
                  onTap: () {
                    controller.setIcon(entry.key);
                    Navigator.pop(context);
                  },
                  child: GetBuilder<EntryEditController>(
                    builder: (controller) => Icon(
                      entry.value,
                      color: vaultEntry.icon == entry.key ? Theme.of(context).colorScheme.primary : null,
                      size: 24,
                    ),
                  ),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                controller.setIcon(null);
                Navigator.pop(context);
              },
              child: const Text('Clear'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    FormTemplate template = vaultEntry.form;

    return Scaffold(
      appBar: AppBar(
        leading: GetBuilder<EntryEditController>(
          builder: (controller) => IconButton(
            icon: Icon(
              vaultEntry.icon != null && controller.iconMap.containsKey(vaultEntry.icon)
                  ? controller.iconMap[vaultEntry.icon]!
                  : Icons.folder,
              size: 24,
            ),
            onPressed: () => _showIconSelector(context),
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
              appStore.getVault().saveVault();
            }),
        const SizedBox(height: 16),
      ],
    );
  }
}
