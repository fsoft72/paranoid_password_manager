import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../components/gradient_background.dart';
import '../components/icon_dialog.dart';
import '../components/tag_editor.dart';
import '../components/workspace_checkbox_list.dart';
import '../config/app_colors.dart';
import '../icons.dart';
import '../screens/home.dart';
import '../components/text_edit.dart';
import '../config/store.dart';
import '../config/template_field_types.dart';
import '../models/entry_field.dart';
import '../models/vault_entry.dart';
import '../controllers/entry_edit_controller.dart';
import '../utils/snackbar_helper.dart';

/// Edits a self-describing entry: title, icon, the ordered list of fields
/// (value, label, type, sensitive / required flags, reorder, remove), tags and
/// workspaces. Changes are made on a working copy and stored on Save.
class EntryEditScreen extends StatefulWidget {
  /// The entry to edit (a new entry or one of the vault).
  final VaultEntry vaultEntry;

  /// Creates the editor for [vaultEntry].
  const EntryEditScreen({super.key, required this.vaultEntry});

  @override
  State<EntryEditScreen> createState() => _EntryEditScreenState();
}

class _EntryEditScreenState extends State<EntryEditScreen> {
  late final EntryEditController controller;

  VaultEntry get entry => controller.vaultEntry;

  @override
  void initState() {
    super.initState();
    controller = EntryEditController(vaultEntry: widget.vaultEntry.copy());
    final wsId = appStore.currentWorkspaceId.value;
    if (wsId.isNotEmpty && entry.title.isEmpty && entry.workspaceIds.isEmpty) {
      entry.workspaceIds.add(wsId);
    }
    // The preselected workspace is not a user change.
    controller.markClean();
  }

  /// Leaves the editor, after a "Discard changes?" confirmation when the
  /// working copy has unsaved changes.
  Future<void> _onPop(bool didPop, Object? result) async {
    if (didPop) return;
    if (controller.isDirty && !await _confirmDiscard()) return;
    if (mounted) Navigator.of(context).pop();
  }

