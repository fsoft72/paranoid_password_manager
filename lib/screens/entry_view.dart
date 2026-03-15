// ignore_for_file: no_leading_underscores_for_local_identifiers

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:liwe3/components/dialog.dart';
import 'package:liwe3/utils/debug.dart';
import 'package:paranoid_password_manager/config/app_colors.dart';
import 'package:paranoid_password_manager/config/store.dart';
import 'package:paranoid_password_manager/config/template_field_types.dart';
import 'package:paranoid_password_manager/screens/template_edit.dart';
import '../icons.dart';
import '../models/field_description.dart';
import '../models/form_template.dart';
import '../models/vault_entry.dart';
import '../utils/snackbar_helper.dart';
import 'entry_edit.dart';
import 'home.dart';

/// Seconds before the clipboard is automatically wiped after copying a
/// sensitive field value (e.g. password).
const _CLIPBOARD_CLEAR_SECONDS = 30;

/// Active auto-clear timer.  Cancelled and restarted each time a sensitive
/// value is copied so only the most-recent copy window counts down.
Timer? _clipboardClearTimer;

/// Copies [value] to the clipboard.
///
/// For [sensitive] fields a 30-second timer wipes the clipboard afterwards
/// and the snackbar message warns the user.  The previous timer (if any) is
/// cancelled so back-to-back copies reset the countdown.
Future<void> _copyField(
  BuildContext context,
  String fieldName,
  String value, {
  required bool sensitive,
}) async {
  await Clipboard.setData(ClipboardData(text: value));

  if (sensitive) {
    _clipboardClearTimer?.cancel();
    _clipboardClearTimer = Timer(
      const Duration(seconds: _CLIPBOARD_CLEAR_SECONDS),
      () => Clipboard.setData(const ClipboardData(text: '')),
    );
  }

  if (!context.mounted) return;

  final msg =
      sensitive ? '$fieldName copied — clears in ${_CLIPBOARD_CLEAR_SECONDS}s' : '$fieldName copied to clipboard';
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(msg),
      duration: const Duration(seconds: 2),
      backgroundColor: Colors.green,
      behavior: SnackBarBehavior.floating,
    ),
  );
}

class EntryViewScreen extends StatelessWidget {
  final VaultEntry vaultEntry;

  const EntryViewScreen({super.key, required this.vaultEntry});

  void deleteRecord() {
    // Open a dialog to confirm deletion
    void ok() async {
      final vault = appStore.getVault();

      await vault.delEntry(vaultEntry);
      Get.off(const HomeScreen());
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
    final colorScheme = Theme.of(context).colorScheme;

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
        String displayValue = "No file selected";
        if (value.isNotEmpty) {
          displayValue = "File selected (click to change)";
        }
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: const BoxDecoration(
            color: AppColors.FIELD_ROW_BG,
            border: Border(
              bottom: BorderSide(color: AppColors.FIELD_ROW_BORDER, width: 0.5),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: Text(
                  field.name.toUpperCase(),
                  style: TextStyle(
                    color: colorScheme.primary,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0.5,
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
        decoration: const BoxDecoration(
          color: AppColors.FIELD_ROW_BG,
          border: Border(
            bottom: BorderSide(color: AppColors.FIELD_ROW_BORDER, width: 0.5),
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
                  color: colorScheme.primary,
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
                              showValue.value ? value : '\u2022' * 8,
                              style: TextStyle(
                                color: field.url ? Colors.blue[300] : Colors.white,
                                fontSize: 14,
                                decoration: field.url ? TextDecoration.underline : null,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          )
                        : Text(
                            showValue.value ? value : '\u2022' * 8,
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
                            color: colorScheme.primary.withAlpha(120),
                            size: 20,
                          )),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      onPressed: () {
                        showValue.value = !showValue.value;
                      },
                    ),
                  if (isSensitive) const SizedBox(width: 16),
                  IconButton(
                    icon: Icon(
                      Icons.copy_rounded,
                      color: colorScheme.primary.withAlpha(120),
                      size: 20,
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: () => _copyField(
                      context,
                      field.name,
                      value,
                      sensitive: isSensitive,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.DEEP_DARK,
      appBar: AppBar(
        backgroundColor: AppColors.NAVY_DARK,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        title: Text(vaultEntry.title),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_rounded),
            onPressed: () {
              Get.to(() => EntryEditScreen(vaultEntry: vaultEntry));
            },
          ),
          _menu(),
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
            // Header with icon and subtitle
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: colorScheme.primary.withAlpha(10),
                border: Border(
                  bottom: BorderSide(color: colorScheme.primary.withAlpha(25), width: 0.5),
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
                          : colorScheme.primary.withAlpha(60),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: (vaultEntry.iconColor != null
                                  ? Color(
                                      int.parse(vaultEntry.iconColor!.replaceFirst('#', ''), radix: 16) | 0xFF000000)
                                  : colorScheme.primary)
                              .withAlpha(40),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Center(
                      child: AppIcons.getColoredIcon(
                        vaultEntry.icon,
                        'FFFFFF',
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
                            color: colorScheme.primary.withAlpha(180),
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.star_border, color: colorScheme.primary.withAlpha(120)),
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
                    margin: const EdgeInsets.only(top: 8),
                    decoration: BoxDecoration(
                      color: colorScheme.primary.withAlpha(8),
                      border: Border(
                        top: BorderSide(color: colorScheme.primary.withAlpha(25), width: 0.5),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Last Modified: ${DateTime.now().toString().split('.')[0]} CEST',
                          style: TextStyle(
                            color: Colors.grey[600],
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Created: ${DateTime.now().toString().split('.')[0]} CEST',
                          style: TextStyle(
                            color: Colors.grey[600],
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
      ),
    );
  }
}
