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

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    zprint('=== STATE: $state');
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      appStore.stopTimer();
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.detached || state == AppLifecycleState.inactive) {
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
          return const MaterialApp(
            home: Scaffold(
              body: Center(
                child: CircularProgressIndicator(
                  color: Color(0xFF6750A4),
                ),
              ),
            ),
          );
        } else if (snapshot.hasError) {
          return Text('Error: ${snapshot.error}');
        } else {
          vault.vaultExists();

          return GetMaterialApp(
            title: 'Paranoid Password Manager',
            theme: ThemeData(
              useMaterial3: true,
              colorScheme: ColorScheme.dark(
                primary: const Color(0xFF6750A4),
                secondary: const Color(0xFF03DAC6),
                tertiary: const Color(0xFFEFB8C8),
                surface: const Color(0xFF1C1B1F),
                background: const Color(0xFF1C1B1F),
                error: const Color(0xFFCF6679),
                onPrimary: Colors.white,
                onSecondary: Colors.black,
                onSurface: Colors.white,
                onBackground: Colors.white,
                onError: Colors.black,
                brightness: Brightness.dark,
              ),
              elevatedButtonTheme: ElevatedButtonThemeData(
                style: ElevatedButton.styleFrom(
                  elevation: 4,
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(28),
                  ),
                ),
              ),
              inputDecorationTheme: InputDecorationTheme(
                filled: true,
                fillColor: const Color(0xFF2F2F2F),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: const BorderSide(color: Color(0xFF6750A4), width: 2),
                ),
              ),
              cardTheme: CardTheme(
                elevation: 4,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              appBarTheme: const AppBarTheme(
                elevation: 0,
                centerTitle: true,
                backgroundColor: Color(0xFF1C1B1F),
              ),
            ),
            home: appStore.vaultExists.value ? const MasterPasswordScreen() : const CreateMasterPassword(),
            debugShowCheckedModeBanner: false,
          );
        }
      },
    );
  }
}
