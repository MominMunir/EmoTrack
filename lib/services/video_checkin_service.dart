import 'dart:convert';
import 'dart:io';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../config/api_config.dart';
import '../emotion_classifier.dart' as text_model;
import '../models/cbt_models.dart';
import '../models/multimodal_models.dart';
import '../models/model_explanation.dart';
import '../vision/face_cropper.dart';
import '../vision/face_quality.dart';
import 'backend_auth_headers.dart';
import 'behavioral_tracking_service.dart';
import 'multimodal_fusion_service.dart';
import 'research_feature_fusion.dart';
import 'vision_emotion_runtime.dart';
import 'text_emotion_runtime.dart';
import 'checkin_context.dart';
import 'crisis_detection_service.dart';
import 'wellness_exercises.dart';

class VideoFrameSample {
  const VideoFrameSample(this.path, this.timeMs, {this.sourceTimeMs});
  final String path;
  final int timeMs;

  /// Actual decoder presentation time; timeMs remains the 100 ms sampling bin.
  final int? sourceTimeMs;
}

class PreparedCheckinVideo {
  const PreparedCheckinVideo({
    required this.directory,
    required this.durationMs,
    required this.frames,
    this.audioPath,
    this.audioWarning,
    this.mediaDiagnostics = const {},
  });
  final String directory;
  final int durationMs;
  final List<VideoFrameSample> frames;
  final String? audioPath, audioWarning;
  final Map<String, dynamic> mediaDiagnostics;

  factory PreparedCheckinVideo.fromMap(Map<Object?, Object?> value) {
    final directory = value['directory'] as String;
    final duration = (value['durationMs'] as num).toInt();
    if (duration < 1000 || duration > 35000) {
      throw StateError('Invalid video duration');
    }
    final frames = (value['frames'] as List).map((raw) {
      final frame = raw as Map;
      return VideoFrameSample(
        frame['path'] as String,
        (frame['timeMs'] as num).toInt(),
        sourceTimeMs: (frame['sourceTimeMs'] as num?)?.toInt(),
      );
    }).toList();
    final audio = value['audioPath'] as String?;
    var last = -1;
    for (final frame in frames) {
      if (!frame.path.startsWith('$directory/') ||
          frame.path.contains('/../') ||
          frame.timeMs <= last ||
          frame.timeMs < 0 ||
          frame.timeMs >= duration ||
          frame.timeMs % 100 != 0 ||
          (frame.sourceTimeMs != null &&
              (frame.sourceTimeMs! < frame.timeMs ||
                  frame.sourceTimeMs! >= frame.timeMs + 100 ||
                  frame.sourceTimeMs! >= duration))) {
        throw StateError('Invalid sampled frame');
      }
      last = frame.timeMs;
    }
    if (frames.length > 350 ||
        (audio != null &&
            (!audio.startsWith('$directory/') || audio.contains('/../')))) {
      throw StateError('Unexpected media extraction result');
    }
    return PreparedCheckinVideo(
      directory: directory,
      durationMs: duration,
      frames: frames,
      audioPath: audio,
      audioWarning: value['audioWarning'] as String?,
      mediaDiagnostics: checkedMediaDiagnostics(value['mediaDiagnostics']),
    );
  }
}

/// Allow only bounded, non-personal native diagnostics into account/JSON data.
Map<String, dynamic> checkedMediaDiagnostics(Object? raw) {
  if (raw is! Map) return const {};
  final result = <String, dynamic>{};
  if (const [
    'sequential_codec_v1',
    'scaled_retriever_v1',
    'retriever_v1',
  ].contains(raw['frameMethod'])) {
    result['frameMethod'] = raw['frameMethod'];
  }
  if (raw['compatibilityFallback'] is bool) {
    result['compatibilityFallback'] = raw['compatibilityFallback'];
  }
  for (final key in ['requestedSamples', 'returnedSamples', 'missingSamples']) {
    final value = raw[key];
    if (value is int && value >= 0 && value <= 350) result[key] = value;
  }
  if (const [
    'presentation_time_in_100ms_bin',
    'requested_nearby_frame',
  ].contains(raw['timestampPolicy'])) {
    result['timestampPolicy'] = raw['timestampPolicy'];
  }
  final timings = raw['timingsMs'];
  if (timings is Map) {
    result['timingsMs'] = {
      for (final key in ['audioExtraction', 'frameExtraction'])
        if (timings[key] is int && timings[key] >= 0 && timings[key] <= 600000)
          key: timings[key],
    };
  }
  return result;
}

typedef PreparedVideoAudio = ({String? path, String? warning, int? elapsedMs});

class VideoMediaSession {
  const VideoMediaSession({
    required this.frames,
    required this.audio,
    required this.cleanup,
  });
  final Future<PreparedCheckinVideo> frames;
  final Future<PreparedVideoAudio> audio;
  final Future<void> Function() cleanup;
}

class VideoMediaAdapter {
  static const channel = MethodChannel('emotrack/video_checkin');
  static bool get supported => !kIsWeb && Platform.isAndroid;

  Future<PreparedCheckinVideo> prepare(String path) async {
    if (!supported) {
      throw UnsupportedError(
        'Unified video check-in currently supports Android.',
      );
    }
    final raw = await channel.invokeMapMethod<Object?, Object?>('prepare', {
      'path': path,
    });
    if (raw == null) throw StateError('Video extraction did not return media.');
    try {
      return PreparedCheckinVideo.fromMap(raw);
    } catch (_) {
      if (raw['directory'] is String) {
        await channel.invokeMethod<void>('cleanup', {
          'directory': raw['directory'],
        });
      }
      rethrow;
    }
  }

  Future<VideoMediaSession> open(String path) async {
    final prepared = await prepare(path);
    return VideoMediaSession(
      frames: Future.value(prepared),
      audio: Future.value((
        path: prepared.audioPath,
        warning: prepared.audioWarning,
        elapsedMs: null,
      )),
      cleanup: () => cleanup(prepared),
    );
  }

