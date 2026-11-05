// ignore_for_file: no_leading_underscores_for_local_identifiers

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:liwe3/components/dialog.dart';
import 'package:liwe3/utils/debug.dart';
import 'package:paranoid_password_manager/components/gradient_background.dart';
import 'package:paranoid_password_manager/config/app_colors.dart';
import 'package:paranoid_password_manager/config/store.dart';
import 'package:paranoid_password_manager/config/template_field_types.dart';
import 'package:url_launcher/url_launcher.dart';
import '../icons.dart';
import '../utils/color_utils.dart';
import '../models/entry_field.dart';
import '../models/form_template.dart';
import '../models/vault_entry.dart';
import '../utils/clipboard_clear.dart';
import '../utils/snackbar_helper.dart';
import 'entry_edit.dart';
import 'home.dart';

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
  await copyToClipboard(value, sensitive: sensitive);

  if (!context.mounted) return;

  final msg =
      sensitive ? '$fieldName copied — clears in ${CLIPBOARD_CLEAR_SECONDS}s' : '$fieldName copied to clipboard';
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(msg),
      duration: const Duration(seconds: 2),
      backgroundColor: Colors.green,
      behavior: SnackBarBehavior.floating,
    ),
  );
}

/// Opens [url] in the external browser (adds `https://` when no scheme is given).
Future<void> _openUrl(String url) async {
  final uri = Uri.tryParse(url.contains('://') ? url : 'https://$url');
  if (uri == null) return;
  try {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (e) {
    showSafeSnackbar(title: 'Error', message: 'Cannot open $url', backgroundColor: Colors.red);
  }
}

/// Read-only view of an entry: its own fields in order.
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

  /// Asks for a name and stores a new template with the fields of this entry.
  Future<void> saveAsTemplate() async {
    final nameCtrl = TextEditingController(text: vaultEntry.title);
    String? error;

    await Get.dialog(
      StatefulBuilder(
        builder: (context, setDialogState) {
          void submit() {
            final name = nameCtrl.text.trim();
            if (name.isEmpty) {
              setDialogState(() => error = 'Name is required');
              return;
            }
            final vault = appStore.getVault();
            vault.templateManager.addTemplate(FormTemplate.fromEntry(vaultEntry, name));
            vault.requestSaveVault();
            Get.back();
            showSafeSnackbar(title: 'Template', message: 'Template "$name" created', backgroundColor: Colors.green);
          }

          return AlertDialog(
            backgroundColor: AppColors.FIELD_ROW_BG,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Text('Save as template'),
            content: TextField(
              controller: nameCtrl,
              autofocus: true,
              decoration: InputDecoration(labelText: 'Template name', errorText: error),
              onSubmitted: (_) => submit(),
            ),
            actions: [
              TextButton(onPressed: Get.back, child: const Text('Cancel')),
              TextButton(onPressed: submit, child: const Text('Save')),
            ],
          );
        },
      ),
    );
  }

  /// The tags as small buttons, below the fields. Tapping one goes back to the
  /// list filtered by that tag.
  Widget _buildTags(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Tags', style: TextStyle(color: AppColors.FIELD_LABEL, fontSize: 12)),
          Wrap(
            spacing: 8,
            children: [
              for (final tag in vaultEntry.tags)
                ActionChip(
                  label: Text(tag),
                  onPressed: () {
                    appStore.filterByTag(tag);
                    Navigator.of(context).pop();
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// Fields shown by the view: non-empty fields, and a section only when a
  /// shown field follows it before the next section.
  List<MapEntry<String, EntryField>> _visibleFields() {
    final result = <MapEntry<String, EntryField>>[];
    MapEntry<String, EntryField>? pendingSection;
    for (final kv in vaultEntry.fields.entries) {
      if (kv.value.type == FIELD_TYPE_SECTION) {
        pendingSection = kv;
        continue;
      }
      if (kv.value.value.isEmpty) continue;
      if (pendingSection != null) result.add(pendingSection);
      pendingSection = null;
      result.add(kv);
    }
    return result;
  }

  /// First non-sensitive text value, shown under the title.
  String _subtitle() {
    for (final f in vaultEntry.fields.values) {
      if (f.sensitive || f.value.isEmpty) continue;
      if (f.type == FIELD_TYPE_SECTION || f.type == FIELD_TYPE_FILE || f.type == FIELD_TYPE_PASSWORD) continue;
      return f.value;
    }
    return '';
  }

  /// Formats a ms timestamp as local `yyyy-mm-dd hh:mm:ss`.
  String _formatTime(int ms) {
    if (ms <= 0) return '-';
    return DateTime.fromMillisecondsSinceEpoch(ms).toString().split('.')[0];
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    Widget _menu() {
      return PopupMenuButton(
        itemBuilder: (BuildContext context) => [
          PopupMenuItem(
            value: 1,
            onTap: saveAsTemplate,
            child: const Text('Save as template'),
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

    Widget _buildSection(BuildContext context, EntryField field) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
        decoration: BoxDecoration(
          color: colorScheme.primary.withAlpha(15),
          border: Border(
            bottom: BorderSide(color: colorScheme.primary.withAlpha(25), width: 0.5),
          ),
        ),
        child: Text(
          field.label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.bold,
            color: AppColors.FIELD_LABEL,
            letterSpacing: 1,
          ),
        ),
      );
    }

    Widget _buildField(BuildContext context, EntryField field) {
      final value = field.value;
      final bool isSensitive = field.sensitive || field.type == FIELD_TYPE_PASSWORD;
      final bool isUrl = field.type == FIELD_TYPE_URL;
      final bool isTextArea = field.type == FIELD_TYPE_TEXTAREA;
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
                  field.label.toUpperCase(),
                  style: TextStyle(
                    color: AppColors.FIELD_LABEL,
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
                field.label,
                style: TextStyle(
                  color: AppColors.FIELD_LABEL,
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
                    child: Obx(() => isUrl && showValue.value
                        ? GestureDetector(
                            onTap: () => _openUrl(value),
                            child: Text(
                              value,
                              style: TextStyle(
                                color: Colors.blue[300],
                                fontSize: 14,
                                decoration: TextDecoration.underline,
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
                            // Text areas show every line.
                            overflow: isTextArea ? null : TextOverflow.ellipsis,
                          )),
                  ),
                  const SizedBox(width: 8),
                  if (isSensitive)
                    IconButton(
                      icon: Obx(() => Icon(
                            showValue.value ? Icons.visibility_off : Icons.visibility,
                            color: AppColors.FIELD_ICON,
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
                      color: AppColors.FIELD_ICON,
                      size: 20,
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: () => _copyField(
                      context,
                      field.label,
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
      body: GradientBackground(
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
                      color: colorFromHex(vaultEntry.iconColor) ?? colorScheme.primary.withAlpha(60),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: (colorFromHex(vaultEntry.iconColor) ?? colorScheme.primary)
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
                          _subtitle(),
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.FIELD_LABEL,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.star_border, color: AppColors.FIELD_ICON),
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
                  // The entry's own fields, in order
                  ..._visibleFields().map((kv) => Builder(
                        key: ValueKey('view-${kv.key}'),
                        builder: (ctx) => kv.value.type == FIELD_TYPE_SECTION
                            ? _buildSection(ctx, kv.value)
                            : _buildField(ctx, kv.value),
                      )),

                  if (vaultEntry.tags.isNotEmpty) _buildTags(context),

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
                          'Last Modified: ${_formatTime(vaultEntry.updated)}',
                          style: TextStyle(
                            color: AppColors.FIELD_META,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Created: ${_formatTime(vaultEntry.created)}',
                          style: TextStyle(
                            color: AppColors.FIELD_META,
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
