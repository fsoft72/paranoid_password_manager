import 'dart:io';

import 'package:get/get.dart';
import 'package:path_provider/path_provider.dart';
import '../models/vault.dart';

class AppStore extends GetxController {
  // Define your global state variables here
  RxInt counter = 0.obs;
  Rx<Vault> vault = Rx<Vault>(Vault());
  RxString password = "".obs;
  RxBool vaultExists = false.obs;
  Rx<Directory> appDirectory = Rx<Directory>(Directory(""));

  Vault getVault() {
    return vault.value;
  }

  Future<bool> init() async {
    appDirectory.value = await getApplicationDocumentsDirectory();

    return true;
  }

  void setPassword(String password) {
    this.password.value = password;
  }

  String getPassword() {
    return password.value;
  }

  // create vault demo
  void createTemplates() {
    final testVault = getVault();

    if (vault.value.templates.isNotEmpty) {
      return;
    }

    final web = testVault.addNewTemplate("website", "website");
    web.add(name: "name");
    web.add(name: "url", type: "url");
    web.add(name: "username");
    web.add(name: "password", sensitive: true);

    final email = testVault.addNewTemplate("email", "email");

    email.add(name: "email");
    email.add(name: "password", sensitive: true);
    email.add(name: "imap");
    email.add(name: "smtp");
    email.add(name: "imap_port", type: "number");
    email.add(name: "smtp_port", type: "number");
  }
}

final _appStore = AppStore().obs;
AppStore appStore = _appStore.value;