  Future<void> cleanup(PreparedCheckinVideo video) =>
      channel.invokeMethod<void>('cleanup', {'directory': video.directory});

  Future<void> discardRecording(String path) async {
    final cache = await getTemporaryDirectory();
    final file = File(path);
    if (!await file.exists()) return;
    final realPath = await file.resolveSymbolicLinks();
    final realCache = await cache.resolveSymbolicLinks();
    if (!realPath.startsWith('$realCache${Platform.pathSeparator}')) {
      throw StateError('Refusing to delete a recording outside the app cache.');
    }
    await file.delete();
  }
}

class AndroidVideoMediaAdapter extends VideoMediaAdapter {
  @override
  Future<VideoMediaSession> open(String path) async {
    if (!VideoMediaAdapter.supported) return super.open(path);
    const channel = VideoMediaAdapter.channel;
    final inputs = <String, Object?>{'path': path};
    final session = await channel.invokeMapMethod<Object?, Object?>(
      'begin',
      inputs,
    );
    final directory = session?['directory'] as String?;
    if (directory == null) {
      throw StateError('Video extraction did not return a directory.');
    }
    Future<void> cleanup() =>
        channel.invokeMethod<void>('cleanup', {'directory': directory});
    final duration = session?['durationMs'];
    if (duration is! int || duration < 1000 || duration > 35000) {
      await cleanup();
      throw StateError('Invalid video duration');
    }
    inputs.addAll({'directory': directory, 'durationMs': duration});
    Future<PreparedVideoAudio> audio() async {
      final raw = await channel.invokeMapMethod<Object?, Object?>(
        'extractAudio',
        inputs,
      );
      final audioPath = raw?['audioPath'] as String?;
      if (audioPath != null && audioPath != '$directory/audio.wav') {
        throw StateError('Unexpected audio extraction result');
      }
      return (
        path: audioPath,
        warning: raw?['audioWarning'] as String?,
        elapsedMs: raw?['audioExtraction'] as int?,
      );
    }

    Future<PreparedCheckinVideo> frames() async {
      final raw = await channel.invokeMapMethod<Object?, Object?>(
        'extractFrames',
        inputs,
      );
      if (raw == null ||
          raw['directory'] != directory ||
          raw['durationMs'] != duration) {
        throw StateError(
          'Video extraction did not return the expected frames.',
        );
      }
      return PreparedCheckinVideo.fromMap(raw);
    }

    return VideoMediaSession(
      frames: frames(),
      audio: audio(),
      cleanup: cleanup,
    );
  }
}

/// Exact padded JPEG used for inference, before resize/normalization/TTA.
/// Bytes are memory-only and deliberately omitted from JSON/account storage.
class FaceCropPreview {
  const FaceCropPreview({
    required this.bytes,
    required this.timeMs,
    required this.status,
    this.scores = const {},
    this.quality = const {},
  });
  final Uint8List bytes;
  final int timeMs;
  final String status;
  final Map<String, double> scores;
  final Map<String, dynamic> quality;
  Map<String, dynamic> toJson() => {
    'timeMs': timeMs,
    'status': status,
    'scores': {
      for (final e in scores.entries) e.key: e.value.isFinite ? e.value : null,
    },
    'quality': _safeDiagnosticJson(quality),
    'imageIncluded': false,
    'inputStage':
        'padded JPEG crop before 260px RGB normalization and flip TTA',
  };
}

dynamic _safeDiagnosticJson(dynamic value) {
  if (value is num && !value.isFinite) return null;
  if (value is Map) {
    return {
      for (final e in value.entries)
        e.key.toString(): _safeDiagnosticJson(e.value),
    };
  }
  if (value is List) return value.map(_safeDiagnosticJson).toList();
  return value;
}

/// Keep failure categories, but never retain arbitrary response bodies/errors.
Map<String, dynamic> checkedAudioExplanation(
  Map<String, dynamic> response,
  VoiceEmotionResult original,
) {
  final raw = response['explanation'];
  final metadata = <String, dynamic>{
    if (response['api_version'] is String)
      'apiVersion': response['api_version'],
    if (response['timings_ms'] is Map)
      'serverTimingsMs': {
        for (final entry in (response['timings_ms'] as Map).entries)
          if (entry.value is num &&
              (entry.value as num).isFinite &&
              (entry.value as num) >= 0)
            entry.key.toString(): entry.value,
      },
  };
  String? failure;
  if (raw is! Map) {
    failure = 'missing_explanation';
  } else if (raw['status'] != 'ready') {
    const known = {
      'not_eligible',
      'unavailable',
      'processing_budget_exceeded',
      'baseline_mismatch',
      'invalid_model_output',
      'server_error',
    };
    failure = known.contains(raw['status'])
        ? raw['status'] as String
        : 'unsupported_server_status';
  } else {
    final parsed = AudioModelExplanation.parse(raw);
    if (parsed == null) {
      failure = 'invalid_explanation_payload';
    } else if (parsed.target != original.emotion) {
      failure = 'target_mismatch';
    } else if ((parsed.baseline - original.confidence).abs() > 1e-5) {
      failure = 'baseline_mismatch';
    } else {
      return {
        'status': 'ready',
        ...parsed.toJson(),
        ...metadata,
        if (raw['inference_work'] is Map)
          'inferenceWork': {
            for (final e in (raw['inference_work'] as Map).entries)
              if ([
                    'model_chunk_evaluations',
                    'reused_chunks',
                  ].contains(e.key) &&
                  e.value is num &&
                  (e.value as num).isFinite &&
                  (e.value as num) >= 0)
                e.key.toString(): e.value,
          },
      };
    }
  }
  return {'status': failure, ...metadata};
}

