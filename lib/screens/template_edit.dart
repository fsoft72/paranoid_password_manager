// ignore_for_file: must_be_immutable

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:paranoid_password_manager/config/app_colors.dart';
import 'package:paranoid_password_manager/config/env.dart';
import '../components/gradient_background.dart';
import '../components/text_edit.dart';
import '../components/icon_dialog.dart';
import '../config/store.dart';
import '../config/template_field_types.dart';
import '../models/entry_field.dart';
import '../models/form_template.dart';
import '../icons.dart';
import 'template_field_edit.dart';

class TemplateEditScreen extends StatelessWidget {
  FormTemplate template;
  late RxList<TemplateField> fields;
  RxBool modified = false.obs;
  RxString name = ''.obs;
  bool isModified = false;
  Rx<String?> selectedIcon = Rx<String?>(null);
  Rx<String?> selectedIconColor = Rx<String?>(null);

  TemplateEditScreen({super.key, required this.template}) {
    // Edit a copy of the fields: the template changes only on save.
    fields = template.fields.map((f) => f.copy()).toList().obs;
    name = template.name;
    selectedIcon.value = template.icon.value;
    selectedIconColor.value = template.iconColor.value;
  }

  Widget _field(List<TemplateField> fields, int i, BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          icon: Icon(Icons.edit, color: colorScheme.primary.withAlpha(180)),
          onPressed: () async {
            final TemplateField? result = await Get.to(() => TemplateFieldEditScreen(field: fields[i]));
            if (result != null) {
              fields[i] = result;
              isModified = true;
            }
          },
        ),
        IconButton(
          icon: Icon(Icons.delete, color: Colors.red.withAlpha(180)),
          onPressed: () {
            fields.removeAt(i);
            isModified = true;
          },
        ),
        IS_DESKTOP ? const SizedBox(width: 30) : const SizedBox(width: 0),
      ],
    );
  }

  Widget _fieldsList(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Obx(
      () => ReorderableListView(
        children: [
          for (var i = 0; i < fields.length; i++)
            Container(
              key: ObjectKey(fields[i]),
              margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.FIELD_ROW_BG,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colorScheme.primary.withAlpha(20), width: 0.5),
              ),
              child: ListTile(
                leading: IS_DESKTOP
                    ? null
                    : Icon(Icons.drag_handle, color: Colors.grey[600]),
                title: Text(fields[i].label, style: const TextStyle(fontWeight: FontWeight.w500)),
                subtitle: Text(
                  'Type: ${fieldTypeLabel(fields[i].type)}${fields[i].sensitive ? ', sensitive' : ''}${fields[i].required ? ', required' : ''}',
                  style: TextStyle(color: Colors.grey[500], fontSize: 13),
                ),
                trailing: _field(fields, i, context),
              ),
            ),
        ],
        onReorderItem: (oldIndex, newIndex) {
          final field = fields[oldIndex];
          fields.removeAt(oldIndex);
          fields.insert(newIndex, field);
          isModified = true;
        },
      ),
    );
  }

  Widget _iconSelector(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      margin: const EdgeInsets.all(12),
      padding: const EdgeInsets.all(16.0),
      decoration: BoxDecoration(
        color: AppColors.FIELD_ROW_BG,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.primary.withAlpha(25), width: 0.5),
        boxShadow: [
          BoxShadow(
            color: colorScheme.primary.withAlpha(10),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Template Icon',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: colorScheme.primary.withAlpha(200),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Obx(() => Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: colorScheme.primary.withAlpha(30),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: colorScheme.primary.withAlpha(40), width: 0.5),
                    ),
                    child: selectedIcon.value == null
                        ? Icon(
                            Icons.add_photo_alternate,
                            color: colorScheme.primary.withAlpha(150),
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
                style: ElevatedButton.styleFrom(
                  backgroundColor: colorScheme.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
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
                  style: TextButton.styleFrom(foregroundColor: Colors.red.withAlpha(180)),
                  child: const Text('Clear'),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    // ignore: deprecated_member_use
    return WillPopScope(
      onWillPop: () async {
        if (!isModified) return true;

        return await Get.dialog(
              AlertDialog(
                backgroundColor: AppColors.FIELD_ROW_BG,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                title: const Text('Confirm'),
                content: const Text('You didn\'t save your changes. Are you sure you want to leave?'),
                actions: <Widget>[
                  TextButton(
                    child: Text('No', style: TextStyle(color: colorScheme.primary)),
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
        backgroundColor: AppColors.DEEP_DARK,
        appBar: AppBar(
          backgroundColor: AppColors.NAVY_DARK,
          elevation: 0,
          surfaceTintColor: Colors.transparent,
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
                template.fields.clear();

                for (var field in fields) {
                  template.fields.add(field.copy());
                }

                template.name = name;
                template.setIcon(selectedIcon.value, selectedIconColor.value);

                appStore.getVault().templatesSave(true);

                Get.back(result: true);
              },
            ),
          ],
        ),
        body: GradientBackground(
          child: Column(
            children: [
              _iconSelector(context),
              Expanded(
                child: _fieldsList(context),
              ),
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton(
          backgroundColor: colorScheme.primary,
          foregroundColor: Colors.white,
          elevation: 6,
          child: const Icon(Icons.add),
          onPressed: () {
            fields.add(TemplateField(label: 'New Field', type: FIELD_TYPE_TEXT));
            isModified = true;
          },
        ),
      ),
    );
  }
}
