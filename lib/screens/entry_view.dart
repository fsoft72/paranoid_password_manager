// ignore_for_file: no_leading_underscores_for_local_identifiers

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:liwe3/components/dialog.dart';
import 'package:liwe3/utils/debug.dart';
import 'package:paranoid_password_manager/config/store.dart';
import 'package:paranoid_password_manager/config/template_field_types.dart';
import 'package:paranoid_password_manager/screens/template_edit.dart';
import '../components/icon_dialog.dart';
import '../icons.dart';
import '../models/field_description.dart';
import '../models/form_template.dart';
import '../models/vault_entry.dart';
import '../utils/snackbar_helper.dart';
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

    Widget _buildField(BuildContext context, FieldDescription field, String value) {
      bool isSensitive = field.sensitive;
      final RxBool showValue = isSensitive ? false.obs : true.obs;

      if (field.type == FIELD_TYPE_FILE) {
        // For file type, we might want to display the filename or a placeholder.
        String displayValue = "No file selected";
        if (value.isNotEmpty) {
          displayValue = "File selected (click to change)";
        }
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.grey[900],
            border: Border(
              bottom: BorderSide(color: Colors.grey[800]!, width: 1),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: Text(
                  field.name.toUpperCase(),
                  style: TextStyle(
                    color: Colors.grey[400],
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Expanded(
                flex: 7,
                child: TextButton(
                  child: Text(displayValue),
                  onPressed: () {
                    showSafeSnackbar(
                      title: 'File Handling',
                      message: 'File interaction logic to be implemented here.',
                    );
                  },
                ),
              ),
            ],
          ),
        );
      }

      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.grey[900],
          border: Border(
            bottom: BorderSide(color: Colors.grey[800]!, width: 1),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              flex: 3,
              child: Text(
                field.name.replaceAll('_', ' ').capitalize!,
                style: TextStyle(
                  color: Colors.grey[400],
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Expanded(
              flex: 7,
              child: Row(
                children: [
                  Expanded(
                    child: Obx(() => field.url
                        ? GestureDetector(
                            onTap: () {
                              // You could open URL here
                            },
                            child: Text(
                              showValue.value ? value : '•' * 8,
                              style: TextStyle(
                                color: field.url ? Colors.blue[300] : Colors.white,
                                fontSize: 14,
                                decoration: field.url ? TextDecoration.underline : null,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          )
                        : Text(
                            showValue.value ? value : '•' * 8,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                            ),
                            overflow: TextOverflow.ellipsis,
                          )),
                  ),
                  const SizedBox(width: 8),
                  if (isSensitive)
                    IconButton(
                      icon: Obx(() => Icon(
                            showValue.value ? Icons.visibility_off : Icons.visibility,
                            color: Colors.grey[400],
                            size: 20,
                          )),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      onPressed: () {
                        showValue.value = !showValue.value;
                      },
                    ),
                  IconButton(
                    icon: Icon(
                      Icons.copy,
                      color: Colors.grey[400],
                      size: 20,
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: value));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('${field.name} copied to clipboard'),
                            duration: const Duration(seconds: 2),
                            backgroundColor: Colors.green,
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      }
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.grey[900],
        title: Text(vaultEntry.title),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit),
            onPressed: () {
              Get.to(() => EntryEditScreen(vaultEntry: vaultEntry));
            },
          ),
          _menu(),
        ],
      ),
      body: Column(
        children: [
          // Header with icon and subtitle
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.grey[900],
              border: Border(
                bottom: BorderSide(color: Colors.grey[800]!, width: 1),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    color: vaultEntry.iconColor != null
                        ? Color(int.parse(vaultEntry.iconColor!.replaceFirst('#', ''), radix: 16) | 0xFF000000)
                        : Colors.blue,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Center(
                    child: AppIcons.getColoredIcon(
                      vaultEntry.icon,
                      'FFFFFF', // White color for icon
                      32,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        vaultEntry.title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        template.name.value.capitalize ?? '',
                        style: TextStyle(
                          color: Colors.grey[400],
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.star_border, color: Colors.grey[400]),
                  onPressed: () {
                    // TODO: Add favorite functionality
                  },
                ),
              ],
            ),
          ),

          // Fields list
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                // Template fields
                ...template.fields.map((field) {
                  final value = vaultEntry.values[field.id] ?? '';
                  if (value == '') {
                    return const SizedBox.shrink();
                  }
                  return Builder(
                    builder: (ctx) => _buildField(ctx, field, value),
                  );
                }),

                // Custom fields section
                if (vaultEntry.customFields.isNotEmpty) ...[
                  ...vaultEntry.customFields.map((field) {
                    final value = vaultEntry.values[field.id] ?? '';
                    if (value == '') {
                      return const SizedBox.shrink();
                    }
                    return Builder(
                      builder: (ctx) => _buildField(ctx, field, value),
                    );
                  }),
                ],

                // Metadata section at bottom
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.grey[900],
                    border: Border(
                      top: BorderSide(color: Colors.grey[800]!, width: 1),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Last Modified: ${DateTime.now().toString().split('.')[0]} CEST',
                        style: TextStyle(
                          color: Colors.grey[500],
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Created: ${DateTime.now().toString().split('.')[0]} CEST',
                        style: TextStyle(
                          color: Colors.grey[500],
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
