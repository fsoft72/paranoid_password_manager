import 'package:flutter/material.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';

class AppIcons {
  static final Map<String, List<String>> iconCategories = {
    'General': [
      'folder',
      'key',
      'creditCard',
      'bank',
      'web',
      'email',
      'account',
      'wifi',
      'shield',
      'database',
      'server',
      'cellphone',
      'desktopClassic',
      'application',
      'cloud',
      'note',
      'pound',
      'wallet',
      'briefcase',
      'file',
      'music',
      'video',
      'image',
      'shopping'
    ],
    'Social Media': [
      'facebook',
      'instagram',
      'twitter',
      'linkedin',
      'whatsapp',
      'snapchat',
      'tiktok',
      'skype',
      'slack'
    ],
    'Tech Companies': ['google', 'microsoft', 'apple', 'dropbox', 'github', 'gitlab', 'android'],
    'Entertainment': ['spotify', 'youtube', 'netflix', 'twitch', 'steam', 'playstation', 'xbox', 'nintendo'],
    'Payment & Finance': ['visa', 'mastercard', 'bitcoin', 'ethereum'],
    'Cloud Services': ['aws', 'azure', 'googleCloud', 'digitalOcean'],
    'Productivity': ['office365', 'googleDrive', 'googleMail', 'outlook'],
  };

  static final Map<String, IconData> iconMap = {
    // Existing categories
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
    'shopping': MdiIcons.shopping,

    // Social Media & Communication
    'facebook': MdiIcons.facebook,
    'instagram': MdiIcons.instagram,
    'twitter': MdiIcons.twitter,
    'linkedin': MdiIcons.linkedin,
    'whatsapp': MdiIcons.whatsapp,
    'snapchat': MdiIcons.snapchat,
    'tiktok': MdiIcons.videoVintage, // TikTok-like icon
    'skype': MdiIcons.skype,
    'slack': MdiIcons.slack,

    // Tech Companies
    'google': MdiIcons.google,
    'microsoft': MdiIcons.microsoft,
    'apple': MdiIcons.apple,
    'dropbox': MdiIcons.dropbox,
    'github': MdiIcons.github,
    'gitlab': MdiIcons.gitlab,
    'android': MdiIcons.android,

    // Entertainment & Media
    'spotify': MdiIcons.spotify,
    'youtube': MdiIcons.youtube,
    'netflix': MdiIcons.netflix,
    'twitch': MdiIcons.twitch,
    'steam': MdiIcons.steam,
    'playstation': MdiIcons.sonyPlaystation,
    'xbox': MdiIcons.microsoftXbox,
    'nintendo': MdiIcons.nintendoSwitch,

    // Payment & Finance
    'visa': MdiIcons.creditCardOutline,
    'mastercard': MdiIcons.creditCardOutline,
    'bitcoin': MdiIcons.bitcoin,
    'ethereum': MdiIcons.ethereum,

    // Cloud Services
    'aws': MdiIcons.aws,
    'azure': MdiIcons.microsoftAzure,
    'googleCloud': MdiIcons.googleCloud,
    'digitalOcean': MdiIcons.digitalOcean,

    // Productivity
    'office365': MdiIcons.microsoftOffice,
    'googleDrive': MdiIcons.googleDrive,
    'googleMail': MdiIcons.gmail,
    'outlook': MdiIcons.microsoftOutlook,
  };

  static IconData getIcon(String? iconKey) {
    if (iconKey == null || !iconMap.containsKey(iconKey)) {
      return Icons.description; // Default icon
    }
    return iconMap[iconKey]!;
  }
}
