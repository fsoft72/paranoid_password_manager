import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:liwe3/components/dialog.dart';

import '../components/sync_status_banner.dart';
import '../components/totp_countdown.dart';
import '../config/app_colors.dart';
import '../config/env.dart';
import '../config/store.dart';
import '../icons.dart';
import '../otp/otp_entry.dart';
import '../otp/otp_import_export.dart';
import '../otp/totp.dart';
import '../utils/color_utils.dart';
import '../utils/snackbar_helper.dart';
import 'otp_edit_screen.dart';
import 'otp_scan_screen.dart';
import 'workspace_selection.dart';

/// Main 2FA / OTP token list screen.
///
/// Displays all OTP entries with live TOTP codes and countdown circles.
/// A single 1-second periodic timer drives all code regeneration via a
/// reactive [RxInt] epoch second.
class OtpListScreen extends StatefulWidget {
  const OtpListScreen({super.key});

  @override
  State<OtpListScreen> createState() => _OtpListScreenState();
}

class _OtpListScreenState extends State<OtpListScreen> {
  Timer? _timer;
  final RxInt _epochSecond = 0.obs;
  final RxString _searchQuery = ''.obs;
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(text: _searchQuery.value);
    _searchController.addListener(() {
      _searchQuery.value = _searchController.text;
    });
    _epochSecond.value = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      _epochSecond.value = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  List<OtpEntry> get _filteredEntries {
    final entries = appStore.otpVault.search(_searchQuery.value);
    final wsId = appStore.currentWorkspaceId.value;
    final filtered = wsId.isEmpty
        ? entries
        : entries.where((e) => e.workspaceIds.contains(wsId)).toList();
    filtered.sort((a, b) => a.order.compareTo(b.order));
    return filtered;
  }

  void _copyCode(OtpEntry entry) {
    final code = generateTotp(entry);
    final cleanCode = code.replaceAll(' ', '');
    Clipboard.setData(ClipboardData(text: cleanCode));
    showSafeSnackbar(
      title: 'Copied',
      message: '${entry.serviceName} code copied — auto-clears in 30s',
      backgroundColor: Colors.green.withAlpha(180),
    );

    // Auto-clear clipboard after 30 seconds
    Future.delayed(const Duration(seconds: 30), () {
      Clipboard.setData(const ClipboardData(text: ''));
    });
  }

  void _deleteEntry(OtpEntry entry) async {
    final confirmed = await confirmDialog(
      title: 'Delete token',
      content: 'Are you sure you want to delete ${entry.serviceName}?',
      confirm: () => Get.back(result: true),
    );
    if (confirmed == true) {
      appStore.otpVault.delEntry(entry);
    }
  }

