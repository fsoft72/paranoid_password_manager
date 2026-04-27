// ignore_for_file: no_leading_underscores_for_local_identifiers

import 'dart:convert'; // Added for base64Encode
import 'package:file_selector/file_selector.dart'; // Added for file selection
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:liwe3/components/tag_input.dart';
import '../components/icon_dialog.dart';
import '../config/app_colors.dart';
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
    final wsId = appStore.currentWorkspaceId.value;
    if (wsId.isNotEmpty &&
        vaultEntry.title.isEmpty &&
        vaultEntry.workspaceIds.isEmpty) {
      vaultEntry.workspaceIds.add(wsId);
    }
  }

  void saveData() {
    appStore.getVault().addEntry(vaultEntry);
    Get.offAll(() => const HomeScreen());
  }

  @override
  Widget build(BuildContext context) {
    FormTemplate template = vaultEntry.form;
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: AppColors.DEEP_DARK,
      appBar: AppBar(
        backgroundColor: AppColors.NAVY_DARK,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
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
            style: ElevatedButton.styleFrom(
              backgroundColor: colorScheme.primary.withAlpha(30),
              foregroundColor: colorScheme.primary,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text('Template'),
          ),
          IconButton(
            icon: const Icon(Icons.check_rounded),
            onPressed: saveData,
          ),
        ],
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [AppColors.NAVY_DARK, AppColors.DEEP_DARK],
            stops: [0.0, 0.3],
          ),
        ),
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: GetBuilder<EntryEditController>(
                  builder: (controller) => ListView(
                    children: [
                      ...template.fields.map((field) {
                        final value = vaultEntry.values[field.id] ?? '';
                        return _buildField(context, field, value);
                      }),
                      if (vaultEntry.customFields.isNotEmpty) ...[
                        ...vaultEntry.customFields.map((field) {
                          final value = vaultEntry.values[field.id] ?? '';
                          return _buildField(context, field, value, isCustom: true);
                        }),
                      ],
                      _buildWorkspaceSection(context),
                    ],
                  ),
                ),
              ),
            ),
            TagInput()
          ],
        ),
      ),
      floatingActionButton: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: colorScheme.primary.withAlpha(80),
              blurRadius: 16,
              spreadRadius: 2,
            ),
          ],
        ),
        child: FloatingActionButton(
          backgroundColor: colorScheme.primary,
          elevation: 6,
          onPressed: () async {
            final FieldDescription? newField = await Get.to(
              () => TemplateFieldEditScreen(field: null),
            );
            if (newField != null) {
              vaultEntry.addCustomField(newField);
              controller.update();
            }
          },
          child: const Icon(Icons.add, size: 28, color: Colors.white),
        ),
      ),
    );
  }

  Widget _buildField(BuildContext context, FieldDescription field, String value, {bool isCustom = false}) {
    final colorScheme = Theme.of(context).colorScheme;

    if (field.type == FIELD_TYPE_SECTION) {
      return Padding(
        padding: const EdgeInsets.only(top: 20.0, bottom: 8.0),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: colorScheme.primary.withAlpha(15),
            borderRadius: BorderRadius.circular(8),
            border: Border(
              bottom: BorderSide(color: colorScheme.primary.withAlpha(25), width: 0.5),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  value.isEmpty ? field.name : value,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: colorScheme.primary.withAlpha(200),
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              if (isCustom)
                IconButton(
                  icon: Icon(Icons.delete_outline, size: 20, color: colorScheme.primary.withAlpha(120)),
                  onPressed: () {
                    vaultEntry.customFields.remove(field);
                    vaultEntry.values.remove(field.id);
                    controller.update();
                  },
                ),
            ],
          ),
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
                style: TextStyle(
                  color: colorScheme.primary.withAlpha(180),
                  fontSize: 12,
                ),
              ),
              if (isCustom) ...[
                const Spacer(),
                IconButton(
                  icon: Icon(Icons.delete_outline, size: 20, color: colorScheme.primary.withAlpha(120)),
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
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.INPUT_FILL,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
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
              child: Text("Clear selected file", style: TextStyle(color: colorScheme.primary.withAlpha(150))),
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
              style: TextStyle(
                color: colorScheme.primary.withAlpha(180),
                fontSize: 12,
              ),
            ),
            if (isCustom) ...[
              const Spacer(),
              IconButton(
                icon: Icon(Icons.delete_outline, size: 20, color: colorScheme.primary.withAlpha(120)),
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
            }),
        const SizedBox(height: 16),
      ],
    );
  }

  /// Renders the "Workspaces" section at the bottom of the edit form.
  ///
  /// One CheckboxListTile per existing workspace; toggling adds/removes the
  /// workspace ID on the entry. Hidden entirely when no workspaces exist.
  Widget _buildWorkspaceSection(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Obx(() {
      final workspaces = appStore.workspaceVault.workspaces;
      if (workspaces.isEmpty) return const SizedBox.shrink();

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 24.0, bottom: 8.0),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: colorScheme.primary.withAlpha(15),
                borderRadius: BorderRadius.circular(8),
                border: Border(
                  bottom: BorderSide(color: colorScheme.primary.withAlpha(25), width: 0.5),
                ),
              ),
              child: Text(
                'Workspaces',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: colorScheme.primary.withAlpha(200),
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ),
          ...workspaces.map((w) => Obx(() {
                final isChecked = vaultEntry.workspaceIds.contains(w.id);
                return CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  dense: true,
                  title: Text(w.name.value),
                  value: isChecked,
                  onChanged: (v) {
                    if (v == true) {
                      if (!vaultEntry.workspaceIds.contains(w.id)) {
                        vaultEntry.workspaceIds.add(w.id);
                      }
                    } else {
                      vaultEntry.workspaceIds.remove(w.id);
                    }
                  },
                );
              })),
        ],
      );
    });
  }
}
