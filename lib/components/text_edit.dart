import 'package:flutter/material.dart';
import 'package:get/get.dart';

class TextEdit extends StatelessWidget {
  final RxString text = ''.obs;
  late final TextEditingController textEditingController;
  late final Function(String)? onChanged;

  TextEdit({
    Key? key,
    required String value,
    this.onChanged,
  }) : super(key: key) {
    text.value = value;
    textEditingController = TextEditingController(text: text.value);
    textEditingController.addListener(() {
      text.value = textEditingController.text;
      if (onChanged != null) {
        onChanged!(text.value);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: textEditingController,
      style: const TextStyle(
        fontSize: 14,
      ),
    );
  }
}
