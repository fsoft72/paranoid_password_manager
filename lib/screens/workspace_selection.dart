import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../config/app_colors.dart';
import '../config/store.dart';
import '../models/workspace.dart';
import '../models/workspace_exceptions.dart';
import '../utils/snackbar_helper.dart';

/// Screen that lists workspaces and lets the user select / create / rename / delete.
///
/// Mirrors [TemplateManagerScreen]'s visual style. The pinned "All" row maps
/// to `currentWorkspaceId == ''` (no filter).
class WorkspaceSelectionScreen extends StatelessWidget {
  const WorkspaceSelectionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: AppColors.DEEP_DARK,
      appBar: AppBar(
        backgroundColor: AppColors.NAVY_DARK,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        title: const Text('Workspaces'),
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
        child: Obx(() {
          final workspaces = appStore.workspaceVault.workspaces;
          return ListView(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
            children: [
              _buildAllRow(context),
              if (workspaces.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
                  child: Center(
                    child: Text(
                      'No workspaces yet. Tap + to create one.',
                      style: TextStyle(color: Colors.grey[500]),
                    ),
                  ),
                )
              else
                ...workspaces.map((w) => _buildWorkspaceRow(context, w)),
            ],
          );
        }),
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: colorScheme.primary,
        onPressed: () => _showCreateDialog(context),
        child: const Icon(Icons.add, color: Colors.white),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Rows
  // ---------------------------------------------------------------------------

  /// Builds the pinned-first "All" row (no-filter selector).
  Widget _buildAllRow(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () async {
          await appStore.setCurrentWorkspaceId('');
          Get.back();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          decoration: BoxDecoration(
            color: AppColors.FIELD_ROW_BG,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colorScheme.primary.withAlpha(30), width: 0.5),
          ),
          child: Row(
            children: [
              Icon(Icons.all_inclusive_rounded, color: colorScheme.primary.withAlpha(180)),
              const SizedBox(width: 12),
              const Expanded(
                child: Text('All', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
              ),
              Obx(() => appStore.currentWorkspaceId.value.isEmpty
                  ? Icon(Icons.check_rounded, color: colorScheme.primary)
                  : const SizedBox.shrink()),
            ],
          ),
        ),
      ),
    );
  }

  /// Builds a single user-workspace row with tap-to-select + long-press / ⋮ menu.
  Widget _buildWorkspaceRow(BuildContext context, Workspace w) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () async {
          await appStore.setCurrentWorkspaceId(w.id);
          Get.back();
        },
        onLongPress: () => _showRowMenu(context, w),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          decoration: BoxDecoration(
            color: AppColors.FIELD_ROW_BG,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colorScheme.primary.withAlpha(30), width: 0.5),
          ),
          child: Row(
            children: [
              Icon(Icons.folder_rounded, color: colorScheme.primary.withAlpha(180)),
              const SizedBox(width: 12),
              Expanded(
                child: Obx(() => Text(
                      w.name.value,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
                    )),
              ),
              Obx(() {
                final isSelected = appStore.currentWorkspaceId.value == w.id;
                if (isSelected) {
                  return Icon(Icons.check_rounded, color: colorScheme.primary);
                }
                return PopupMenuButton<String>(
                  icon: Icon(Icons.more_vert, color: colorScheme.primary.withAlpha(150)),
                  onSelected: (value) {
                    if (value == 'rename') _showRenameDialog(context, w);
                    if (value == 'delete') _showDeleteDialog(context, w);
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem<String>(value: 'rename', child: Text('Rename')),
                    PopupMenuItem<String>(value: 'delete', child: Text('Delete')),
                  ],
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  /// Shows the long-press bottom-sheet menu (Rename / Delete).
  void _showRowMenu(BuildContext context, Workspace w) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.NAVY_DARK,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit),
              title: const Text('Rename'),
              onTap: () {
                Navigator.pop(ctx);
                _showRenameDialog(context, w);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete, color: Colors.red),
              title: const Text('Delete', style: TextStyle(color: Colors.red)),
              onTap: () {
                Navigator.pop(ctx);
                _showDeleteDialog(context, w);
              },
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Dialogs
  // ---------------------------------------------------------------------------

  /// Shows the "create workspace" single-field dialog.
  void _showCreateDialog(BuildContext context) {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New workspace'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Name'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            onPressed: () async {
              final name = controller.text;
              try {
                appStore.workspaceVault.create(name);
                await appStore.workspaceVault.save();
                if (ctx.mounted) Navigator.pop(ctx);
              } on WorkspaceNameInvalidException {
                _showError('Workspace name cannot be empty');
              } on WorkspaceNameDuplicateException catch (e) {
                _showError('A workspace named "${e.name}" already exists');
              } catch (e) {
                _showError('Could not save workspace: $e');
              }
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
  }

  /// Shows the "rename workspace" pre-filled single-field dialog.
  void _showRenameDialog(BuildContext context, Workspace w) {
    final controller = TextEditingController(text: w.name.value);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename workspace'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Name'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            onPressed: () async {
              final name = controller.text;
              try {
                appStore.workspaceVault.rename(w.id, name);
                await appStore.workspaceVault.save();
                if (ctx.mounted) Navigator.pop(ctx);
              } on WorkspaceNameInvalidException {
                _showError('Workspace name cannot be empty');
              } on WorkspaceNameDuplicateException catch (e) {
                _showError('A workspace named "${e.name}" already exists');
              } catch (e) {
                _showError('Could not save workspace: $e');
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  /// Shows the destructive delete confirmation dialog.
  void _showDeleteDialog(BuildContext context, Workspace w) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text("Delete workspace '${w.name.value}'?"),
        content: const Text(
          'Entries assigned to this workspace will not be deleted. '
          'Only the workspace tag is removed.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await appStore.deleteWorkspace(w.id);
            },
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  /// Displays a red snackbar with the supplied message.
  void _showError(String message) {
    showSafeSnackbar(
      title: 'Error',
      message: message,
      backgroundColor: Colors.red.withAlpha(200),
    );
  }
}
