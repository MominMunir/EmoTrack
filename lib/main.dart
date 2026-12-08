import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screens/account_gate.dart';
import 'services/account_service.dart';
import 'screens/splash_screen.dart';
import 'theme/colors.dart';
import 'theme/text_styles.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AccountService.instance.initialize();
  runApp(const EmoTrackApp());
}

class EmoTrackApp extends StatefulWidget {
  const EmoTrackApp({super.key});

  @override
  State<EmoTrackApp> createState() => _EmoTrackAppState();
}

class _EmoTrackAppState extends State<EmoTrackApp> {
  late final Future<bool> _isFirstLaunchFuture = _checkFirstLaunch();

  Future<bool> _checkFirstLaunch() async {
    final prefs = await SharedPreferences.getInstance();
    final hasSeenSplash = prefs.getBool('has_seen_splash') ?? false;
    if (!hasSeenSplash) {
      await prefs.setBool('has_seen_splash', true);
    }
    return !hasSeenSplash;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _isFirstLaunchFuture,
      builder: (context, snapshot) {
        final isFirstLaunch = snapshot.data ?? true;

        return MaterialApp(
          title: 'EmoTrack',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.dark,
            scaffoldBackgroundColor: kBg,
            colorScheme: ColorScheme.fromSeed(
              seedColor: kAccent,
              brightness: Brightness.dark,
              primary: kAccent,
              secondary: kAccent2,
              surface: kBg,
            ),
            textTheme: buildAppTextTheme(),
            appBarTheme: const AppBarTheme(
              backgroundColor: kBg,
              elevation: 0,
            ),
          ),
          home: !snapshot.hasData
              ? const SizedBox.shrink()
              : isFirstLaunch
                  ? const SplashScreen()
                  : const AccountGate(),
        );
      },
    );
  }
}
