import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liwe3/components/dialog.dart';
import 'package:liwe3/utils/debug.dart';
import 'package:paranoid_password_manager/config/env.dart';
import 'package:paranoid_password_manager/config/store.dart';
import 'package:get/get.dart';
import 'package:paranoid_password_manager/config/version.dart';
import 'package:share_plus/share_plus.dart';

import 'form_template.dart';
import 'template_manager.dart';
import 'tombstone.dart';
import 'sync_manifest.dart';

import 'vault_entry.dart';
import '../utils.dart';

// ignore: constant_identifier_names
const SAVE_FORMAT = 1;

class Vault {
  final RxList<VaultEntry> _entries = <VaultEntry>[].obs;
  final TemplateManager _templateManager = TemplateManager();
  final List<Tombstone> _tombstones = [];
  SyncManifest _syncManifest = SyncManifest();

  // return the list of all the SecureRecord objects
  RxList<VaultEntry> get entries => _entries;
  RxList<FormTemplate> get templates => _templateManager.templates;
  List<Tombstone> get tombstones => _tombstones;
  SyncManifest get syncManifest => _syncManifest;
  TemplateManager get templateManager => _templateManager;

  Vault();

  /// Checks if a sync is pending and blocks the mutation with a dialog.
  /// Returns true if the mutation should be blocked.
  bool _syncGuard() {
    if (!appStore.syncEnabled.value) return false;
    if (!appStore.syncAvailable.value) return false;

    Get.dialog(
      AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.sync, color: Colors.amber),
            SizedBox(width: 8),
            Text('Sync Required'),
          ],
        ),
        content: const Text(
          'A newer version is available on the server. '
          'Please sync before making changes.',
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(),
            child: const Text('Cancel'),
          ),
          ElevatedButton.icon(
            onPressed: () {
              Get.back();
              appStore.syncEngine.performSync();
            },
            icon: const Icon(Icons.sync),
            label: const Text('Sync Now'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.amber,
              foregroundColor: Colors.black,
            ),
          ),
        ],
      ),
    );

    return true;
  }

  FormTemplate addNewTemplate(String name, String? id) {
    return _templateManager.addNewTemplate(name, id);
  }

  // add a new SecureRecord object to the _secureRecords list
  void addEntry(VaultEntry entry) async {
    if (_syncGuard()) return;

    entry.lastModified = DateTime.now().millisecondsSinceEpoch;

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

  Future<bool> delEntry(VaultEntry entry) async {
    if (_syncGuard()) return false;

    _entries.removeWhere((element) => element.id == entry.id);
    _tombstones.add(Tombstone(
      id: entry.id,
      type: 'entry',
      deletedAt: DateTime.now().millisecondsSinceEpoch,
    ));

    saveVault();

    return true;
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

  String entriesToJSON() {
    String json = jsonEncode({
      "entries": _entries.map((e) => e.toJson()).toList(),
    });

    return json;
  }

  bool vaultExists() {
    final directory = appStore.appDirectory.value;
    final file = File('${directory.path}/Paranoid/vault.meta');

    // check if the file exists
    if (!file.existsSync()) return false;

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

    // check if map['enc'] exists and is not null or empty
    if (map['enc'] == null || map['enc'].isEmpty) {
      return false;
    }

    // convert dt in List<int>
    final dtInt = map['dt'];
    final enc = mkEncCheck(dtInt);

    if (enc != map['enc']) {
      return false;
    }

    return true;
  }

  String getPartialPassword(String dt) {
    String pwd = appStore.getPassword().substring(0, min(4, appStore.getPassword().length));
    // Convert pwd in md5
    String pwdMD5 = toMD5(pwd);
    // add dt to pwdMD5
    String pwdMD5dt = pwdMD5 + dt;
    // Convert pwdMD5dt in md5
    String randomized = toMD5(pwdMD5dt);

    // Get the first 16 chars
    return randomized.substring(0, 16);
  }

  String mkEncCheck(dtInt) {
    final dt = dtInt.toString();
    final dtMD5 = md5.convert(utf8.encode(dt)).toString();
    final enc = encryptString(dtMD5, getPartialPassword(dt));

    return enc;
  }

  Future<bool> saveMeta() async {
    final directory = appStore.appDirectory.value;
    // Get the DateTime.now() in milliseconds as a string
    final dtInt = DateTime.now().millisecondsSinceEpoch;
    final enc = mkEncCheck(dtInt);

    final json = jsonEncode({
      "version": APP_VERSION,
      "dt": dtInt,
      "enc": enc,
      "format": SAVE_FORMAT,
    });

    await createVaultDir();

    final file = File('${directory.path}/Paranoid/vault.meta.tmp');
    await file.writeAsString(json);
    await file.rename('${directory.path}/Paranoid/vault.meta');

    return true;
  }

  String enc3(String source, String masterPassword) {
    // Convert masterPassword in md5
    String mp = toMD5(masterPassword);
    // split mp in 3 parts
    List<String> parts = [
      mp.substring(0, 8),
      mp.substring(8, 16),
      mp.substring(16, 32)
    ];

    // encode the source with the 3 parts
    String enc = encryptString(source, parts[0]);
    enc = encryptString(enc, parts[1]);
    enc = encryptString(enc, parts[2]);

    return enc;
  }

  String dec3(String source, String masterPassword) {
    // Convert masterPassword in md5
    String mp = toMD5(masterPassword);
    // split mp in 3 parts
    List<String> parts = [
      mp.substring(0, 8),
      mp.substring(8, 16),
      mp.substring(16, 32)
    ];

    // decode the source with the 3 parts
    String dec = decryptString(source, parts[2]);
    dec = decryptString(dec, parts[1]);
    dec = decryptString(dec, parts[0]);

    return dec;
  }

  Future<bool> entriesSave(bool force) async {
    zprint("=== entriesSave $force");
    final directory = appStore.appDirectory.value;
    String json = entriesToJSON();

    // Save the entries in a plain JSON file if the user wants it
    if (appStore.saveJSON.value == true || DEBUG_MODE) {
      final file = File('${directory.path}/Paranoid/vault.json.tmp');
      await file.writeAsString(json);
      await file.rename('${directory.path}/Paranoid/vault.json');
    }

    // Save the entries in an encrypted file
    final encFile = File('${directory.path}/Paranoid/vault.enc.tmp');
    final encJSON = enc3(json, appStore.getPassword());
    await encFile.writeAsString(encJSON);
    await encFile.rename('${directory.path}/Paranoid/vault.enc');

    return true;
  }

  Future<bool> createVaultDir() async {
    final directory = appStore.appDirectory.value;

    // create the Paranoid directory if it doesn't exist
    final paranoidDir = Directory('${directory.path}/Paranoid');
    if (!await paranoidDir.exists()) await paranoidDir.create();

    return true;
  }

  Future<void> saveVault({bool force = false}) async {
    createVaultDir();
    await _templateManager.save(force);
    await entriesSave(force);
    await tombstonesSave();
    await saveMeta();

    // Bump the sync manifest version on every save
    _syncManifest.bump();
    await _syncManifest.save();

    appStore.vaultExists.value = true;
  }

  // ---------------------------------------------------------------------------
  // Tombstones persistence
  // ---------------------------------------------------------------------------

  /// Serializes tombstones to a JSON string.
  String tombstonesToJson() {
    return jsonEncode({
      'tombstones': _tombstones.map((t) => t.toJson()).toList(),
    });
  }

  /// Saves tombstones to disk as plain JSON.
  Future<void> tombstonesSave() async {
    final directory = appStore.appDirectory.value;
    final file = File('${directory.path}/Paranoid/tombstones.json.tmp');
    await file.writeAsString(tombstonesToJson());
    await file.rename('${directory.path}/Paranoid/tombstones.json');
  }

  /// Loads tombstones from disk.
  Future<void> tombstonesLoad() async {
    final directory = appStore.appDirectory.value;
    final file = File('${directory.path}/Paranoid/tombstones.json');

    if (!await file.exists()) return;

    final json = await file.readAsString();
    tombstonesFromJson(json);
  }

  /// Parses tombstones from a JSON string.
  void tombstonesFromJson(String json) {
    final map = jsonDecode(json) as Map<String, dynamic>;
    final list = map['tombstones'] as List<dynamic>? ?? [];

    _tombstones.clear();
    for (final item in list) {
      _tombstones.add(Tombstone.fromJson(item as Map<String, dynamic>));
    }
  }

  /// Adds a tombstone for a deleted template.
  void addTemplateTombstone(String templateId) {
    _tombstones.add(Tombstone(
      id: templateId,
      type: 'template',
      deletedAt: DateTime.now().millisecondsSinceEpoch,
    ));
  }

  // Creates a zip containing the vault (in clear) and the templates
  Future<File?> createZip(String? password) async {
    final directory = appStore.appDirectory.value;
    String json = entriesToJSON();

    // first of all, save the vault
    await saveVault();

    final file = File('${directory.path}/Paranoid/vault.json.tmp');
    await file.writeAsString(json);

    // create the zip file
    try {
      final zipFile = File('${directory.path}/Paranoid/vault.zip.tmp');
      final encoder = ZipFileEncoder();
      encoder.create(zipFile.path);
      await encoder.addFile(File.fromUri(Uri.file('${directory.path}/Paranoid/vault.json.tmp')), 'vault.json');
      await encoder.addFile(File.fromUri(Uri.file('${directory.path}/Paranoid/templates.json')), 'templates.json');
      encoder.close();

      await file.delete();

      if (password != null && password.isNotEmpty) {
        // Encrypt the zip file with the provided password using the triple encryption method
        return _encryptZipFile(zipFile, password);
      } else {
        // Return unencrypted zip
        return zipFile.rename('${directory.path}/Paranoid/vault.zip');
      }
    } catch (e) {
      alertDialog(title: 'Error', content: e.toString());
    }

    return null;
  }

  // Internal method to encrypt a zip file with triple encryption
  Future<File> _encryptZipFile(File zipFile, String password) async {
    final directory = appStore.appDirectory.value;
    final encryptedZip = File('${directory.path}/Paranoid/vault.enc.xzip.tmp');

    final zipBytes = await zipFile.readAsBytes();
    // Use the triple encryption method instead of single-pass encryption
    final encryptedBytes = encBytes3(zipBytes, password);

    await encryptedZip.writeAsBytes(encryptedBytes);
    await zipFile.delete();
    return encryptedZip.rename('${directory.path}/Paranoid/vault.enc.xzip');
  }

  Future<void> deleteBackup() async {
    final directory = appStore.appDirectory.value;

    // delete all zip and xzip files in directory
    final files = directory.listSync();
    for (var file in files) {
      if (file.path.endsWith('.zip') || file.path.endsWith('.xzip')) {
        await file.delete();
      }
    }
  }

  Future<void> backupExport(String? password) async {
    await deleteBackup();

    final File? zip = await createZip(password);

    if (zip == null) {
      alertDialog(title: 'Error', content: 'Error creating zip');
      return;
    }

    if (!IS_DESKTOP) {
      try {
        await Share.shareXFiles([
          XFile(zip.path)
        ]);
        deleteBackup();
      } on PlatformException catch (e) {
        alertDialog(title: 'Share Error', content: e.message ?? 'An error occurred');
        zprint("=== ERROR: ${e.message}");
      } catch (e) {
        alertDialog(title: 'Share Error', content: e.toString());
        zprint("=== ERROR: ${e.toString()}");
      }
    } else {
      final location = await getSaveLocation(
        suggestedName: password != null && password.isNotEmpty ? 'paranoid-export.xzip' : 'paranoid-export.zip',
        acceptedTypeGroups: [
          XTypeGroup(
            label: 'ZIP files',
            extensions: password != null && password.isNotEmpty
                ? [
                    'xzip'
                  ]
                : [
                    'zip'
                  ],
          ),
        ],
      );

      if (location == null) {
        await zip.delete();
        await deleteBackup();
        return;
      }

      // copy the file to the selected path
      await zip.copy(location.path);
      await zip.delete();
      await deleteBackup();
    }
  }

  Future<void> backupImport(String? password) async {
    final directory = appStore.appDirectory.value;

    final XFile? result = await openFile(
      acceptedTypeGroups: [
        XTypeGroup(
          label: 'ZIP files',
          extensions: [
            'zip',
            'xzip'
          ],
        ),
      ],
    );

    if (result == null) return;

    try {
      File file = File(result.path);
      if (file.path.endsWith('.xzip')) {
        if (password == null || password.isEmpty) {
          alertDialog(title: 'Error', content: 'Password required for encrypted backup');
          return;
        }
        // Handle encrypted zip file
        file = await _decryptZipFile(file, password);
      } else {
        // For .zip files, just copy to temp location
        File zipFile = File('${directory.path}/Paranoid/vault.zip');
        await file.copy(zipFile.path);
        file = zipFile;
      }

      final decoder = ZipDecoder();
      final zip = decoder.decodeBytes(file.readAsBytesSync());

      // get the templates.json file and save it in a variable as a string
      final templateFile = zip.firstWhere((file) => file.name == 'templates.json');
      String templateJSON = utf8.decode(templateFile.content);
      _templateManager.fromJSONAppend(templateJSON, false);

      // get the vault.json file and save it in a variable as a string
      final vaultFile = zip.firstWhere((file) => file.name == 'vault.json');
      String vaultJSON = utf8.decode(vaultFile.content);
      entriesFromJSON(vaultJSON);

      // save the vault
      saveVault(force: true);

      // delete the zip file
      await file.delete();
      deleteBackup();

      alertDialog(title: 'Success', content: 'Backup imported successfully');
    } catch (e) {
      alertDialog(title: 'Error', content: 'Invalid backup file or wrong password');
      deleteBackup();
    }
  }

  // Internal method to decrypt a zip file with triple decryption
  Future<File> _decryptZipFile(File encryptedFile, String password) async {
    final directory = appStore.appDirectory.value;
    File encZipFile = File('${directory.path}/Paranoid/vault.enc.xzip');
    await encryptedFile.copy(encZipFile.path);

    // Decrypt the zip file with the provided password using triple decryption
    final encryptedBytes = await encZipFile.readAsBytes();
    final decryptedBytes = decBytes3(encryptedBytes, password);

    final decryptedZipFile = File('${directory.path}/Paranoid/vault.zip');
    await decryptedZipFile.writeAsBytes(decryptedBytes);
    await encZipFile.delete();
    return decryptedZipFile;
  }

  Future<bool> entriesLoad() async {
    final directory = appStore.appDirectory.value;

    final encFile = File('${directory.path}/Paranoid/vault.enc');

    // check if the file exists
    if (!await encFile.exists()) return false;

    String encJSON = await encFile.readAsString();
    String json = dec3(encJSON, appStore.getPassword());
    entriesFromJSON(json);

    return true;
  }

  void entriesFromJSON(String json) {
    Map<String, dynamic> map = jsonDecode(json);

    // check if map['entries'] exists and is not null or empty
    if (map['entries'] == null || map['entries'].length == 0) {
      map['entries'] = [];
    }

    _entries.clear();

    for (var element in map['entries']) {
      _entries.add(VaultEntry.fromJson(element));
    }
  }

  void loadVault() async {
    if (appStore.getPassword().isNotEmpty) {
      await _templateManager.load();
      await entriesLoad();
      await tombstonesLoad();
      _syncManifest = await SyncManifest.load();
    }
  }

  FormTemplate? getTemplate(String id) {
    return _templateManager.getTemplate(id);
  }

  FormTemplate duplicateTemplate(FormTemplate template) {
    if (_syncGuard()) return template;
    return _templateManager.duplicateTemplate(template);
  }

  void templateRemove(FormTemplate template) {
    if (_syncGuard()) return;
    addTemplateTombstone(template.id);
    return _templateManager.removeTemplate(template);
  }

  void templatesSave(bool force) async {
    await _templateManager.save(force);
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
