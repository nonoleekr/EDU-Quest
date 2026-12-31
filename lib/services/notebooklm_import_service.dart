import 'dart:convert';

import '../models/question.dart';
import '../models/study_guide.dart';
import 'question_transfer_service.dart';
import 'study_pack_parser.dart';

/// Day-1 zero-API-cost companion bridge for Google NotebookLM and plain-text
/// study material extraction (.txt / .md / pasted text).
class NotebookLmImportService {
  static const int minSourceChars = 200;
  static const int freePlanMaxSourceChars = 15000;
  static const int byokMaxSourceChars = 25000;

  /// One-click prompt template users paste into NotebookLM to get structured
  /// JSON that EduQuest imports deterministically.
  static const String companionPromptTemplate = '''
Using ONLY the uploaded sources in this notebook, create an EduQuest Study Pack as a single valid JSON code block with NO extra keys:

```json
{
  "title": "Short topic title",
  "summary": "2-4 sentence overview grounded strictly in the sources.",
  "notes": [
    {
      "heading": "Key concept heading",
      "body": "Concise study note explaining the concept.",
      "sourceQuote": "Short verbatim quote copied directly from the source."
    }
  ],
  "questions": [
    {
      "text": "Clear multiple-choice question?",
      "options": ["Option A", "Option B", "Option C", "Option D"],
      "correctIndex": 0,
      "explanation": "Why the correct option is right, referencing the source."
    }
  ]
}
```

Rules:
- Generate 4 to 8 study notes and 5 to 10 multiple-choice questions.
- Every question MUST have exactly 4 distinct options and correctIndex between 0 and 3.
- Do not invent facts outside the uploaded sources.
''';

  /// Reads and validates a `.txt` or `.md` source file from raw bytes.
  static String extractSourceTextFromBytes(
    List<int> bytes, {
    required String fileName,
    int maxChars = freePlanMaxSourceChars,
  }) {
    final lower = fileName.trim().toLowerCase();
    if (lower.endsWith('.pdf')) {
      throw const FormatException(
        'PDF extraction is coming in the next update. Paste the text or upload a .txt or .md file for now.',
      );
    }
    if (!lower.endsWith('.txt') && !lower.endsWith('.md') && !lower.endsWith('.markdown')) {
      throw const FormatException(
        'Unsupported file type. Upload a .txt or .md file, or paste your study notes directly.',
      );
    }
    final decoded = QuestionTransferService.decode(bytes);
    return validateSourceText(decoded, maxChars: maxChars);
  }

  /// Normalizes and validates pasted or file-extracted study material before
  /// sending it to an AI provider or importer.
  static String validateSourceText(
    String rawText, {
    int maxChars = freePlanMaxSourceChars,
  }) {
    final normalized = rawText
        .replaceFirst('\uFEFF', '')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll('\u0000', '')
        .trim();

    if (normalized.length < minSourceChars) {
      throw const FormatException(
        'Add at least $minSourceChars characters of study material so EduQuest can build grounded notes and questions.',
      );
    }
    if (normalized.length > maxChars) {
      throw FormatException(
        'Study material is ${normalized.length} characters (limit: $maxChars). Trim the source text or switch to BYOK for longer sources.',
      );
    }
    return normalized;
  }

  /// Parses NotebookLM output pasted as raw JSON, fenced ```json``` inside
  /// Markdown, a plain JSON question array, or structured Markdown sections.
  static StudyPackDraft parseOutput(
    String rawInput, {
    List<Question> existingQuestions = const [],
  }) {
    final text = rawInput.replaceFirst('\uFEFF', '').trim();
    if (text.isEmpty) {
      throw const FormatException('Paste NotebookLM output before importing.');
    }

    // 1. Try fenced JSON code block (common when NotebookLM wraps JSON in prose).
    final fencedJson = _extractFencedJson(text);
    if (fencedJson != null) {
      return _parseJsonPayload(fencedJson, existingQuestions: existingQuestions);
    }
    if (RegExp(r'```json\b', caseSensitive: false).hasMatch(text)) {
      throw const FormatException(
        'The JSON code block is incomplete (missing closing ```). Copy the full response from NotebookLM and try again.',
      );
    }

    // 2. Try raw JSON object or array.
    if (text.startsWith('{') || text.startsWith('[')) {
      return _parseJsonPayload(text, existingQuestions: existingQuestions);
    }

    // 3. Fall back to deterministic structured Markdown parsing.
    return _parseStructuredMarkdown(text, existingQuestions: existingQuestions);
  }

