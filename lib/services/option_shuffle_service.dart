import '../models/question.dart';

/// Web-safe (strictly <= 2^37 intermediate integers, safe under JS IEEE-754
/// 2^53 precision) deterministic option shuffling with safety guards for
/// letter-referencing options ("Both A and B") and pinned-last options
/// ("All of the above", "None of the above").
class OptionShuffleService {
  static final RegExp _letterRefPattern = RegExp(
    r'(?:\b(?:both\s+[a-d]\s+and\s+[a-d]|neither\s+[a-d]\s+nor\s+[a-d]|[a-d]\s*(?:,|and|or|nor|&)\s*[a-d]|option\s+[a-d]|choice\s+[a-d]|except\s+[a-d]|only\s+[b-d]|[a-d]\s+only)\b|^\s*only\s+[a-d]\s*[.)!?]?\s*$)',
    caseSensitive: false,
  );

  static final RegExp _pinnedLastPattern = RegExp(
    r'^\s*(?:all|none|both|neither)\s+(?:of\s+)?(?:the\s+above|these|the\s+following)\b',
    caseSensitive: false,
  );

  /// Produces a web-safe 32-bit unsigned seed from [parts]. Identical across
  /// Dart VM, dart2js, and dart2wasm.
  static int seedFromStrings(List<String> parts) {
    var h = 2166136261;
    for (final part in parts) {
      for (var i = 0; i < part.length; i++) {
        // Max intermediate: 0xFFFFFFFF * 31 + 65535 < 2^37 << 2^53.
        h = ((h * 31) + part.codeUnitAt(i)) & 0xFFFFFFFF;
      }
      h = ((h * 31) + 0x7C) & 0xFFFFFFFF; // '|' delimiter
    }
    // Three xorshift32 avalanche rounds so adjacent IDs decorrelate completely.
    h = _xorshift32(h);
    h = _xorshift32(h);
    h = _xorshift32(h);
    return h;
  }

  /// Returns `displayOrder` where `displayOrder[displayIdx] == originalIdx`.
  ///
  /// - If any option references another option by letter (e.g. "Both A and B"),
  ///   returns identity order `[0, 1, ..., n-1]`.
  /// - If any option says "All of the above" / "None of the above", keeps those
  ///   options pinned at the end in their original relative order and shuffles
  ///   only the remaining options.
  static List<int> buildDisplayOrder(List<String> options, {required int seed}) {
    final n = options.length;
    final identity = [for (var i = 0; i < n; i++) i];
    if (n <= 1) return identity;

    if (options.any((opt) => _letterRefPattern.hasMatch(opt))) {
      return identity;
    }

    final shufflable = <int>[];
    final pinnedLast = <int>[];
    for (var i = 0; i < n; i++) {
      if (_pinnedLastPattern.hasMatch(options[i])) {
        pinnedLast.add(i);
      } else {
        shufflable.add(i);
      }
    }

    var state = _xorshift32(seed);
    for (var i = shufflable.length - 1; i > 0; i--) {
      state = _xorshift32(state);
      final j = state % (i + 1);
      final tmp = shufflable[i];
      shufflable[i] = shufflable[j];
      shufflable[j] = tmp;
    }

    return [...shufflable, ...pinnedLast];
  }

  /// Returns a NEW [Question] copy with options reordered and [correctIndex]
  /// updated to match. Never mutates [question] or its original options list.
  static Question shuffleQuestionCopy(Question question, {required int seed}) {
    final order = buildDisplayOrder(question.options, seed: seed);
    final reordered = [for (final origIdx in order) question.options[origIdx]];
    final newCorrectIndex = question.correctIndex >= 0 &&
            question.correctIndex < question.options.length
        ? order.indexOf(question.correctIndex)
        : question.correctIndex;

    return question.copyWith(
      options: reordered,
      correctIndex: newCorrectIndex,
    );
  }

  /// Pure unsigned 32-bit xorshift using strictly <= 32-bit bitwise operations
  /// (zero 53-bit JS float precision loss).
  static int _xorshift32(int state) {
    var x = state & 0xFFFFFFFF;
    if (x == 0) x = 0x9E3779B9;
    x = (x ^ ((x << 13) & 0xFFFFFFFF)) & 0xFFFFFFFF;
    x = (x ^ (x >>> 17)) & 0xFFFFFFFF;
    x = (x ^ ((x << 5) & 0xFFFFFFFF)) & 0xFFFFFFFF;
    return x;
  }
}
