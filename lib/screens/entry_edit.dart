// ignore_for_file: no_leading_underscores_for_local_identifiers

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:liwe3/components/tag_input.dart';
import 'package:paranoid_password_manager/screens/home.dart';
import '../components/text_edit.dart';
import '../config/store.dart';
import '../screens/template_edit.dart';
import '../models/field_description.dart';
import '../models/form_template.dart';
import '../models/vault_entry.dart';

class EntryEditScreen extends StatelessWidget {
  final VaultEntry vaultEntry;

  const EntryEditScreen({super.key, required this.vaultEntry});

  void saveData() {
    // Add your save logic here
    appStore.getVault().addEntry(vaultEntry);

    Get.offAll(() => HomeScreen());
  }

  @override
  Widget build(BuildContext context) {
    FormTemplate template = vaultEntry.form;

    /*
    Widget _menu() {
      return PopupMenuButton(
        itemBuilder: (BuildContext context) => [
          const PopupMenuItem(
            value: 1,
            child: Text('Option 1'),
          ),
          const PopupMenuItem(
            value: 2,
            child: Text('Option 2'),
          ),
          const PopupMenuItem(
            value: 3,
            child: Text('Option 3'),
          ),
        ],
        icon: const Icon(Icons.more_vert),
        onSelected: (value) {
          // Add your menu button logic here
        },
      );
    }
		*/

    Widget _buildField(FieldDescription field, String value) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            field.name,
            style: const TextStyle(
              color: Colors.blue,
              fontSize: 12,
            ),
          ),
          TextEdit(
              value: value,
              onChanged: (value) {
                vaultEntry.values[field.id] = value;
              }),
          const SizedBox(height: 16),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: TextEdit(
          value: vaultEntry.title,
          onChanged: (newTitle) {
            vaultEntry.title = newTitle;
          },
        ),
        actions: [
          ElevatedButton(
            // icon: const Icon(Icons.edit),
            onPressed: () {
              // use GetX to navigate to TemplateEditScreen and pass the template object
              Get.to(() => TemplateEditScreen(template: template));
            },
            child: const Text('Template'),
          ),
          IconButton(
            icon: const Icon(Icons.check),
            onPressed: () {
              saveData();
            },
            // child: const Text('Save'),
          ),
          // _menu(),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: ListView.builder(
                itemCount: template.fields.length,
                itemBuilder: (context, index) {
                  final field = template.fields[index];
                  final value = vaultEntry.values[field.id] ?? '';

                  return _buildField(field, value);
                },
              ),
            ),
          ),
          TagInput()
        ],
      ),
    );
  }
}
