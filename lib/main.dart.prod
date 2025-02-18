import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:liwe3/utils/debug.dart';
import 'screens/create_master_password.dart';
import 'models/vault.dart';
import 'config/store.dart';
import 'screens/master_password_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  runApp(MyApp());
}

class MyApp extends StatelessWidget with WidgetsBindingObserver {
  MyApp({super.key}) {
    WidgetsBinding.instance.addObserver(this);
  }

/*
  @override
  void dispose() {
    WidgetsBinding.instance?.removeObserver(this);
    super.dispose();
  }
	*/

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    zprint('=== STATE: $state');
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      appStore.stopTimer();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.inactive) {
      appStore.startTimer();
    }
  }

  // This widget is the root of your application.
  @override
  Widget build(BuildContext context) {
    Vault vault = appStore.getVault();
    appStore.createTemplates();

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
            home: appStore.vaultExists.value ? const MasterPasswordScreen() : const CreateMasterPassword(),
            // home: TemplateEditScreen(template: appStore.getVault().templates[0]),
            debugShowCheckedModeBanner: false,
          );
        }
      },
    );
  }
}
