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
        padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 16.0), // Reduced from 16.0 to 8.0 horizontal
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 16.0, left: 8.0), // Added left padding to align with list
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
                                () => ListTile(
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
                                  leading: template.icon.value != null
                                      ? CircleAvatar(
                                          backgroundColor: Theme.of(context).colorScheme.surfaceVariant,
                                          child: AppIcons.getColoredIcon(
                                            template.icon.value,
                                            template.iconColor.value,
                                            24,
                                          ),
                                        )
                                      : CircleAvatar(
                                          backgroundColor: Theme.of(context).colorScheme.primary,
                                          child: Text(
                                            template.name.value.isNotEmpty ? template.name.value[0].toUpperCase() : '?',
                                            style: const TextStyle(color: Colors.white),
                                          ),
                                        ),
                                  title: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          template.name.value,
                                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
                                        ),
                                      ),
                                      // Checkbox for preferred status
                                      Obx(
                                        () => Checkbox(
                                          value: template.preferred.value,
                                          onChanged: (bool? value) {
                                            template.setPreferred(value ?? false);
                                            // Save changes
                                            appStore.getVault().templatesSave(true);
                                          },
                                          activeColor: Theme.of(context).colorScheme.primary,
                                          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      const Text(
                                        'Preferred',
                                        style: TextStyle(fontSize: 12),
                                      ),
                                    ],
                                  ),
                                  subtitle: Text(
                                    '${template.fields.length} fields',
                                    style: TextStyle(color: Colors.grey[600]),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      IconButton(
                                        icon: const Icon(Icons.edit),
                                        tooltip: 'Edit template',
                                        onPressed: () {
                                          Get.to(() => TemplateEditScreen(template: template));
                                        },
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.copy),
                                        tooltip: 'Duplicate template',
                                        onPressed: () {
                                          vault.duplicateTemplate(template);
                                          templates.refresh();
                                          appStore.getVault().templatesSave(true);
                                        },
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.delete),
                                        tooltip: 'Delete template',
                                        onPressed: () {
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
                                        },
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
