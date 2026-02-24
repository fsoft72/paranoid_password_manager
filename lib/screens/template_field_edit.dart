// ignore_for_file: must_be_immutable

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:paranoid_password_manager/components/text_edit.dart';
import 'package:paranoid_password_manager/config/app_colors.dart';

import '../models/field_description.dart';
import '../config/template_field_types.dart';

class TemplateFieldEditScreen extends StatelessWidget {
  RxString id = "".obs;
  RxString name = "".obs;
  RxString type = "".obs;
  RxBool sensitive = false.obs;
  RxBool required = false.obs;
  RxBool url = false.obs;

  TemplateFieldEditScreen({super.key, required FieldDescription? field}) {
    id.value = field?.id ?? "";
    name.value = field?.name ?? "";
    type.value = field?.type ?? "text";
    sensitive.value = field?.sensitive ?? false;
    url.value = field?.url ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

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
            onPressed: () {
              FieldDescription field = FieldDescription.fromJson({
                "id": id.value,
                "name": name.value,
                "type": type.value,
                "sensitive": sensitive.value,
                "required": required.value,
                "url": url.value,
              });
              Get.back(result: field);
            },
          ),
        ],
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [AppColors.NAVY_DARK, AppColors.DEEP_DARK],
            stops: [0.0, 0.3],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            children: [
              TextEdit(
                  value: name.value, onChanged: (value) => name.value = value),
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
                        onChanged: (value) => type.value = value!,
                        dropdownColor: AppColors.FIELD_ROW_BG,
                        underline: const SizedBox(),
                        items: templateFieldTypes.map((dynamic typ) {
                          return DropdownMenuItem<String>(
                            value: typ?["type"] ?? 'text',
                            child: Text(typ["name"]),
                          );
                        }).toList(),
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
                          Divider(height: 0.5, color: colorScheme.primary.withAlpha(20)),
                          CheckboxListTile(
                            title: const Text('URL'),
                            value: url.value,
                            onChanged: (value) => url.value = value!,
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
