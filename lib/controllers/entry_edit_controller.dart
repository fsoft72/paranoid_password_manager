import 'dart:convert';

import 'package:get/get.dart';
import 'package:flutter/material.dart';
import '../models/vault_entry.dart';
import '../icons.dart';

/// State of the entry editor: a working copy of the entry and the field
/// operations of the form. Nothing reaches the vault until the screen saves.
class EntryEditController extends GetxController {
  /// Working copy edited by the form.
  final VaultEntry vaultEntry;

  /// Text typed in the tag input and not confirmed yet.
  String pendingTag = '';

  /// JSON of the working copy as last marked clean, to detect unsaved changes.
  late String _clean;

  /// Creates the controller for [vaultEntry] (already a working copy).
  EntryEditController({required this.vaultEntry}) {
    markClean();
  }

  String _snapshot() => jsonEncode(vaultEntry.toJson());

  /// True when the working copy differs from the state last marked clean.
  bool get isDirty => _snapshot() != _clean;

  /// Takes the current working copy as the unchanged state.
  void markClean() {
    _clean = _snapshot();
  }

  /// Icons offered by the icon dialog.
  Map<String, IconInfo> get iconMap => AppIcons.iconMap;

  /// Sets the entry icon and color.
  void setIcon(String? iconName, [String? colorHex]) {
    vaultEntry.setIcon(iconName, colorHex);
    update();
  }

  /// The entry icon color, null when none.
  Color? get currentIconColor {
    if (vaultEntry.iconColor == null) return null;

    final colorStr = vaultEntry.iconColor!.replaceFirst('#', '');
    return Color(int.parse(colorStr, radix: 16) | 0xFF000000);
  }

  /// Appends a field; returns the validation error, or null on success.
  String? addField(String label, String type) {
    try {
      vaultEntry.addField(label, type);
    } on ArgumentError catch (e) {
      return '${e.message}';
    }
    update();
    return null;
  }

  /// Renames the field [key]; returns the validation error, or null on success.
  String? renameField(String key, String label) {
    try {
      vaultEntry.renameField(key, label);
    } on ArgumentError catch (e) {
      return '${e.message}';
    }
    update();
    return null;
  }

  /// Changes the type of the field [key] (switching to password makes it sensitive).
  void setFieldType(String key, String type) {
    vaultEntry.setFieldType(key, type);
    update();
  }

  /// Sets the sensitive flag of the field [key].
  void setSensitive(String key, bool value) {
    final f = vaultEntry.fields[key];
    if (f == null) return;
    f.sensitive = value;
    update();
  }

  /// Sets the required flag of the field [key].
  void setRequired(String key, bool value) {
    final f = vaultEntry.fields[key];
    if (f == null) return;
    f.required = value;
    update();
  }

  /// Sets the value of the field [key] (no rebuild: the input already shows it).
  void setValue(String key, String value) {
    final f = vaultEntry.fields[key];
    if (f == null) return;
    f.value = value;
  }

  /// Sets the value of the field [key] and rebuilds (file fields).
  void setValueAndRefresh(String key, String value) {
    setValue(key, value);
    update();
  }

  /// Removes the field [key] and its value.
  void removeField(String key) {
    vaultEntry.removeField(key);
    update();
  }

  /// Moves the field at [oldIndex] to [newIndex] (indexes already adjusted for the removal).
  void moveField(int oldIndex, int newIndex) {
    final keys = vaultEntry.fields.keys.toList();
    if (oldIndex < 0 || oldIndex >= keys.length) return;
    vaultEntry.moveField(keys[oldIndex], newIndex);
    update();
  }

  /// Adds [tag] to the entry (normalized; empty or duplicate tags are ignored).
  void addTag(String tag) {
    vaultEntry.addTag(tag);
    update();
  }

  /// Removes [tag] from the entry.
  void removeTag(String tag) {
    vaultEntry.tags.remove(tag);
    update();
  }

  /// Adds the tag typed but not confirmed, so it is not lost on Save.
  void commitPendingTag() {
    vaultEntry.addTag(pendingTag);
    pendingTag = '';
  }

  /// Labels of the required fields still empty; saving is blocked while not empty.
  List<String> missingRequired() => vaultEntry.missingRequired();
}
