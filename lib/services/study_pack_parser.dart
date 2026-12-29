import '../models/question.dart';
import '../models/study_guide.dart';
import 'question_transfer_service.dart';
import 'quiz_authoring_service.dart';

/// Deterministic validator and sanitizer for AI-generated and NotebookLM-imported
/// study packs. Delegates core MCQ validation and duplicate checks to
/// [QuizAuthoringService] so validation rules live in one place.
class StudyPackParser {
  static const int maxNotes = 40;
  static const int maxCitations = 40;
  static const int maxQuestions = 50;

  static const _letters = ['A', 'B', 'C', 'D'];

  static final _scriptBlock = RegExp(
    r'<\s*(script|style|iframe|object|embed)\b[^>]*>[\s\S]*?<\s*/\s*\1\s*>',
    caseSensitive: false,
  );
  static final _htmlTag = RegExp(r'</?[a-zA-Z][^>]*>');
  static final _unsafeMarkdownLink = RegExp(
    r'\[([^\]]+)\]\(\s*(?:javascript|vbscript|data)\s*:[^)]*\)',
    caseSensitive: false,
  );
  static final _unsafeRawScheme = RegExp(
    r'\b(?:javascript|vbscript)\s*:',
    caseSensitive: false,
  );
  static final _controlChars = RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]');

  /// Strips unsafe HTML/script tags, dangerous link schemes, and control chars
  /// while keeping plain text and readable Markdown intact.
  static String sanitizeText(String input) {
    var out = input.replaceAll(_controlChars, '');
    out = out.replaceAll(_scriptBlock, '');
    out = out.replaceAllMapped(_unsafeMarkdownLink, (m) => m.group(1) ?? '');
    out = out.replaceAll(_htmlTag, '');
    out = out.replaceAll(_unsafeRawScheme, '');
    return out.trim();
  }

  /// Parses a structured JSON map into a validated [StudyPackDraft].
  ///
  /// Invalid individual questions are skipped with clear reasons in
  /// [StudyPackDraft.warnings]. Throws [FormatException] if the payload
  /// contains neither study content nor valid questions.
  static StudyPackDraft parseStructuredJson(
    Map<String, dynamic> data, {
    required String providerMode,
    List<Question> existingQuestions = const [],
    String fallbackTitle = 'Study Guide',
  }) {
    final rawTitle = data['title'] is String ? sanitizeText(data['title'] as String) : '';
    final title = rawTitle.isEmpty ? fallbackTitle : rawTitle;

    final rawSummary = data['summary'] ?? data['summary_md'] ?? data['summaryMd'];
    final summaryMd = rawSummary is String ? sanitizeText(rawSummary) : '';

    final warnings = <String>[];
    final notes = _parseNotes(data['notes'] ?? data['study_notes'], warnings);
    final citations = _parseCitations(data['citations'], notes);

    final rawQuestions = data['questions'] ?? data['quiz'];
    var questions = const <Question>[];
    if (rawQuestions is List) {
      final result = validateQuestionList(
        rawQuestions,
        existing: existingQuestions,
      );
      questions = result.questions;
      warnings.addAll(result.problems);
    } else if (rawQuestions != null) {
      warnings.add('Questions section was ignored because it was not a list.');
    }

    if (summaryMd.isEmpty && notes.isEmpty && questions.isEmpty) {
      throw const FormatException(
        'No usable summary, study notes, or valid questions were found.',
      );
    }

    return StudyPackDraft(
      title: title,
      summaryMd: summaryMd,
      notes: notes,
      citations: citations,
      questions: questions,
      warnings: warnings,
      providerMode: providerMode,
    );
  }

  /// Validates a list of raw JSON question maps into 4-option MCQs with
  /// unique options, valid correct index, and duplicate detection.
  static QuestionImport validateQuestionList(
    List<dynamic> rawQuestions, {
    List<Question> existing = const [],
    int limit = maxQuestions,
  }) {
    if (rawQuestions.length > limit) {
      throw FormatException('Import up to $limit questions per study pack.');
    }

    final questions = <Question>[];
    final problems = <String>[];

    for (final (index, entry) in rawQuestions.indexed) {
      final label = 'Question ${index + 1}';
      if (entry is! Map) {
        problems.add('$label: The question could not be read.');
        continue;
      }

      final map = Map<String, dynamic>.from(entry);
      final rawText = map['text'] ?? map['question'] ?? map['prompt'];
      final rawOptions = map['options'] ?? map['choices'];
      final rawCorrect = map['correctIndex'] ?? map['correct_index'] ?? map['correct'] ?? map['answer'];
      final rawExplanation = map['explanation'] ?? map['rationale'] ?? '';
      final rawCategory = map['category'];

      if (rawText is! String || rawOptions is! List) {
        problems.add('$label: Missing question text or answer options.');
        continue;
      }
      if (!rawOptions.every((o) => o is String)) {
        problems.add('$label: All answer options must be plain text.');
        continue;
      }

      final text = sanitizeText(rawText);
      final options = [for (final opt in rawOptions.cast<String>()) sanitizeText(opt)];
      final explanation = rawExplanation is String ? sanitizeText(rawExplanation) : '';
      final category = rawCategory is String ? sanitizeText(rawCategory) : '';
      final correctIndex = _parseCorrectIndex(rawCorrect, options);

      if (options.length != QuestionTransferService.optionCount) {
        problems.add(
          '$label: A question needs ${QuestionTransferService.optionCount} answer options.',
        );
        continue;
      }

      final uniqueNormalized = {for (final opt in options) opt.toLowerCase()};
      if (uniqueNormalized.length != options.length) {
        problems.add('$label: Answer options must be unique.');
        continue;
      }

      final validationError = QuizAuthoringService.validateQuestionDraft(
        text: text,
        options: options,
        correctIndex: correctIndex,
        existing: [...existing, ...questions],
      );
      if (validationError != null) {
        problems.add('$label: $validationError');
        continue;
      }

      questions.add(
        Question(
          id: '',
          category: category,
          text: text,
          options: options,
          correctIndex: correctIndex,
          explanation: explanation,
        ),
      );
    }

    return QuestionImport(questions: questions, problems: problems);
  }

  static int _parseCorrectIndex(Object? raw, List<String> options) {
    if (raw is int) return raw;
    if (raw is num && raw == raw.roundToDouble()) return raw.toInt();
    if (raw is String) {
      final trimmed = raw.trim();
      final asInt = int.tryParse(trimmed);
      if (asInt != null) return asInt;
      final letterIdx = _letters.indexOf(trimmed.toUpperCase());
      if (letterIdx >= 0) return letterIdx;
      // Match option letter prefixes like "Option B" or "B)"
      final match = RegExp(r'^(?:option\s+)?([A-D])(?:[.)\]:])?$', caseSensitive: false)
          .firstMatch(trimmed);
      if (match != null) {
        return _letters.indexOf(match.group(1)!.toUpperCase());
      }
      // Fall back to exact match against one of the options.
      final exact = options.indexWhere((o) => o.toLowerCase() == trimmed.toLowerCase());
      if (exact >= 0) return exact;
    }
    return -1;
  }

  static List<StudyNote> _parseNotes(Object? raw, List<String> warnings) {
    if (raw == null) return const [];
    if (raw is! List) {
      warnings.add('Study notes section was ignored because it was not a list.');
      return const [];
    }

    final notes = <StudyNote>[];
    for (final item in raw) {
      if (notes.length >= maxNotes) {
        warnings.add('Only the first $maxNotes study notes were kept.');
        break;
      }
      if (item is String) {
        final cleaned = sanitizeText(item);
        if (cleaned.isNotEmpty) {
          notes.add(StudyNote(heading: '', body: cleaned));
        }
      } else if (item is Map) {
        final map = Map<String, dynamic>.from(item);
        final heading = sanitizeText((map['heading'] ?? map['title'] ?? '').toString());
        final body = sanitizeText((map['body'] ?? map['content'] ?? map['text'] ?? '').toString());
        final rawQuote = map['sourceQuote'] ?? map['source_quote'] ?? map['quote'];
        final quote = rawQuote is String ? sanitizeText(rawQuote) : '';
        if (heading.isNotEmpty || body.isNotEmpty) {
          notes.add(
            StudyNote(
              heading: heading,
              body: body.isEmpty ? heading : body,
              sourceQuote: quote.isEmpty ? null : quote,
            ),
          );
        }
      }
    }
    return notes;
  }

  static List<StudyCitation> _parseCitations(Object? raw, List<StudyNote> notes) {
    final citations = <StudyCitation>[];
    final seenQuotes = <String>{};

    void addUnique(String label, String quote) {
      if (citations.length >= maxCitations) return;
      final cleanQuote = sanitizeText(quote);
      if (cleanQuote.isEmpty) return;
      final key = cleanQuote.toLowerCase();
      if (seenQuotes.add(key)) {
        final cleanLabel = sanitizeText(label);
        citations.add(
          StudyCitation(
            label: cleanLabel.isEmpty ? 'Source ${citations.length + 1}' : cleanLabel,
            quote: cleanQuote,
          ),
        );
      }
    }

    if (raw is List) {
      for (final item in raw) {
        if (item is String) {
          addUnique('Source ${citations.length + 1}', item);
        } else if (item is Map) {
          final map = Map<String, dynamic>.from(item);
          addUnique(
            (map['label'] ?? map['source'] ?? '').toString(),
            (map['quote'] ?? map['text'] ?? '').toString(),
          );
        }
      }
    }

    for (final (index, note) in notes.indexed) {
      if (note.sourceQuote != null && note.sourceQuote!.isNotEmpty) {
        final label = note.heading.isNotEmpty ? note.heading : 'Note ${index + 1}';
        addUnique(label, note.sourceQuote!);
      }
    }

    return citations;
  }
}
