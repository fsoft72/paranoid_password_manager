import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:paranoid_password_manager/screens/create_master_password.dart';
import 'package:paranoid_password_manager/screens/home.dart';
import 'package:paranoid_password_manager/screens/template_edit.dart';
import 'package:paranoid_password_manager/screens/template_field_edit.dart';
import 'models/field_description.dart';
import 'models/vault.dart';
import 'config/store.dart';
import 'screens/master_password_screen.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  // This widget is the root of your application.
  @override
  Widget build(BuildContext context) {
    Vault vault = appStore.getVault();
    appStore.createTemplates();

/*
    FieldDescription field = FieldDescription.fromJson({
      "id": "test",
      "name": "Test Field",
      "type": "integer",
      "sensitive": false,
      "required": false,
      "url": true,
    });
*/

    return FutureBuilder(
      future: appStore.init(),
      builder: (BuildContext context, AsyncSnapshot snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const CircularProgressIndicator(); // Show a loading spinner while waiting
        } else if (snapshot.hasError) {
          return Text('Error: ${snapshot.error}'); // Show error if something went wrong
        } else {
          vault.vaultExists();

          return GetMaterialApp(
            title: 'Paranoid Password Manager',
            theme: ThemeData.dark(
              useMaterial3: true,
            ),
            // home: appStore.vaultExists.value ? const MasterPasswordScreen() : const CreateMasterPassword(),
            home: const HomeScreen(),
            // home: TemplateEditScreen(template: appStore.getVault().templates[0]),
            debugShowCheckedModeBanner: false,
          );
        }
      },
    );
  }
}
