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

  // Get sorted templates with preferred ones first
  Map<String, List<FormTemplate>> get sortedTemplates {
    final List<FormTemplate> allTemplates = List.from(vault.templates);

    // Sort all templates alphabetically
    allTemplates.sort((a, b) => a.name.value.compareTo(b.name.value));

    // Separate preferred and non-preferred templates
    final preferredTemplates = allTemplates.where((t) => t.preferred.value).toList();
    final nonPreferredTemplates = allTemplates.where((t) => !t.preferred.value).toList();

    return {
      'preferred': preferredTemplates,
      'nonPreferred': nonPreferredTemplates,
    };
  }

  @override
  Widget build(BuildContext context) {
    final templates = sortedTemplates;
    final preferredTemplates = templates['preferred']!;
    final nonPreferredTemplates = templates['nonPreferred']!;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Select Template'),
      ),
      body: ListView(
        children: [
          if (preferredTemplates.isNotEmpty) ...[
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                'Preferred Templates',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
            ),
            ...preferredTemplates.map((template) => _buildTemplateItem(template)),
          ],
          if (nonPreferredTemplates.isNotEmpty) ...[
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                'Other Templates',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
            ),
            ...nonPreferredTemplates.map((template) => _buildTemplateItem(template)),
          ],
        ],
      ),
    );
  }

  Widget _buildTemplateItem(FormTemplate template) {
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
  }
}
