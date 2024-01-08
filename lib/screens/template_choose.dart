import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../config/store.dart';
import '../models/form_template.dart';
import '../models/vault.dart';
import '../models/vault_entry.dart';
import 'entry_edit.dart';

class TemplateChooseScreen extends StatelessWidget {
  const TemplateChooseScreen({super.key});

  Vault get vault => appStore.value.vault.value;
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
          return ListTile(
            title: Text(templates[index].name),
            onTap: () {
              // Handle user click here
              // create an empty VaultEntry object
              final entry = VaultEntry(
                title: 'New ${templates[index].name}',
                idTemplate: templates[index].id,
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
