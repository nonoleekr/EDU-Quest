import 'package:eduquest/models/question.dart';
import 'package:eduquest/models/study_guide.dart';
import 'package:eduquest/services/study_pack_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('StudyPackParser.sanitizeText', () {
    test('strips script tags, raw HTML, and javascript links while keeping Markdown', () {
      const dirty =
          'Key **concept** <script>alert("xss")</script> '
          'see [docs](javascript:alert(1)) and <b>bold</b>\u0000';
      final clean = StudyPackParser.sanitizeText(dirty);

      expect(clean, contains('Key **concept**'));
      expect(clean, contains('docs'));
      expect(clean, contains('bold'));
      expect(clean, isNot(contains('<script>')));
      expect(clean, isNot(contains('alert("xss")')));
      expect(clean, isNot(contains('javascript:')));
      expect(clean, isNot(contains('\u0000')));
    });
  });

  group('StudyPackParser.parseStructuredJson', () {
    test('parses grounded study pack and auto-collects citations from note quotes', () {
      final draft = StudyPackParser.parseStructuredJson(
        {
          'title': 'TCP vs UDP',
          'summary': 'TCP is connection-oriented while UDP is connectionless.',
          'notes': [
            {
              'heading': 'TCP Handshake',
              'body': 'Uses a three-way SYN, SYN-ACK, ACK handshake.',
              'sourceQuote': 'TCP establishes a reliable session using SYN, SYN-ACK, and ACK.',
            },
            'UDP skips handshakes for lower latency.',
          ],
          'questions': [
            {
              'text': 'Which transport protocol uses a three-way handshake?',
              'options': ['UDP', 'TCP', 'ICMP', 'ARP'],
              'correctIndex': 1,
              'explanation': 'TCP establishes a connection before sending data.',
            },
          ],
        },
        providerMode: StudyProviderMode.freePlan,
      );

      expect(draft.title, 'TCP vs UDP');
      expect(draft.summaryMd, contains('connection-oriented'));
      expect(draft.notes, hasLength(2));
      expect(draft.notes.first.sourceQuote, contains('SYN, SYN-ACK'));
      expect(draft.citations, hasLength(1));
      expect(draft.citations.first.label, 'TCP Handshake');
      expect(draft.questions, hasLength(1));
      expect(draft.questions.first.correctIndex, 1);
      expect(draft.warnings, isEmpty);
    });

    test('skips invalid questions (duplicate options, bad index, duplicates) with warnings', () {
      final existing = [
        Question(
          id: 'q-1',
          category: 'Net',
          text: 'What port does HTTPS use?',
          options: const ['80', '443', '22', '53'],
          correctIndex: 1,
          explanation: 'HTTPS defaults to TCP port 443.',
        ),
      ];

      final draft = StudyPackParser.parseStructuredJson(
        {
          'title': 'Network Ports',
          'summary': 'Common well-known ports.',
          'questions': [
            // Duplicate of existing question
            {
              'text': 'what port does https use?',
              'options': ['80', '443', '22', '53'],
              'correctIndex': 1,
            },
            // Duplicate options inside the same question
            {
              'text': 'Which port is DNS?',
              'options': ['53', '53', '80', '443'],
              'correctIndex': 0,
            },
            // Out-of-range correctIndex
            {
              'text': 'Which port is SSH?',
              'options': ['21', '22', '23', '25'],
              'correctIndex': 9,
            },
            // Valid question using letter answer
            {
              'text': 'Which port does SSH use by default?',
              'options': ['21', '22', '23', '25'],
              'correct': 'B',
              'explanation': 'SSH defaults to port 22.',
            },
          ],
        },
        providerMode: StudyProviderMode.byokGemini,
        existingQuestions: existing,
      );

      expect(draft.questions, hasLength(1));
      expect(draft.questions.first.text, 'Which port does SSH use by default?');
      expect(draft.questions.first.correctIndex, 1);
      expect(draft.warnings, hasLength(3));
      expect(draft.warnings[0], contains('already exists'));
      expect(draft.warnings[1], contains('unique'));
      expect(draft.warnings[2], contains('valid correct answer'));
    });

    test('throws FormatException when payload has neither study content nor valid questions', () {
      expect(
        () => StudyPackParser.parseStructuredJson(
          {'title': 'Empty', 'questions': []},
          providerMode: StudyProviderMode.notebooklmImport,
        ),
        throwsFormatException,
      );
    });
  });
}
