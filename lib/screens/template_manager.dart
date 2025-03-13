import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../config/store.dart';
import '../models/form_template.dart';
import '../models/vault.dart';
import '../icons.dart';
import 'template_edit.dart';

class TemplateManagerScreen extends StatelessWidget {
  const TemplateManagerScreen({super.key});

  Vault get vault => appStore.getVault();

  // Sort templates alphabetically by name
  RxList<FormTemplate> get templates {
    final templatesList = vault.templates;
    templatesList.sort((a, b) => a.name.value.toLowerCase().compareTo(b.name.value.toLowerCase()));
    return templatesList;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Template Manager'),
        elevation: 0,
      ),
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 16.0, left: 8.0),
              child: Text(
                'Manage your password templates',
                style: TextStyle(
                  fontSize: 16,
                  color: Colors.grey,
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
                              color: Theme.of(context).colorScheme.primary.withOpacity(0.5),
                            ),
                            const SizedBox(height: 16),
                            const Text(
                              'No templates yet',
                              style: TextStyle(fontSize: 18),
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'Create your first template to get started',
                              style: TextStyle(color: Colors.grey),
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
                            child: Card(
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
                                              ? CircleAvatar(
                                                  radius: 18,
                                                  backgroundColor: Theme.of(context).colorScheme.surfaceVariant,
                                                  child: AppIcons.getColoredIcon(
                                                    template.icon.value,
                                                    template.iconColor.value,
                                                    20,
                                                  ),
                                                )
                                              : CircleAvatar(
                                                  radius: 18,
                                                  backgroundColor: Theme.of(context).colorScheme.primary,
                                                  child: Text(
                                                    template.name.value.isNotEmpty ? template.name.value[0].toUpperCase() : '?',
                                                    style: const TextStyle(color: Colors.white),
                                                  ),
                                                ),
                                          const SizedBox(width: 12),
                                          // Template name - full width
                                          Expanded(
                                            child: Text(
                                              template.name.value,
                                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
                                            ),
                                          ),
                                          // Actions Menu
                                          PopupMenuButton<String>(
                                            icon: const Icon(Icons.more_vert),
                                            onSelected: (value) {
                                              switch (value) {
                                                case 'edit':
                                                  Get.to(() => TemplateEditScreen(template: template));
                                                  break;
                                                case 'duplicate':
                                                  vault.duplicateTemplate(template);
                                                  templates.refresh();
                                                  appStore.getVault().templatesSave(true);
                                                  break;
                                                case 'delete':
                                                  String use = vault.templateInUse(template);
                                                  if (use.isNotEmpty) {
                                                    Get.snackbar(
                                                      'Error',
                                                      'Template is in use by $use',
                                                      snackPosition: SnackPosition.BOTTOM,
                                                      duration: const Duration(seconds: 5),
                                                      isDismissible: true,
                                                      backgroundColor: Colors.red,
                                                      colorText: Colors.white,
                                                      icon: const Icon(Icons.error, color: Colors.white),
                                                      margin: const EdgeInsets.all(16),
                                                      borderRadius: 8,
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
                                                    Icon(Icons.edit, size: 20),
                                                    SizedBox(width: 8),
                                                    Text('Edit'),
                                                  ],
                                                ),
                                              ),
                                              const PopupMenuItem<String>(
                                                value: 'duplicate',
                                                child: Row(
                                                  children: [
                                                    Icon(Icons.copy, size: 20),
                                                    SizedBox(width: 8),
                                                    Text('Duplicate'),
                                                  ],
                                                ),
                                              ),
                                              const PopupMenuItem<String>(
                                                value: 'delete',
                                                child: Row(
                                                  children: [
                                                    Icon(Icons.delete, size: 20),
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
                                          // Fields count
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: Theme.of(context).colorScheme.surfaceVariant,
                                              borderRadius: BorderRadius.circular(12),
                                            ),
                                            child: Text(
                                              '${template.fields.length} fields',
                                              style: TextStyle(
                                                fontSize: 13,
                                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                                              ),
                                            ),
                                          ),
                                          // Preferred status with chip-like appearance
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                'Preferred',
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  color: Theme.of(context).colorScheme.onSurface.withOpacity(0.8),
                                                ),
                                              ),
                                              Checkbox(
                                                value: template.preferred.value,
                                                onChanged: (bool? value) {
                                                  template.setPreferred(value ?? false);
                                                  // Save changes
                                                  appStore.getVault().templatesSave(true);
                                                },
                                                activeColor: Theme.of(context).colorScheme.primary,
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
                                            icon: const Icon(Icons.edit, size: 18),
                                            label: const Text('Edit'),
                                            onPressed: () {
                                              Get.to(() => TemplateEditScreen(template: template));
                                            },
                                            style: TextButton.styleFrom(
                                              visualDensity: VisualDensity.compact,
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          TextButton.icon(
                                            icon: const Icon(Icons.copy, size: 18),
                                            label: const Text('Duplicate'),
                                            onPressed: () {
                                              vault.duplicateTemplate(template);
                                              templates.refresh();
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
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('New Template'),
        onPressed: () {
          final t = vault.addNewTemplate('New Template', null);
          Get.to(() => TemplateEditScreen(template: t));
        },
      ),
    );
  }
}