/// Aggregate diagnostics and at most three local in-memory crop examples.
class FaceAnalysisDiagnostics {
  int attempted = 0, accepted = 0;
  bool modelReady = false;
  String summaryStatus = 'not_evaluated';
  Map<String, double> averagedScores = {};
  String? aggregateRejectionReason;
  void recordAverage(Map<String, double> scores, DateTime at) {
    averagedScores = Map.of(scores);
    if (scores.isEmpty) return;
    final winner = scores.entries.reduce((a, b) => a.value >= b.value ? a : b);
    final summary = FacialEmotionResult(
      emotion: winner.key,
      confidence: winner.value,
      allScores: scores,
      capturedAt: at,
    );
    final reason = reliabilityReason(summary);
    aggregateRejectionReason = reason == 'accepted' ? null : reason;
  }

  final Map<String, int> sampleFailures = {};
  final Map<String, int> rejections = {};
  final Map<String, FaceCropPreview> _previewSlots = {};
  List<FaceCropPreview> get previews =>
      _previewSlots.values.toSet().toList()
        ..sort((a, b) => a.timeMs.compareTo(b.timeMs));
  void addPreview(FaceCropPreview preview) {
    _previewSlots.putIfAbsent('first', () => preview);
    _previewSlots[preview.status == 'accepted' ? 'accepted' : 'rejected'] =
        preview;
  }

  void missing(String reason) =>
      sampleFailures.update(reason, (n) => n + 1, ifAbsent: () => 1);
  void reject(String reason) =>
      rejections.update(reason, (n) => n + 1, ifAbsent: () => 1);
  void rejectQuality(FaceQuality quality) {
    if (quality.faceWidth < 100 || quality.faceHeight < 100) {
      reject('face_too_small');
    }
    if (quality.meanBrightness < 25) reject('too_dark');
    if (quality.meanBrightness > 245) reject('too_bright');
    if ((quality.yaw?.abs() ?? 0) > 40 || (quality.pitch?.abs() ?? 0) > 35) {
      reject('head_angle');
    }
  }

  static String reliabilityReason(FacialEmotionResult result) {
    if (result.isReliable) return 'accepted';
    final values = result.allScores.values.toList()
      ..sort((a, b) => b.compareTo(a));
    if (!result.confidence.isFinite ||
        result.confidence > 1 ||
        values.isEmpty ||
        values.any((v) => !v.isFinite || v < 0 || v > 1) ||
        (values.fold(0.0, (a, b) => a + b) - 1).abs() > .01 ||
        !result.allScores.containsKey(result.emotion) ||
        (result.allScores[result.emotion]! - result.confidence).abs() > .001 ||
        (values.first - result.confidence).abs() > .001) {
      return 'invalid_distribution';
    }
    if (result.confidence < .50) return 'low_confidence';
    return 'small_top_two_margin';
  }

  Map<String, dynamic> toJson() => {
    'attempted': attempted,
    'accepted': accepted,
    'acceptanceFraction': attempted == 0 ? 0.0 : accepted / attempted,
    'modelReady': modelReady,
    'summaryStatus': summaryStatus,
    'averagedScores': _safeDiagnosticJson(averagedScores),
    'aggregateRejectionReason': aggregateRejectionReason,
    'aggregateTopTwoMargin': averagedScores.length < 2
        ? null
        : (() {
            final sorted = averagedScores.values.toList()
              ..sort((a, b) => b.compareTo(a));
            return _safeDiagnosticJson(sorted[0] - sorted[1]);
          })(),
    'sampleFailures': sampleFailures,
    'rejections': rejections,
    'countingNote':
        'Sample failures are 10 Hz observations; attempts are about 1 Hz. A quality-rejected attempt may have multiple reasons.',
    'thresholdVersion': 'provisional_v1_unchanged',
    'cropSamples': previews.map((p) => p.toJson()).toList(),
  };
}

class VideoVisionResult {
  const VideoVisionResult({
    this.evidence,
    this.behavior,
    this.warnings = const [],
    this.diagnostics,
    this.researchFace,
  });
  final ModalityEvidence? evidence;
  final BehavioralSignal? behavior;
  final List<String> warnings;
  final FaceAnalysisDiagnostics? diagnostics;
  final List<double>? researchFace;
}

class VideoCheckinResult {
  const VideoCheckinResult({
    required this.capturedAt,
    required this.durationMs,
    required this.evidence,
    required this.warnings,
    this.voice,
    this.text,
    this.behavior,
    this.fusion,
    this.faceDiagnostics,
    this.inputSource = 'camera_recording',
    this.explanationsRequested = false,
    this.researchFusionRequested = false,
    this.researchFusionLabel,
    this.faceExplanation,
    this.timingsMs = const {},
    this.mediaDiagnostics = const {},
  });
  final DateTime capturedAt;
  final int durationMs;
  final VoiceEmotionResult? voice;
  final text_model.EmotionResult? text;
  final BehavioralSignal? behavior;
  final FusionResult? fusion;
  final List<ModalityEvidence> evidence;
  final List<String> warnings;
  final FaceAnalysisDiagnostics? faceDiagnostics;
  final String inputSource;
  final bool explanationsRequested;
  final bool researchFusionRequested;
  final String? researchFusionLabel;
  final FaceModelExplanation? faceExplanation;
  final Map<String, int> timingsMs;
  final Map<String, dynamic> mediaDiagnostics;
  AudioModelExplanation? get audioExplanation {
    final parsed = AudioModelExplanation.parse(voice?.explanation);
    if (voice?.isReliable != true ||
        parsed == null ||
        parsed.target != voice!.emotion ||
        (parsed.baseline - voice!.confidence).abs() > 1e-5) {
      return null;
    }
    return parsed;
  }

  FusionResult? get supportedSubset =>
      MultimodalFusionService().supportedSubset(
        evidence,
        fusion,
        behavior: behavior,
        textFromVoice: true,
      );

