import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:get/get.dart';
import 'package:liwe3/utils/debug.dart';
import 'components/sync_activity_indicator.dart';
import 'config/app_colors.dart';
import 'screens/create_master_password.dart';
import 'config/store.dart';
import 'screens/loading_screen.dart';
import 'screens/master_password_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await dotenv.load(fileName: '.env');
  // ISSUE-17: FLAG_SECURE (Android) and app-switcher blur (iOS) are applied
  // from appStore.init() based on the user-controlled "Allow screenshots"
  // setting (default: OFF).
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  /// App initialization future, created once so rebuilds don't restart it.
  late final Future<bool> _initFuture;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    // Seed the default templates once (in-memory only, no I/O) and start app
    // init exactly once. These are side effects that must not re-run on every
    // build; refresh the vault-exists flag after init sets the app directory.
    appStore.createTemplates();
    _initFuture = appStore.init().then((ok) {
      appStore.getVault().vaultExists();
      return ok;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    zprint('=== STATE: $state');
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      appStore.stopTimer();
      // Trigger immediate sync check on app resume
      appStore.syncScheduler.onAppResumed();
    } else if (state == AppLifecycleState.detached) {
      // App is being terminated — wipe key material immediately (ISSUE-10).
      appStore.stopTimer();
      appStore.lockSession();
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      // App moved to background: pause sync (not stop, or it would stay off
      // after resuming) + start the inactivity timer.
      appStore.syncScheduler.pause();
      appStore.startTimer();
    }
  }

  // This widget is the root of your application.
  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _initFuture,
      builder: (BuildContext context, AsyncSnapshot snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const MaterialApp(
            home: Scaffold(
              body: Center(
                child: CircularProgressIndicator(
                  color: AppColors.PRIMARY,
                ),
              ),
            ),
          );
        } else if (snapshot.hasError) {
          return MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              backgroundColor: AppColors.SURFACE,
              body: SafeArea(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'Failed to start: ${snapshot.error}',
                      style: const TextStyle(color: Colors.white, fontSize: 16),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
            ),
          );
        } else {
          return GetMaterialApp(
            title: 'Paranoid Password Manager',
            theme: ThemeData(
              useMaterial3: true,
              colorScheme: const ColorScheme.dark(
                primary: AppColors.PRIMARY,
                secondary: AppColors.SECONDARY,
                tertiary: AppColors.TERTIARY,
                surface: AppColors.SURFACE,
                error: AppColors.ERROR,
                onPrimary: Colors.white,
                onSecondary: Colors.black,
                onSurface: Colors.white,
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
                fillColor: AppColors.INPUT_FILL_LEGACY,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: const BorderSide(color: AppColors.FOCUS_BORDER_LEGACY, width: 2),
                ),
              ),
              cardTheme: CardThemeData(
                elevation: 4,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              appBarTheme: const AppBarTheme(
                elevation: 0,
                centerTitle: true,
                backgroundColor: AppColors.SURFACE,
              ),
            ),
            // Route straight past the MasterPasswordScreen when fast unlock
            // already restored the derived key during appStore.init(),
            // turning cold launches into a silent open.
            home: !appStore.vaultExists.value
                ? const CreateMasterPassword()
                : (appStore.derivedKeyBytes != null
                    ? const LoadingScreen()
                    : const MasterPasswordScreen()),
            debugShowCheckedModeBanner: false,
            // Mount the sync-activity indicator once, above every route, so the
            // "syncing" pill shows on all screens. IgnorePointer guarantees it
            // never intercepts touches; SafeArea keeps it clear of the notch.
            builder: (context, child) {
              return Stack(
                children: [
                  child ?? const SizedBox.shrink(),
                  const Positioned(
                    top: 0,
                    right: 0,
                    child: SafeArea(
                      child: IgnorePointer(
                        child: Padding(
                          padding: EdgeInsets.all(8),
                          child: SyncActivityIndicator(),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        }
      },
    );
  }
}
