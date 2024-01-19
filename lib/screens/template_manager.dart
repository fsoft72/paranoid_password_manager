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
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete),
                      onPressed: () {
                        vault.templateRemove(templates[index]);
                        // Handle delete button press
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
