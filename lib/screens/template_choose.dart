import 'package:flutter/material.dart';
import '../config/store.dart';
import '../models/form_template.dart';
import '../models/vault.dart';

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
              print("=== TEMPLATE: " + templates[index].toString());
              // Handle user click here
            },
          );
        },
      ),
    );
  }
}
