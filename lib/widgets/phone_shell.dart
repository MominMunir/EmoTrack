import 'package:flutter/material.dart';

import '../theme/colors.dart';
import 'bottom_nav_bar.dart';

/// Optional phone frame shell for marketing/preview.
class PhoneShell extends StatelessWidget {
  const PhoneShell({
    super.key,
    required this.child,
    this.currentIndex = 0,
    this.onNavTap,
  });

  final Widget child;
  final int currentIndex;
  final ValueChanged<int>? onNavTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 360,
      height: 780,
      decoration: BoxDecoration(
        color: const Color(0xFF0A0B10),
        borderRadius: BorderRadius.circular(44),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.12),
          width: 2,
        ),
        boxShadow: const [
          BoxShadow(
            color: Colors.black54,
            blurRadius: 32,
            offset: Offset(0, 12),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          const PhoneNotch(),
          const PhoneStatusBar(),
          Expanded(child: child),
          if (onNavTap != null)
            BottomNavBar(
              currentIndex: currentIndex,
              onItemSelected: onNavTap!,
              onFabTap: () {},
            ),
        ],
      ),
    );
  }
}

class PhoneNotch extends StatelessWidget {
  const PhoneNotch({super.key});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 36,
      child: Center(
        child: Container(
          width: 110,
          height: 26,
          decoration: const BoxDecoration(
            color: Colors.black,
            borderRadius: BorderRadius.vertical(
              bottom: Radius.circular(18),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: const Color(0xFF1A1A1A),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              const SizedBox(width: 12),
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: const Color(0xFF151515),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: const Color(0xFF222222),
                    width: 1.5,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class PhoneStatusBar extends StatelessWidget {
  const PhoneStatusBar({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      alignment: Alignment.center,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: const [
          Text(
            '9:41',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: kText2,
            ),
          ),
          Row(
            children: [
              Icon(Icons.signal_cellular_4_bar, size: 14, color: kText2),
              SizedBox(width: 4),
              Icon(Icons.wifi, size: 14, color: kText2),
              SizedBox(width: 4),
              Icon(Icons.battery_full, size: 14, color: kText2),
            ],
          ),
        ],
      ),
    );
  }
}

