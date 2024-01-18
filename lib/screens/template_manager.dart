import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../config/store.dart';
import '../models/form_template.dart';
import '../models/vault.dart';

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
            return ListTile(
              title: Text(templates[index].name),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  IconButton(
                    icon: const Icon(Icons.edit),
                    onPressed: () {
                      // Handle edit button press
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
            );
          },
        ),
      ),
    );
  }
}
