import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../widgets/back_top_bar.dart';
import '../widgets/primary_button.dart';
import '../widgets/xai_box.dart';

class EyeHeadTrackingScreen extends StatelessWidget {
  const EyeHeadTrackingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: kBg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const BackTopBar(title: 'Eye & Head Tracking'),
              const SizedBox(height: 16),
              _CameraPreview(textTheme: textTheme),
              const SizedBox(height: 24),
              Text(
                'Gaze Direction Map',
                style: textTheme.titleSmall?.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: kText2,
                ),
              ),
              const SizedBox(height: 10),
              const _GazeDirectionGrid(),
              const SizedBox(height: 24),
              Text(
                'Blink & Head Gestures',
                style: textTheme.titleSmall?.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: kText2,
                ),
              ),
              const SizedBox(height: 10),
              const _BlinkHeadGesturesCard(),
              const SizedBox(height: 16),
              const XaiBox(
                title: 'What your eyes suggest',
                body:
                    'Your gaze stays centred with low tilt and a moderate blink rate. This often corresponds to focused but not overstrained attention.',
              ),
              const SizedBox(height: 28),
              const PrimaryButton(
                label: 'Add to Multimodal Analysis',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CameraPreview extends StatelessWidget {
  const _CameraPreview({required this.textTheme});

  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 180,
      decoration: BoxDecoration(
        color: kSurface2,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kBorder),
      ),
      child: Stack(
        children: [
          const Center(
            child: Text(
              '👁',
              style: TextStyle(fontSize: 52),
            ),
          ),
          Positioned(
            top: 12,
            right: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: kSurface3,
                borderRadius: BorderRadius.circular(50),
                border: Border.all(color: kAccent.withValues(alpha: 0.5)),
              ),
              child: Text(
                '👁  Gaze: Centre',
                style: textTheme.bodySmall?.copyWith(
                  fontSize: 11,
                  color: kText,
                ),
              ),
            ),
          ),
          Positioned(
            bottom: 14,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(
                  color: kSurface3,
                  borderRadius: BorderRadius.circular(50),
                  border: Border.all(color: kAccent3.withValues(alpha: 0.5)),
                ),
                child: Text(
                  'Head pose detected · ±3° tilt',
                  style: textTheme.bodySmall?.copyWith(
                    fontSize: 11,
                    color: kText,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GazeDirectionGrid extends StatelessWidget {
  const _GazeDirectionGrid();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    const labels = [
      'Up-Left',
      'Up',
      'Up-Right',
      'Left',
      'Centre',
      'Right',
      'Down-Left',
      'Down',
      'Down-Right',
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: 9,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 1.4,
      ),
      itemBuilder: (context, index) {
        final isCentre = index == 4;
        return Container(
          decoration: BoxDecoration(
            color: isCentre ? kAccent3.withValues(alpha: 0.18) : kSurface2,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isCentre ? kAccent3 : kBorder,
              width: isCentre ? 1.7 : 1.3,
            ),
          ),
          child: Center(
            child: Text(
              labels[index],
              style: textTheme.bodySmall?.copyWith(
                fontSize: 11,
                fontWeight: isCentre ? FontWeight.w600 : FontWeight.w400,
                color: isCentre ? kText : kText2,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        );
      },
    );
  }
}

class _BlinkHeadGesturesCard extends StatelessWidget {
  const _BlinkHeadGesturesCard();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    final rows = [
      ('Blink Rate', '14 / min', kAccent3),
      ('Head Tilt', '±3°', kAccent4),
      ('Nodding', 'Occasional', kAccent),
      ('Head Shake', 'Rare', kDanger),
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kSurface2,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kBorder),
      ),
      child: Column(
        children: rows
            .map(
              (row) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    SizedBox(
                      width: 90,
                      child: Text(
                        row.$1,
                        style: textTheme.bodySmall?.copyWith(
                          fontSize: 12,
                          color: kText2,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: _ValueBadge(
                          label: row.$2,
                          color: row.$3,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
            .toList(),
      ),
    );
  }
}

class _ValueBadge extends StatelessWidget {
  const _ValueBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(50),
        border: Border.all(color: color.withValues(alpha: 0.7)),
      ),
      child: Text(
        label,
        style: textTheme.bodySmall?.copyWith(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