  static String? _extractFencedJson(String text) {
    final match = RegExp(
      r'```(?:json)?\s*\r?\n([\s\S]*?)```',
      caseSensitive: false,
    ).firstMatch(text);
    if (match == null) return null;
    final body = match.group(1)?.trim() ?? '';
    if (body.startsWith('{') || body.startsWith('[')) {
      return body;
    }
    return null;
  }

  static StudyPackDraft _parseJsonPayload(
    String jsonText, {
    required List<Question> existingQuestions,
  }) {
    final Object? decoded;
    try {
      decoded = jsonDecode(jsonText);
    } on FormatException {
      throw const FormatException(
        'The pasted JSON is incomplete or invalid. Copy the full JSON block from NotebookLM and try again.',
      );
    }

    if (decoded is Map) {
      return StudyPackParser.parseStructuredJson(
        Map<String, dynamic>.from(decoded),
        providerMode: StudyProviderMode.notebooklmImport,
        existingQuestions: existingQuestions,
      );
    }

    if (decoded is List) {
      final imported = QuestionTransferService.parse(
        jsonText,
        existing: existingQuestions,
      );
      if (imported.questions.isEmpty) {
        throw const FormatException(
          'No valid 4-option questions were found in the JSON array.',
        );
      }
      return StudyPackDraft(
        title: 'Imported NotebookLM Quiz',
        summaryMd: '',
        notes: const [],
        citations: const [],
        questions: imported.questions,
        warnings: imported.problems,
        providerMode: StudyProviderMode.notebooklmImport,
      );
    }

    throw const FormatException(
      'Expected a JSON study pack object or a JSON list of questions.',
    );
  }

  static StudyPackDraft _parseStructuredMarkdown(
    String text, {
    required List<Question> existingQuestions,
  }) {
    final lines = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
    String title = 'NotebookLM Study Guide';
    final summaryLines = <String>[];
    final noteLines = <String>[];
    final questionLines = <String>[];

    var section = _MdSection.preamble;
    var hasRecognisedHeading = false;

    for (final line in lines) {
      final trimmed = line.trim();
      final h1 = RegExp(r'^#\s+(.+)$').firstMatch(trimmed);
      if (h1 != null && section == _MdSection.preamble) {
        title = StudyPackParser.sanitizeText(h1.group(1)!);
        continue;
      }

      final heading = RegExp(r'^#{2,3}\s+(.+)$').firstMatch(trimmed);
      if (heading != null) {
        final name = heading.group(1)!.trim().toLowerCase();
        if (name.contains('summary') || name.contains('overview')) {
          section = _MdSection.summary;
          hasRecognisedHeading = true;
          continue;
        }
        if (name.contains('note') || name.contains('key point') || name.contains('concept')) {
          section = _MdSection.notes;
          hasRecognisedHeading = true;
          continue;
        }
        if (name.contains('question') || name.contains('quiz') || name.contains('mcq')) {
          section = _MdSection.questions;
          hasRecognisedHeading = true;
          continue;
        }
      }

      switch (section) {
        case _MdSection.preamble:
          if (trimmed.isNotEmpty) summaryLines.add(line);
        case _MdSection.summary:
          summaryLines.add(line);
        case _MdSection.notes:
          noteLines.add(line);
        case _MdSection.questions:
          questionLines.add(line);
      }
    }

    final parsedNotes = _parseMarkdownNotes(noteLines);
    final rawQuestions = _parseMarkdownQuestions(questionLines);
    if (!hasRecognisedHeading && rawQuestions.isEmpty) {
      throw const FormatException(
        'No questions found. Copy the prompt above into NotebookLM, then paste its whole reply here.',
      );
    }

    final summary = StudyPackParser.sanitizeText(summaryLines.join('\n'));

    return StudyPackParser.parseStructuredJson(
      {
        'title': title,
        'summary': summary,
        'notes': [for (final n in parsedNotes) n.toJson()],
        'questions': rawQuestions,
      },
      providerMode: StudyProviderMode.notebooklmImport,
      existingQuestions: existingQuestions,
    );
  }

