import 'dart:convert';

import '../models/question.dart';
import 'quiz_authoring_service.dart';

/// The outcome of reading an import: questions ready to save, plus a
/// teacher-readable reason for each one that was skipped.
class QuestionImport {
  const QuestionImport({required this.questions, required this.problems});

  final List<Question> questions;
  final List<String> problems;
}

/// Reads and writes question banks as CSV or JSON. JSON uses the same shape as
/// the bundled `assets/data/questions.json`.
class QuestionTransferService {
  /// The question editor works with exactly four options.
  static const optionCount = 4;
  static const maxQuestions = 500;
  static const _letters = ['A', 'B', 'C', 'D'];
  static const csvHeader = 'Question,Option A,Option B,Option C,Option D,Correct,Explanation';

  static String exportCsv(List<Question> questions) {
    final buffer = StringBuffer('$csvHeader\n');
    for (final q in questions) {
      buffer.writeln([
        q.text,
        for (var i = 0; i < optionCount; i++) i < q.options.length ? q.options[i] : '',
        q.correctIndex >= 0 && q.correctIndex < optionCount ? _letters[q.correctIndex] : '',
        q.explanation,
      ].map(QuizAuthoringService.escapeCsv).join(','));
    }
    return buffer.toString();
  }

  static String exportJson(List<Question> questions) => const JsonEncoder.withIndent('  ').convert([
        for (final q in questions)
          {
            'category': q.category,
            'text': q.text,
            'options': q.options,
            'correctIndex': q.correctIndex,
            'explanation': q.explanation,
          },
      ]);

  /// Windows-1252 characters for bytes 0x80 to 0x9F, where Latin-1 has control codes.
  static const _windows1252 = '\u20AC\uFFFD\u201A\u0192\u201E\u2026\u2020\u2021\u02C6\u2030\u0160\u2039\u0152\uFFFD\u017D\uFFFD'
      '\uFFFD\u2018\u2019\u201C\u201D\u2022\u2013\u2014\u02DC\u2122\u0161\u203A\u0153\uFFFD\u017E\u0178';

  /// Excel on Windows still saves plain "CSV" files as Windows-1252.
  static String decode(List<int> bytes) {
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return String.fromCharCodes([
        for (final byte in bytes)
          byte >= 0x80 && byte <= 0x9F ? _windows1252.codeUnitAt(byte - 0x80) : byte,
      ]);
    }
  }

  /// Throws a [FormatException] with a teacher-readable message when the text
  /// as a whole cannot be read. Problems with single questions are returned.
  static QuestionImport parse(String input, {List<Question> existing = const []}) {
    final text = input.replaceFirst('\uFEFF', '').trim();
    if (text.isEmpty) throw const FormatException('There is nothing to import yet.');

    final drafts = text.startsWith('[') || text.startsWith('{') ? _readJson(text) : _readCsv(text);
    if (drafts.isEmpty) throw const FormatException('No questions were found.');
    if (drafts.length > maxQuestions) {
      throw const FormatException('Import up to $maxQuestions questions at a time.');
    }

    final questions = <Question>[];
    final problems = <String>[];
    for (final (index, draft) in drafts.indexed) {
      final problem = draft == null
          ? 'The question could not be read.'
          : draft.options.length != optionCount
              ? 'A question needs $optionCount answer options.'
              : QuizAuthoringService.validateQuestionDraft(
                  text: draft.text,
                  options: draft.options,
                  correctIndex: draft.correctIndex,
                  existing: [...existing, ...questions],
                );
      if (problem == null) {
        questions.add(draft!);
      } else {
        problems.add('Question ${index + 1}: $problem');
      }
    }
    return QuestionImport(questions: questions, problems: problems);
  }

  static Question _draft(String text, List<String> options, int correctIndex, String explanation) =>
      Question(
        id: '',
        category: '',
        text: text.trim(),
        options: [for (final option in options) option.trim()],
        correctIndex: correctIndex,
        explanation: explanation.trim(),
      );

  static List<Question?> _readJson(String text) {
    final Object? data;
    try {
      data = jsonDecode(text);
    } on FormatException {
      throw const FormatException('This is not valid JSON.');
    }
    if (data is! List) throw const FormatException('The JSON must be a list of questions.');
    return [
      for (final entry in data)
        switch (entry) {
          {
            'text': final String text,
            'options': final List<dynamic> options,
            'correctIndex': final int correctIndex,
          }
              when options.every((option) => option is String) =>
            _draft(
              text,
              options.cast<String>(),
              correctIndex,
              entry['explanation'] is String ? entry['explanation'] as String : '',
            ),
          _ => null,
        },
    ];
  }

  static List<Question?> _readCsv(String text) {
    // Cells copied from a spreadsheet are tab-separated, and some regions save
    // CSV files with semicolons.
    final firstLine = text.split('\n').first;
    final delimiter = [',', '\t', ';'].reduce(
      (a, b) => b.allMatches(firstLine).length > a.allMatches(firstLine).length ? b : a,
    );
    final rows = _splitRows(text, delimiter);
    final header = [for (final cell in rows.first) cell.trim().toLowerCase()];
    final columns = [
      for (final name in ['question', 'option a', 'option b', 'option c', 'option d', 'correct'])
        header.indexOf(name),
    ];
    if (columns.contains(-1)) {
      throw const FormatException('The first row must contain these columns: $csvHeader');
    }
    final explanation = header.indexOf('explanation');

    return [
      for (final row in rows.skip(1))
        if (row.any((cell) => cell.trim().isNotEmpty))
          () {
            String cell(int column) => column >= 0 && column < row.length ? row[column] : '';
            return _draft(
              cell(columns[0]),
              [for (final column in columns.sublist(1, 5)) cell(column)],
              _letters.indexOf(cell(columns[5]).trim().toUpperCase()),
              cell(explanation),
            );
          }(),
    ];
  }

  static List<List<String>> _splitRows(String text, String delimiter) {
    final rows = <List<String>>[];
    var row = <String>[];
    final cell = StringBuffer();
    var quoted = false;

    void endCell() {
      row.add(cell.toString());
      cell.clear();
    }

    for (var i = 0; i < text.length; i++) {
      final char = text[i];
      if (quoted) {
        if (char != '"') {
          cell.write(char);
        } else if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else if (char == '"' && cell.isEmpty) {
        quoted = true;
      } else if (char == delimiter) {
        endCell();
      } else if (char == '\n') {
        endCell();
        rows.add(row);
        row = [];
      } else if (char != '\r') {
        cell.write(char);
      }
    }
    if (quoted) throw const FormatException('A quotation mark is never closed.');
    endCell();
    rows.add(row);
    return rows;
  }
}
