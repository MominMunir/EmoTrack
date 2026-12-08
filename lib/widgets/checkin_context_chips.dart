import 'package:flutter/material.dart';

import '../services/checkin_context.dart';

class CheckinContextChips extends StatelessWidget {
  const CheckinContextChips({
    super.key,
    required this.selected,
    this.onChanged,
  });

  final Set<CheckinContext> selected;
  final void Function(CheckinContext)? onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text('What was going on? (optional)'),
      const Text(
        'Saved check-ins can include categories matched from your words.',
      ),
      Wrap(
        spacing: 6,
        children: [
          for (final category in CheckinContext.values)
            FilterChip(
              label: Text(category.label),
              selected: selected.contains(category),
              onSelected: onChanged == null
                  ? null
                  : (_) => onChanged!(category),
            ),
        ],
      ),
    ],
  );
}
