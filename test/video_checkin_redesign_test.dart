import 'package:EmoTrack/emotion_classifier.dart' as text_model;
import 'package:EmoTrack/models/cbt_models.dart';
import 'package:EmoTrack/models/multimodal_models.dart';
import 'package:EmoTrack/services/video_checkin_service.dart';
import 'package:EmoTrack/widgets/video_checkin_parts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _at = DateTime(2026, 12, 10, 9);

FusionResult _fusion({
  String emotion = 'sadness',
  Map<String, double> weights = const {'voice': .5, 'text': .5},
  String status = 'compatible',
  bool disagreement = false,
  Map<String, String> leaders = const {},
}) => FusionResult(
  capturedAt: _at,
  emotion: emotion,
  confidence: emotion == 'unknown' ? 0 : .7,
  scores: emotion == 'unknown' ? const {} : {emotion: .7},
  weights: weights,
  contributions: emotion == 'unknown' ? const {} : weights,
  agreement: emotion == 'unknown' ? 0 : 1,
  explanations: const [],
  excluded: const [],
  disagreement: disagreement,
  decisionStatus: status,
  modalityLeaders: leaders,
);

VideoCheckinResult _result({
  VoiceEmotionResult? voice,
  text_model.EmotionResult? text,
  List<ModalityEvidence> evidence = const [],
  FusionResult? fusion,
  FaceAnalysisDiagnostics? diagnostics,
  bool research = false,
  String? researchLabel,
  int durationMs = 10000,
}) => VideoCheckinResult(
  capturedAt: _at,
  durationMs: durationMs,
  voice: voice,
  text: text,
  evidence: evidence,
  fusion: fusion,
  warnings: const [],
  faceDiagnostics: diagnostics,
  researchFusionRequested: research,
  researchFusionLabel: researchLabel,
);

const _reliableVoice = VoiceEmotionResult(
  emotion: 'sad',
  confidence: .8,
  allScores: {'sad': .8, 'happy': .2},
  transcript: 'I had a long day',
);

const _text = text_model.EmotionResult(
  label: 'sadness',
  confidence: .7,
  allScores: {'sadness': .7, 'joy': .3},
);

