import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import '../models/vault_entry.dart';
import '../config/store.dart';

class EntryEditController extends GetxController {
  final VaultEntry vaultEntry;

  EntryEditController({required this.vaultEntry});

  // Map to store icon name to IconData mappings
  final Map<String, IconData> iconMap = {
    'folder': MdiIcons.folder,
    'key': MdiIcons.key,
    'creditCard': MdiIcons.creditCard,
    'bank': MdiIcons.bank,
    'web': MdiIcons.web,
    'email': MdiIcons.email,
    'account': MdiIcons.account,
    'wifi': MdiIcons.wifi,
    'shield': MdiIcons.shield,
    'database': MdiIcons.database,
    'server': MdiIcons.server,
    'cellphone': MdiIcons.cellphone,
    'desktopClassic': MdiIcons.desktopClassic,
    'application': MdiIcons.application,
    'cloud': MdiIcons.cloud,
    'note': MdiIcons.note,
    'pound': MdiIcons.pound,
    'wallet': MdiIcons.wallet,
    'briefcase': MdiIcons.briefcase,
    'file': MdiIcons.file,
    'music': MdiIcons.music,
    'video': MdiIcons.video,
    'image': MdiIcons.image,
    'shopping': MdiIcons.shopping
  };

  void setIcon(String? iconName) {
    vaultEntry.setIcon(iconName);
    appStore.getVault().saveVault();
    update();
  }
}