  ({CrisisAssessment assessment, CbtIntervention exercise}) followUp({
    String? reportedMood,
  }) {
    final primary =
        reportedMood ??
        (fusion?.hasEstimate == true ? fusion!.emotion : null) ??
        text?.label ??
        (voice?.isReliable == true ? normalizeEmotion(voice!.emotion) : null);
    final confidence = reportedMood != null
        ? null
        : fusion?.hasEstimate == true
        ? fusion!.confidence
        : text?.confidence ??
              (voice?.isReliable == true ? voice!.confidence : null);
    FacialEmotionResult? face;
    for (final item in evidence) {
      if (item.modality != 'face' || item.scores.isEmpty) continue;
      final leader = item.scores.entries.reduce(
        (a, b) => a.value >= b.value ? a : b,
      );
      final candidate = FacialEmotionResult(
        emotion: leader.key,
        confidence: item.confidence,
        allScores: item.scores,
        capturedAt: item.capturedAt,
      );
      if (candidate.isReliable) face = candidate;
      break;
    }
    return (
      assessment: const CrisisDetectionService().assess(
        intensity: 0,
        primaryEmotion: primary,
        primaryConfidence: confidence,
        userText: voice?.transcript,
        voiceResult: voice,
        facialResult: face,
      ),
      exercise: WellnessExercise.recommendedFor(
        primary,
      ).intervention(emotion: primary),
    );
  }

  /// Replays the same model outputs; does not rerun models or estimate accuracy.
  Map<String, dynamic> evaluationComparisons() {
    final service = MultimodalFusionService();
    Map<String, dynamic>? compare(
      List<ModalityEvidence> inputs, {
      bool equal = false,
      bool linked = true,
      bool behaviorQuality = true,
    }) => service
        .fuse(
          inputs,
          now: capturedAt,
          behavior: behavior,
          equalWeights: equal,
          textFromVoice: linked,
          useBehaviorQuality: behaviorQuality,
        )
        ?.toJson();
    final subset = supportedSubset;
    return {
      'twoChannelSubset': subset == null
          ? null
          : {
              ...subset.toJson(),
              'participatingChannels': subset.weights.keys.toList(),
              'otherChannelLeaders': {
                for (final entry in fusion!.modalityLeaders.entries)
                  if (!subset.weights.containsKey(entry.key))
                    entry.key: entry.value,
              },
            },
      'protocol': 'same saved evidence; capture-time replay; no accuracy claim',
      'qualityWeighted': compare(evidence),
      'equalWeight': compare(evidence, equal: true),
      'withoutLinkedDiscount': compare(evidence, linked: false),
      'withoutBehaviorQuality': compare(evidence, behaviorQuality: false),
      'singleModels': {
        for (final modality in ['text', 'voice', 'face'])
          modality: compare(
            evidence.where((e) => e.modality == modality).toList(),
          ),
      },
      'leaveOneOut': {
        for (final modality in ['text', 'voice', 'face'])
          modality: compare(
            evidence.where((e) => e.modality != modality).toList(),
          ),
      },
    };
  }

  Map<String, dynamic> toJson({
    String? reportedMood,
    Iterable<CheckinContext> selectedContext = const [],
  }) => {
    'capturedAt': capturedAt.toUtc().toIso8601String(),
    'source': 'video_checkin',
    'inputSource': inputSource,
    'emotion': reportedMood ?? fusion?.emotion ?? 'unknown',
    'confidence': reportedMood != null ? null : fusion?.confidence ?? 0.0,
    'primarySource': reportedMood != null ? 'self_report' : 'model_fusion',
    'confidenceMeaning': reportedMood != null
        ? 'not_applicable_to_self_report'
        : 'uncalibrated_fused_model_score',
    'modelEmotion': fusion?.emotion,
    'modelScore': fusion?.confidence,
    'reportedMood': reportedMood,
    'contextTags': CheckinContext.tags(
      voice?.transcript ?? '',
      selectedContext,
    ),
    'durationMs': durationMs,
    'transcript': voice?.transcript ?? '',
    'textFromVoice': true,
    'textAnalysis': text?.documentAnalysis,
    'timingsMs': timingsMs,
    'mediaDiagnostics': checkedMediaDiagnostics(mediaDiagnostics),
    'voiceApiVersion': voice?.apiVersion,
    'voiceServerTimingsMs': voice?.serverTimingsMs,
    'timingNote':
        'Monotonic elapsed milliseconds; parallel and nested stages overlap and must not be added. Includes no model-accuracy measurement.',
    'fusion': fusion?.toJson(),
    'faceDiagnostics': faceDiagnostics?.toJson(),
    'modelExplanations': {
      'requested': explanationsRequested,
      'face': faceExplanation?.toJson(),
      'audio': audioExplanation?.toJson(),
      'audioStatus':
          voice?.explanation?['status'] ?? 'not_requested_or_unsupported',
      'audioDiagnostics': voice?.explanation == null
          ? null
          : {
              for (final key in [
                'status',
                'apiVersion',
                'httpStatus',
                'serverTimingsMs',
                'inferenceWork',
              ])
                if (voice!.explanation!.containsKey(key))
                  key: voice!.explanation![key],
            },
    },
    'evaluationComparisons': evaluationComparisons(),
    'modalities': [
      for (final item in evidence)
        {
          'modality': item.modality,
          'scores': item.scores,
          'confidence': item.confidence,
          'quality': item.quality,
          'observations': item.observations,
          'capturedAt': item.capturedAt.toUtc().toIso8601String(),
        },
    ],
    'voiceStatus': voice?.status ?? 'unavailable',
    'acousticObservations': voice == null
        ? null
        : voiceObservationSummary(voice!),
    'behavior': behavior == null
        ? null
        : {
            'sampleCount': behavior!.sampleCount,
            'facePresence': behavior!.facePresence,
            'durationSeconds': behavior!.durationSeconds,
            'blinkCount': behavior!.blinkCount,
            'blinkRate': behavior!.blinkRate,
            'nodCount': behavior!.nodCount,
            'shakeCount': behavior!.shakeCount,
            'gazeDirection': behavior!.gazeDirection,
            'attentionScore': behavior!.attentionScore,
            'eyeSampleFraction': behavior!.eyeSampleFraction,
            'observations': behavior!.observations,
          },
    'warnings': warnings,
    'privacy':
        'Raw video and frames stay on device; extracted audio is sent to the authenticated voice API. Temporary media cleanup is attempted after analysis.',
  };
}

