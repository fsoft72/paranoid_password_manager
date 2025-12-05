// ignore_for_file: no_leading_underscores_for_local_identifiers

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:liwe3/components/dialog.dart';
import 'package:liwe3/utils/debug.dart';
import 'package:paranoid_password_manager/config/store.dart';
import 'package:paranoid_password_manager/config/template_field_types.dart';
import 'package:paranoid_password_manager/screens/template_edit.dart';
import '../models/field_description.dart';
import '../models/form_template.dart';
import '../models/vault_entry.dart';
import 'entry_edit.dart';
import 'home.dart';

class EntryViewScreen extends StatelessWidget {
  final VaultEntry vaultEntry;

  const EntryViewScreen({super.key, required this.vaultEntry});

  void deleteRecord() {
    // Open a dialog to confirm deletion
    void ok() async {
      final vault = appStore.getVault();

      await vault.delEntry(vaultEntry);
      Get.off(HomeScreen());
    }

    void cancel() {
      zprint("Cancel");
    }

    confirmDialog(
      confirm: ok,
      cancel: cancel,
    );
  }

  @override
  Widget build(BuildContext context) {
    FormTemplate template = vaultEntry.form;

    Widget _menu() {
      return PopupMenuButton(
        itemBuilder: (BuildContext context) => [
          PopupMenuItem(
            value: 1,
            onTap: () => Get.to(() => TemplateEditScreen(template: template)),
            child: const Text('Edit Template'),
          ),
          PopupMenuItem(
            value: 2,
            onTap: deleteRecord,
            child: const Text('Delete Record'),
          ),
        ],
        icon: const Icon(Icons.more_vert),
        onSelected: (value) {
          // Add your menu button logic here
        },
      );
    }

    Widget _buildField(FieldDescription field, String value) {
      bool isSensitive = field.sensitive;
      final RxBool showValue = isSensitive ? false.obs : true.obs;

      if (field.type == FIELD_TYPE_FILE) {
        // For file type, we might want to display the filename or a placeholder.
        // The actual base64 content is too large to display directly.
        // We'll show a button to view/change the file and the filename if available.
        String displayValue = "No file selected";
        if (value.isNotEmpty) {
          // Assuming you might store filename like: "filename.ext:base64string"
          // Or, you might have a separate field for filename.
          // For this example, let's just indicate a file is present.
          displayValue = "File selected (click to change)";
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(field.name, style: const TextStyle(fontWeight: FontWeight.bold)),
            TextButton(
              child: Text(displayValue),
              onPressed: () {
                // Potentially open the file or allow changing it.
                // This part would be similar to the edit screen's file handling.
                // For viewing, you might decode and open with a suitable app.
                // For simplicity, this example doesn't implement full view/change here.
                Get.snackbar(
                  "File Handling",
                  "File interaction logic to be implemented here.",
                  snackPosition: SnackPosition.BOTTOM,
                );
              },
            ),
            const SizedBox(height: 10),
          ],
        );
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            field.name,
            style: const TextStyle(
              color: Colors.blue,
              fontSize: 12,
            ),
          ),
          GestureDetector(
            onTap: () {
              Get.snackbar(
                'Clipboard ready',
                '${field.name} copied to clipboard',
                snackPosition: SnackPosition.BOTTOM,
                duration: const Duration(seconds: 3),
                backgroundColor: Colors.green,
              );
              Clipboard.setData(
                ClipboardData(text: value),
              );
            },
            child: Row(
              children: [
                Expanded(
                  child: Obx(() => Text(
                        showValue.value ? value : '•' * value.length,
                        style: const TextStyle(
                          fontSize: 14,
                        ),
                      )),
                ),
                if (isSensitive)
                  IconButton(
                    icon: Obx(() => Icon(showValue.value ? Icons.visibility : Icons.visibility_off)),
                    onPressed: () {
                      showValue.value = !showValue.value;
                    },
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(vaultEntry.title),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit),
            onPressed: () {
              // use GetX to navigate to EntryEditScreen and pass the vaultEntry object
              Get.to(() => EntryEditScreen(vaultEntry: vaultEntry));
            },
          ),
          _menu(),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: ListView(
                children: [
                  // Template fields
                  ...template.fields.map((field) {
                    final value = vaultEntry.values[field.id] ?? '';
                    if (value == '') {
                      return const SizedBox();
                    }
                    return _buildField(field, value);
                  }),

                  // Custom fields section
                  if (vaultEntry.customFields.isNotEmpty) ...[
                    ...vaultEntry.customFields.map((field) {
                      final value = vaultEntry.values[field.id] ?? '';
                      if (value == '') {
                        return const SizedBox();
                      }
                      return _buildField(field, value);
                    }),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
