import 'package:flutter/material.dart';

import 'theme/colors.dart';
import 'theme/text_styles.dart';
import 'screens/splash_screen.dart';

void main() {
  runApp(const EmoTrackApp());
}

class EmoTrackApp extends StatelessWidget {
  const EmoTrackApp({super.key});

  @override
  Widget build(BuildContext context) {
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
          background: kBg,
        ),
        textTheme: buildAppTextTheme(),
        appBarTheme: const AppBarTheme(
          backgroundColor: kBg,
          elevation: 0,
        ),
      ),
      home: const SplashScreen(),
    );
  }
}
