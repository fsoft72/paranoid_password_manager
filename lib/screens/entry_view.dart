// ignore_for_file: no_leading_underscores_for_local_identifiers

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:liwe3/components/dialog.dart';
import 'package:liwe3/utils/debug.dart';
import 'package:paranoid_password_manager/config/store.dart';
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
          /*
          const PopupMenuItem(
            value: 2,
            child: Text('Option 2'),
          ),
          const PopupMenuItem(
            value: 3,
            child: Text('Option 3'),
          ),
					*/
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
                    icon: Obx(() => Icon(showValue.value
                        ? Icons.visibility
                        : Icons.visibility_off)),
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
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16.0),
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
