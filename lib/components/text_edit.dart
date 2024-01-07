import 'package:flutter/material.dart';
import 'package:get/get.dart';

class TextEditController extends GetxController {
  RxString text;
  late TextEditingController textEditingController;

  TextEditController(String initialValue) : text = initialValue.obs;

  @override
  void onInit() {
    super.onInit();
    textEditingController = TextEditingController(text: text.value);
    textEditingController.addListener(() {
      text.value = textEditingController.text;
    });
  }

  @override
  void onClose() {
    textEditingController.dispose();
    super.onClose();
  }
}

class TextEdit extends StatelessWidget {
  final TextEditController controller;

  TextEdit({Key? key, required String value})
      : controller = Get.put(TextEditController(value)),
        super(key: key);

  @override
  Widget build(BuildContext context) {
    return Obx(
      () => TextField(
        controller: controller.textEditingController,
        style: const TextStyle(
          fontSize: 14,
        ),
      ),
    );
  }
}
