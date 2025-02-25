// ignore_for_file: must_be_immutable

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../config/store.dart';

class BiometricEnable extends StatelessWidget {
  final bool silent;

  const BiometricEnable({super.key, required this.silent});

  @override
  Widget build(BuildContext context) {
    if (appStore.supportsBiometric.value == false) {
      if (!silent) {
        return const Text('Biometric authentication is not supported on this device');
      } else {
        return const SizedBox();
      }
    }

    return Row(
      children: [
        Obx(
          () => Switch(
            value: appStore.enableBiometric.value,
            onChanged: (value) {
              appStore.setEnableBiometric(value);
            },
          ),
        ),
        const SizedBox(width: 5.0),
        const Expanded(
          child: Text("Enable biometric authentication"),
        ),
      ],
    );
  }
}
