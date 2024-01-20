import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../config/store.dart';
import '../models/form_template.dart';
import '../models/vault.dart';
import 'template_edit.dart';

class TemplateManagerScreen extends StatelessWidget {
  const TemplateManagerScreen({super.key});

  Vault get vault => appStore.getVault();
  RxList<FormTemplate> get templates => vault.templates;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Template Manager'),
      ),
      body: Obx(
        () => ListView.builder(
          itemCount: templates.length,
          itemBuilder: (context, index) {
            return Obx(
              () => ListTile(
                title: Text(templates[index].name.value),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    IconButton(
                      icon: const Icon(Icons.edit),
                      onPressed: () {
                        Get.to(() => TemplateEditScreen(template: templates[index]));
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.copy),
                      onPressed: () {
                        vault.duplicateTemplate(templates[index]);
                        templates.refresh();
                        appStore.getVault().templatesSave(true);
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete),
                      onPressed: () {
                        String use = vault.templateInUse(templates[index]);

                        if (use.isNotEmpty) {
                          Get.snackbar(
                            'Error',
                            'Template is in use by $use',
                            snackPosition: SnackPosition.BOTTOM,
                            duration: const Duration(seconds: 5),
                            isDismissible: true,
                            backgroundColor: Colors.red,
                            colorText: Colors.white,
                            icon: const Icon(Icons.error),
                            mainButton: TextButton(
                              onPressed: () {
                                Get.back();
                              },
                              child: const Text('OK'),
                            ),
                          );
                          return;
                        }

                        vault.templateRemove(templates[index]);
                        appStore.getVault().templatesSave(true);
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
      floatingActionButton: FloatingActionButton(
        child: const Icon(Icons.add),
        onPressed: () {
          // Create an empty template
          final t = vault.addNewTemplate('New Template', null);
          // Navigate to the edit screen
          Get.to(() => TemplateEditScreen(template: t));
        },
      ),
    );
  }
}
