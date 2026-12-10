import 'package:EmoTrack/services/checkin_priority.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('different report and text estimate are both kept and labelled', () {
    final outcome = checkinOutcome(
      reportedMood: 'calm',
      textEstimate: 'gratitude',
      textScore: .963,
    );
    expect(outcome.agreement, CheckinAgreement.differ);
    expect(outcome.savedLabel, 'calm');
    expect(outcome.modelLabel, 'gratitude');
    expect(outcome.modelTitle, 'Text model estimate');
    expect(outcome.modelScore, .963);
    expect(outcome.note, contains('are different'));
    expect(outcome.note, contains('saved next to it for comparison'));
  });

  test('matching labels are reported as a match', () {
    final outcome = checkinOutcome(
      reportedMood: 'sadness',
      textEstimate: 'Sadness',
      textScore: .7,
    );
    expect(outcome.agreement, CheckinAgreement.match);
  });

  test('without a report the model estimate is the saved label', () {
    final outcome = checkinOutcome(
      reliableVoiceEstimate: 'sadness',
      voiceScore: .8,
    );
    expect(outcome.agreement, CheckinAgreement.modelOnly);
    expect(outcome.savedLabel, 'sadness');
    expect(outcome.modelTitle, 'Voice model estimate');
  });

  test('text estimate is preferred over voice, as on the screen', () {
    final outcome = checkinOutcome(
      textEstimate: 'anxiety',
      reliableVoiceEstimate: 'sadness',
    );
    expect(outcome.modelSource, 'text');
    expect(outcome.modelLabel, 'anxiety');
  });

  test('report only and no evidence stay explicit', () {
    expect(
      checkinOutcome(reportedMood: 'low').agreement,
      CheckinAgreement.reportOnly,
    );
    final none = checkinOutcome();
    expect(none.agreement, CheckinAgreement.none);
    expect(none.savedLabel, isNull);
  });
}