  void _onFabPressed() {
    if (IS_DESKTOP) {
      // Desktop: go directly to manual entry
      Get.to(() => const OtpEditScreen());
    } else {
      // Mobile: open QR scanner
      Get.to(() => const OtpScanScreen());
    }
  }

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
                hintText: 'Search tokens...',
                hintStyle: TextStyle(color: Colors.grey[600], fontSize: 15),
                prefixIcon: Icon(Icons.search, color: colorScheme.primary.withAlpha(180)),
                suffixIcon: _searchQuery.value.isNotEmpty
                    ? IconButton(
                        icon: Icon(Icons.clear, size: 20, color: Colors.grey[500]),
                        onPressed: () {
                          _searchController.clear();
                          _searchQuery.value = '';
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

  Widget _menu() {
    return PopupMenuButton(
      itemBuilder: (BuildContext context) => [
        PopupMenuItem(
          value: 1,
          child: const Text('Import 2FAS JSON'),
          onTap: () async {
            final count = await import2fasJson();
            if (count > 0) {
              showSafeSnackbar(
                title: 'Import',
                message: 'Imported $count tokens',
                backgroundColor: Colors.green.withAlpha(180),
              );
            }
          },
        ),
        PopupMenuItem(
          value: 2,
          child: const Text('Export 2FAS JSON'),
          onTap: () async {
            await export2fasJson();
          },
        ),
        PopupMenuItem(
          value: 3,
          child: const Text('Remove all tokens', style: TextStyle(color: Colors.red)),
          onTap: () async {
            final confirmed = await confirmDialog(
              title: 'Remove all tokens',
              content: 'Are you sure you want to delete all ${appStore.otpVault.entries.length} tokens? This cannot be undone.',
              confirm: () => Get.back(result: true),
            );
            if (confirmed == true) {
              appStore.otpVault.clearAll();
              showSafeSnackbar(
                title: 'Removed',
                message: 'All tokens deleted',
                backgroundColor: Colors.orange.withAlpha(180),
              );
            }
          },
        ),
      ],
      icon: const Icon(Icons.more_vert),
    );
  }

  Widget _bottom() {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.NAVY_BOTTOM, AppColors.NAVY_DARK],
        ),
        border: Border(
          top: BorderSide(color: colorScheme.primary.withAlpha(40), width: 1),
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              IconButton(
                icon: Icon(Icons.lock_rounded, color: colorScheme.primary.withAlpha(150), size: 26),
                tooltip: 'Passwords',
                onPressed: () => Get.back(),
              ),
              IconButton(
                icon: Icon(Icons.settings_rounded, color: colorScheme.primary.withAlpha(150), size: 26),
                tooltip: 'Settings',
                onPressed: () => Get.back(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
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
        automaticallyImplyLeading: false,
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
        child: Column(
          children: [
            const SyncStatusBanner(),
            Expanded(child: Obx(() {
          // Touch _epochSecond so the whole list rebuilds every second
          _epochSecond.value;

          final entries = _filteredEntries;

          if (entries.isEmpty) {
            final wsId = appStore.currentWorkspaceId.value;
            final wsActive = wsId.isNotEmpty && _searchQuery.value.isEmpty;
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.security, size: 64, color: colorScheme.primary.withAlpha(60)),
                  const SizedBox(height: 16),
                  Text(
                    wsActive ? 'No 2FA tokens in this workspace yet' : 'No 2FA tokens yet',
                    style: TextStyle(fontSize: 18, color: Colors.grey[500]),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    IS_DESKTOP ? 'Tap + to add manually' : 'Tap + to scan a QR code',
                    style: TextStyle(fontSize: 14, color: Colors.grey[600]),
                  ),
                ],
              ),
            );
          }

          return ListView.builder(
            itemCount: entries.length,
            itemBuilder: (context, index) {
              final entry = entries[index];
              final code = generateTotp(entry);
              final remaining = secondsRemaining(entry.period);

              return Dismissible(
                key: Key(entry.id),
                direction: DismissDirection.endToStart,
                confirmDismiss: (_) async {
                  _deleteEntry(entry);
                  return false;
                },
                background: Container(
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 20),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Colors.red.withAlpha(0), Colors.red.withAlpha(200)],
                    ),
                  ),
                  child: const Icon(Icons.delete, color: Colors.white),
                ),
                child: InkWell(
                  onTap: () => _copyCode(entry),
                  onLongPress: () => _showEntryMenu(entry),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: colorScheme.primary.withAlpha(15), width: 0.5),
                      ),
                    ),
                    child: Row(
                      children: [
                        // Icon
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: colorFromHex(entry.iconColor) ?? colorScheme.primary.withAlpha(60),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Center(
                            child: entry.icon != null && entry.icon!.isNotEmpty
                                ? AppIcons.getColoredIcon(entry.icon, 'FFFFFF', 24)
                                : const Icon(Icons.security, size: 24, color: Colors.white),
                          ),
                        ),
                        const SizedBox(width: 14),
                        // Service name + username
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                entry.serviceName,
                                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                              ),
                              if (entry.username.isNotEmpty)
                                Text(
                                  entry.username,
                                  style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                                ),
                            ],
                          ),
                        ),
                        // TOTP code
                        Text(
                          code,
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'monospace',
                            letterSpacing: 2,
                            color: remaining <= 5 ? Colors.red : Colors.white,
                          ),
                        ),
                        const SizedBox(width: 12),
                        // Countdown
                        TotpCountdown(
                          secondsRemaining: remaining,
                          period: entry.period,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        })),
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
          onPressed: _onFabPressed,
          elevation: 6,
          backgroundColor: colorScheme.primary,
          child: const Icon(Icons.add, size: 32, color: Colors.white),
        ),
      ),
      bottomNavigationBar: _bottom(),
    );
  }

  /// Shows a popup menu for an entry (long-press).
  void _showEntryMenu(OtpEntry entry) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.NAVY_DARK,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit),
              title: const Text('Edit'),
              onTap: () {
                Navigator.pop(context);
                Get.to(() => OtpEditScreen(entry: entry));
              },
            ),
            ListTile(
              leading: const Icon(Icons.copy),
              title: const Text('Copy code'),
              onTap: () {
                Navigator.pop(context);
                _copyCode(entry);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete, color: Colors.red),
              title: const Text('Delete', style: TextStyle(color: Colors.red)),
              onTap: () {
                Navigator.pop(context);
                _deleteEntry(entry);
              },
            ),
          ],
        ),
      ),
    );
  }
}
