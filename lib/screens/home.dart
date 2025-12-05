// ignore_for_file: must_be_immutable

import 'package:liwe3/components/dialog.dart';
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
import 'export_data_screen.dart';
import 'template_choose.dart';
import 'template_manager.dart';
import '../icons.dart';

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
    return Container(
      constraints: const BoxConstraints(maxWidth: 600),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: TextField(
        decoration: InputDecoration(
          hintText: 'Search passwords...',
          prefixIcon: const Icon(Icons.search),
          filled: true,
          fillColor: Theme.of(Get.context!).colorScheme.surfaceContainerHighest,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
        onChanged: (value) {
          searchQuery.value = value;
        },
      ),
    );
  }

  Widget _bottom() {
    return BottomAppBar(
      color: Colors.grey[900],
      elevation: 8,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          IconButton(
            icon: const Icon(Icons.edit_note, color: Colors.white),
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
            icon: const Icon(Icons.settings, color: Colors.white),
            onPressed: () {
              Get.to(() => ConfigurationScreen());
            },
          ),
        ],
      ),
    );
  }

  void showAbout() {
    showDialog(
      context: Get.context!,
      builder: (context) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(24),
                  color: Theme.of(context).colorScheme.primary,
                  width: double.infinity,
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Theme.of(context).colorScheme.surfaceContainerHighest,
                        ),
                        child: const Icon(
                          Icons.security,
                          size: 48,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Paranoid Password Manager',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Version $APP_VERSION',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.surfaceContainerLow,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'The super secure password manager.',
                        style: TextStyle(fontSize: 16),
                      ),
                      const SizedBox(height: 16),
                      const Row(
                        children: [
                          Icon(Icons.code, size: 20),
                          SizedBox(width: 8),
                          Expanded(
                            child: Wrap(
                              children: [
                                Text(
                                  'Developed by ',
                                  style: TextStyle(fontSize: 14),
                                ),
                                Text(
                                  'Fabio Rotondo',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      const Row(
                        children: [
                          Icon(Icons.business, size: 20),
                          SizedBox(width: 8),
                          Text(
                            'OS3 srl',
                            style: TextStyle(fontSize: 14),
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      InkWell(
                        onTap: () {
                          launchUrl(Uri.parse("https://paranoidpm.os3sites.com"));
                        },
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            color: Theme.of(context).colorScheme.tertiaryContainer,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.language,
                                size: 20,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Visit Website',
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.primary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 8.0, bottom: 8.0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _menu() {
    return PopupMenuButton(
      itemBuilder: (BuildContext context) => [
        PopupMenuItem(
            value: 1,
            child: const Text('Import backup'),
            onTap: () async {
              final password = await promptForPassword(
                title: 'Import Backup',
                message: 'Enter the password to decrypt the backup file:',
              );
              if (password != null) {
                appStore.getVault().backupImport(password);
              }
            }),
        PopupMenuItem(
            value: 2,
            child: const Text('Export backup'),
            onTap: () {
              Get.to(() => const ExportDataScreen());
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

  Future<String?> promptForPassword({required String title, required String message}) {
    final controller = TextEditingController();
    return showDialog<String>(
      context: Get.context!,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              obscureText: true,
              decoration: const InputDecoration(
                hintText: 'Password',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('OK'),
          ),
        ],
      ),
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
          centerTitle: true,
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
                          Get.back(result: true);
                        },
                      )) ??
                      false;
                  return confirm;
                },
                background: Container(
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 20.0),
                  color: Colors.red,
                  child: const Icon(Icons.delete, color: Colors.white),
                ),
                child: Card(
                  margin: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                      color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.5),
                      width: 1,
                    ),
                  ),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
                    leading: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Center(
                        child: entries[index].icon != null && entries[index].icon!.isNotEmpty
                            ? AppIcons.getColoredIcon(entries[index].icon, entries[index].iconColor, 28)
                            : Icon(Icons.lock, size: 28, color: Theme.of(context).colorScheme.primary),
                      ),
                    ),
                    title: Text(
                      entries[index].title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      '${entries[index].values.length} fields',
                      style: TextStyle(
                        fontSize: 13,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    trailing: Icon(
                      Icons.chevron_right,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    onTap: () {
                      Get.to(() => EntryViewScreen(vaultEntry: entries[index]));
                    },
                  ),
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
