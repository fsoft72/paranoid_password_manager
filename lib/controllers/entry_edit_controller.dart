import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../models/vault_entry.dart';
import '../config/store.dart';
import '../icons.dart';

class EntryEditController extends GetxController {
  final VaultEntry vaultEntry;

  EntryEditController({required this.vaultEntry});

  // Use AppIcons directly
  Map<String, IconData> get iconMap => AppIcons.iconMap;

  void setIcon(String? iconName) {
    vaultEntry.setIcon(iconName);
    appStore.getVault().saveVault();
    update();
  }
}
