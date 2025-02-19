// ignore_for_file: no_leading_underscores_for_local_identifiers

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:liwe3/components/tag_input.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:paranoid_password_manager/screens/home.dart';
import 'package:paranoid_password_manager/screens/template_field_edit.dart';
import '../components/text_edit.dart';
import '../config/store.dart';
import '../config/template_field_types.dart';
import '../screens/template_edit.dart';
import '../models/field_description.dart';
import '../models/form_template.dart';
import '../models/vault_entry.dart';

class EntryEditScreen extends StatefulWidget {
  final VaultEntry vaultEntry;

  const EntryEditScreen({super.key, required this.vaultEntry});

  @override
  State<EntryEditScreen> createState() => _EntryEditScreenState();
}

class _EntryEditScreenState extends State<EntryEditScreen> {
  // Map to store icon name to IconData mappings
  final Map<String, IconData> iconMap = {
    'folder': MdiIcons.folder,
    'key': MdiIcons.key,
    'creditCard': MdiIcons.creditCard,
    'bank': MdiIcons.bank,
    'web': MdiIcons.web,
    'email': MdiIcons.email,
    'account': MdiIcons.account,
    'wifi': MdiIcons.wifi,
    'shield': MdiIcons.shield,
    'database': MdiIcons.database,
    'server': MdiIcons.server,
    'cellphone': MdiIcons.cellphone,
    'desktopClassic': MdiIcons.desktopClassic,
    'application': MdiIcons.application,
    'cloud': MdiIcons.cloud,
    'note': MdiIcons.note,
    'pound': MdiIcons.pound,
    'wallet': MdiIcons.wallet,
    'briefcase': MdiIcons.briefcase,
    'file': MdiIcons.file,
    'music': MdiIcons.music,
    'video': MdiIcons.video,
    'image': MdiIcons.image,
    'shopping': MdiIcons.shopping
  };

  void saveData() {
    // Ensure both template and custom fields are saved before saving the entry
    appStore.getVault().addEntry(widget.vaultEntry);
    Get.offAll(() => HomeScreen());
  }

  void _showIconSelector(BuildContext context) {
    // Use iconMap to build the icons list
    final List<MapEntry<String, IconData>> icons = iconMap.entries.toList();

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Select Icon'),
          content: SizedBox(
            width: double.maxFinite,
            child: GridView.builder(
              shrinkWrap: true,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 6,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
              )
              itemCount: icons.length,
              itemBuilder: (context, index) {
                final entry = icons[index];
                return InkWell(
                  onTap: () {
                    widget.vaultEntry.setIcon(entry.key);
                    appStore.getVault().saveVault();
                    Navigator.pop(context);
                    setState(() {});
                  },
                  child: Icon(
                    entry.value,
                    color: widget.vaultEntry.icon == entry.key ? Theme.of(context).colorScheme.primary : null,
                    size: 24,
                  ),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                widget.vaultEntry.setIcon(null);
                appStore.getVault().saveVault();
                Navigator.pop(context);
                setState(() {});
              },
              child: const Text('Clear'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    FormTemplate template = widget.vaultEntry.form;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: Icon(
            widget.vaultEntry.icon != null && iconMap.containsKey(widget.vaultEntry.icon)
                ? iconMap[widget.vaultEntry.icon]!
                : Icons.folder,
            size: 24,
          ),
          onPressed: () => _showIconSelector(context),
          tooltip: 'Change icon',
        ),
        title: TextEdit(
          value: widget.vaultEntry.title,
          onChanged: (newTitle) {
            widget.vaultEntry.title = newTitle;
          },
        ),
        actions: [
          ElevatedButton(
            onPressed: () {
              Get.to(() => TemplateEditScreen(template: template));
            },
            child: const Text('Template'),
          ),
          IconButton(
            icon: const Icon(Icons.check),
            onPressed: saveData,
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: ListView(
                children: [
                  ...template.fields.map((field) {
                    final value = widget.vaultEntry.values[field.id] ?? '';
                    return _buildField(field, value);
                  }),
                  if (widget.vaultEntry.customFields.isNotEmpty) ...[
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8.0),
                      child: Text(
                        'Custom Fields',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    ...widget.vaultEntry.customFields.map((field) {
                      final value = widget.vaultEntry.values[field.id] ?? '';
                      return _buildField(field, value, isCustom: true);
                    }),
                  ],
                ],
              ),
            ),
          ),
          TagInput()
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () async {
          final FieldDescription? newField = await Get.to(
            () => TemplateFieldEditScreen(field: null),
          );
          if (newField != null) {
            widget.vaultEntry.addCustomField(newField);
            setState(() {});
          }
        },
        child: const Icon(Icons.add),
      ),
    );
  }

  Widget _buildField(FieldDescription field, String value, {bool isCustom = false}) {
    if (field.type == FIELD_TYPE_SECTION) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16.0),
        child: Row(
          children: [
            Expanded(
              child: Text(
                value.isEmpty ? field.name : value,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            if (isCustom)
              IconButton(
                icon: const Icon(Icons.delete_outline, size: 20),
                onPressed: () {
                  widget.vaultEntry.customFields.remove(field);
                  widget.vaultEntry.values.remove(field.id);
                  setState(() {});
                },
              ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              field.name,
              style: const TextStyle(
                color: Colors.blue,
                fontSize: 12,
              ),
            ),
            if (isCustom) ...[
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.delete_outline, size: 20),
                onPressed: () {
                  widget.vaultEntry.customFields.remove(field);
                  widget.vaultEntry.values.remove(field.id);
                  setState(() {});
                },
              ),
            ],
          ],
        ),
        TextEdit(
            value: value,
            onChanged: (value) {
              widget.vaultEntry.values[field.id] = value;
              appStore.getVault().saveVault();
            }),
        const SizedBox(height: 16),
      ],
    );
  }
}