typedef VideoVisionAnalyzer =
    Future<VideoVisionResult> Function(
      PreparedCheckinVideo video,
      DateTime capturedAt,
      bool Function() cancelled,
      void Function(String) progress,
    );

/// Does not save/capture individual modalities: the screen saves one result.
class VideoCheckinService {
  VideoCheckinService({
    VideoMediaAdapter? media,
    Future<VoiceEmotionResult> Function(String)? analyzeVoice,
    Future<text_model.EmotionResult> Function(String)? analyzeText,
    VideoVisionAnalyzer? analyzeVision,
    Future<FaceModelExplanation> Function(
      FaceCropPreview,
      String,
      bool Function(),
    )?
    explainFace,
    Future<ResearchFusionModel> Function()? loadResearchFusionModel,
  }) : media = media ?? AndroidVideoMediaAdapter(),
       _voiceOverride = analyzeVoice,
       _textOverride = analyzeText,
       _visionOverride = analyzeVision,
       _faceExplanationOverride = explainFace,
       _loadResearchFusionModel =
           loadResearchFusionModel ?? (() => ResearchFusionModel.bundled);
  final VideoMediaAdapter media;
  final Future<VoiceEmotionResult> Function(String)? _voiceOverride;
  final Future<text_model.EmotionResult> Function(String)? _textOverride;
  final VideoVisionAnalyzer? _visionOverride;
  final Future<FaceModelExplanation> Function(
    FaceCropPreview,
    String,
    bool Function(),
  )?
  _faceExplanationOverride;
  final Future<ResearchFusionModel> Function() _loadResearchFusionModel;
  http.Client? _client;

  void cancel() => _client?.close();

