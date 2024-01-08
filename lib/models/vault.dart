import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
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
  List<FormTemplate> get templates => _templateManager.templates;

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

  // return the encrypted vault
  String get encryptedVault {
    final json = toJson();

    return json;
  }

  void saveVault() async {
    final json = encryptedVault;
    final directory = await getApplicationDocumentsDirectory();
    final file = File('${directory.path}/vault.json');

    print("=== SAVE: " + directory.path);
    await file.writeAsString(json);
  }

  void loadVault() async {
    final directory = await getApplicationDocumentsDirectory();
    final file = File('${directory.path}/vault.json');
    // check if the file exists
    if (!await file.exists()) {
      return;
    }

    String json = await file.readAsString();
    fromJson(json);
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
}
