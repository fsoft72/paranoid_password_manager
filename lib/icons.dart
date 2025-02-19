import 'package:flutter/material.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';

class AppIcons {
  static final Map<String, IconData> iconMap = {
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

  static IconData getIcon(String? iconKey) {
    if (iconKey == null || !iconMap.containsKey(iconKey)) {
      return Icons.description; // Default icon
    }
    return iconMap[iconKey]!;
  }
}
