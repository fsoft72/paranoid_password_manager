import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../config/store.dart';
import '../models/template_manager.dart';
import '../models/vault.dart';
import '../models/form_template.dart';
import '../models/vault_entry.dart';
import '../screens/entry_view.dart';
import 'config_screen.dart';
import 'template_choose.dart';
import 'template_manager.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  Vault get vault => appStore.getVault();
  RxList<VaultEntry> get entries => vault.entries;
  List<FormTemplate> get templates => vault.templates;

  Widget _searchBar() {
    return const Row(
      children: [
        Icon(Icons.search),
        SizedBox(width: 8),
        Expanded(
          child: TextField(
            decoration: InputDecoration.collapsed(
              hintText: 'Search',
            ),
          ),
        ),
      ],
    );
  }

  Widget _bottom() {
    return BottomAppBar(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          IconButton(
            icon: const Icon(Icons.edit_note),
            onPressed: () {
              Get.to(() => const TemplateManagerScreen());
              // Handle home button press
            },
          ),
          IconButton(
            icon: const Icon(Icons.favorite),
            onPressed: () {
              // Handle favorite button press
            },
          ),
          FloatingActionButton(
            child: const Icon(Icons.add),
            onPressed: () {
              Get.to(() => const TemplateChooseScreen());
              // Handle add button press
            },
          ),
          IconButton(
            icon: const Icon(Icons.notifications),
            onPressed: () {
              // Handle notifications button press
            },
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () {
              Get.to(() => ConfigurationScreen());
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: _searchBar(),
        // Add any other app bar customization here
      ),
      body: Obx(
        () => ListView.builder(
          itemCount: entries.length,
          itemBuilder: (context, index) {
            return ListTile(
              title: Text(entries[index].title),
              onTap: () {
                Get.to(() => EntryViewScreen(vaultEntry: entries[index]));
              },
            );
          },
        ),
      ),
      bottomNavigationBar: _bottom(),
    );
  }
}
