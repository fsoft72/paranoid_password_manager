import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../config/app_colors.dart';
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

    allTemplates.sort((a, b) => a.name.value.compareTo(b.name.value));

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
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: AppColors.DEEP_DARK,
      appBar: AppBar(
        backgroundColor: AppColors.NAVY_DARK,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        title: const Text('Select Template'),
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [AppColors.NAVY_DARK, AppColors.DEEP_DARK],
            stops: [0.0, 0.3],
          ),
        ),
        child: ListView(
          children: [
            if (preferredTemplates.isNotEmpty) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  color: colorScheme.primary.withAlpha(15),
                  border: Border(
                    bottom: BorderSide(color: colorScheme.primary.withAlpha(25), width: 0.5),
                  ),
                ),
                child: Text(
                  'Preferred Templates',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: colorScheme.primary.withAlpha(200),
                    letterSpacing: 1,
                  ),
                ),
              ),
              ...preferredTemplates.map((template) => _buildTemplateItem(context, template)),
            ],
            if (nonPreferredTemplates.isNotEmpty) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  color: colorScheme.primary.withAlpha(15),
                  border: Border(
                    bottom: BorderSide(color: colorScheme.primary.withAlpha(25), width: 0.5),
                  ),
                ),
                child: Text(
                  'Other Templates',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: colorScheme.primary.withAlpha(200),
                    letterSpacing: 1,
                  ),
                ),
              ),
              ...nonPreferredTemplates.map((template) => _buildTemplateItem(context, template)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTemplateItem(BuildContext context, FormTemplate template) {
    final colorScheme = Theme.of(context).colorScheme;

    return ListTile(
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: colorScheme.primary.withAlpha(40),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Center(
          child: template.icon.value != null
              ? AppIcons.getColoredIcon(template.icon.value, template.iconColor.value, 24)
              : Icon(Icons.description, color: colorScheme.primary.withAlpha(150)),
        ),
      ),
      title: Text(template.name.value, style: const TextStyle(fontWeight: FontWeight.w500)),
      onTap: () {
        final entry = VaultEntry(
          title: 'New ${template.name}',
          idTemplate: template.id,
          icon: template.icon.value,
          iconColor: template.iconColor.value,
        );
        Get.to(() => EntryEditScreen(vaultEntry: entry));
      },
    );
  }
}
