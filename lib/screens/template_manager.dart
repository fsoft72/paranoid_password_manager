import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../components/gradient_background.dart';
import '../config/app_colors.dart';
import '../config/store.dart';
import '../models/form_template.dart';
import '../models/vault.dart';
import '../icons.dart';
import '../utils/snackbar_helper.dart';
import 'template_edit.dart';

class TemplateManagerScreen extends StatelessWidget {
  const TemplateManagerScreen({super.key});

  Vault get vault => appStore.getVault();

  // Sort templates alphabetically by name.
  //
  // MUST sort a copy, never `vault.templates` itself: this getter runs inside
  // an Obx/ListView build, and mutating the RxList (.sort reorders in place)
  // fires a change notification mid-build -> "markNeedsBuild during build",
  // which loops and freezes the UI in release. Reading `vault.templates` via
  // toList() still subscribes the Obx, so reactivity is preserved.
  List<FormTemplate> get templates {
    final templatesList = vault.templates.toList();
    templatesList.sort((a, b) => a.name.value.toLowerCase().compareTo(b.name.value.toLowerCase()));
    return templatesList;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: AppColors.DEEP_DARK,
      appBar: AppBar(
        backgroundColor: AppColors.NAVY_DARK,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        title: const Text('Template Manager'),
      ),
      body: GradientBackground(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 16.0, left: 8.0),
                child: Text(
                  'Manage your password templates',
                  style: TextStyle(
                    fontSize: 16,
                    color: Colors.grey[500],
                  ),
                ),
              ),
              Expanded(
                child: Obx(
                  () => templates.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.note_add_outlined,
                                size: 64,
                                color: colorScheme.primary.withAlpha(100),
                              ),
                              const SizedBox(height: 16),
                              const Text(
                                'No templates yet',
                                style: TextStyle(fontSize: 18),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Create your first template to get started',
                                style: TextStyle(color: Colors.grey[500]),
                              ),
                            ],
                          ),
                        )
                      : ListView.builder(
                          itemCount: templates.length,
                          itemBuilder: (context, index) {
                            final template = templates[index];
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8.0),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: AppColors.FIELD_ROW_BG,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: colorScheme.primary.withAlpha(20),
                                    width: 0.5,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: colorScheme.primary.withAlpha(10),
                                      blurRadius: 8,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                                child: Obx(
                                  () => Padding(
                                    padding: const EdgeInsets.all(12.0),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            // Template icon
                                            template.icon.value != null
                                                ? Container(
                                                    width: 36,
                                                    height: 36,
                                                    decoration: BoxDecoration(
                                                      shape: BoxShape.circle,
                                                      color: colorScheme.primary.withAlpha(25),
                                                    ),
                                                    child: Center(
                                                      child: AppIcons.getColoredIcon(
                                                        template.icon.value,
                                                        template.iconColor.value,
                                                        20,
                                                      ),
                                                    ),
                                                  )
                                                : Container(
                                                    width: 36,
                                                    height: 36,
                                                    decoration: BoxDecoration(
                                                      shape: BoxShape.circle,
                                                      color: colorScheme.primary.withAlpha(50),
                                                    ),
                                                    child: Center(
                                                      child: Text(
                                                        template.name.value.isNotEmpty
                                                            ? template.name.value[0].toUpperCase()
                                                            : '?',
                                                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                                                      ),
                                                    ),
                                                  ),
                                            const SizedBox(width: 12),
                                            // Template name
                                            Expanded(
                                              child: Text(
                                                template.name.value,
                                                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
                                              ),
                                            ),
                                            // Actions Menu
                                            PopupMenuButton<String>(
                                              icon: Icon(Icons.more_vert, color: colorScheme.primary.withAlpha(150)),
                                              onSelected: (value) {
                                                switch (value) {
                                                  case 'edit':
                                                    Get.to(() => TemplateEditScreen(template: template));
                                                    break;
                                                  case 'duplicate':
                                                    vault.duplicateTemplate(template);
                                                    vault.templates.refresh();
                                                    appStore.getVault().templatesSave(true);
                                                    break;
                                                  case 'delete':
                                                    String use = vault.templateInUse(template);
                                                    if (use.isNotEmpty) {
                                                      showSafeSnackbar(
                                                        title: 'Error',
                                                        message: 'Template is in use by $use',
                                                        backgroundColor: Colors.red,
                                                        duration: const Duration(seconds: 5),
                                                      );
                                                      return;
                                                    }
                                                    vault.templateRemove(template);
                                                    appStore.getVault().templatesSave(true);
                                                    break;
                                                }
                                              },
                                              itemBuilder: (context) => [
                                                const PopupMenuItem<String>(
                                                  value: 'edit',
                                                  child: Row(
                                                    children: [
                                                      Icon(Icons.edit_rounded, size: 20),
                                                      SizedBox(width: 8),
                                                      Text('Edit'),
                                                    ],
                                                  ),
                                                ),
                                                const PopupMenuItem<String>(
                                                  value: 'duplicate',
                                                  child: Row(
                                                    children: [
                                                      Icon(Icons.copy_rounded, size: 20),
                                                      SizedBox(width: 8),
                                                      Text('Duplicate'),
                                                    ],
                                                  ),
                                                ),
                                                const PopupMenuItem<String>(
                                                  value: 'delete',
                                                  child: Row(
                                                    children: [
                                                      Icon(Icons.delete_rounded, size: 20),
                                                      SizedBox(width: 8),
                                                      Text('Delete'),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 8),
                                        // Info row with fields count and preferred status
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            // Fields count pill
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                              decoration: BoxDecoration(
                                                color: colorScheme.primary.withAlpha(20),
                                                borderRadius: BorderRadius.circular(12),
                                                border: Border.all(
                                                  color: colorScheme.primary.withAlpha(30),
                                                  width: 0.5,
                                                ),
                                              ),
                                              child: Text(
                                                '${template.fields.length} fields',
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  color: colorScheme.primary.withAlpha(180),
                                                ),
                                              ),
                                            ),
                                            // Preferred status
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  'Preferred',
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    color: Colors.grey[500],
                                                  ),
                                                ),
                                                Checkbox(
                                                  value: template.preferred.value,
                                                  onChanged: (bool? value) {
                                                    template.setPreferred(value ?? false);
                                                    appStore.getVault().templatesSave(true);
                                                  },
                                                  activeColor: colorScheme.primary,
                                                  visualDensity: VisualDensity.compact,
                                                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                        // Quick action buttons row
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.end,
                                          children: [
                                            TextButton.icon(
                                              icon: Icon(Icons.edit_rounded, size: 18, color: colorScheme.primary.withAlpha(180)),
                                              label: Text('Edit', style: TextStyle(color: colorScheme.primary.withAlpha(180))),
                                              onPressed: () {
                                                Get.to(() => TemplateEditScreen(template: template));
                                              },
                                              style: TextButton.styleFrom(
                                                visualDensity: VisualDensity.compact,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            TextButton.icon(
                                              icon: Icon(Icons.copy_rounded, size: 18, color: colorScheme.primary.withAlpha(180)),
                                              label: Text('Duplicate', style: TextStyle(color: colorScheme.primary.withAlpha(180))),
                                              onPressed: () {
                                                vault.duplicateTemplate(template);
                                                // Refresh the underlying RxList (safe here - event
                                                // handler, not during build) so the Obx rebuilds.
                                                vault.templates.refresh();
                                                appStore.getVault().templatesSave(true);
                                              },
                                              style: TextButton.styleFrom(
                                                visualDensity: VisualDensity.compact,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
      floatingActionButton: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: colorScheme.primary.withAlpha(80),
              blurRadius: 16,
              spreadRadius: 2,
            ),
          ],
        ),
        child: FloatingActionButton.extended(
          backgroundColor: colorScheme.primary,
          elevation: 6,
          icon: const Icon(Icons.add, color: Colors.white),
          label: const Text('New Template', style: TextStyle(color: Colors.white)),
          onPressed: () {
            final t = vault.addNewTemplate('New Template', null);
            Get.to(() => TemplateEditScreen(template: t));
          },
        ),
      ),
    );
  }
}