ModalityEvidence _face(String label) => ModalityEvidence(
  modality: 'face',
  scores: {label: .8, 'sad': .2},
  confidence: .8,
  capturedAt: _at,
);

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  double width = 400,
  double textScale = 1,
  bool reduceMotion = false,
}) async {
  tester.view.physicalSize = Size(width, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(),
      home: MediaQuery(
        data: MediaQueryData(
          size: Size(width, 2400),
          textScaler: TextScaler.linear(textScale),
          disableAnimations: reduceMotion,
        ),
        child: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  group('analysis stages come from existing progress messages', () {
    test('preparing marks only the first stage active', () {
      final stages = analysisStages('Preparing audio and video frames…');
      expect(stages.map((s) => s.state), [
        StageState.active,
        StageState.waiting,
        StageState.waiting,
        StageState.waiting,
      ]);
    });

    test('parallel branches report detail and face percentage', () {
      final stages = analysisStages(
        'Analysing the full transcript…\nFace and behavior · 40%',
      );
      expect(stages[0].state, StageState.done);
      expect(stages[1].state, StageState.active);
      expect(stages[1].detail, 'Analysing the full transcript');
      expect(stages[2].state, StageState.active);
      expect(stages[2].fraction, closeTo(.4, 1e-9));
      expect(stages[3].state, StageState.waiting);
    });

    test('finished branches and combining are shown as done', () {
      final branch = analysisStages(
        'Voice and words processing finished\nstarting',
      );
      expect(branch[1].state, StageState.done);
      expect(branch[2].state, StageState.waiting);
      final combining = analysisStages('Combining the available results…');
      expect(combining.take(3).every((s) => s.state == StageState.done), true);
      expect(combining.last.state, StageState.active);
    });
  });

  group('modality status reflects actual result fields', () {
    test('used channels follow the fusion weights', () {
      final statuses = ModalityStatus.fromResult(
        _result(
          voice: _reliableVoice,
          text: _text,
          fusion: _fusion(),
          evidence: [_face('neutral')],
        ),
      );
      expect(statuses.map((s) => s.state), [
        ModalityState.used,
        ModalityState.used,
        ModalityState.notUsed,
      ]);
      // Neutral stays neutral; it is never relabelled as calm.
      expect(statuses[2].label, 'neutral');
    });

    test('low-quality and missing channels get no invented label', () {
      final diagnostics = FaceAnalysisDiagnostics()
        ..attempted = 6
        ..accepted = 1;
      final statuses = ModalityStatus.fromResult(
        _result(
          voice: const VoiceEmotionResult(
            emotion: 'happy',
            confidence: .4,
            allScores: {'happy': .4},
            status: 'low_quality',
          ),
          diagnostics: diagnostics,
        ),
      );
      expect(statuses[0].state, ModalityState.unavailable);
      expect(statuses[1].state, ModalityState.lowQuality);
      expect(statuses[2].state, ModalityState.lowQuality);
      expect(statuses[2].detail, contains('1 of 6 face checks passed'));
      expect(statuses.every((s) => s.label == null), true);
    });

    test('transcript without a text result is reported, not guessed', () {
      final statuses = ModalityStatus.fromResult(
        _result(voice: _reliableVoice),
      );
      expect(statuses[0].state, ModalityState.unavailable);
      expect(statuses[0].detail, contains('text model could not run'));
    });
  });

  group('combined result card', () {
    testWidgets('keeps unknown outcomes and names unused channels', (
      tester,
    ) async {
      await _pump(
        tester,
        CombinedResultCard(
          result: _result(
            voice: _reliableVoice,
            text: _text,
            fusion: _fusion(
              emotion: 'unknown',
              status: 'limited_label_support',
              disagreement: true,
              leaders: const {'text': 'anxiety', 'voice': 'sad'},
            ),
          ),
        ),
      );
      expect(find.text('COMBINED RESULT'), findsOneWidget);
      expect(find.text('No clear combined result'), findsOneWidget);
      expect(
        find.textContaining('Not in the combined check: Face.'),
        findsOneWidget,
      );
      expect(find.textContaining('Combined estimate'), findsNothing);
    });

    testWidgets('no fusion shows not enough evidence', (tester) async {
      await _pump(tester, CombinedResultCard(result: _result()));
      expect(find.text('Not enough evidence'), findsOneWidget);
      expect(
        find.textContaining('Not in the combined check: Text, Voice, Face.'),
        findsOneWidget,
      );
    });

    testWidgets('weight bar has a text and screen reader equivalent', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, const WeightBar(weights: {'voice': .6, 'text': .4}));
      expect(find.text('Voice 60%'), findsOneWidget);
      expect(find.text('Text 40%'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('Voice 60%, Text 40%.*not accuracy')),
        findsOneWidget,
      );
      handle.dispose();
    });
  });

  group('research comparison card', () {
    testWidgets('unavailable comparison shows requirements, no score', (
      tester,
    ) async {
      await _pump(
        tester,
        ResearchFusionCard(
          result: _result(
            voice: _reliableVoice,
            text: _text,
            research: true,
            durationMs: 20000,
          ),
        ),
      );
      expect(
        find.text('TRAINED FEATURE FUSION RESEARCH COMPARISON'),
        findsOneWidget,
      );
      expect(find.text('Not available for this clip'), findsOneWidget);
      expect(find.textContaining('Research estimate'), findsNothing);
      expect(find.textContaining('20.0 s'), findsOneWidget);
      expect(find.byIcon(Icons.close_rounded), findsNWidgets(2));
    });

    testWidgets('available comparison is labelled as research only', (
      tester,
    ) async {
      await _pump(
        tester,
        ResearchFusionCard(
          result: _result(research: true, researchLabel: 'happiness'),
        ),
      );
      expect(find.text('Research estimate: happiness'), findsOneWidget);
      expect(
        find.textContaining('has not been shown to be more accurate'),
        findsOneWidget,
      );
    });
  });

  testWidgets('recording card respects reduced motion and reports time', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      const RecordingStatusCard(elapsedSeconds: 7, totalSeconds: 20),
      reduceMotion: true,
    );
    expect(find.text('7 / 20 s'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('Recording. 7 of 20 seconds')),
      findsOneWidget,
    );
    expect(tester.hasRunningAnimations, false);
    handle.dispose();
  });

  testWidgets('progress card lists stages with a live summary', (tester) async {
    await _pump(
      tester,
      const AnalysisProgressCard(
        progress: 'Analysing voice and transcribing your recording…\nstarting',
      ),
    );
    expect(find.text('Analysing your check-in'), findsOneWidget);
    expect(find.text('1 / 4'), findsOneWidget);
    expect(find.text('Voice and words'), findsOneWidget);
    expect(find.text('Face and head movement'), findsOneWidget);
  });

  testWidgets('error card offers a retry action', (tester) async {
    var retried = false;
    await _pump(
      tester,
      CheckinErrorCard(
        message: 'Video check-in could not finish.',
        onRetry: () => retried = true,
      ),
    );
    await tester.tap(find.text('Try again'));
    expect(retried, true);
  });

  testWidgets('result cards fit a 320 pixel screen with large text', (
    tester,
  ) async {
    final result = _result(
      voice: _reliableVoice,
      text: _text,
      fusion: _fusion(),
      evidence: [_face('neutral')],
      research: true,
    );
    await _pump(
      tester,
      Column(
        children: [
          const CheckinStepStrip(step: CheckinStep.review),
          CombinedResultCard(result: result),
          for (final status in ModalityStatus.fromResult(result))
            ModalityStatusTile(status: status),
          ResearchFusionCard(result: result),
        ],
      ),
      width: 320,
      textScale: 1.6,
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Text analysis'), findsOneWidget);
    expect(find.text('Voice analysis'), findsOneWidget);
    expect(find.text('Face analysis'), findsOneWidget);
  });
}
