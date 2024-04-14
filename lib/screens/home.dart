// ignore_for_file: must_be_immutable

import 'package:liwe3/components/dialog.dart';
import 'package:liwe3/components/txt.dart';
import 'package:upgrader/upgrader.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config/store.dart';
import '../config/version.dart';
import '../models/vault.dart';
import '../models/form_template.dart';
import '../models/vault_entry.dart';
import '../screens/entry_view.dart';
import 'config_screen.dart';
import 'template_choose.dart';
import 'template_manager.dart';

class HomeScreen extends StatelessWidget {
  HomeScreen({super.key});

  Vault get vault => appStore.getVault();
  RxString searchQuery = ''.obs;
  // RxList<VaultEntry> get entries {
  List<VaultEntry> get entries {
    // Create a VaultEntry list
    List<VaultEntry> entr = [];

    if (searchQuery.value == '') {
      entr = [...vault.entries];
    } else {
      entr = [...vault.search(searchQuery.value)];
    }

    entr.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));

    return entr;
  }

  List<FormTemplate> get templates => vault.templates;

  Widget _searchBar() {
    return Row(
      // Removed 'const' keyword
      children: [
        const Icon(Icons.search),
        const SizedBox(width: 8),
        Expanded(
          child: TextField(
              decoration: const InputDecoration.collapsed(
                hintText: 'Search',
              ),
              onChanged: (value) {
                searchQuery.value = value;
              }),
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
          const SizedBox(width: 10),
          /*
          IconButton(
            icon: const Icon(Icons.favorite),
            onPressed: () {
              // Handle favorite button press
            },
          ),
					*/
          FloatingActionButton(
            child: const Icon(Icons.add),
            onPressed: () {
              Get.to(() => const TemplateChooseScreen());
              // Handle add button press
            },
          ),
          const SizedBox(width: 10),
          /*
          IconButton(
            icon: const Icon(Icons.notifications),
            onPressed: () {
              // Handle notifications button press
            },
          ),
					*/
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

  void showAbout() {
    showAboutDialog(
      context: Get.context!,
      applicationName: 'Paranoid Password Manager',
      applicationVersion: APP_VERSION,
      applicationIcon: const Icon(Icons.security),
      children: [
        const Text('The super secure password manager.'),
        const Text('Developed by Fabio Rotondo - OS3 srl.'),
        const Text(''),
        GestureDetector(
          onTap: () {
            launchUrl(Uri.parse("https://paranoidpm.os3sites.com"));
          },
          child: const Txt(
            'Official website',
            color: Colors.blue,
            isUnderline: true,
          ),
        ),
        const Text(''),
        GestureDetector(
          onTap: () {
            launchUrl(Uri.parse("https://www.os3.it"));
          },
          child: const Txt(
            'OS3 official website',
            color: Colors.blue,
            isUnderline: true,
          ),
        ),
      ],
    );
  }

  Widget _menu() {
    return PopupMenuButton(
      itemBuilder: (BuildContext context) => [
        PopupMenuItem(
            value: 1,
            child: const Text('Import backup'),
            onTap: () {
              appStore.getVault().backupImport();
            }),
        PopupMenuItem(
            value: 2,
            child: const Text('Export backup'),
            onTap: () async {
              await appStore.getVault().backupExport();
            }),
        PopupMenuItem(
          value: 3,
          onTap: showAbout,
          child: const Text('About'),
        )
      ],
      icon: const Icon(Icons.more_vert),
      onSelected: (value) {
        // Add your menu button logic here
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return UpgradeAlert(
      child: Scaffold(
        appBar: AppBar(
          title: _searchBar(),
          actions: [
            _menu(),
          ],
          // Add any other app bar customization here
        ),
        body: Obx(
          () => ListView.builder(
            itemCount: entries.length,
            itemBuilder: (context, index) {
              return Dismissible(
                key: Key(entries[index].title),
                direction: DismissDirection.endToStart,
                confirmDismiss: (direction) async {
                  var ent = entries[index];
                  bool confirm = (await confirmDialog(
                        title: 'Delete entry',
                        content: 'Are you sure you want to delete ${ent.title}?',
                        confirm: () {
                          vault.delEntry(ent);
                          Get.back(result: true); // Close the dialog and return true.
                        },
                      )) ??
                      false;
                  /*
                  bool confirm = await Get.defaultDialog(
                    title: 'Delete entry',
                    middleText: 'Are you sure you want to delete ${ent.title}?',
                    textConfirm: 'Yes',
                    textCancel: 'No',
                    confirmTextColor: Colors.white,
                    onConfirm: () {
                      vault.delEntry(ent);
                      Get.back(result: true); // Close the dialog and return true.
                    },
                    onCancel: () {
                      Get.back(result: false); // Close the dialog and return false.
                    },
                  );
								*/
                  return confirm; // If confirmDialog returns false, the dismiss action is cancelled.
                },
                background: Container(
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 20.0),
                  color: Colors.red,
                  child: const Icon(Icons.delete, color: Colors.white),
                ),
                child: ListTile(
                  title: Text(entries[index].title),
                  onTap: () {
                    Get.to(() => EntryViewScreen(vaultEntry: entries[index]));
                  },
                ),
              );
            },
          ),
        ),
        bottomNavigationBar: _bottom(),
      ),
    );
  }
}
