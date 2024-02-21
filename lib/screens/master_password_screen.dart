// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:paranoid_password_manager/config/version.dart';
import 'package:paranoid_password_manager/screens/loading_screen.dart';
import '../components/text_edit.dart';
import '../config/store.dart';

class MasterPasswordScreen extends StatelessWidget {
  const MasterPasswordScreen({super.key});

  Widget _biometricButton() {
    if (appStore.supportsBiometric.value == false ||
        appStore.enableBiometric.value == false ||
        appStore.isMasterPasswordSaved() == false) {
      return const SizedBox();
    }

    return Column(children: [
      const SizedBox(height: 50),
      ElevatedButton(
        style: ButtonStyle(
          backgroundColor: MaterialStateProperty.all<Color>(Colors.grey),
        ),
        child: const Icon(Icons.fingerprint, size: 60.0, color: Colors.white),
        onPressed: () async {
          appStore.auth
              .authenticate(
            localizedReason: 'Please authenticate to unlock your vault',
          )
              .then((value) {
            if (value) {
              appStore.getMasterPassword();
              Get.off(() => const LoadingScreen());
            }
          });
        },
      )
    ]);
  }

  void login(String pwd) {
    appStore.setPassword(pwd);
    Get.off(() => const LoadingScreen());
  }

  @override
  Widget build(BuildContext context) {
    RxString password = "".obs;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Paranoid Password Manager'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(30.0),
        child: Center(
          child: SingleChildScrollView(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text(
                  'Enter your master password',
                  style: TextStyle(fontSize: 24),
                ),
                const SizedBox(height: 50),
                RawKeyboardListener(
                  focusNode: FocusNode(),
                  onKey: (RawKeyEvent event) {
                    if (event is RawKeyDownEvent && event.logicalKey == LogicalKeyboardKey.enter) {
                      login(password.value);
                    }
                  },
                  child: TextEdit(
                    value: "",
                    obscureText: true,
                    onChanged: (value) {
                      password.value = value;
                    },
                  ),
                ),
                const SizedBox(height: 50),
                ElevatedButton(
                  child: const Text('Submit'),
                  onPressed: () {
                    // Handle password submission
                    login(password.value);
                  },
                ),
                _biometricButton(),
                const SizedBox(height: 50),
                const Text(
                  APP_VERSION,
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
