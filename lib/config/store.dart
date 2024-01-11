// ignore_for_file: constant_identifier_names

import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';
import 'package:path_provider/path_provider.dart';
import '../models/vault.dart';

const SETTING_SAVE_JSON = "saveJSON";
const SETTING_ENABLE_BIOMETRIC = "enableBiometric";

class AppStore extends GetxController {
  // Define your global state variables here
  RxInt counter = 0.obs;
  Rx<Vault> vault = Rx<Vault>(Vault());
  RxString password = "".obs;
  RxBool vaultExists = false.obs;
  Rx<Directory> appDirectory = Rx<Directory>(Directory(""));

  // Config settings
  RxBool saveJSON = false.obs;
  RxBool enableBiometric = false.obs;

  final secureStorage = const FlutterSecureStorage();

  Vault getVault() {
    return vault.value;
  }

  Future<bool> init() async {
    appDirectory.value = await getApplicationDocumentsDirectory();

    saveJSON.value = await secureStorage.read(key: SETTING_SAVE_JSON) == 'true';
    enableBiometric.value = await secureStorage.read(key: SETTING_ENABLE_BIOMETRIC) == 'true';

    return true;
  }

  void setSaveJSON(bool value) {
    saveJSON.value = value;

    secureStorage.write(key: SETTING_SAVE_JSON, value: value.toString());
  }

  void setEnableBiometric(bool value) {
    enableBiometric.value = value;

    secureStorage.write(key: SETTING_ENABLE_BIOMETRIC, value: value.toString());
  }

  void getMasterPassword() async {
    password.value = await secureStorage.read(key: 'masterPassword') ?? "";
  }

  void setMasterPassword(String value) async {
    password.value = value;
    if (enableBiometric.value) {
      await secureStorage.write(key: 'masterPassword', value: value);
    }
  }

  void deleteMasterPassword() async {
    await secureStorage.delete(key: 'masterPassword');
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
