import 'dart:async';
import 'dart:convert';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import '../services/checkin_context.dart';
import '../widgets/checkin_context_chips.dart';
import 'cbt_exercise_screen.dart';
import 'crisis_screen.dart';
import 'package:flutter/services.dart';

import '../models/cbt_models.dart';
import '../models/multimodal_models.dart';
import '../services/account_service.dart';
import '../services/care_follow_up_service.dart';
import '../services/emotion_state_service.dart';
import '../services/live_face_outline_service.dart';
import '../services/research_feature_fusion.dart';
import '../services/video_checkin_service.dart';
import '../services/evaluation_export_service.dart';
import '../services/video_upload_service.dart';
import '../vision/face_feature_overlay.dart';
import '../widgets/fusion_summary.dart';
import '../widgets/face_crop_preview_panel.dart';
import '../widgets/checkin_insights.dart';
import '../widgets/care_follow_up_option.dart';

class VideoCheckinScreen extends StatefulWidget {
  const VideoCheckinScreen({super.key});

  @override
  State<VideoCheckinScreen> createState() => _VideoCheckinScreenState();
}

class _VideoCheckinScreenState extends State<VideoCheckinScreen>
    with WidgetsBindingObserver {
  final _service = VideoCheckinService();
  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  final _outlines = LiveFaceOutlineService();
  CameraController? _camera;
  List<CameraDescription> _cameras = [];
  Future<void> _cameraQueue = Future.value();
  Timer? _timer;
  final _clock = Stopwatch();
  int _seconds = 20, _elapsedSeconds = 0, _generation = 0;
  bool _recording = false,
      _busy = false,
      _changing = false,
      _initializing = false,
      _foreground = true,
      _consent = false,
      _saving = false,
      _saved = false;
  String? _cameraError, _error, _sessionScope, _reportedMood;
  String _progress = '';
  VideoCheckinResult? _result;
  ({CrisisAssessment assessment, CbtIntervention exercise})? _followUp;
  FusionResult? _supportedSubset;
  Map<String, dynamic>? _comparisons;
  final _contextTags = <CheckinContext>{};
  CareAssignment? _careAssignment;
  CareAssignment? _resultCareAssignment;
  String? _careScope;
  bool _openedCrisisAutomatically = false;
  List<FaceCropPreview> _cropPreviews = [];
  bool _exporting = false;
  bool _includeExplanations = false;
  bool _compareResearchFusion = false;
  bool _pickingVideo = false;
  UploadedVideo? _uploadedVideo;

  void _setResult(
    VideoCheckinResult? result, {
    CareAssignment? careAssignment,
  }) {
    _result = result;
    _resultCareAssignment = careAssignment;
    _followUp = result?.followUp(reportedMood: _reportedMood);
    _supportedSubset = result?.supportedSubset;
    _comparisons = null;
  }

  Future<void> _clearUploadedVideo() async {
    final uploaded = _uploadedVideo;
    _uploadedVideo = null;
    if (uploaded != null) {
      try {
        await _service.media.discardRecording(uploaded.path);
      } catch (_) {
        // Delete only the owned imported copy, never the user's source video.
      }
    }
  }

  void _setCropPreviews(List<FaceCropPreview> previews) {
    for (final old in _cropPreviews) {
      if (!previews.any((p) => identical(p.bytes, old.bytes))) {
        unawaited(MemoryImage(old.bytes).evict());
      }
    }
    _cropPreviews = previews;
  }

  void _clearExplanationImage() {
    final image = _result?.faceExplanation?.png;
    if (image != null) unawaited(MemoryImage(image).evict());
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _outlines.addListener(_refreshOutlines);
    AccountService.instance.addListener(_accountChanged);
    unawaited(_initCamera());
  }

  void _refreshOutlines() {
    if (mounted) setState(() {});
  }

  void _accountChanged() {
    if (!_profileEnabled && (_recording || _busy || _sessionScope != null)) {
      _interrupt('Camera or voice analysis was disabled in Profile.');
      return;
    }
    if (_sessionScope != null &&
        (_sessionScope != AccountService.instance.scope ||
            AccountService.instance.switching)) {
      _interrupt('Account changed. Please make a new video check-in.');
    }
  }

  Future<T> _cameraAction<T>(Future<T> Function() action) {
    final work = _cameraQueue.then((_) => action());
    _cameraQueue = work.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return work;
  }

  bool get _profileEnabled =>
      AccountService.instance.profile['cameraEnabled'] != false &&
      AccountService.instance.profile['voiceEnabled'] != false;

  Future<void> _initCamera({bool flip = false}) async {
    if (_initializing ||
        !mounted ||
        !_foreground ||
        _busy ||
        _recording ||
        _pickingVideo ||
        _uploadedVideo != null) {
      return;
    }
    if (!VideoMediaAdapter.supported || !_profileEnabled) return;
    _initializing = true;
    final generation = _generation;
    try {
      await _cameraAction(() async {
        final previous = _camera?.description;
        await _releaseCameraNow();
        if (!mounted || !_foreground || generation != _generation) return;
        _cameras = await availableCameras();
        if (_cameras.isEmpty) throw StateError('No camera found.');
        final description = flip && previous != null
            ? _cameras.firstWhere(
                (c) => c.lensDirection != previous.lensDirection,
                orElse: () => previous,
              )
            : _cameras.firstWhere(
                (c) => c.lensDirection == CameraLensDirection.front,
                orElse: () => _cameras.first,
              );
        final camera = CameraController(
          description,
          ResolutionPreset.medium,
          enableAudio: true,
          imageFormatGroup: ImageFormatGroup.nv21,
        );
        try {
          await camera.initialize();
          await camera.lockCaptureOrientation(DeviceOrientation.portraitUp);
          if (!mounted || !_foreground || generation != _generation) {
            await camera.dispose();
            return;
          }
          _camera = camera;
          _cameraError = null;
          await _outlines.start(camera);
        } catch (_) {
          if (_camera == camera) _camera = null;
          await camera.dispose();
          rethrow;
        }
      });
    } catch (_) {
      if (mounted) {
        _cameraError =
            'Camera or microphone unavailable. Check app permissions in phone Settings, then retry.';
      }
    } finally {
      _initializing = false;
      if (mounted) setState(() {});
      if (mounted &&
          _foreground &&
          generation != _generation &&
          _camera == null) {
        unawaited(_initCamera());
      }
    }
  }

  Future<void> _releaseCameraNow() async {
    await _outlines.stop();
    final camera = _camera;
    _camera = null;
    if (camera == null) return;
    try {
      if (camera.value.isRecordingVideo) {
        final abandoned = await camera.stopVideoRecording();
        await _service.media.discardRecording(abandoned.path);
      }
    } catch (_) {
      /* Best-effort cleanup after an interrupted capture. */
    }
    await camera.dispose();
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _foreground = true;
      unawaited(_initCamera());
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _foreground = false;
      if (_pickingVideo) {
        unawaited(_cameraAction(_releaseCameraNow));
        return; // The system picker is expected to background the app.
      }
      _interrupt(
        'Recording interrupted. Keep the app open and try again.',
        clearResult: _recording || _busy || (_changing && _result == null),
      );
    }
  }

  void _interrupt(String message, {bool clearResult = true}) {
    ++_generation;
    _timer?.cancel();
    _clock.stop();
    _service.cancel();
    _recording = false;
    _careAssignment = null;
    if (clearResult) {
      unawaited(_clearUploadedVideo());
      _clearExplanationImage();
      _setResult(null);
      _contextTags.clear();
      _openedCrisisAutomatically = false;
      _setCropPreviews([]);
      _sessionScope = null;
      _saved = false;
      _error = message;
    }
    if (mounted) setState(() {});
    unawaited(_cameraAction(_releaseCameraNow));
  }

  @override
  void dispose() {
    unawaited(_clearUploadedVideo());
    _setCropPreviews([]);
    _clearExplanationImage();
    _setResult(null);
    ++_generation;
    WidgetsBinding.instance.removeObserver(this);
    AccountService.instance.removeListener(_accountChanged);
    _outlines.removeListener(_refreshOutlines);
    _timer?.cancel();
    _service.cancel();
    unawaited(
      _cameraAction(() async {
        await _releaseCameraNow();
        await _outlines.close();
      }),
    );
    super.dispose();
  }

  Future<void> _start() async {
    if (_changing ||
        _busy ||
        _recording ||
        _exporting ||
        _uploadedVideo != null ||
        !_consent ||
        !_profileEnabled) {
      return;
    }
    final camera = _camera;
    if (camera == null || !camera.value.isInitialized) return;
    final generation = ++_generation;
    _sessionScope = AccountService.instance.scope;
    _changing = true;
    setState(() {
      _error = null;
      _clearExplanationImage();
      _setResult(null);
      _contextTags.clear();
      _openedCrisisAutomatically = false;
      _setCropPreviews([]);
      _saved = false;
      _reportedMood = null;
    });
    try {
      await _cameraAction(() async {
        await _outlines.stop();
        if (!mounted || !_foreground || generation != _generation) return;
        await camera.startVideoRecording();
      });
      if (!mounted || !_foreground || generation != _generation) return;
      _clock
        ..reset()
        ..start();
      setState(() {
        _recording = true;
        _elapsedSeconds = 0;
      });
      _timer = Timer.periodic(const Duration(milliseconds: 200), (_) {
        if (!mounted || !_recording) return;
        setState(() => _elapsedSeconds = _clock.elapsed.inSeconds);
        if (_elapsedSeconds >= _seconds) unawaited(_stop());
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Could not start video recording. Check microphone/camera permissions and retry.',
        );
      }
      if (mounted && _foreground && _camera == camera) {
        await _cameraAction(() => _outlines.start(camera));
      }
    } finally {
      _changing = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _stop() async {
    if (_changing || !_recording) return;
    _changing = true;
    _timer?.cancel();
    _clock.stop();
    final generation = _generation;
    final scope = _sessionScope;
    final careAssignment = _careScope == scope ? _careAssignment : null;
    _careAssignment = null;
    String? path;
    bool cancelled() =>
        !mounted ||
        !_profileEnabled ||
        generation != _generation ||
        (scope != AccountService.instance.scope ||
            AccountService.instance.switching);
    try {
      final camera = _camera;
      if (camera == null) throw StateError('Camera closed.');
      final file = await _cameraAction(() => camera.stopVideoRecording());
      path = file.path;
      if (cancelled()) {
        await _service.media.discardRecording(path);
        return;
      }
      setState(() {
        _recording = false;
        _busy = true;
      });
      final result = await _service.analyze(
        path,
        includeExplanations: _includeExplanations,
        compareResearchFusion: _compareResearchFusion,
        capturedAt: DateTime.now(),
        cancelled: cancelled,
        progress: (value) {
          if (!cancelled()) setState(() => _progress = value);
        },
        onCropPreviews: (previews) {
          if (!cancelled()) setState(() => _setCropPreviews(previews));
        },
      );
      path = null; // The service owns cleanup once analysis begins.
      if (cancelled()) return;
      setState(() {
        _setResult(result, careAssignment: careAssignment);
        _setCropPreviews(result.faceDiagnostics?.previews ?? []);
      });
      _checkForUrgentSupport(result);
    } catch (_) {
      if (!cancelled()) {
        _setCropPreviews([]);
        setState(
          () => _error =
              'Video check-in could not finish. Try a clear recording with one face visible.',
        );
      }
    } finally {
      if (path != null) {
        try {
          await _service.media.discardRecording(path);
        } catch (_) {}
      }
      _changing = false;
      _busy = false;
      if (mounted) {
        setState(() => _recording = false);
        if (_foreground) {
          await _cameraAction(() async {
            final current = _camera;
            if (mounted && _foreground && current != null) {
              await _outlines.start(current);
            }
          });
          if (mounted && _foreground && _camera == null) {
            unawaited(_initCamera());
          }
        }
      }
    }
  }

  void _checkForUrgentSupport(VideoCheckinResult result) {
    if (_openedCrisisAutomatically) return;
    final assessment = _followUp!.assessment;
    if (!assessment.shouldEscalateImmediately) return;
    _openedCrisisAutomatically = true;
    final careAssignment = _resultCareAssignment;
    _resultCareAssignment = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !identical(_result, result) ||
          ModalRoute.of(context)?.isCurrent != true ||
          AccountService.instance.scope != _sessionScope ||
          AccountService.instance.switching) {
        return;
      }
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => CrisisScreen(
            assessment: assessment,
            careAssignment: careAssignment,
          ),
        ),
      );
    });
  }

  Future<void> _save() async {
    final result = _result;
    if (result == null ||
        _saving ||
        _saved ||
        _sessionScope != AccountService.instance.scope) {
      return;
    }
    setState(() => _saving = true);
    try {
      await AccountService.instance.saveRecord(
        'checkin',
        result.toJson(
          reportedMood: _reportedMood,
          selectedContext: _contextTags,
        ),
        expectedScope: _sessionScope,
        id: 'video_${result.capturedAt.microsecondsSinceEpoch}',
      );
      if (!mounted || _sessionScope != AccountService.instance.scope) return;
      EmotionStateService.instance.captureVideoCheckin(
        evidence: result.evidence,
        behavior: result.behavior,
        fusion: result.fusion,
        reportedMood: _reportedMood,
      );
      setState(() => _saved = true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AccountService.instance.syncLabel)),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save. Please retry.')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickVideo() async {
    if (_busy ||
        _recording ||
        _changing ||
        _exporting ||
        _saving ||
        !_foreground ||
        !_profileEnabled ||
        !_consent) {
      return;
    }
    final generation = ++_generation;
    final scope = AccountService.instance.scope;
    _sessionScope = scope;
    setState(() {
      _pickingVideo = true;
      _changing = true;
      _error = null;
    });
    try {
      await _cameraAction(_releaseCameraNow);
      if (!mounted ||
          generation != _generation ||
          scope != AccountService.instance.scope) {
        return;
      }
      final selected = await VideoUploadService().pick();
      if (selected == null) return;
      if (!mounted ||
          generation != _generation ||
          scope != AccountService.instance.scope ||
          !_profileEnabled) {
        await _service.media.discardRecording(selected.path);
        return;
      }
      await _clearUploadedVideo();
      if (!mounted ||
          generation != _generation ||
          scope != AccountService.instance.scope ||
          !_profileEnabled) {
        await _service.media.discardRecording(selected.path);
        return;
      }
      setState(() {
        _uploadedVideo = selected;
        _clearExplanationImage();
        _setResult(null);
        _setCropPreviews([]);
        _saved = false;
        _reportedMood = null;
        _contextTags.clear();
        _openedCrisisAutomatically = false;
      });
    } on PlatformException catch (error) {
      if (mounted && generation == _generation) {
        setState(() => _error = error.message ?? 'Video import failed.');
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(
          () => _error =
              'Could not import video. Choose a valid 1–35 second video under 80 MiB.',
        );
      }
    } finally {
      _pickingVideo = false;
      _changing = false;
      if (mounted) {
        setState(() {});
        if (_foreground && _uploadedVideo == null) unawaited(_initCamera());
      }
    }
  }

  Future<void> _analyseUploadedVideo() async {
    final uploaded = _uploadedVideo;
    if (uploaded == null ||
        _busy ||
        _saving ||
        _changing ||
        _exporting ||
        !_foreground ||
        !_consent ||
        !_profileEnabled) {
      return;
    }
    final generation = ++_generation;
    final scope = AccountService.instance.scope;
    final careAssignment = _careScope == scope ? _careAssignment : null;
    _sessionScope = scope;
    _uploadedVideo =
        null; // Analysis owns disposal of the cache copy from now on.
    bool cancelled() =>
        !mounted ||
        generation != _generation ||
        !_profileEnabled ||
        (scope != AccountService.instance.scope ||
            AccountService.instance.switching);
    setState(() {
      _busy = true;
      _error = null;
      _careAssignment = null;
    });
    try {
      final result = await _service.analyze(
        uploaded.path,
        includeExplanations: _includeExplanations,
        compareResearchFusion: _compareResearchFusion,
        capturedAt: DateTime.now(),
        inputSource: 'uploaded_video',
        cancelled: cancelled,
        progress: (value) {
          if (!cancelled()) setState(() => _progress = value);
        },
        onCropPreviews: (previews) {
          if (!cancelled()) setState(() => _setCropPreviews(previews));
        },
      );
      if (!cancelled()) {
        setState(() {
          _setResult(result, careAssignment: careAssignment);
          _setCropPreviews(result.faceDiagnostics?.previews ?? []);
        });
        _checkForUrgentSupport(result);
      }
    } catch (_) {
      if (!cancelled()) {
        setState(() {
          _setCropPreviews([]);
          _error =
              'Video analysis failed. Try a supported video with one clear face and audible speech.';
        });
      }
    } finally {
      _busy = false;
      if (mounted) {
        setState(() {});
        if (_foreground) unawaited(_initCamera());
      }
    }
  }

  Future<void> _exportEvaluation() async {
    final result = _result;
    if (result == null || _exporting || _busy || _recording) return;
    final scope = AccountService.instance.scope;
    setState(() => _exporting = true);
    try {
      final saved = await EvaluationExportService().save(
        result,
        reportedMood: _reportedMood,
        selectedContext: _contextTags,
      );
      if (mounted &&
          scope == AccountService.instance.scope &&
          identical(result, _result)) {
        _message(
          saved
              ? 'Complete JSON saved to your selected location.'
              : 'Export cancelled.',
        );
      }
    } catch (_) {
      if (mounted &&
          scope == AccountService.instance.scope &&
          identical(result, _result)) {
        _message('Could not save JSON. Delete any incomplete file and retry.');
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    final result = _result;
    final followUp = _followUp;
    final blocked =
        _changing || _busy || _saving || _initializing || _exporting;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Video Check-in'),
        actions: [
          IconButton(
            tooltip: 'Flip camera',
            onPressed: blocked || _recording || _cameras.length < 2
                ? null
                : () => _initCamera(flip: true),
            icon: const Icon(Icons.flip_camera_android),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Record or upload one video. Voice, spoken words, facial expression and eye/head observations.',
          ),
          const SizedBox(height: 12),
          if (!VideoMediaAdapter.supported)
            const Text(
              'Unified video recording currently supports Android. Use the separate analysis screens on other platforms.',
            )
          else if (!_profileEnabled)
            const Text(
              'Enable camera and voice analysis in Profile before starting.',
            )
          else if (camera != null && camera.value.isInitialized)
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: CameraPreview(
                camera,
                child: _recording || _busy
                    ? null
                    : IgnorePointer(
                        child: CustomPaint(
                          painter: FaceFeaturePainter(
                            _outlines.faces,
                            _outlines.sourceSize,
                            mirror:
                                camera.description.lensDirection ==
                                CameraLensDirection.front,
                          ),
                        ),
                      ),
              ),
            )
          else if (_uploadedVideo != null || _pickingVideo)
            const Text('Camera paused while selecting an uploaded video.')
          else if (_initializing)
            const Center(child: CircularProgressIndicator())
          else
            Text(_cameraError ?? 'Camera paused. Tap Retry to reopen it.'),
          if (!_recording &&
              !_busy &&
              !_initializing &&
              !_pickingVideo &&
              _uploadedVideo == null &&
              _camera == null &&
              VideoMediaAdapter.supported &&
              _profileEnabled)
            TextButton(
              onPressed: () => _initCamera(),
              child: const Text('Retry camera'),
            ),
          const SizedBox(height: 12),
          if (_recording)
            Text(
              '● Recording · $_elapsedSeconds / $_seconds seconds',
              style: const TextStyle(
                color: Colors.redAccent,
                fontWeight: FontWeight.bold,
              ),
            ),
          const Text(
            'Face outlines are a preview aid. Expression and eye/head analysis run on the recorded video after stopping.',
          ),
          DropdownButtonFormField<int>(
            initialValue: _seconds,
            decoration: const InputDecoration(labelText: 'Recording duration'),
            items: [10, 20, 25]
                .map(
                  (n) => DropdownMenuItem(value: n, child: Text('$n seconds')),
                )
                .toList(),
            onChanged: blocked || _recording
                ? null
                : (value) => setState(() => _seconds = value!),
          ),
          const Text(
            'Use 20–25 seconds for blink-rate estimates. Speak naturally in English and keep one face clearly visible.',
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _consent,
            title: const Text('Allow this recording to be analysed'),
            subtitle: const Text(
              'Video and images stay on this device. Audio goes to AWS and Groq STT. Saving keeps the transcript and results, not raw video.',
            ),
            onChanged: blocked || _recording
                ? null
                : (value) => setState(() => _consent = value ?? false),
          ),
          if (AccountService.instance.careFollowUp case final service?)
            CareFollowUpOption(
              key: ValueKey(AccountService.instance.scope),
              service: service,
              selected: _careAssignment,
              onChanged: blocked || _recording
                  ? null
                  : (value) => setState(() {
                      _careScope = AccountService.instance.scope;
                      _careAssignment = value;
                    }),
            ),
          OutlinedButton.icon(
            onPressed:
                blocked ||
                    _recording ||
                    !_foreground ||
                    !_consent ||
                    !_profileEnabled ||
                    !VideoMediaAdapter.supported
                ? null
                : _pickVideo,
            icon: const Icon(Icons.video_library),
            label: Text(
              _pickingVideo
                  ? 'Importing video…'
                  : 'Upload video (up to 35 seconds)',
            ),
          ),
          const Text(
            'Videos must be 1–35 seconds and at most 80 MiB. Only a temporary local copy is analysed; your original stays unchanged. No automatic trimming.',
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Include model explanations'),
            subtitle: const Text(
              'Optional facial heatmap and voice moments. Takes extra time and sends audio to AWS again; no extra media is saved.',
            ),
            value: _includeExplanations,
            onChanged: blocked || _recording
                ? null
                : (value) => setState(() => _includeExplanations = value),
          ),
          if (researchFusionEnabled)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Compare trained feature fusion'),
              subtitle: const Text(
                'Research comparison for 3–14 second English clips with usable words, voice and face.',
              ),
              value: _compareResearchFusion,
              onChanged: blocked || _recording
                  ? null
                  : (value) => setState(() => _compareResearchFusion = value),
            ),
          if (_uploadedVideo != null) ...[
            Text(
              'Selected video: ${(_uploadedVideo!.durationMs / 1000).toStringAsFixed(1)} seconds',
            ),
            FilledButton.icon(
              onPressed: blocked || !_foreground || !_consent
                  ? null
                  : _analyseUploadedVideo,
              icon: const Icon(Icons.analytics),
              label: const Text('Analyse uploaded video'),
            ),
            TextButton(
              onPressed: blocked
                  ? null
                  : () async {
                      await _clearUploadedVideo();
                      if (mounted) {
                        setState(() {});
                        unawaited(_initCamera());
                      }
                    },
              child: const Text('Discard selection and record instead'),
            ),
          ],
          FilledButton.icon(
            onPressed:
                blocked ||
                    !_foreground ||
                    !_profileEnabled ||
                    camera == null ||
                    (!_recording && !_consent)
                ? null
                : _recording
                ? _stop
                : _start,
            icon: Icon(_recording ? Icons.stop : Icons.videocam),
            label: Text(
              _recording ? 'Stop and analyse' : 'Record video check-in',
            ),
          ),
          if (_busy) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(),
            Text(_progress),
          ],
          if (_busy)
            ExpansionTile(
              title: const Text('Facial processing preview'),
              children: [FaceCropPreviewPanel(previews: _cropPreviews)],
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(_error!),
            ),
          if (result != null) ...[
            const Divider(height: 32),
            CheckinInsights(result: result),
            if (result.researchFusionRequested)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Trained feature fusion (research)'),
                subtitle: Text(
                  result.researchFusionLabel == null
                      ? 'Comparison unavailable. This experiment needs its model and a 3–14 second English clip with clear speech and a clear view of one face.'
                      : 'Estimated expression: ${result.researchFusionLabel}. Uses features from words, voice and face. The estimate is for research comparison.',
                ),
              ),
            ExpansionTile(
              title: const Text('Debug & evaluation details'),
              children: [
                ExpansionTile(
                  title: const Text('Processing timings'),
                  children: [
                    for (final e in result.timingsMs.entries)
                      Text(
                        '${e.key}: ${(e.value / 1000).toStringAsFixed(2)} s',
                      ),
                    const Text(
                      'Parallel stages overlap. Do not add these durations.',
                    ),
                    if (result.mediaDiagnostics.isNotEmpty) ...[
                      Text(
                        'Frame decoder: ${result.mediaDiagnostics['frameMethod'] ?? 'unavailable'}',
                      ),
                      Text(
                        'Extracted samples: ${result.mediaDiagnostics['returnedSamples'] ?? '?'} / ${result.mediaDiagnostics['requestedSamples'] ?? '?'}',
                      ),
                      if (result.mediaDiagnostics['compatibilityFallback'] ==
                          true)
                        const Text(
                          'Compatibility decoder used for this video.',
                        ),
                    ],
                    if (result.text?.documentAnalysis != null)
                      Text(
                        'Transcript: ${result.text!.documentAnalysis!['coveredTokens']}/${result.text!.documentAnalysis!['contentTokens']} tokens in ${result.text!.documentAnalysis!['windowCount']} windows.',
                      ),
                    Text(
                      'Audio explanation: ${result.voice?.explanation?['status'] ?? 'not requested or unavailable'}',
                    ),
                  ],
                ),
                FaceCropPreviewPanel(previews: _cropPreviews),
                if (result.fusion == null) const Text('Not enough evidence'),
                if (result.fusion != null)
                  FusionSummary(
                    result: result.fusion!,
                    supportedSubset: _supportedSubset,
                  ),
                ListTile(
                  title: const Text('Voice'),
                  subtitle: Text(
                    result.voice?.isReliable == true
                        ? result.voice!.displayLabel
                        : 'Unavailable or uncertain',
                  ),
                ),
                ListTile(
                  title: const Text('Spoken words'),
                  subtitle: Text(
                    result.voice?.hasTranscript == true
                        ? result.voice!.transcript
                        : 'No transcript available',
                  ),
                ),
                ListTile(
                  title: const Text('Text emotion'),
                  subtitle: Text(result.text?.label ?? 'Unavailable'),
                ),
                ListTile(
                  title: const Text('Facial expression'),
                  subtitle: Text(() {
                    final face = result.evidence
                        .where((e) => e.modality == 'face')
                        .firstOrNull;
                    if (face == null) return 'Unavailable or uncertain';
                    final top = face.scores.entries.reduce(
                      (a, b) => a.value >= b.value ? a : b,
                    );
                    return '${top.key} · ${(top.value * 100).toStringAsFixed(1)}% model score\n${face.observations.join(' ')}';
                  }()),
                ),
                if (result.behavior != null) ...[
                  Text(
                    'Eye & head observations',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text('Detected blinks: ${result.behavior!.blinkCount}'),
                  ...result.behavior!.observations.map((value) => Text(value)),
                ],
                if (result.voice != null)
                  Text(voiceObservationSummary(result.voice!)),
                if (result.faceDiagnostics != null)
                  ExpansionTile(
                    title: Text(
                      'Facial quality: ${result.faceDiagnostics!.accepted}/${result.faceDiagnostics!.attempted} attempts accepted',
                    ),
                    children: [
                      Text('Summary: ${result.faceDiagnostics!.summaryStatus}'),
                      if (result.faceDiagnostics!.aggregateRejectionReason !=
                          null)
                        Text(
                          'Averaged rejection: ${result.faceDiagnostics!.aggregateRejectionReason}',
                        ),
                      for (final e
                          in result.faceDiagnostics!.averagedScores.entries)
                        Text(
                          '${e.key}: ${(e.value * 100).toStringAsFixed(1)}% averaged model score',
                        ),
                      ...result.faceDiagnostics!.rejections.entries.map(
                        (e) =>
                            Text('${e.key.replaceAll('_', ' ')}: ${e.value}'),
                      ),
                      ...result.faceDiagnostics!.sampleFailures.entries.map(
                        (e) => Text(
                          'Sampled frames - ${e.key.replaceAll('_', ' ')}: ${e.value}',
                        ),
                      ),
                      const Text(
                        'Sample failures are counted at 10 Hz; expression attempts at about 1 Hz. One quality rejection may have multiple reasons. Gates have not been relaxed.',
                      ),
                    ],
                  ),
                ExpansionTile(
                  title: const Text('Evaluation comparisons'),
                  children: [
                    const Text(
                      'Same outputs replayed with different settings. These are predictions, not accuracy results. Copy includes your transcript; store privately.',
                    ),
                    for (final name in [
                      'qualityWeighted',
                      'equalWeight',
                      'withoutLinkedDiscount',
                      'withoutBehaviorQuality',
                    ])
                      Text(
                        '$name: ${((_comparisons ??= result.evaluationComparisons())[name] as Map?)?['emotion'] ?? 'unavailable'}',
                      ),
                    TextButton.icon(
                      icon: const Icon(Icons.download),
                      label: Text(
                        _exporting ? 'Saving JSON…' : 'Save full JSON file',
                      ),
                      onPressed: _exporting ? null : _exportEvaluation,
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.copy),
                      label: const Text('Copy evaluation JSON'),
                      onPressed: () async {
                        try {
                          await Clipboard.setData(
                            ClipboardData(
                              text: const JsonEncoder.withIndent('  ').convert(
                                result.toJson(
                                  reportedMood: _reportedMood,
                                  selectedContext: _contextTags,
                                ),
                              ),
                            ),
                          );
                          if (mounted) {
                            _message(
                              'Evaluation copied. Includes transcript; keep it private.',
                            );
                          }
                        } catch (_) {
                          if (mounted) {
                            _message('Could not copy the evaluation.');
                          }
                        }
                      },
                    ),
                  ],
                ),
                ...result.warnings.map(
                  (value) => Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(value),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (followUp!.assessment.shouldShowReferral)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.favorite_outline),
                  title: const Text('Support is available'),
                  subtitle: const Text(
                    'You can contact a trusted person or view support options now.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          CrisisScreen(assessment: followUp.assessment),
                    ),
                  ),
                ),
              ),
            OutlinedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      CbtExerciseScreen(intervention: followUp.exercise),
                ),
              ),
              child: const Text('Try recommended CBT exercise'),
            ),
            CheckinContextChips(
              selected: _contextTags,
              onChanged: _saved || _saving
                  ? null
                  : (tag) => setState(() {
                      if (!_contextTags.add(tag)) _contextTags.remove(tag);
                    }),
            ),
            DropdownButtonFormField<String>(
              initialValue: _reportedMood,
              decoration: const InputDecoration(
                labelText: 'How do you feel? (optional)',
              ),
              items:
                  [
                        'happiness',
                        'sadness',
                        'anger',
                        'fear',
                        'anxiety',
                        'calm',
                        'surprise',
                        'love',
                        'disgust',
                        'gratitude',
                        'loneliness',
                      ]
                      .map(
                        (label) =>
                            DropdownMenuItem(value: label, child: Text(label)),
                      )
                      .toList(),
              onChanged: _saved || _saving
                  ? null
                  : (value) {
                      setState(() {
                        _reportedMood = value;
                        _followUp = result.followUp(reportedMood: value);
                      });
                      _checkForUrgentSupport(result);
                    },
            ),
            FilledButton(
              onPressed: _saved || _saving ? null : _save,
              child: Text(
                _saved
                    ? 'Check-in saved'
                    : _saving
                    ? 'Saving…'
                    : 'Save this check-in',
              ),
            ),
          ],
        ],
      ),
    );
  }
}
