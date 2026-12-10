import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:EmoTrack/screens/multimodal_fusion_screen.dart';
import 'package:EmoTrack/services/emotion_state_service.dart';
import 'package:EmoTrack/models/cbt_models.dart';
import 'package:EmoTrack/services/account_service.dart';
import 'package:EmoTrack/services/account_local_store.dart';
import 'dart:convert';

void main() {
  testWidgets('calculated report saves and reopens its actual explanation', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await AccountService.instance.useLocalStoreForTesting(
      await SharedPreferences.getInstance(),
    );
    final state = EmotionStateService.instance;
    state.clear();
    state.captureVoiceEmotion(
      const VoiceEmotionResult(
        emotion: 'sad',
        confidence: .8,
        allScores: {'sad': .8, 'neutral': .2},
      ),
    );
    await tester.pumpWidget(const MaterialApp(home: MultimodalFusionScreen()));
    await tester.pumpAndSettle();
    final save = find.text('Save Fusion Report');
    await tester.scrollUntilVisible(
      save,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    final stored =
        jsonDecode(prefs.getString(AccountLocalStore.key('guest'))!) as Map;
    final fusion = (stored['records'] as Map).values
        .where((r) => r['kind'] == 'fusion')
        .toList();
    expect(fusion, hasLength(1));
    final report = fusion.single['data'] as Map;
    expect(report['emotion'], 'sadness');
    expect(report['weights'], {'voice': 1.0});
    expect(report['confidence'], closeTo(.8, 1e-9));
    ScaffoldMessenger.of(
      tester.element(find.byType(MultimodalFusionScreen)),
    ).hideCurrentSnackBar();
    await tester.pumpAndSettle();
    final savedTile = find.widgetWithText(ListTile, 'sadness').last;
    await tester.scrollUntilVisible(
      savedTile,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(savedTile);
    await tester.pumpAndSettle();
    await tester.tap(savedTile);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('fusion screen renders empty state and collection actions', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await AccountService.instance.useLocalStoreForTesting(
      await SharedPreferences.getInstance(),
    );
    EmotionStateService.instance.clear();
    await tester.pumpWidget(const MaterialApp(home: MultimodalFusionScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Text check-in'), findsOneWidget);
    expect(find.text('Voice'), findsOneWidget);
    expect(find.text('Face'), findsOneWidget);
    expect(find.text('Eye & head'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('No combined result yet'),
      200,
    );
    expect(find.textContaining('No combined result yet'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
