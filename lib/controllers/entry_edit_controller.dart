import 'package:get/get.dart';
import 'package:flutter/material.dart';
import '../models/vault_entry.dart';
import '../config/store.dart';
import '../icons.dart';

class EntryEditController extends GetxController {
  final VaultEntry vaultEntry;
  EntryEditController({required this.vaultEntry});

  Map<String, IconInfo> get iconMap => AppIcons.iconMap;

  void setIcon(String? iconName, [String? colorHex]) {
    vaultEntry.setIcon(iconName, colorHex);
    appStore.getVault().saveVault();
    update();
  }

  Color? get currentIconColor =>
      vaultEntry.iconColor != null ? Color(int.parse(vaultEntry.iconColor!, radix: 16) | 0xFF000000) : null;
}
