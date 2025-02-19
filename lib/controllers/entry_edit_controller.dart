import 'package:get/get.dart';
import '../models/vault_entry.dart';
import '../config/store.dart';
import '../icons.dart';

class EntryEditController extends GetxController {
  final VaultEntry vaultEntry;
  EntryEditController({required this.vaultEntry});

  Map<String, IconInfo> get iconMap => AppIcons.iconMap;

  void setIcon(String? iconName) {
    vaultEntry.setIcon(iconName);
    appStore.getVault().saveVault();
    update();
  }
}
