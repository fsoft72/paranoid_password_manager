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
    appStore.getVault().requestSaveVault();
    update();
  }

  Color? get currentIconColor {
    if (vaultEntry.iconColor == null) return null;

    final colorStr = vaultEntry.iconColor!.replaceFirst('#', '');
    return Color(int.parse(colorStr, radix: 16) | 0xFF000000);
  }
}
