/// Explicit user selection has priority; camera expressions never substitute for it.
String? primaryCheckinLabel({
  String? reportedMood,
  String? textEstimate,
  String? reliableVoiceEstimate,
}) => reportedMood ?? textEstimate ?? reliableVoiceEstimate;

enum CheckinAgreement { none, reportOnly, modelOnly, match, differ }

/// Keeps the user's own mood and the model estimate side by side, so the
/// result screen never presents one as if it were the other.
class CheckinOutcome {
  const CheckinOutcome({
    this.reportedMood,
    this.modelLabel,
    this.modelSource,
    this.modelScore,
  });
  final String? reportedMood, modelLabel, modelSource;
  final double? modelScore;

  CheckinAgreement get agreement => reportedMood == null
      ? (modelLabel == null
            ? CheckinAgreement.none
            : CheckinAgreement.modelOnly)
      : modelLabel == null
      ? CheckinAgreement.reportOnly
      : reportedMood!.trim().toLowerCase() == modelLabel!.trim().toLowerCase()
      ? CheckinAgreement.match
      : CheckinAgreement.differ;

  /// The label saved as the check-in mood and used for suggestions.
  String? get savedLabel => primaryCheckinLabel(
    reportedMood: reportedMood,
    textEstimate: modelSource == 'text' ? modelLabel : null,
    reliableVoiceEstimate: modelSource == 'voice' ? modelLabel : null,
  );

  String get modelTitle =>
      modelSource == 'voice' ? 'Voice model estimate' : 'Text model estimate';

  String get note => switch (agreement) {
    CheckinAgreement.differ =>
      'Your mood and the model estimate are different. Your own answer is '
          'saved as this check-in\'s mood and guides the suggestions. The '
          'model estimate is saved next to it for comparison.',
    CheckinAgreement.match =>
      'Your mood and the model estimate match. Your own answer is saved as '
          'this check-in\'s mood.',
    CheckinAgreement.reportOnly =>
      'No model estimate was available, so only your own answer is saved.',
    CheckinAgreement.modelOnly =>
      'You did not pick a mood, so the model estimate is saved for this '
          'check-in. You can pick a mood next time to record your own view.',
    CheckinAgreement.none =>
      'No reliable estimate. Your feelings still matter.',
  };
}

/// Model estimate in the same priority order as the check-in screen:
/// text first, then a reliable voice estimate.
CheckinOutcome checkinOutcome({
  String? reportedMood,
  String? textEstimate,
  double? textScore,
  String? reliableVoiceEstimate,
  double? voiceScore,
}) => textEstimate != null
    ? CheckinOutcome(
        reportedMood: reportedMood,
        modelLabel: textEstimate,
        modelSource: 'text',
        modelScore: textScore,
      )
    : reliableVoiceEstimate != null
    ? CheckinOutcome(
        reportedMood: reportedMood,
        modelLabel: reliableVoiceEstimate,
        modelSource: 'voice',
        modelScore: voiceScore,
      )
    : CheckinOutcome(reportedMood: reportedMood);
