import 'package:flutter/material.dart';

import '../theme/colors.dart';

class BackTopBar extends StatelessWidget {
  const BackTopBar({
    super.key,
    required this.title,
    this.onBack,
  });

  final String title;
  /// If set, called when back is pressed instead of default pop.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton(
          onPressed: () {
            if (onBack != null) {
              onBack!();
            } else {
              Navigator.of(context).maybePop();
            }
          },
          icon: const Icon(Icons.arrow_back_rounded, color: kText),
        ),
        const SizedBox(width: 4),
        Text(
          title,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: kText,
          ),
        ),
      ],
    );
  }
}

