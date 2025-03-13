import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../config/store.dart';
import '../icons.dart';
import '../models/form_template.dart';
import '../models/vault.dart';
import '../models/vault_entry.dart';
import 'entry_edit.dart';

class TemplateChooseScreen extends StatelessWidget {
  const TemplateChooseScreen({super.key});

  Vault get vault => appStore.getVault();

  // Updated to get sorted templates
  List<FormTemplate> get templates {
    final List<FormTemplate> sortedTemplates = List.from(vault.templates);
    sortedTemplates.sort((a, b) => a.name.value.compareTo(b.name.value));
    return sortedTemplates;
  }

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
            leading: template.icon.value != null ? AppIcons.getColoredIcon(template.icon.value, template.iconColor.value) : const Icon(Icons.description),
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
