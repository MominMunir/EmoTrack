import 'package:flutter/material.dart';

import '../theme/colors.dart';

class MoodPickItem extends StatelessWidget {
  const MoodPickItem({
    super.key,
    required this.emoji,
    required this.label,
    this.selected = false,
  });

  final String emoji;
  final String label;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final borderColor = selected ? kAccent : kBorder;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            color: kSurface2,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: borderColor,
              width: selected ? 2 : 1.5,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            emoji,
            style: const TextStyle(fontSize: 30),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: selected ? kText : kText2,
          ),
        ),
      ],
    );
  }
}