  Future<VideoCheckinResult> analyze(
    String path, {
    required DateTime capturedAt,
    required bool Function() cancelled,
    required void Function(String) progress,
    void Function(List<FaceCropPreview>)? onCropPreviews,
    String inputSource = 'camera_recording',
    bool includeExplanations = false,
    bool compareResearchFusion = false,
  }) async {
    VideoMediaSession? session;
    final warnings = <String>[];
    final timings = <String, int>{};
    final totalWatch = Stopwatch()..start();
    Future<T> measured<T>(String stage, Future<T> Function() action) async {
      final watch = Stopwatch()..start();
      try {
        return await action();
      } finally {
        timings[stage] = watch.elapsedMilliseconds;
      }
    }

    void check() {
      if (cancelled()) throw StateError('Video check-in was cancelled.');
    }

    try {
      check();
      progress('Preparing audio and video frames…');
      final preparationWatch = Stopwatch()..start();
      final mediaSession = session = await media.open(path);
      late PreparedCheckinVideo prepared;
      int? audioExtractionMs;
      var audioReady = false, framesReady = false;
      void recordPreparationTime() {
        if (audioReady && framesReady) {
          timings['mediaPreparation'] = preparationWatch.elapsedMilliseconds;
        }
      }

      VoiceEmotionResult? voice;
      text_model.EmotionResult? text;
      VideoVisionResult vision = const VideoVisionResult();
      FaceModelExplanation? faceExplanation;
      var audioStage = 'starting', visualStage = 'starting';
      void audioProgress(String message) {
        audioStage = message;
        if (!cancelled()) progress('$audioStage\n$visualStage');
      }

      void visualProgress(String message) {
        visualStage = message;
        if (!cancelled()) progress('$audioStage\n$visualStage');
      }

      Future<void> audioWork() async {
        PreparedVideoAudio? audio;
        try {
          audio = await mediaSession.audio;
          audioExtractionMs = audio.elapsedMs;
          if (audio.warning != null) warnings.add(audio.warning!);
        } catch (_) {
          warnings.add(
            'Video audio could not be prepared. Voice and text are unavailable.',
          );
        } finally {
          audioReady = true;
          recordPreparationTime();
        }
        check();
        final audioPath = audio?.path;
        if (audioPath != null) {
          audioProgress('Analysing voice and transcribing your recording…');
          try {
            voice = await measured(
              'voiceAndTranscript',
              () => _voiceOverride != null
                  ? _voiceOverride(audioPath)
                  : _analyzeVoice(
                      audioPath,
                      explain: includeExplanations,
                      cancelled: cancelled,
                      timings: timings,
                    ),
            );
            warnings.addAll(voice!.warnings);
          } catch (error) {
            warnings.add(
              error is BackendSignInException
                  ? error.message
                  : 'Voice and transcript unavailable. Check your sign-in and internet connection.',
            );
          }
          check();
        }
        if (voice?.hasTranscript == true) {
          audioProgress('Analysing the full transcript…');
          try {
            final candidate = await measured(
              'textAnalysis',
              () => _textOverride != null
                  ? _textOverride(voice!.transcript)
                  : _analyzeText(voice!.transcript, cancelled: cancelled),
            );
            final values = candidate.allScores.values;
            final total = values.fold(0.0, (a, b) => a + b);
            if (!candidate.confidence.isFinite ||
                candidate.confidence <= 0 ||
                candidate.confidence > 1 ||
                candidate.allScores.isEmpty ||
                values.any((v) => !v.isFinite || v < 0 || v > 1) ||
                (total - 1).abs() > .01 ||
                candidate.allScores[candidate.label] != candidate.confidence) {
              throw StateError('Invalid text distribution');
            }
            text = candidate;
          } catch (_) {
            warnings.add('Text model unavailable; transcript was retained.');
          }
        } else {
          warnings.add('No transcript available; text evidence is excluded.');
        }
        check();
        audioProgress('Voice and words processing finished');
      }

      Future<void> visualWork() async {
        try {
          prepared = await mediaSession.frames;
        } finally {
          framesReady = true;
          recordPreparationTime();
        }
        check();
        final missingSamples = prepared.mediaDiagnostics['missingSamples'];
        if (missingSamples is int && missingSamples > 0) {
          warnings.add(
            'Some video samples could not be extracted. Missing samples are not repeated or invented.',
          );
        }
        visualProgress('Analysing face, eyes and head movements…');
        try {
          vision = await measured(
            'visualAnalysis',
            () => _visionOverride != null
                ? _visionOverride(
                    prepared,
                    capturedAt,
                    cancelled,
                    visualProgress,
                  )
                : _analyzeVision(
                    prepared,
                    capturedAt,
                    cancelled,
                    visualProgress,
                    onCropPreviews: onCropPreviews,
                    includeResearchFeatures:
                        compareResearchFusion &&
                        _inResearchRange(prepared.durationMs),
                  ),
          );
        } catch (_) {
          check();
          warnings.add('Visual analysis unavailable for this recording.');
        }
        check();
        warnings.addAll(vision.warnings);
        if (includeExplanations && vision.evidence != null) {
          final samples =
              vision.diagnostics?.previews
                  .where((p) => p.status == 'accepted')
                  .toList() ??
              [];
          final target = vision.evidence!.scores.entries
              .reduce((a, b) => a.value >= b.value ? a : b)
              .key;
          samples.sort(
            (a, b) => (b.scores[target] ?? 0).compareTo(a.scores[target] ?? 0),
          );
          if (samples.isNotEmpty) {
            visualProgress('Explaining a representative facial frame…');
            try {
              final sample = samples.first;
              faceExplanation = await measured(
                'facialExplanation',
                () => (_faceExplanationOverride ?? _explainFace)(
                  sample,
                  target,
                  cancelled,
                ),
              );
              check();
            } catch (_) {
              check();
              warnings.add(
                'Optional facial explanation unavailable. The original result is unchanged.',
              );
            }
          }
        }
        visualProgress('Face and behavior processing finished');
      }

      // Wait for BOTH branches, even if cancellation makes one fail. Cleanup
      // must never delete frames/audio while the other branch is using them.
      await measured('parallelAnalysis', () async {
        await Future.wait<void>([audioWork(), visualWork()], eagerError: false);
      });
      check();
      final nativeTimings = {
        ...?prepared.mediaDiagnostics['timingsMs'] as Map?,
        'audioExtraction': ?audioExtractionMs,
      };
      final mediaDiagnostics = checkedMediaDiagnostics({
        ...prepared.mediaDiagnostics,
        if (nativeTimings.isNotEmpty) 'timingsMs': nativeTimings,
      });
      timings.addAll(
        Map<String, int>.from(mediaDiagnostics['timingsMs'] as Map? ?? {}),
      );
      progress('Combining the available results…');
      final evidence = <ModalityEvidence>[
        if (voice?.isReliable == true)
          ModalityEvidence(
            modality: 'voice',
            scores: voice!.allScores,
            confidence: voice!.confidence,
            capturedAt: capturedAt,
            observations: [voiceObservationSummary(voice!)],
          ),
        if (text != null)
          ModalityEvidence(
            modality: 'text',
            scores: text!.allScores,
            confidence: text!.confidence,
            capturedAt: capturedAt,
            observations: [
              'Text estimate from the spoken transcript: ${text!.label}.',
            ],
          ),
        if (vision.evidence != null) vision.evidence!,
      ];
      if (voice != null && !voice!.isReliable) {
        warnings.add(
          'Uncertain or poor-quality vocal emotion is excluded from fusion.',
        );
      }
      final fusionWatch = Stopwatch()..start();
      final fusion = MultimodalFusionService().fuse(
        evidence,
        now: capturedAt,
        behavior: vision.behavior,
        textFromVoice: true,
      );
      timings['fusion'] = fusionWatch.elapsedMilliseconds;
      String? researchFusionLabel;
      final voiceVector = voice?.acousticFeatures?.researchVector;
      if (compareResearchFusion &&
          _inResearchRange(prepared.durationMs) &&
          voice?.isReliable == true &&
          text != null &&
          voiceVector != null &&
          vision.evidence != null &&
          vision.researchFace != null) {
        final words = ResearchFusionFeatures.words(voice!.transcript);
        if (words != null) {
          try {
            final model = await _loadResearchFusionModel();
            check();
            final scores = model.predict(
              words: words,
              voice: voiceVector,
              face: vision.researchFace,
            );
            if (scores != null) {
              researchFusionLabel = scores.entries
                  .reduce((a, b) => a.value >= b.value ? a : b)
                  .key;
            }
          } catch (_) {
            check();
          }
        }
      }
      return VideoCheckinResult(
        capturedAt: capturedAt,
        durationMs: prepared.durationMs,
        voice: voice,
        text: text,
        behavior: vision.behavior,
        evidence: evidence,
        fusion: fusion,
        faceDiagnostics: vision.diagnostics,
        inputSource: inputSource,
        explanationsRequested: includeExplanations,
        researchFusionRequested: compareResearchFusion,
        researchFusionLabel: researchFusionLabel,
        faceExplanation: faceExplanation,
        warnings: warnings,
        timingsMs: timings,
        mediaDiagnostics: mediaDiagnostics,
      );
    } finally {
      _client?.close();
      _client = null;
      final cleanupWatch = Stopwatch()..start();
      if (session != null) {
        try {
          await session.cleanup();
        } catch (_) {
          warnings.add(
            'Temporary extracted media could not be deleted; clear app cache if needed.',
          );
        }
      }
      try {
        await media.discardRecording(path);
      } catch (_) {
        warnings.add(
          'Temporary video could not be deleted; clear app cache if needed.',
        );
      }
      timings['cleanup'] = cleanupWatch.elapsedMilliseconds;
      timings['total'] = totalWatch.elapsedMilliseconds;
    }
  }