  static List<StudyNote> _parseMarkdownNotes(List<String> lines) {
    final notes = <StudyNote>[];
    final bulletPattern = RegExp(r'^\s*[-*]\s+(.+)$');
    final boldHeading = RegExp(r'^\*\*(.+?)\*\*\s*[:\-–]?\s*(.*)$');
    final quotePattern = RegExp(r'^\s*>\s*"?(.+?)"?\s*$');

    for (final line in lines) {
      final quoteMatch = quotePattern.firstMatch(line);
      if (quoteMatch != null && notes.isNotEmpty) {
        final quote = StudyPackParser.sanitizeText(quoteMatch.group(1)!);
        if (quote.isNotEmpty) {
          notes[notes.length - 1] = notes.last.copyWith(sourceQuote: quote);
        }
        continue;
      }

      final bulletMatch = bulletPattern.firstMatch(line);
      if (bulletMatch != null) {
        final content = bulletMatch.group(1)!.trim();
        final boldMatch = boldHeading.firstMatch(content);
        if (boldMatch != null) {
          final cleanedHeading = StudyPackParser.sanitizeText(boldMatch.group(1)!)
              .replaceAll(RegExp(r'[:\-–\s]+$'), '');
          notes.add(
            StudyNote(
              heading: cleanedHeading,
              body: StudyPackParser.sanitizeText(boldMatch.group(2)!),
            ),
          );
        } else {
          notes.add(
            StudyNote(
              heading: '',
              body: StudyPackParser.sanitizeText(content),
            ),
          );
        }
      }
    }
    return notes;
  }

  static List<Map<String, dynamic>> _parseMarkdownQuestions(List<String> lines) {
    final results = <Map<String, dynamic>>[];
    final questionStart = RegExp(r'^\s*(?:Q?\d+[.)]|Question\s+\d+\s*[:.])\s*(.+)$', caseSensitive: false);
    final optionLine = RegExp(r'^\s*(?:[-*]\s+)?([A-D])[.)\]:]\s*(.+)$', caseSensitive: false);
    final answerLine = RegExp(r'^\s*(?:\*\*)?(?:Answer|Correct(?:\s+Answer)?)(?:\*\*)?\s*[:\-]\s*(.+)$', caseSensitive: false);
    final explanationLine = RegExp(r'^\s*(?:\*\*)?(?:Explanation|Rationale)(?:\*\*)?\s*[:\-]\s*(.+)$', caseSensitive: false);

    String? currentText;
    final currentOptions = <String>[];
    String? currentAnswer;
    String currentExplanation = '';

    void flush() {
      if (currentText == null) return;
      results.add({
        'text': currentText,
        'options': List<String>.from(currentOptions),
        'correct': currentAnswer ?? '',
        'explanation': currentExplanation,
      });
      currentText = null;
      currentOptions.clear();
      currentAnswer = null;
      currentExplanation = '';
    }

    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;

      final qMatch = questionStart.firstMatch(trimmed);
      if (qMatch != null) {
        flush();
        currentText = qMatch.group(1)!.replaceAll(RegExp(r'^\*\*|\*\*$'), '').trim();
        continue;
      }

      if (currentText == null) continue;

      final optMatch = optionLine.firstMatch(trimmed);
      if (optMatch != null) {
        currentOptions.add(optMatch.group(2)!.trim());
        continue;
      }

      final ansMatch = answerLine.firstMatch(trimmed);
      if (ansMatch != null) {
        currentAnswer = ansMatch.group(1)!.replaceAll('*', '').trim();
        continue;
      }

      final expMatch = explanationLine.firstMatch(trimmed);
      if (expMatch != null) {
        currentExplanation = expMatch.group(1)!.replaceAll('*', '').trim();
      }
    }
    flush();

    return results;
  }
}

enum _MdSection { preamble, summary, notes, questions }
