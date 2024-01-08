import 'dart:convert';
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

  FormTemplate addNewTemplate(String name) {
    return _templateManager.addNewTemplate(name);
  }

  // add a new SecureRecord object to the _secureRecords list
  void addEntry(VaultEntry entry) {
    if (entry.id == '') {
      entry.id = generateID();
      _entries.add(entry);
    } else {
      // update the entry by id
      _entries.removeWhere((element) => element.id == entry.id);
      _entries.add(entry);
    }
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

  // create the vault starting from a JSON string
  Vault.fromJson(String json) {
    Map<String, dynamic> map = jsonDecode(json);

    // check if map['entries'] exists and is not null or empty
    if (map['entries'] == null || map['entries'].length == 0) {
      map['entries'] = [];
    }

    if (map['templates'] == null || map['templates'].length == 0) {
      map['templates'] = [];
    }

    _entries.clear();

    for (var element in map['entries']) {
      _entries.add(VaultEntry.fromJson(element));
    }

    _templateManager.fromJson(map['templates']);
  }

  FormTemplate? getTemplate(String id) {
    return _templateManager.getTemplate(id);
  }
}
