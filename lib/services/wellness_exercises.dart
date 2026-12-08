import '../models/cbt_models.dart';

enum WellnessExercise {
  breathing(
    'Breathing',
    'Box Breathing',
    'breathing',
    'Follow a steady, comfortable four-count rhythm.',
    4,
    [
      'Sit comfortably and relax your shoulders.',
      'Breathe in, pause, breathe out, and pause for four counts each.',
      'Return to normal breathing if holding your breath feels uncomfortable.',
    ],
  ),
  reframing(
    'Cognitive Reframing',
    'Cognitive Reframing',
    'thought_record',
    'Look for another way to understand a difficult thought.',
    6,
    [
      'Describe the situation and the thought that came up.',
      'Consider evidence for the thought and evidence that points to another explanation.',
      'Write a balanced thought you could try using next time.',
    ],
  ),
  grounding(
    'Grounding',
    '5-4-3-2-1 Grounding',
    'grounding',
    'Reconnect with your surroundings using your senses.',
    5,
    [
      'Notice five things you can see and four things you can feel.',
      'Notice three things you can hear and two things you can smell.',
      'Notice one thing you can taste or recall a taste you enjoy.',
    ],
  ),
  gratitude(
    'Gratitude Journal',
    'Gratitude Journal',
    'journaling',
    'Make time to notice something you appreciated today.',
    3,
    [
      'Recall one small thing you appreciated today.',
      'Write what made that moment matter to you.',
      'Pick one way to make space for a similar moment tomorrow.',
    ],
  ),
  bodyScan(
    'Body Scan',
    'Body Scan',
    'body_scan',
    'Notice physical tension at a pace that feels comfortable.',
    7,
    [
      'Sit or lie down and notice where your body touches the surface beneath you.',
      'Move your attention slowly from your feet toward your head. Pause where you feel tension.',
      'Take a normal breath and notice how you feel before returning to your activity.',
    ],
  );

  const WellnessExercise(
    this.label,
    this.title,
    this.type,
    this.description,
    this.minutes,
    this.steps,
  );
  final String label, title, type, description;
  final int minutes;
  final List<String> steps;

  CbtIntervention intervention({String? emotion}) => CbtIntervention(
    id: name,
    title: title,
    shortDescription: description,
    type: type,
    steps: steps,
    estimatedDuration: Duration(minutes: minutes),
    emotionTarget: emotion ?? 'general wellness',
  );

  static WellnessExercise recommendedFor(String? label) => switch (label) {
    'anxiety' || 'fear' || 'numb' => grounding,
    'anger' || 'sadness' || 'loneliness' || 'low' => reframing,
    'happiness' || 'gratitude' || 'love' => gratitude,
    'stress' => bodyScan,
    _ => breathing,
  };
}
