import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../config/store.dart';
import '../models/form_template.dart';
import '../models/vault.dart';
import '../models/vault_entry.dart';
import 'entry_edit.dart';

class TemplateChooseScreen extends StatelessWidget {
  const TemplateChooseScreen({super.key});

  Vault get vault => appStore.getVault();
  List<FormTemplate> get templates => vault.templates;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Select Template'),
      ),
      body: ListView.builder(
        itemCount: templates.length,
        itemBuilder: (context, index) {
          final template = templates[index];
          return ListTile(
            title: Text(template.name.value),
            onTap: () {
              // Handle user click here
              // create an empty VaultEntry object and inherit template icon
              final entry = VaultEntry(
                title: 'New ${template.name}',
                idTemplate: template.id,
                icon: template.icon.value,
                iconColor: template.iconColor.value,
              );
              // pass the VaultEntry object to the EntryEdit screen
              Get.to(() => EntryEditScreen(vaultEntry: entry));
            },
          );
        },
      ),
    );
  }
}
