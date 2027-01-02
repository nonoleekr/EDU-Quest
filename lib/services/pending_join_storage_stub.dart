String? _inMemoryPendingCode;

String? readPendingJoinCode() => _inMemoryPendingCode;

void writePendingJoinCode(String? code) {
  final trimmed = code?.trim();
  _inMemoryPendingCode = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
}