  /// Asks whether to drop the unsaved changes; true means discard.
  Future<bool> _confirmDiscard() async {
    final colorScheme = Theme.of(context).colorScheme;
    final discard = await Get.dialog<bool>(
      AlertDialog(
        backgroundColor: AppColors.FIELD_ROW_BG,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Discard changes?'),
        content: const Text('This entry has unsaved changes.'),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: Text('Keep editing', style: TextStyle(color: colorScheme.primary)),
          ),
          TextButton(
            onPressed: () => Get.back(result: true),
            child: const Text('Discard', style: TextStyle(color: AppColors.ERROR)),
          ),
        ],
      ),
    );
    return discard == true;
  }

  /// Stores the working copy in the vault, unless a required field is empty.
  void _save() {
    final missing = controller.missingRequired();
    if (missing.isNotEmpty) {
      showSafeSnackbar(
        title: 'Required fields',
        message: 'Fill in: ${missing.join(', ')}',
        backgroundColor: Colors.red,
      );
      return;
    }
    controller.commitPendingTag();
    entry.touch();
    appStore.getVault().addEntry(entry);
    Get.offAll(() => const HomeScreen());
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return GetBuilder<EntryEditController>(
      init: controller,
      global: false,
      builder: (controller) => PopScope<Object?>(
        canPop: false,
        onPopInvokedWithResult: _onPop,
        child: Scaffold(
          backgroundColor: AppColors.DEEP_DARK,
          appBar: AppBar(
            backgroundColor: AppColors.NAVY_DARK,
            elevation: 0,
            surfaceTintColor: Colors.transparent,
            leading: IconButton(
              icon: AppIcons.getColoredIcon(entry.icon, entry.iconColor, 24),
              onPressed: () => showIconDialog(
                context: context,
                currentIcon: entry.icon,
                currentColor: controller.currentIconColor,
                onIconSelected: controller.setIcon,
              ),
              tooltip: 'Change icon',
            ),
            title: TextEdit(
              value: entry.title,
              onChanged: (newTitle) => entry.title = newTitle,
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.check_rounded),
                tooltip: 'Save',
                onPressed: _save,
              ),
            ],
          ),
          body: GradientBackground(
            child: _fieldsList(context),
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
              tooltip: 'Add field',
              onPressed: () => _showAddFieldDialog(context),
              child: const Icon(Icons.add, size: 28, color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }

  /// The reorderable list of fields, with tags and workspaces as footer.
  Widget _fieldsList(BuildContext context) {
    final keys = entry.fields.keys.toList();
    return ReorderableListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      buildDefaultDragHandles: false,
      itemCount: keys.length,
      onReorderItem: controller.moveField,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionHeader(context, 'Tags'),
          TagEditor(controller: controller, allTags: _allTags()),
          _buildWorkspaceSection(context),
        ],
      ),
      itemBuilder: (context, index) {
        final key = keys[index];
        return _fieldCard(context, key, entry.fields[key]!, index);
      },
    );
  }

  /// One field: header (drag handle, label, type, remove), value editor and flags.
  Widget _fieldCard(BuildContext context, String key, EntryField field, int index) {
    final colorScheme = Theme.of(context).colorScheme;
    final isSection = field.type == FIELD_TYPE_SECTION;

    return Container(
      key: ValueKey('field-$key'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(4, 4, 8, 12),
      decoration: BoxDecoration(
        color: isSection ? colorScheme.primary.withAlpha(15) : AppColors.FIELD_ROW_BG,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.FIELD_ROW_BORDER, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ReorderableDragStartListener(
                index: index,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Icon(Icons.drag_indicator_rounded, color: Colors.grey[600], size: 20),
                ),
              ),
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _showRenameDialog(context, key, field.label),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            field.label,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colorScheme.primary.withAlpha(200),
                              fontSize: isSection ? 16 : 13,
                              fontWeight: isSection ? FontWeight.bold : FontWeight.w500,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(Icons.edit_rounded, size: 14, color: colorScheme.primary.withAlpha(100)),
                      ],
                    ),
                  ),
                ),
              ),
              _typeDropdown(key, field),
              IconButton(
                icon: Icon(Icons.delete_outline_rounded, size: 20, color: colorScheme.primary.withAlpha(120)),
                tooltip: 'Remove field',
                onPressed: () => _confirmRemove(context, key, field.label),
              ),
            ],
          ),
          if (!isSection) ...[
            Padding(
              padding: const EdgeInsets.only(left: 12, right: 4),
              child: _valueEditor(context, key, field),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Wrap(
                spacing: 8,
                children: [
                  _flagChip('Sensitive', field.sensitive, (v) => controller.setSensitive(key, v)),
                  _flagChip('Required', field.required, (v) => controller.setRequired(key, v)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Compact type picker of a field.
  Widget _typeDropdown(String key, EntryField field) {
    final known = templateFieldTypes.any((t) => t['type'] == field.type);
    return DropdownButton<String>(
      value: field.type,
      isDense: true,
      dropdownColor: AppColors.FIELD_ROW_BG,
      underline: const SizedBox(),
      style: TextStyle(color: Colors.grey[500], fontSize: 13),
      onChanged: (value) {
        if (value != null) controller.setFieldType(key, value);
      },
      items: [
        for (final t in templateFieldTypes) DropdownMenuItem<String>(value: t['type'], child: Text(t['name']!)),
        if (!known) DropdownMenuItem<String>(value: field.type, child: Text(field.type)),
      ],
    );
  }

  /// A small on / off chip for the sensitive and required flags.
  Widget _flagChip(String label, bool selected, ValueChanged<bool> onSelected) {
    return FilterChip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      selected: selected,
      onSelected: onSelected,
      visualDensity: VisualDensity.compact,
      backgroundColor: AppColors.INPUT_FILL,
      selectedColor: AppColors.PRIMARY.withAlpha(60),
      side: BorderSide(color: AppColors.PRIMARY.withAlpha(40)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    );
  }

  /// Value input of a field: file picker for files, masked input (with eye) for
  /// password / sensitive fields, plain input otherwise.
  Widget _valueEditor(BuildContext context, String key, EntryField field) {
    final colorScheme = Theme.of(context).colorScheme;

    if (field.type == FIELD_TYPE_FILE) {
      return Row(
        children: [
          ElevatedButton.icon(
            icon: const Icon(Icons.attach_file),
            label: Text(field.value.isNotEmpty ? 'File selected' : 'Select File'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.INPUT_FILL,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () async {
              const typeGroup = XTypeGroup(label: 'files', extensions: ['*']);
              final XFile? file = await openFile(acceptedTypeGroups: [typeGroup]);
              if (file == null) return;
              final bytes = await file.readAsBytes();
              controller.setValueAndRefresh(key, base64Encode(bytes));
            },
          ),
          if (field.value.isNotEmpty)
            TextButton(
              child: Text('Clear', style: TextStyle(color: colorScheme.primary.withAlpha(150))),
              onPressed: () => controller.setValueAndRefresh(key, ''),
            ),
        ],
      );
    }

    final masked = field.sensitive || field.type == FIELD_TYPE_PASSWORD;
    return TextEdit(
      // A new key when masking changes, so the input re-reads the flag.
      key: ValueKey('value-$key-$masked'),
      value: field.value,
      obscureText: masked,
      multiline: field.type == FIELD_TYPE_TEXTAREA,
      onChanged: (value) => controller.setValue(key, value),
    );
  }

  /// Asks for a label and a type, then appends the field.
  Future<void> _showAddFieldDialog(BuildContext context) async {
    final labelCtrl = TextEditingController();
    String type = FIELD_TYPE_TEXT;
    String? error;

    await Get.dialog(
      StatefulBuilder(
        builder: (context, setDialogState) {
          void submit() {
            final err = controller.addField(labelCtrl.text, type);
            if (err != null) {
              setDialogState(() => error = err);
              return;
            }
            Get.back();
          }

          return AlertDialog(
            backgroundColor: AppColors.FIELD_ROW_BG,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Text('Add field'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: labelCtrl,
                  autofocus: true,
                  decoration: InputDecoration(labelText: 'Label', errorText: error),
                  onSubmitted: (_) => submit(),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: type,
                  dropdownColor: AppColors.FIELD_ROW_BG,
                  decoration: const InputDecoration(labelText: 'Type'),
                  items: [
                    for (final t in templateFieldTypes)
                      DropdownMenuItem<String>(value: t['type'], child: Text(t['name']!)),
                  ],
                  onChanged: (value) => type = value ?? FIELD_TYPE_TEXT,
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: Get.back, child: const Text('Cancel')),
              TextButton(onPressed: submit, child: const Text('Add')),
            ],
          );
        },
      ),
    );
  }

  /// Asks for a new label of the field [key].
  Future<void> _showRenameDialog(BuildContext context, String key, String current) async {
    final labelCtrl = TextEditingController(text: current);
    String? error;

    await Get.dialog(
      StatefulBuilder(
        builder: (context, setDialogState) {
          void submit() {
            final err = controller.renameField(key, labelCtrl.text);
            if (err != null) {
              setDialogState(() => error = err);
              return;
            }
            Get.back();
          }

          return AlertDialog(
            backgroundColor: AppColors.FIELD_ROW_BG,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Text('Rename field'),
            content: TextField(
              controller: labelCtrl,
              autofocus: true,
              decoration: InputDecoration(labelText: 'Label', errorText: error),
              onSubmitted: (_) => submit(),
            ),
            actions: [
              TextButton(onPressed: Get.back, child: const Text('Cancel')),
              TextButton(onPressed: submit, child: const Text('Rename')),
            ],
          );
        },
      ),
    );
  }

  /// Removes the field [key] (and its value) after a confirmation.
  Future<void> _confirmRemove(BuildContext context, String key, String label) async {
    final colorScheme = Theme.of(context).colorScheme;
    final confirmed = await Get.dialog<bool>(
      AlertDialog(
        backgroundColor: AppColors.FIELD_ROW_BG,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Remove field'),
        content: Text('Remove "$label" and its value?'),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: Text('Cancel', style: TextStyle(color: colorScheme.primary)),
          ),
          TextButton(
            onPressed: () => Get.back(result: true),
            child: const Text('Remove', style: TextStyle(color: AppColors.ERROR)),
          ),
        ],
      ),
    );
    if (confirmed == true) controller.removeField(key);
  }

  /// Every tag used in the vault.
  List<String> _allTags() => appStore.vault.value.allTags;

  /// Title of a section below the fields.
  Widget _sectionHeader(BuildContext context, String title) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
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
          title,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: colorScheme.primary.withAlpha(200),
            letterSpacing: 0.5,
          ),
        ),
      ),
    );
  }

  /// Renders the "Workspaces" section at the bottom of the edit form.
  ///
  /// One CheckboxListTile per existing workspace; toggling adds/removes the
  /// workspace ID on the entry. Hidden entirely when no workspaces exist.
  Widget _buildWorkspaceSection(BuildContext context) {
    return Obx(() => WorkspaceCheckboxList(
          // toList() reads the RxList inside the builder, so Obx tracks it.
          workspaces: appStore.workspaceVault.workspaces.toList(),
          isChecked: (id) => entry.workspaceIds.contains(id),
          onChanged: (id, checked) {
            if (checked) {
              if (!entry.workspaceIds.contains(id)) {
                entry.workspaceIds.add(id);
              }
            } else {
              entry.workspaceIds.remove(id);
            }
          },
          header: _sectionHeader(context, 'Workspaces'),
        ));
  }
}
