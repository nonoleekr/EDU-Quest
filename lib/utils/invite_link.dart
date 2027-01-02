/// Helpers for normalizing teacher quiz join codes and building direct
/// shareable `/join/:code` invite URLs.
String normalizeJoinCode(String raw) {
  final cleaned = raw.trim().toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
  if (cleaned.length <= 6) return cleaned;
  return cleaned.substring(0, 6);
}

const String defaultPublicWebOrigin = 'https://eduquest-quiz-2026.web.app';

/// Builds a direct shareable invite URL for a published teacher quiz.
/// Uses the active browser origin on web (e.g. localhost in dev, Firebase
/// Hosting in production) and falls back to [defaultPublicWebOrigin] on
/// non-web platforms and in unit tests.
String buildQuizInviteLink(String joinCode, {Uri? baseUri}) {
  final code = normalizeJoinCode(joinCode);
  final uri = baseUri ?? Uri.base;
  final origin = (uri.hasScheme && (uri.scheme == 'http' || uri.scheme == 'https'))
      ? uri.origin
      : defaultPublicWebOrigin;
  return '$origin/#/join/$code';
}
