import 'dart:convert';
import 'dart:io';

import 'package:eduquest/data/repositories/quiz_repository.dart';
import 'package:eduquest/models/question.dart';
import 'package:eduquest/services/question_transfer_service.dart';
import 'package:flutter_test/flutter_test.dart';

Question _question(String text, {int correct = 0, String explanation = '', int order = 0}) => Question(
      id: 'id-$text',
      category: 'Science',
      text: text,
      options: const ['One, two', 'Say "hi"', 'Line\nbreak', '4'],
      correctIndex: correct,
      explanation: explanation,
      orderIndex: order,
    );

void main() {
  group('QuestionTransferService', () {
    test('exported CSV and JSON import back unchanged', () {
      final original = [
        _question('First, with comma?', correct: 2, explanation: 'Because "so".'),
        _question('Second?', correct: 3),
      ];
      for (final text in [
        QuestionTransferService.exportCsv(original),
        QuestionTransferService.exportJson(original),
      ]) {
        final result = QuestionTransferService.parse(text);
        expect(result.problems, isEmpty);
        expect(result.questions.map((q) => q.text), original.map((q) => q.text));
        expect(result.questions.map((q) => q.options), original.map((q) => q.options));
        expect(result.questions.map((q) => q.correctIndex), [2, 3]);
        expect(result.questions.first.explanation, 'Because "so".');
      }
    });

    test('reads the bundled question bank format', () {
      final raw = File('assets/data/questions.json').readAsStringSync();
      final result = QuestionTransferService.parse(raw);
      expect(result.problems, isEmpty);
      expect(result.questions.length, (jsonDecode(raw) as List).length);
    });

    test('reads cells pasted from a spreadsheet, in any column order', () {
      final result = QuestionTransferService.parse(
        '\uFEFFCorrect\tQuestion\tOption A\tOption B\tOption C\tOption D\r\n'
        'b\tCapital of Malaysia?\tPenang\tKuala Lumpur\tIpoh\tMelaka\r\n\r\n',
      );
      expect(result.problems, isEmpty);
      expect(result.questions.single.correctIndex, 1);
      expect(result.questions.single.explanation, '');
    });

    test('skips bad rows and duplicates and says which and why', () {
      final result = QuestionTransferService.parse(
        'Question,Option A,Option B,Option C,Option D,Correct\n'
        'Good?,1,2,3,4,A\n'
        ' good? ,1,2,3,4,A\n'
        'Existing?,1,2,3,4,A\n'
        'Blank option?,1,,3,4,A\n'
        'Bad answer?,1,2,3,4,E\n',
        existing: [_question('existing?')],
      );
      expect(result.questions.map((q) => q.text), ['Good?']);
      expect(result.problems, hasLength(4));
      expect(result.problems[0], allOf(startsWith('Question 2:'), contains('already exists')));
      expect(result.problems[1], startsWith('Question 3:'));
      expect(result.problems[2], allOf(startsWith('Question 4:'), contains('options')));
      expect(result.problems[3], allOf(startsWith('Question 5:'), contains('correct answer')));
    });

    test('requires the four options that the question editor supports', () {
      String json(int count) => jsonEncode([
            {'text': 'How many?', 'options': List.generate(count, (i) => '$i'), 'correctIndex': 0},
          ]);
      expect(QuestionTransferService.parse(json(4)).questions, hasLength(1));
      for (final count in [2, 5]) {
        final result = QuestionTransferService.parse(json(count));
        expect(result.questions, isEmpty);
        expect(result.problems.single, contains('4 answer options'));
      }
    });

    test('malformed JSON entries are reported instead of throwing', () {
      final result = QuestionTransferService.parse(
        '[3, {"text": 5}, {"text": "T", "options": ["1","2","3",4], "correctIndex": "0"}]',
      );
      expect(result.questions, isEmpty);
      expect(result.problems, hasLength(3));
    });

    test('unreadable input explains what is expected', () {
      for (final text in ['', '[]', '[{', '{"a": 1}', 'just some text', 'Question,Correct\nQ,A',
          'Question,Option A,Option B,Option C,Option D,Correct\n"unclosed,1,2,3,4,A']) {
        expect(() => QuestionTransferService.parse(text), throwsFormatException, reason: text);
      }
    });

    test('decodes both UTF-8 and older Excel files', () {
      expect(QuestionTransferService.decode(utf8.encode('café')), 'café');
      expect(QuestionTransferService.decode(latin1.encode('café')), 'café');
      expect(QuestionTransferService.decode([0x93, 0x48, 0x69, 0x94, 0x20, 0x96, 0x20, 0x80, 0x35]), '\u201CHi\u201D \u2013 \u20AC5');
    });
  });

  test('imported questions follow the existing ones with distinct ids', () async {
    final repo = LocalQuizRepository();
    final before = await repo.getQuizQuestions('quiz-sample-101');
    await repo.addQuizQuestions('quiz-sample-101', [_question('A?'), _question('B?')]);
    final after = await repo.getQuizQuestions('quiz-sample-101');
    expect(after.map((q) => q.text).skip(before.length), ['A?', 'B?']);
    expect(after.map((q) => q.id).toSet(), hasLength(after.length));
    expect(after.map((q) => q.orderIndex), List.generate(after.length, (i) => i));
  });
}
