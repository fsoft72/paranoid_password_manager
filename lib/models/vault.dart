import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:paranoid_password_manager/config/env.dart';
import 'package:paranoid_password_manager/config/store.dart';
import 'package:get/get.dart';

import 'form_template.dart';
import 'template_manager.dart';

import 'vault_entry.dart';
import '../utils.dart';

class Vault {
  final RxList<VaultEntry> _entries = <VaultEntry>[].obs;
  final TemplateManager _templateManager = TemplateManager();

  // return the list of all the SecureRecord objects
  RxList<VaultEntry> get entries => _entries;
  RxList<FormTemplate> get templates => _templateManager.templates;

  Vault();

  FormTemplate addNewTemplate(String name, String? id) {
    return _templateManager.addNewTemplate(name, id);
  }

  // add a new SecureRecord object to the _secureRecords list
  void addEntry(VaultEntry entry) async {
    if (entry.id == '') {
      entry.id = generateID();
      _entries.add(entry);
    } else {
      // update the entry by id
      _entries.removeWhere((element) => element.id == entry.id);
      _entries.add(entry);
    }

    saveVault();
  }

  RxList<VaultEntry> search(String query) {
    RxList<VaultEntry> result = <VaultEntry>[].obs;
    for (var entry in _entries) {
      if (entry.match(query)) {
        result.add(entry);
      }
    }
    return result;
  }

  String toJson() {
    String json = jsonEncode({
      "templates": _templateManager.toJson(),
      "entries": _entries.map((e) => e.toJson()).toList(),
    });

    return json;
  }

  bool vaultExists() {
    final directory = appStore.appDirectory.value;
    final file = File('${directory.path}/Paranoid/vault.meta');

    // check if the file exists
    if (!file.existsSync()) {
      return false;
    }

    appStore.vaultExists.value = true;

    return true;
  }

  Future<bool> checkMasterPassword() async {
    final directory = appStore.appDirectory.value;
    final file = File('${directory.path}/Paranoid/vault.meta');

    // check if the file exists
    if (!file.existsSync()) {
      return false;
    }

    String json = await file.readAsString();
    Map<String, dynamic> map = jsonDecode(json);

    // check if map['dt'] exists and is not null or empty
    if (map['dt'] == null || map['dt'].isEmpty) {
      return false;
    }

    // check if map['enc'] exists and is not null or empty
    if (map['enc'] == null || map['enc'].isEmpty) {
      return false;
    }

    // try to encrypt dt and compare it with enc
    final enc2 = encryptString(map['dt'], appStore.getPassword());

    if (enc2 != map['enc']) {
      return false;
    }

    return true;
  }

  Future<bool> saveMeta() async {
    final directory = appStore.appDirectory.value;
    // Get the DateTime.now() in milliseconds as a string
    final dt = DateTime.now().millisecondsSinceEpoch.toString();
    final dtMD5 = md5.convert(utf8.encode(dt)).hashCode.toString();
    final enc = encryptString(dtMD5, appStore.getPassword());

    final json = jsonEncode({
      "version": DateTime.now().millisecondsSinceEpoch,
      "dt": dtMD5,
      "enc": enc,
    });

    final file = File('${directory.path}/Paranoid/vault.meta.tmp');
    await file.writeAsString(json);

    final tmpFile = File('${directory.path}/Paranoid/vault.meta.tmp');
    await tmpFile.rename('${directory.path}/Paranoid/vault.meta');

    return true;
  }

  void saveVault() async {
    final json = toJson();
    final directory = appStore.appDirectory.value;

    // create the Paranoid directory if it doesn't exist
    final paranoidDir = Directory('${directory.path}/Paranoid');
    if (!await paranoidDir.exists()) {
      await paranoidDir.create();
    }

    if (appStore.saveJSON.value == true || DEBUG_MODE) {
      final file = File('${directory.path}/Paranoid/vault.json.tmp');
      await file.writeAsString(json);

      // if we are here, the file has been written correctly
      // now we can rename the file
      final tmpFile = File('${directory.path}/Paranoid/vault.json.tmp');
      await tmpFile.rename('${directory.path}/Paranoid/vault.json');
    }

    final encFile = File('${directory.path}/Paranoid/vault.enc.tmp');
    final encJSON = encryptString(json, appStore.getPassword());
    await encFile.writeAsString(encJSON);

    final tmpEncFile = File('${directory.path}/Paranoid/vault.enc.tmp');
    await tmpEncFile.rename('${directory.path}/Paranoid/vault.enc');

    await saveMeta();

    appStore.vaultExists.value = true;
  }

  void loadVault() async {
    final directory = appStore.appDirectory.value;

    /*
    if (DEBUG_MODE) {
      final file = File('${directory.path}/Paranoid/vault.json');
      // check if the file exists
      if (!await file.exists()) {
        return;
      }

      String json = await file.readAsString();
      fromJson(json);
    }
		*/

    if (appStore.getPassword().isNotEmpty) {
      final encFile = File('${directory.path}/Paranoid/vault.enc');
      // check if the file exists
      if (!await encFile.exists()) {
        return;
      }

      String encJSON = await encFile.readAsString();
      String json = decryptString(encJSON, appStore.getPassword());
      fromJson(json);
    }
  }

  // create the vault starting from a JSON string
  void fromJson(String json) {
    Map<String, dynamic> map = jsonDecode(json);

    // check if map['entries'] exists and is not null or empty
    if (map['entries'] == null || map['entries'].length == 0) {
      map['entries'] = [];
    }

    if (map['templates'] == null || map['templates'].length == 0) {
      map['templates'] = [];
    }

    _templateManager.fromJson(map['templates']);

    _entries.clear();

    for (var element in map['entries']) {
      _entries.add(VaultEntry.fromJson(element));
    }
  }

  FormTemplate? getTemplate(String id) {
    return _templateManager.getTemplate(id);
  }

  FormTemplate duplicateTemplate(FormTemplate template) {
    return _templateManager.duplicateTemplate(template);
  }

  void templateRemove(FormTemplate template) {
    return _templateManager.removeTemplate(template);
  }

  String templateInUse(FormTemplate template) {
    for (var entry in _entries) {
      if (entry.idTemplate == template.id) {
        return entry.title;
      }
    }

    return '';
  }
}
