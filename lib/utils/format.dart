/// Seconds as minutes and seconds, such as `2:05`.
String formatMinutes(int seconds) {
  final m = seconds ~/ 60;
  final s = seconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

/// `1 Question`, `2 Questions`.
String questionCountLabel(int count) => '$count ${count == 1 ? 'Question' : 'Questions'}';
