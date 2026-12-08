import 'package:flutter/material.dart';
import '../services/video_checkin_service.dart';

class FaceCropPreviewPanel extends StatelessWidget {
  const FaceCropPreviewPanel({super.key, required this.previews});
  final List<FaceCropPreview> previews;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Actual facial crops',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const Text(
        'Sampled after recording. These are the padded crops used for facial analysis, before model resize/normalization-not live camera images.',
      ),
      if (previews.isEmpty)
        const Text(
          'No crop available yet. Crops appear during visual analysis after you stop; no usable detected face may leave this empty.',
        ),
      for (final preview in previews) ...[
        const SizedBox(height: 8),
        Image.memory(
          preview.bytes,
          height: 180,
          width: 180,
          fit: BoxFit.contain,
          gaplessPlayback: false,
          errorBuilder: (_, _, _) =>
              const Text('Crop preview could not be displayed.'),
        ),
        Text(
          '${(preview.timeMs / 1000).toStringAsFixed(1)}s · ${preview.status.replaceAll('_', ' ')}',
        ),
        if (preview.scores.isNotEmpty)
          Text(() {
            final ranked = preview.scores.entries.toList()
              ..sort((a, b) => b.value.compareTo(a.value));
            return ranked
                .take(3)
                .map((e) => '${e.key}: ${(e.value * 100).toStringAsFixed(1)}%')
                .join(' · ');
          }()),
      ],
      const Text(
        'Up to three examples: first, latest accepted, latest rejected. Images stay in memory for this screen and are not saved in reports or uploaded.',
      ),
    ],
  );
}
