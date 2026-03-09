import 'package:flutter/material.dart';

import '../widgets/bottom_nav_bar.dart';
import 'emotion_checkin_screen.dart';
import 'home_screen.dart';
import 'insights_screen.dart';
import 'profile_screen.dart';
import 'wellness_screen.dart';

class MainShellScreen extends StatefulWidget {
  const MainShellScreen({super.key});

  @override
  State<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends State<MainShellScreen> {
  int _currentIndex = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: const [
          HomeScreen(showNavBar: false),
          InsightsScreen(showNavBar: false),
          WellnessScreen(showNavBar: false),
          ProfileScreen(showNavBar: false),
        ],
      ),
      bottomNavigationBar: BottomNavBar(
        currentIndex: _currentIndex,
        onItemSelected: (i) => setState(() => _currentIndex = i),
        onFabTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => const EmotionCheckInScreen(),
            ),
          );
        },
      ),
    );
  }
}
