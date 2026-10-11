import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../components/gradient_background.dart';
import '../config/app_colors.dart';
import '../config/store.dart';
import '../import/enpass_importer.dart';
import '../import/import_models.dart';
import '../import/import_service.dart';

/// Controller of [ImportOthersScreen]: picks the file, runs the import.
class ImportOthersController extends GetxController {
  /// How duplicate titles are handled.
  final Rx<ImportConflictPolicy> policy = ImportConflictPolicy.ask.obs;

  /// True while an import is running.
  final RxBool busy = false.obs;

  /// Sticky decision set by "apply to all" in the conflict dialog.
  ImportConflictDecision? _stickyDecision;

  /// Lets the user pick an Enpass JSON file and imports it.
  Future<void> pickAndImport() async {
    if (busy.value) return;

    const typeGroup = XTypeGroup(label: 'JSON', extensions: ['json']);
    final XFile? file = await openFile(acceptedTypeGroups: [typeGroup]);
    if (file == null) return;

    busy.value = true;
    _stickyDecision = null;
    try {
      final parsed = const EnpassImporter().parse(await file.readAsString());
      final service = ImportService(vault: appStore.getVault(), workspaceVault: appStore.workspaceVault);
      final summary = await service.importItems(parsed.items, policy: policy.value, resolver: _askConflict);
      await _showSummary(parsed, summary);
    } on FormatException catch (e) {
      Get.snackbar('Import failed', e.message, snackPosition: SnackPosition.BOTTOM);
    } catch (e) {
      Get.snackbar('Import failed', '$e', snackPosition: SnackPosition.BOTTOM);
    } finally {
      busy.value = false;
    }
  }

  /// Asks the user what to do with a duplicate [item].
  Future<ImportConflictDecision> _askConflict(ImportItem item) async {
    if (_stickyDecision != null) return _stickyDecision!;

    final result = await Get.dialog<_ConflictAnswer>(
      AlertDialog(
        title: const Text('Duplicate title'),
        content: Text('An entry titled "${item.title}" already exists.'),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: _ConflictAnswer(ImportConflictDecision.skip, false)),
            child: const Text('Skip'),
          ),
          TextButton(
            onPressed: () => Get.back(result: _ConflictAnswer(ImportConflictDecision.skip, true)),
            child: const Text('Skip all'),
          ),
          TextButton(
            onPressed: () => Get.back(result: _ConflictAnswer(ImportConflictDecision.overwrite, false)),
            child: const Text('Overwrite'),
          ),
          TextButton(
            onPressed: () => Get.back(result: _ConflictAnswer(ImportConflictDecision.overwrite, true)),
            child: const Text('Overwrite all'),
          ),
        ],
      ),
      barrierDismissible: false,
    );

    final answer = result ?? _ConflictAnswer(ImportConflictDecision.skip, false);
    if (answer.applyToAll) _stickyDecision = answer.decision;
    return answer.decision;
  }

  /// Shows the final report.
  Future<void> _showSummary(ImportParseResult parsed, ImportSummary summary) async {
    final lines = [
      'Created: ${summary.created}',
      'Overwritten: ${summary.overwritten}',
      'Skipped (duplicate): ${summary.skippedDuplicates}',
      'Skipped (trashed): ${parsed.skippedTrashed}',
      'Skipped (archived): ${parsed.skippedArchived}',
      'Templates created: ${summary.templatesCreated}',
      'Workspaces created: ${summary.workspacesCreated}',
    ];
    await Get.dialog(
      AlertDialog(
        title: const Text('Import completed'),
        content: Text(lines.join('\n')),
        actions: [TextButton(onPressed: Get.back, child: const Text('OK'))],
      ),
    );
  }
}

/// Answer of the conflict dialog.
class _ConflictAnswer {
  final ImportConflictDecision decision;
  final bool applyToAll;

  _ConflictAnswer(this.decision, this.applyToAll);
}

/// Screen to import data exported by other password managers.
class ImportOthersScreen extends StatelessWidget {
  const ImportOthersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return GetBuilder<ImportOthersController>(
      init: ImportOthersController(),
      builder: (controller) => Scaffold(
        backgroundColor: AppColors.DEEP_DARK,
        appBar: AppBar(
          backgroundColor: AppColors.NAVY_DARK,
          elevation: 0,
          surfaceTintColor: Colors.transparent,
          title: const Text('Import from others'),
        ),
        body: GradientBackground(
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Source: Enpass (unencrypted JSON export). Trashed and archived items are not imported.',
                  style: TextStyle(fontSize: 16.0, color: Colors.grey[400]),
                ),
                const SizedBox(height: 24.0),
                const Text('If an entry with the same title already exists:', style: TextStyle(fontSize: 16.0)),
                Obx(
                  () => RadioGroup<ImportConflictPolicy>(
                    groupValue: controller.policy.value,
                    onChanged: (v) => controller.policy.value = v ?? ImportConflictPolicy.ask,
                    child: const Column(
                      children: [
                        RadioListTile<ImportConflictPolicy>(
                          value: ImportConflictPolicy.overwrite,
                          title: Text('Overwrite the one in the vault'),
                        ),
                        RadioListTile<ImportConflictPolicy>(
                          value: ImportConflictPolicy.skip,
                          title: Text('Skip it (exclude from import)'),
                        ),
                        RadioListTile<ImportConflictPolicy>(
                          value: ImportConflictPolicy.ask,
                          title: Text('Ask me every time'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24.0),
                Obx(
                  () => SizedBox(
                    height: 52,
                    child: ElevatedButton(
                      onPressed: controller.busy.value ? null : controller.pickAndImport,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: colorScheme.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                      child: Text(
                        controller.busy.value ? 'Importing...' : 'Choose file and import',
                        style: const TextStyle(fontSize: 16.0, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
