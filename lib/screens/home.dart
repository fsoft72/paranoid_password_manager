import 'package:liwe3/components/dialog.dart';
import 'package:upgrader/upgrader.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';
import '../components/sync_status_banner.dart';
import '../config/app_colors.dart';
import '../config/store.dart';
import '../config/version.dart';
import '../models/vault.dart';
import '../models/form_template.dart';
import '../models/vault_entry.dart';
import '../screens/entry_view.dart';
import '../utils/color_utils.dart';
import 'config_screen.dart';
import 'export_data_screen.dart';
import 'otp_list_screen.dart';
import 'template_choose.dart';
import 'template_manager.dart';
import 'workspace_selection.dart';
import '../icons.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(text: appStore.searchQuery.value);
    _searchController.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    appStore.searchQuery.value = _searchController.text;
  }

  Vault get vault => appStore.getVault();
  RxString get searchQuery => appStore.searchQuery;
  List<VaultEntry> get entries {
    List<VaultEntry> entr = searchQuery.value == ''
        ? [...vault.entries]
        : [...vault.search(searchQuery.value)];

    final wsId = appStore.currentWorkspaceId.value;
    if (wsId.isNotEmpty) {
      entr = entr.where((e) => e.workspaceIds.contains(wsId)).toList();
    }

    entr.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return entr;
  }

  // Group entries by first letter
  Map<String, List<VaultEntry>> get groupedEntries {
    final Map<String, List<VaultEntry>> grouped = {};

    for (final entry in entries) {
      final firstLetter = entry.title.isNotEmpty ? entry.title[0].toUpperCase() : '#';

      if (!grouped.containsKey(firstLetter)) {
        grouped[firstLetter] = [];
      }
      grouped[firstLetter]!.add(entry);
    }

    return grouped;
  }

  List<FormTemplate> get templates => vault.templates;

  Widget _searchBar() {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      constraints: const BoxConstraints(maxWidth: 600),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: colorScheme.primary.withAlpha(20),
              blurRadius: 12,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Obx(() => TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Search passwords...',
                hintStyle: TextStyle(
                  color: Colors.grey[600],
                  fontSize: 15,
                ),
                prefixIcon: Icon(Icons.search, color: colorScheme.primary.withAlpha(180)),
                suffixIcon: searchQuery.value.isNotEmpty
                    ? IconButton(
                        icon: Icon(Icons.clear, size: 20, color: Colors.grey[500]),
                        onPressed: () {
                          _searchController.clear();
                          searchQuery.value = '';
                        },
                      )
                    : null,
                filled: true,
                fillColor: AppColors.INPUT_FILL_BLUE,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: colorScheme.primary.withAlpha(100), width: 1.5),
                ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              ),
            )),
      ),
    );
  }

  Widget _bottom() {
    final colorScheme = Theme.of(Get.context!).colorScheme;

    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            AppColors.NAVY_BOTTOM,
            AppColors.NAVY_DARK,
          ],
        ),
        border: Border(
          top: BorderSide(
            color: colorScheme.primary.withAlpha(40),
            width: 1,
          ),
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IconButton(
                      icon: Icon(
                        Icons.grid_view_rounded,
                        color: colorScheme.primary.withAlpha(150),
                        size: 26,
                      ),
                      tooltip: 'Browse',
                      onPressed: () {
                        Get.to(() => const TemplateManagerScreen());
                      },
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.security_rounded,
                        color: colorScheme.primary.withAlpha(150),
                        size: 26,
                      ),
                      tooltip: '2FA Tokens',
                      onPressed: () {
                        Get.to(() => const OtpListScreen());
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 72),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IconButton(
                      icon: Icon(
                        Icons.settings_rounded,
                        color: colorScheme.primary.withAlpha(150),
                        size: 26,
                      ),
                      tooltip: 'Settings',
                      onPressed: () {
                        Get.to(() => ConfigurationScreen());
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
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
        ),
        if (appStore.syncEnabled.value)
          PopupMenuItem(
            value: 4,
            onTap: () => appStore.syncScheduler.forceSyncNow(),
            child: const Text('Sync Now'),
          ),
      ],
      icon: const Icon(Icons.more_vert),
      onSelected: (value) {
        // Add your menu button logic here
      },
    );
  }

  Future<String?> promptForPassword({required String title, required String message}) async {
    final controller = TextEditingController();
    try {
      return await showDialog<String>(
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
    } finally {
      controller.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return UpgradeAlert(
      child: Scaffold(
        backgroundColor: AppColors.DEEP_DARK,
        appBar: AppBar(
          toolbarHeight: 96,
          title: Obx(() {
            final wsId = appStore.currentWorkspaceId.value;
            if (wsId.isEmpty) return _searchBar();
            final ws = appStore.workspaceVault.byId(wsId);
            if (ws == null) return _searchBar();
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 4.0),
                  child: Text(
                    ws.name.value,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                  ),
                ),
                _searchBar(),
              ],
            );
          }),
          actions: [
            Obx(() {
              final active = appStore.currentWorkspaceId.value.isNotEmpty;
              return IconButton(
                icon: Icon(active ? Icons.folder : Icons.folder_outlined),
                tooltip: 'Workspaces',
                onPressed: () => Get.to(() => const WorkspaceSelectionScreen()),
              );
            }),
            _menu(),
          ],
          centerTitle: true,
          backgroundColor: AppColors.NAVY_DARK,
          elevation: 0,
          surfaceTintColor: Colors.transparent,
        ),
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                AppColors.NAVY_DARK,
                AppColors.DEEP_DARK,
              ],
              stops: [0.0, 0.3],
            ),
          ),
          child: Column(
            children: [
              const SyncStatusBanner(),
              Expanded(child: Obx(
            () {
              final grouped = groupedEntries;
              final letters = grouped.keys.toList()..sort();

              if (letters.isEmpty &&
                  appStore.currentWorkspaceId.value.isNotEmpty &&
                  searchQuery.value.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      'No entries in this workspace yet.',
                      style: TextStyle(color: Colors.grey[500]),
                    ),
                  ),
                );
              }

              return ListView.builder(
                itemCount: letters.fold<int>(
                  0,
                  (sum, letter) => sum + 1 + grouped[letter]!.length,
                ),
                itemBuilder: (context, index) {
                  int currentIndex = 0;

                  for (final letter in letters) {
                    // Section header
                    if (index == currentIndex) {
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
                        decoration: BoxDecoration(
                          color: colorScheme.primary.withAlpha(15),
                          border: Border(
                            bottom: BorderSide(
                              color: colorScheme.primary.withAlpha(25),
                              width: 0.5,
                            ),
                          ),
                        ),
                        child: Text(
                          letter,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: colorScheme.primary.withAlpha(200),
                            letterSpacing: 1,
                          ),
                        ),
                      );
                    }
                    currentIndex++;

                    // Items in this section
                    final itemsInSection = grouped[letter]!;
                    final itemIndex = index - currentIndex;

                    if (itemIndex < itemsInSection.length) {
                      final entry = itemsInSection[itemIndex];

                      return Dismissible(
                        key: Key(entry.id),
                        direction: DismissDirection.endToStart,
                        confirmDismiss: (direction) async {
                          bool confirm = (await confirmDialog(
                                title: 'Delete entry',
                                content: 'Are you sure you want to delete ${entry.title}?',
                                confirm: () {
                                  vault.delEntry(entry);
                                  Get.back(result: true);
                                },
                              )) ??
                              false;
                          return confirm;
                        },
                        background: Container(
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.only(right: 20.0),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [Colors.red.withAlpha(0), Colors.red.withAlpha(200)],
                            ),
                          ),
                          child: const Icon(Icons.delete, color: Colors.white),
                        ),
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 4.0),
                          leading: Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: colorFromHex(entry.iconColor) ?? colorScheme.primary.withAlpha(60),
                              borderRadius: BorderRadius.circular(12),
                              boxShadow: [
                                BoxShadow(
                                  color: (colorFromHex(entry.iconColor) ?? colorScheme.primary)
                                      .withAlpha(30),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Center(
                              child: entry.icon != null && entry.icon!.isNotEmpty
                                  ? AppIcons.getColoredIcon(entry.icon, 'FFFFFF', 28)
                                  : const Icon(Icons.lock, size: 28, color: Colors.white),
                            ),
                          ),
                          title: Text(
                            entry.title,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          onTap: () {
                            Get.to(() => EntryViewScreen(vaultEntry: entry));
                          },
                        ),
                      );
                    }

                    currentIndex += itemsInSection.length;
                  }

                  return const SizedBox.shrink();
                },
              );
            },
          )),
            ],
          ),
        ),
        floatingActionButton: Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: colorScheme.primary.withAlpha(80),
                blurRadius: 16,
                spreadRadius: 2,
              ),
            ],
          ),
          child: FloatingActionButton(
            onPressed: () {
              Get.to(() => const TemplateChooseScreen());
            },
            elevation: 6,
            backgroundColor: colorScheme.primary,
            child: const Icon(Icons.add, size: 32, color: Colors.white),
          ),
        ),
        floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
        bottomNavigationBar: _bottom(),
      ),
    );
  }
}

