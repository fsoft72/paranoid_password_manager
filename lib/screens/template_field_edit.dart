// ignore_for_file: must_be_immutable

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:paranoid_password_manager/components/gradient_background.dart';
import 'package:paranoid_password_manager/components/text_edit.dart';
import 'package:paranoid_password_manager/config/app_colors.dart';

import '../config/template_field_types.dart';
import '../models/entry_field.dart';

/// Edits one template field (label, type, sensitive, required).
///
/// Pops with the edited [TemplateField], or with nothing when cancelled.
class TemplateFieldEditScreen extends StatelessWidget {
  RxString label = "".obs;
  RxString type = FIELD_TYPE_TEXT.obs;
  RxBool sensitive = false.obs;
  RxBool required = false.obs;
  RxnString error = RxnString();

  /// Unknown properties of the edited field, kept on save.
  Map<String, dynamic> _extra = {};

  /// Creates the editor for [field] (null for a new field).
  TemplateFieldEditScreen({super.key, required TemplateField? field}) {
    label.value = field?.label ?? "";
    type.value = field?.type ?? FIELD_TYPE_TEXT;
    sensitive.value = field?.sensitive ?? false;
    required.value = field?.required ?? false;
    _extra = Map<String, dynamic>.from(field?.extra ?? {});
  }

  /// Validates the label and pops with the edited field.
  void _save() {
    final err = validateLabel(label.value);
    error.value = err;
    if (err != null) return;
    Get.back(
      result: TemplateField(
        label: label.value.trim(),
        type: type.value,
        sensitive: sensitive.value,
        required: required.value,
        extra: _extra,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final known = templateFieldTypes.any((t) => t['type'] == type.value);

    return Scaffold(
      backgroundColor: AppColors.DEEP_DARK,
      appBar: AppBar(
        backgroundColor: AppColors.NAVY_DARK,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        title: const Text('Edit Field'),
        actions: [
          IconButton(
            icon: const Icon(Icons.check_rounded),
            onPressed: _save,
          ),
        ],
      ),
      body: GradientBackground(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            children: [
              TextEdit(value: label.value, placeholder: 'Label', onChanged: (value) => label.value = value),
              Obx(() => error.value == null
                  ? const SizedBox()
                  : Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(error.value!, style: const TextStyle(color: AppColors.ERROR, fontSize: 13)),
                    )),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.FIELD_ROW_BG,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: colorScheme.primary.withAlpha(20), width: 0.5),
                ),
                child: Row(
                  children: [
                    Text("Type: ", style: TextStyle(color: Colors.grey[500])),
                    const Spacer(),
                    Obx(
                      () => DropdownButton<String>(
                        value: type.value,
                        onChanged: (value) {
                          if (value == null) return;
                          type.value = value;
                          if (value == FIELD_TYPE_PASSWORD) sensitive.value = true;
                        },
                        dropdownColor: AppColors.FIELD_ROW_BG,
                        underline: const SizedBox(),
                        items: [
                          for (final t in templateFieldTypes)
                            DropdownMenuItem<String>(value: t['type'], child: Text(t['name']!)),
                          if (!known) DropdownMenuItem<String>(value: type.value, child: Text(type.value)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Obx(() => type.value != FIELD_TYPE_SECTION
                  ? Container(
                      decoration: BoxDecoration(
                        color: AppColors.FIELD_ROW_BG,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: colorScheme.primary.withAlpha(20), width: 0.5),
                      ),
                      child: Column(
                        children: [
                          CheckboxListTile(
                            title: const Text('Sensitive'),
                            value: sensitive.value,
                            onChanged: (value) => sensitive.value = value!,
                            activeColor: colorScheme.primary,
                          ),
                          Divider(height: 0.5, color: colorScheme.primary.withAlpha(20)),
                          CheckboxListTile(
                            title: const Text('Required'),
                            value: required.value,
                            onChanged: (value) => required.value = value!,
                            activeColor: colorScheme.primary,
                          ),
                        ],
                      ),
                    )
                  : const SizedBox()),
            ],
          ),
        ),
      ),
    );
  }
}