  static bool _inResearchRange(int durationMs) =>
      durationMs >= 3000 && durationMs <= 14000;

  Future<VoiceEmotionResult> _analyzeVoice(
    String path, {
    bool explain = false,
    bool Function()? cancelled,
    Map<String, int>? timings,
  }) async {
    final client = http.Client();
    _client = client;
    final requestWatch = Stopwatch()..start();
    try {
      final uri = Uri.parse(
        '${normalizedApiBaseUrl(kApiBaseUrl)}/voice/emotion',
      );
      final request = http.MultipartRequest('POST', uri)
        ..headers.addAll(await backendAuthHeaders(uri))
        ..files.add(await http.MultipartFile.fromPath('audio', path));
      final response = await (() async => http.Response.fromStream(
        await client.send(request),
      ))().timeout(const Duration(seconds: 120));
      timings?['voiceRequest'] = requestWatch.elapsedMilliseconds;
      if (response.statusCode != 200) {
        throw StateError('Voice API HTTP ${response.statusCode}');
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final original = VoiceEmotionResult.fromJson(data);
      // Optional work cannot turn a successful voice/STT result into a failure.
      if (explain && original.isReliable && cancelled?.call() != true) {
        final explainWatch = Stopwatch()..start();
        try {
          final extra = http.MultipartRequest('POST', uri)
            ..headers.addAll(await backendAuthHeaders(uri))
            ..fields.addAll({'explain': '1', 'explanation_only': '1'})
            ..files.add(await http.MultipartFile.fromPath('audio', path));
          final explained = await (() async => http.Response.fromStream(
            await client.send(extra),
          ))().timeout(const Duration(seconds: 120));
          if (explained.statusCode == 200) {
            final raw = jsonDecode(explained.body) as Map<String, dynamic>;
            data['explanation'] = checkedAudioExplanation(raw, original);
          } else {
            data['explanation'] = {
              'status': 'http_error',
              'httpStatus': explained.statusCode,
            };
          }
        } on TimeoutException {
          data['explanation'] = {'status': 'client_timeout'};
        } on FormatException {
          data['explanation'] = {'status': 'invalid_response_json'};
        } catch (_) {
          data['explanation'] = {
            'status': cancelled?.call() == true
                ? 'cancelled'
                : 'transport_or_auth_error',
          };
        } finally {
          timings?['audioExplanationRequest'] =
              explainWatch.elapsedMilliseconds;
        }
      } else if (explain) {
        data['explanation'] = {
          'status': cancelled?.call() == true ? 'cancelled' : 'not_eligible',
        };
      }
      return VoiceEmotionResult.fromJson(data);
    } finally {
      client.close();
      if (identical(_client, client)) _client = null;
    }
  }

  Future<FaceModelExplanation> _explainFace(
    FaceCropPreview sample,
    String target,
    bool Function() cancelled,
  ) async {
    final explanation = await VisionEmotionRuntime.classifier.explainOcclusion(
      sample.bytes,
      targetLabel: target,
      cancelled: cancelled,
    );
    return FaceModelExplanation(
      png: explanation.png,
      target: explanation.label,
      baseline: explanation.baseline,
      maxDrop: explanation.maxDrop,
      drops: explanation.drops,
      timeMs: sample.timeMs,
    );
  }

  Future<text_model.EmotionResult> _analyzeText(
    String transcript, {
    bool Function()? cancelled,
  }) async {
    return TextEmotionRuntime.instance.classify(
      transcript,
      transcript: true,
      cancelled: cancelled,
    );
  }

  Future<VideoVisionResult> _analyzeVision(
    PreparedCheckinVideo video,
    DateTime capturedAt,
    bool Function() cancelled,
    void Function(String) progress, {
    void Function(List<FaceCropPreview>)? onCropPreviews,
    bool includeResearchFeatures = false,
  }) async {
    final detector = FaceDetector(
      options: FaceDetectorOptions(
        enableClassification: true,
        enableTracking: true,
        enableLandmarks: true,
        performanceMode: FaceDetectorMode.accurate,
      ),
    );
    final cropper = FaceCropper();
    final tracker = BehavioralTrackingService();
    final warnings = <String>[];
    final sums = <String, double>{};
    var accepted = 0, attempts = 0;
    final featureSums = List<double>.filled(
      includeResearchFeatures ? ResearchFusionFeatures.faceWidth : 0,
      0,
    );
    var featureFrames = 0;
    final diagnostics = FaceAnalysisDiagnostics();
    var visualModelReady = false;
    try {
      try {
        await VisionEmotionRuntime.init();
        visualModelReady = true;
        diagnostics.modelReady = true;
      } catch (_) {
        warnings.add(
          'Facial emotion model unavailable; behavioral observations can still be measured.',
        );
      }
      final start = capturedAt.subtract(
        Duration(milliseconds: video.durationMs),
      );
      var nextEmotionMs = 0;
      final expectedSamples = (video.durationMs / 100).ceil();
      var frameIndex = 0;
      for (var timeMs = 0; timeMs < video.durationMs; timeMs += 100) {
        if (cancelled()) throw StateError('Cancelled');
        if (timeMs % 1000 == 0) {
          progress(
            'Face and behavior · ${(100 * timeMs / video.durationMs).round()}%',
          );
        }
        final at = start.add(Duration(milliseconds: timeMs));
        final sample =
            frameIndex < video.frames.length &&
                video.frames[frameIndex].timeMs == timeMs
            ? video.frames[frameIndex++]
            : null;
        if (sample == null) {
          diagnostics.missing('missing_frame');
          tracker.observe(at: at, faceFound: false);
          continue;
        }
        List<Face> faces;
        try {
          faces = await detector.processImage(
            InputImage.fromFilePath(sample.path),
          );
        } catch (_) {
          diagnostics.missing('face_detection_error');
          tracker.observe(at: at, faceFound: false);
          continue;
        }
        if (faces.length != 1) {
          diagnostics.missing(faces.isEmpty ? 'no_face' : 'multiple_faces');
          tracker.observe(at: at, faceFound: false);
          continue;
        }
        final face = faces.single;
        tracker.observe(
          at: start.add(Duration(milliseconds: sample.sourceTimeMs ?? timeMs)),
          faceFound: true,
          trackingId: face.trackingId,
          leftEye: face.leftEyeOpenProbability,
          rightEye: face.rightEyeOpenProbability,
          pitch: face.headEulerAngleX,
          yaw: face.headEulerAngleY,
          roll: face.headEulerAngleZ,
        );
        if (sample.timeMs < nextEmotionMs || !visualModelReady) continue;
        nextEmotionMs = sample.timeMs + 1000;
        attempts++;
        diagnostics.attempted++;
        FaceCropResult? diagnosticCrop;
        try {
          final crop = await cropper.cropFromDetectedFaces(sample.path, faces);
          if (!crop.faceFound || crop.faceCount != 1) {
            diagnostics.reject(
              crop.faceFound ? 'multiple_crop_faces' : 'no_crop_face',
            );
            continue;
          }
          diagnosticCrop = crop;
          if (crop.quality?.blockers.isNotEmpty == true) {
            diagnostics.rejectQuality(crop.quality!);
            diagnostics.addPreview(
              FaceCropPreview(
                bytes: crop.bytes,
                timeMs: sample.timeMs,
                status: 'quality_rejected',
                quality: crop.quality!.toJson(),
              ),
            );
            if (!cancelled()) onCropPreviews?.call(diagnostics.previews);
            continue;
          }
          final prediction = await VisionEmotionRuntime.classifier.predictBytes(
            crop.bytes,
            useTta: true,
            includeResearchFeatures: includeResearchFeatures,
          );
          final scores = {
            for (final score in prediction.scores) score.label: score.score,
          };
          final result = FacialEmotionResult(
            emotion: prediction.top.label,
            confidence: prediction.top.score,
            allScores: scores,
            capturedAt: capturedAt,
          );
          diagnostics.addPreview(
            FaceCropPreview(
              bytes: crop.bytes,
              timeMs: sample.timeMs,
              status: FaceAnalysisDiagnostics.reliabilityReason(result),
              scores: scores,
              quality: crop.quality?.toJson() ?? const {},
            ),
          );
          if (!cancelled()) onCropPreviews?.call(diagnostics.previews);
          if (!result.isReliable) {
            diagnostics.reject(
              FaceAnalysisDiagnostics.reliabilityReason(result),
            );
            continue;
          }
          accepted++;
          diagnostics.accepted++;
          final features = prediction.researchFeatures;
          if (features != null) {
            featureFrames++;
            for (var i = 0; i < featureSums.length; i++) {
              featureSums[i] += features[i];
            }
          }
          for (final score in scores.entries) {
            sums[score.key] = (sums[score.key] ?? 0) + score.value;
          }
        } catch (_) {
          diagnostics.reject('crop_or_inference_error');
          if (diagnosticCrop != null) {
            diagnostics.addPreview(
              FaceCropPreview(
                bytes: diagnosticCrop.bytes,
                timeMs: sample.timeMs,
                status: 'crop_or_inference_error',
                quality: diagnosticCrop.quality?.toJson() ?? const {},
              ),
            );
            if (!cancelled()) onCropPreviews?.call(diagnostics.previews);
          }
        }
        await Future<void>.delayed(Duration.zero);
      }
      final behavior = tracker.snapshot(capturedAt);
      progress('Visual analysis complete');
      ModalityEvidence? evidence;
      diagnostics.summaryStatus = !visualModelReady
          ? 'model_unavailable'
          : accepted < 3
          ? 'fewer_than_three_accepted'
          : 'averaged_prediction_uncertain';
      final average = {for (final e in sums.entries) e.key: e.value / accepted};
      if (accepted > 0) diagnostics.recordAverage(average, capturedAt);
      if (accepted < 3) {
        diagnostics.aggregateRejectionReason = diagnostics.summaryStatus;
      }
      if (accepted >= 3) {
        final winner = average.entries.reduce(
          (a, b) => a.value >= b.value ? a : b,
        );
        final summary = FacialEmotionResult(
          emotion: winner.key,
          confidence: winner.value,
          allScores: average,
          capturedAt: capturedAt,
        );
        if (summary.isReliable) {
          diagnostics.summaryStatus = 'accepted';
          evidence = ModalityEvidence(
            modality: 'face',
            scores: average,
            confidence: winner.value,
            capturedAt: capturedAt,
            quality: accepted / (video.durationMs / 1000).ceil(),
            observations: [
              'Expression estimated from $accepted accepted frames ($attempts attempted).',
            ],
          );
        }
      }
      if (evidence == null) {
        warnings.add(
          'Not enough clear, consistent facial-expression evidence; face estimate is excluded.',
        );
      }
      if (video.frames.length < expectedSamples) {
        warnings.add(
          'Some video frames were unavailable and count as missing face observations.',
        );
      }
      warnings.add(
        'Eye/head observations use sampled video (10 Hz), not precise eye tracking. Fast blinks may be missed; gaze is a head-angle proxy.',
      );
      return VideoVisionResult(
        evidence: evidence,
        behavior: behavior.sampleCount > 0 ? behavior : null,
        warnings: warnings,
        diagnostics: diagnostics,
        researchFace: evidence != null && featureFrames >= 3
            ? featureSums.map((value) => value / featureFrames).toList()
            : null,
      );
    } finally {
      cropper.dispose();
      await detector.close();
    }
  }
}
