// ignore_for_file: must_be_immutable

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:paranoid_password_manager/config/env.dart';
import '../components/text_edit.dart';
import '../components/icon_dialog.dart';
import '../config/store.dart';
import '../models/form_template.dart';
import '../models/field_description.dart';
import '../utils.dart';
import '../icons.dart';
import 'template_field_edit.dart';

class TemplateEditScreen extends StatelessWidget {
  FormTemplate template;
  late RxList<FieldDescription> fields;
  RxBool modified = false.obs;
  RxString name = ''.obs;
  bool isModified = false;
  Rx<String?> selectedIcon = Rx<String?>(null);
  Rx<String?> selectedIconColor = Rx<String?>(null);

  TemplateEditScreen({super.key, required this.template}) {
    // make a copy of template.fields
    List<FieldDescription> fields = [];
    for (var field in template.fields.obs) {
      fields.add(FieldDescription.fromJson(field.toJson()));
    }

    // assign the copy to the fields variable
    this.fields = fields.obs;
    name = template.name;
    selectedIcon.value = template.icon.value;
    selectedIconColor.value = template.iconColor.value;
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
              isModified = true;
            }
          },
        ),
        IconButton(
          icon: const Icon(Icons.delete),
          onPressed: () {
            fields.removeAt(i);
            isModified = true;
          },
        ),
        IS_DESKTOP ? const SizedBox(width: 30) : const SizedBox(width: 0),
      ],
    );
  }

  Widget _fieldsList() {
    return Obx(
      () => ReorderableListView(
        children: [
          for (var i = 0; i < fields.length; i++)
            ListTile(
              key: Key(fields[i].id),
              leading: IS_DESKTOP ? null : const Icon(Icons.drag_handle),
              title: Text(fields[i].name),
              subtitle: Text('Type: ${fields[i].type}'), // Added to display field type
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
          isModified = true;
        },
      ),
    );
  }

  Widget _iconSelector(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Template Icon',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Obx(() => Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: selectedIcon.value == null
                          ? Icon(
                              Icons.add_photo_alternate,
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                            )
                          : AppIcons.getColoredIcon(
                              selectedIcon.value,
                              selectedIconColor.value,
                              32,
                            ),
                    )),
                const SizedBox(width: 16),
                ElevatedButton(
                  onPressed: () async {
                    await showIconDialog(
                      context: context,
                      currentIcon: selectedIcon.value,
                      currentColor: selectedIconColor.value != null
                          ? Color(int.parse(selectedIconColor.value!, radix: 16) | 0xFF000000)
                          : null,
                      onIconSelected: (icon, color) {
                        selectedIcon.value = icon;
                        selectedIconColor.value = color;
                        isModified = true;
                      },
                    );
                  },
                  child: const Text('Select Icon'),
                ),
                if (selectedIcon.value != null) ...[
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () {
                      selectedIcon.value = null;
                      selectedIconColor.value = null;
                      isModified = true;
                    },
                    child: const Text('Clear'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // ignore: deprecated_member_use
    return WillPopScope(
      onWillPop: () async {
        if (!isModified) return true;

        return await Get.dialog(
              AlertDialog(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(5), // Adjust border radius here
                ),
                title: const Text('Confirm'),
                content: const Text('You didn\'t save your changes. Are you sure you want to leave?'),
                actions: <Widget>[
                  TextButton(
                    child: const Text('No'),
                    onPressed: () => Get.back(result: false),
                  ),
                  TextButton(
                    child: const Text('Yes', style: TextStyle(color: Colors.white)),
                    onPressed: () => {
                      appStore.getVault().templatesSave(true),
                      Get.back(result: true),
                    },
                  ),
                ],
              ),
            ) ??
            false;
      },
      child: Scaffold(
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
                template.setIcon(selectedIcon.value, selectedIconColor.value);

                appStore.getVault().templatesSave(true);

                // Go back to the previous screen and pass the refresh flag to true
                Get.back(result: true);
              },
            ),
          ],
        ),
        body: Column(
          children: [
            _iconSelector(context),
            Expanded(
              child: _fieldsList(),
            ),
          ],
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
            isModified = true;
          },
        ),
      ),
    );
  }
}
