// ignore_for_file: must_be_immutable

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:paranoid_password_manager/components/text_edit.dart';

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
    // required.value = field?.required ?? false;
    url.value = field?.url ?? false;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Edit Field'),
        actions: [
          IconButton(
            icon: const Icon(Icons.check),
            onPressed: () {
              FieldDescription field = FieldDescription.fromJson({
                "id": id.value,
                "name": name.value,
                "type": type.value,
                "sensitive": sensitive.value,
                "required": required.value,
                "url": url.value,
              });
              // Go back to the previous screen and pass the refresh flag to true
              Get.back(result: field);
            },
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(15.0),
        child: Column(
          children: [
            TextEdit(
                value: name.value, onChanged: (value) => name.value = value),
            const SizedBox(height: 20),
            Row(
              children: [
                const SizedBox(width: 15),
                const Text("Type: "),
                const Spacer(),
                Obx(
                  () => DropdownButton<String>(
                    value: type.value,
                    onChanged: (value) => type.value = value!,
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
            Obx(() => type.value != FIELD_TYPE_SECTION
                ? Column(
                    children: [
                      CheckboxListTile(
                        title: const Text('Sensitive'),
                        value: sensitive.value,
                        onChanged: (value) => sensitive.value = value!,
                      ),
                      CheckboxListTile(
                        title: const Text('Required'),
                        value: required.value,
                        onChanged: (value) => required.value = value!,
                      ),
                      CheckboxListTile(
                        title: const Text('URL'),
                        value: url.value,
                        onChanged: (value) => url.value = value!,
                      ),
                    ],
                  )
                : const SizedBox()),
          ],
        ),
      ),
    );
  }
}
