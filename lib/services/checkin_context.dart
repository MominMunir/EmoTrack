/// Only these coarse category IDs are persisted. Input words stay in memory.
enum CheckinContext {
  work(
    'Work & Deadlines',
    r'work|deadline[s]?|exam[s]?|school|job|study|assignment[s]?',
  ),
  sleep(
    'Sleep & Fatigue',
    r'sleep|insomnia|fatigue|exhausted|tired|nightmare[s]?',
  ),
  relationships(
    'Relationships & Social',
    r'relationship[s]?|friend[s]?|partner|social|breakup|lonely',
  ),
  health('Health & Energy', r'health|sick|illness|pain|migraine|energy'),
  finances('Finances', r'money|bill[s]?|rent|debt|financ(?:e[s]?|ial)|budget'),
  family('Family', r'family|parent[s]?|mother|father|sibling[s]?|children'),
  selfDoubt(
    'Self-Doubt',
    r'self[- ]doubt|not good enough|insecure|failure|impost[eo]r',
  );

  const CheckinContext(this.label, this.pattern);
  final String label;
  final String pattern;

  static final _patterns = {
    for (final category in values)
      category: RegExp('\\b(?:${category.pattern})\\b', caseSensitive: false),
  };

  static List<String> tags(String text, Iterable<CheckinContext> selected) => [
    for (final category in values)
      if (selected.contains(category) || _patterns[category]!.hasMatch(text))
        category.name,
  ];
}
