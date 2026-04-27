import 'package:flutter/material.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';

class IconInfo {
  final IconData icon;
  final String category;

  IconInfo({required this.icon, required this.category});
}

class AppIcons {
  static final Map<String, String> iconCategoriesNames = {
    'general': 'General',
    'social': 'Social Media',
    'tech': 'Tech Companies',
    'entertainment': 'Entertainment',
    'payment': 'Payment & Finance',
    'cloud': 'Cloud Services',
    'productivity': 'Productivity',
  };

  static Map<String, List<String>>? _cachedCategories;

  static Map<String, List<String>> getIconCategories() {
    if (_cachedCategories != null) return _cachedCategories!;

    final Map<String, List<String>> categories = {};

    for (var entry in iconCategoriesNames.entries) {
      categories[entry.value] = [];
    }

    for (var entry in iconMap.entries) {
      String categoryKey = entry.value.category;
      String categoryName = iconCategoriesNames[categoryKey] ?? categoryKey;
      categories[categoryName]?.add(entry.key);
    }

    _cachedCategories = categories;
    return categories;
  }

  static final Map<String, IconInfo> iconMap = {
    // General
    'folder': IconInfo(icon: MdiIcons.folder, category: 'general'),
    'key': IconInfo(icon: MdiIcons.key, category: 'general'),
    'creditCard': IconInfo(icon: MdiIcons.creditCard, category: 'general'),
    'bank': IconInfo(icon: MdiIcons.bank, category: 'general'),
    'web': IconInfo(icon: MdiIcons.web, category: 'general'),
    'email': IconInfo(icon: MdiIcons.email, category: 'general'),
    'account': IconInfo(icon: MdiIcons.account, category: 'general'),
    'wifi': IconInfo(icon: MdiIcons.wifi, category: 'general'),
    'shield': IconInfo(icon: MdiIcons.shield, category: 'general'),
    'database': IconInfo(icon: MdiIcons.database, category: 'general'),
    'server': IconInfo(icon: MdiIcons.server, category: 'general'),
    'cellphone': IconInfo(icon: MdiIcons.cellphone, category: 'general'),
    'desktopClassic': IconInfo(icon: MdiIcons.desktopClassic, category: 'general'),
    'application': IconInfo(icon: MdiIcons.application, category: 'general'),
    'cloud': IconInfo(icon: MdiIcons.cloud, category: 'general'),
    'note': IconInfo(icon: MdiIcons.note, category: 'general'),
    'pound': IconInfo(icon: MdiIcons.pound, category: 'general'),
    'wallet': IconInfo(icon: MdiIcons.wallet, category: 'general'),
    'briefcase': IconInfo(icon: MdiIcons.briefcase, category: 'general'),
    'file': IconInfo(icon: MdiIcons.file, category: 'general'),
    'music': IconInfo(icon: MdiIcons.music, category: 'general'),
    'video': IconInfo(icon: MdiIcons.video, category: 'general'),
    'image': IconInfo(icon: MdiIcons.image, category: 'general'),
    'shopping': IconInfo(icon: MdiIcons.shopping, category: 'general'),

    // Social Media
    'facebook': IconInfo(icon: MdiIcons.facebook, category: 'social'),
    'instagram': IconInfo(icon: MdiIcons.instagram, category: 'social'),
    'twitter': IconInfo(icon: MdiIcons.twitter, category: 'social'),
    'linkedin': IconInfo(icon: MdiIcons.linkedin, category: 'social'),
    'whatsapp': IconInfo(icon: MdiIcons.whatsapp, category: 'social'),
    'snapchat': IconInfo(icon: MdiIcons.snapchat, category: 'social'),
    'tiktok': IconInfo(icon: MdiIcons.videoVintage, category: 'social'),
    'skype': IconInfo(icon: MdiIcons.skype, category: 'social'),
    'slack': IconInfo(icon: MdiIcons.slack, category: 'social'),

    // Tech Companies
    'google': IconInfo(icon: MdiIcons.google, category: 'tech'),
    'microsoft': IconInfo(icon: MdiIcons.microsoft, category: 'tech'),
    'apple': IconInfo(icon: MdiIcons.apple, category: 'tech'),
    'dropbox': IconInfo(icon: MdiIcons.dropbox, category: 'tech'),
    'github': IconInfo(icon: MdiIcons.github, category: 'tech'),
    'gitlab': IconInfo(icon: MdiIcons.gitlab, category: 'tech'),
    'android': IconInfo(icon: MdiIcons.android, category: 'tech'),

    // Entertainment
    'spotify': IconInfo(icon: MdiIcons.spotify, category: 'entertainment'),
    'youtube': IconInfo(icon: MdiIcons.youtube, category: 'entertainment'),
    'netflix': IconInfo(icon: MdiIcons.netflix, category: 'entertainment'),
    'twitch': IconInfo(icon: MdiIcons.twitch, category: 'entertainment'),
    'steam': IconInfo(icon: MdiIcons.steam, category: 'entertainment'),
    'playstation': IconInfo(icon: MdiIcons.sonyPlaystation, category: 'entertainment'),
    'xbox': IconInfo(icon: MdiIcons.microsoftXbox, category: 'entertainment'),
    'nintendo': IconInfo(icon: MdiIcons.nintendoSwitch, category: 'entertainment'),

    // Payment & Finance
    'visa': IconInfo(icon: MdiIcons.creditCardOutline, category: 'payment'),
    'mastercard': IconInfo(icon: MdiIcons.creditCardOutline, category: 'payment'),
    'bitcoin': IconInfo(icon: MdiIcons.bitcoin, category: 'payment'),
    'ethereum': IconInfo(icon: MdiIcons.ethereum, category: 'payment'),

    // Cloud Services
    'aws': IconInfo(icon: MdiIcons.aws, category: 'cloud'),
    'azure': IconInfo(icon: MdiIcons.microsoftAzure, category: 'cloud'),
    'googleCloud': IconInfo(icon: MdiIcons.googleCloud, category: 'cloud'),
    'digitalOcean': IconInfo(icon: MdiIcons.digitalOcean, category: 'cloud'),

    // Productivity
    'office365': IconInfo(icon: MdiIcons.microsoftOffice, category: 'productivity'),
    'googleDrive': IconInfo(icon: MdiIcons.googleDrive, category: 'productivity'),
    'googleMail': IconInfo(icon: MdiIcons.gmail, category: 'productivity'),
    'outlook': IconInfo(icon: MdiIcons.microsoftOutlook, category: 'productivity'),
  };

  static IconData getIcon(String? iconKey) {
    if (iconKey == null || !iconMap.containsKey(iconKey)) {
      return Icons.description; // Default icon
    }
    return iconMap[iconKey]!.icon;
  }

  static Icon getColoredIcon(String? iconKey, String? colorHex, [double? size]) {
    IconData iconData;
    Color? color;

    if (iconKey == null || !iconMap.containsKey(iconKey)) {
      iconData = Icons.description;
    } else {
      iconData = iconMap[iconKey]!.icon;
    }

    if (colorHex != null) {
      color = Color(int.parse(colorHex, radix: 16) | 0xFF000000);
    }

    return Icon(iconData, color: color, size: size);
  }
}
