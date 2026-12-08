import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:EmoTrack/services/video_upload_service.dart';
import 'package:EmoTrack/services/video_checkin_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('emotrack/video_upload');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('picker cancellation returns no video', () async {
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    expect(await VideoUploadService(supported: () => true).pick(), isNull);
  });

  test(
    'picker accepts 1 and 35 seconds and rejects out-of-range videos',
    () async {
      for (final duration in [999, 1000, 35000, 35001]) {
        messenger.setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'pick');
          return {'path': '/cache/emotrack_upload.mp4', 'durationMs': duration};
        });
        final work = VideoUploadService(supported: () => true).pick();
        if (duration == 999 || duration == 35001) {
          await expectLater(work, throwsStateError);
        } else {
          expect((await work)!.durationMs, duration);
        }
      }
    },
  );

  test('unsupported platform does not launch a native picker', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => fail('Must not launch'),
    );
    await expectLater(
      VideoUploadService(supported: () => false).pick(),
      throwsUnsupportedError,
    );
  });

  test('35-second manifest accepts 350 ordered frames but no more', () {
    final manifest = <Object?, Object?>{
      'directory': '/cache/session',
      'durationMs': 35000,
      'frames': List.generate(
        350,
        (i) => {'path': '/cache/session/frame_$i.jpg', 'timeMs': i * 100},
      ),
    };
    expect(PreparedCheckinVideo.fromMap(manifest).frames, hasLength(350));
    manifest['durationMs'] = 35001;
    expect(() => PreparedCheckinVideo.fromMap(manifest), throwsStateError);
    manifest['durationMs'] = 35000;
    (manifest['frames'] as List).add({
      'path': '/cache/session/extra.jpg',
      'timeMs': 34999,
    });
    expect(() => PreparedCheckinVideo.fromMap(manifest), throwsStateError);
  });

  test('evaluation distinguishes an uploaded video from camera capture', () {
    final result = VideoCheckinResult(
      capturedAt: DateTime.now(),
      durationMs: 35000,
      inputSource: 'uploaded_video',
      evidence: [],
      warnings: [],
    );
    expect(result.toJson()['inputSource'], 'uploaded_video');
    expect(result.toJson()['durationMs'], 35000);
  });
}
