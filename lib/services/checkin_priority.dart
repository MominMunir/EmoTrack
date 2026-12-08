/// Explicit user selection has priority; camera expressions never substitute for it.
String? primaryCheckinLabel({
  String? reportedMood,
  String? textEstimate,
  String? reliableVoiceEstimate,
}) => reportedMood ?? textEstimate ?? reliableVoiceEstimate;
