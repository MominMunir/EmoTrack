import 'package:flutter/material.dart';

import '../theme/colors.dart';

enum TrendDirection { up, down, neutral }

class TrendBadge extends StatelessWidget {
  const TrendBadge({
    super.key,
    required this.label,
    required this.direction,
  });

  final String label;
  final TrendDirection direction;

  @override
  Widget build(BuildContext context) {
    Color color;
    IconData icon;

    switch (direction) {
      case TrendDirection.up:
        color = kAccent3;
        icon = Icons.arrow_upward_rounded;
      case TrendDirection.down:
        color = kDanger;
        icon = Icons.arrow_downward_rounded;
      case TrendDirection.neutral:
        color = kAccent;
        icon = Icons.remove_rounded;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(50),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ).copyWith(color: color),
          ),
        ],
      ),
    );
  }
}

