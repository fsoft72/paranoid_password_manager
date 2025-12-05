// ignore_for_file: constant_identifier_names

import 'dart:async';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';
import 'package:liwe3/utils/debug.dart';
import 'package:local_auth/local_auth.dart';
import 'package:path_provider/path_provider.dart';
import '../models/vault.dart';
import '../screens/master_password_screen.dart';

const SETTING_SAVE_JSON = "saveJSON";
const SETTING_ENABLE_BIOMETRIC = "enableBiometric";
const SETTING_MASTER_PASSWORD = "masterPassword";
const SETTING_INACTIVITY_TIMEOUT = "inactivityTimeout";

class AppStore extends GetxController {
  // Define your global state variables here
  RxInt counter = 0.obs;
  Rx<Vault> vault = Rx<Vault>(Vault());
  RxString password = "".obs;
  RxBool vaultExists = false.obs;
  RxString searchQuery = ''.obs;

  Rx<Directory> appDirectory = Rx<Directory>(Directory(""));
  RxBool supportsBiometric = false.obs;

  RxBool isMasterPasswordSaved = false.obs;

  // Config settings
  RxBool saveJSON = false.obs;
  RxBool enableBiometric = false.obs;
  RxInt inactivityTimeout = 0.obs;

  final secureStorage = const FlutterSecureStorage();
  final LocalAuthentication auth = LocalAuthentication();

  Vault getVault() {
    return vault.value;
  }

  Future<bool> init() async {
    appDirectory.value = await getApplicationDocumentsDirectory();
    try {
      supportsBiometric.value = await auth.canCheckBiometrics;
      if (supportsBiometric.value) {
        List<BiometricType> availableBiometrics = await auth.getAvailableBiometrics();
        supportsBiometric.value = availableBiometrics.isNotEmpty;
      }
    } catch (e) {
      supportsBiometric.value = false;
    }

    saveJSON.value = await secureStorage.read(key: SETTING_SAVE_JSON) == 'true';
    enableBiometric.value = await secureStorage.read(key: SETTING_ENABLE_BIOMETRIC) == 'true';
    isMasterPasswordSaved.value = await checkIsMasterPasswordSaved();
    inactivityTimeout.value = int.parse(await secureStorage.read(key: SETTING_INACTIVITY_TIMEOUT) ?? "0");

    return true;
  }

  void setSaveJSON(bool value) {
    saveJSON.value = value;

    secureStorage.write(key: SETTING_SAVE_JSON, value: value.toString());
  }

  void setInactivityTimeout(int value) {
    inactivityTimeout.value = value;

    secureStorage.write(key: SETTING_INACTIVITY_TIMEOUT, value: value.toString());
  }

  void setEnableBiometric(bool value) async {
    enableBiometric.value = value;

    await secureStorage.write(key: SETTING_ENABLE_BIOMETRIC, value: value.toString());

    if (value == false) {
      deleteMasterPassword();
    } else {
      setMasterPassword(password.value);
    }
  }

  void getMasterPassword() async {
    password.value = await secureStorage.read(key: SETTING_MASTER_PASSWORD) ?? "";
  }

  void setMasterPassword(String value) async {
    setPassword(value);
    if (enableBiometric.value) {
      await secureStorage.write(key: SETTING_MASTER_PASSWORD, value: value);
    }
  }

  Future<bool> checkIsMasterPasswordSaved() async {
    final p = await secureStorage.read(key: SETTING_MASTER_PASSWORD);

    if (p != null && p.isNotEmpty) return true;

    return false;
  }

  void deleteMasterPassword() async {
    await secureStorage.delete(key: SETTING_MASTER_PASSWORD);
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

  Timer? _inactivityTimer;

  void startTimer() {
    if (password.value.isEmpty) return;
    if (inactivityTimeout.value == 0) return;

    stopTimer();
    zprint("=== Inactivity timer started - minutes: ${inactivityTimeout.value}");
    _inactivityTimer = Timer(Duration(minutes: inactivityTimeout.value), inactivity);
    // _inactivityTimer = Timer(Duration(seconds: inactivityTimeout.value), inactivity);
  }

  void stopTimer() {
    zprint("=== Inactivity timer stop");
    _inactivityTimer?.cancel();
    _inactivityTimer = null;
  }

  void inactivity() {
    // Handle inactivity here
    zprint("=== Inactivity timer expired");
    Get.off(() => const MasterPasswordScreen());
  }
}

final _appStore = AppStore().obs;
AppStore appStore = _appStore.value;
