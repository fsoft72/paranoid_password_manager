import 'package:flutter/material.dart';
import 'package:get/get.dart';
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
    vault.loadVault();

    return GetMaterialApp(
      title: 'Paranoid Password Manager',
      theme: ThemeData.dark(),
      home: const MasterPasswordScreen(),
      debugShowCheckedModeBanner: false,
    );
  }
}
