import 'dart:convert';

import 'package:eduquest/models/study_guide.dart';
import 'package:eduquest/services/notebooklm_import_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('NotebookLmImportService.parseOutput', () {
    test('parses fenced JSON block wrapped in NotebookLM prose', () {
      const pasted = '''
Sure! Here is your grounded EduQuest study pack:

```json
{
  "title": "Public Key Cryptography",
  "summary": "Asymmetric cryptography uses a public/private key pair.",
  "notes": [
    {
      "heading": "Key Pairs",
      "body": "Data encrypted with a public key can only be decrypted with the matching private key.",
      "sourceQuote": "A message encrypted with the recipient's public key requires their private key to decrypt."
    }
  ],
  "questions": [
    {
      "text": "Which key decrypts a message encrypted with Alice's public key?",
      "options": ["Alice's public key", "Alice's private key", "Bob's private key", "A shared session key"],
      "correctIndex": 1,
      "explanation": "Only Alice's private key can decrypt messages encrypted with her public key."
    }
  ]
}
```

Let me know if you want more questions!
''';

      final draft = NotebookLmImportService.parseOutput(pasted);

      expect(draft.providerMode, StudyProviderMode.notebooklmImport);
      expect(draft.title, 'Public Key Cryptography');
      expect(draft.notes, hasLength(1));
      expect(draft.citations, hasLength(1));
      expect(draft.questions, hasLength(1));
      expect(draft.questions.first.correctIndex, 1);
      expect(draft.warnings, isEmpty);
    });

    test('parses structured Markdown when NotebookLM ignores JSON formatting', () {
      const markdown = '''
# TLS Handshake Overview

## Summary
TLS provides confidentiality and integrity over insecure networks.

## Study Notes
- **Server Certificate:** The server proves its identity using an X.509 certificate.
  > "Clients verify the server certificate against trusted Certificate Authorities."
- **Session Keys:** Symmetric keys are negotiated for fast bulk encryption.

## Questions
1. Why does TLS switch to symmetric encryption after the handshake?
A) Asymmetric encryption cannot encrypt numbers
B) Symmetric encryption is much faster for bulk data
C) Certificates expire after one packet
D) TCP requires symmetric keys
Answer: B
Explanation: Asymmetric crypto is used for key exchange, while symmetric crypto handles bulk traffic efficiently.
''';

      final draft = NotebookLmImportService.parseOutput(markdown);

      expect(draft.title, 'TLS Handshake Overview');
      expect(draft.summaryMd, contains('confidentiality and integrity'));
      expect(draft.notes, hasLength(2));
      expect(draft.notes.first.heading, 'Server Certificate');
      expect(draft.notes.first.sourceQuote, contains('Certificate Authorities'));
      expect(draft.questions, hasLength(1));
      expect(draft.questions.first.correctIndex, 1);
      expect(draft.questions.first.explanation, contains('bulk traffic'));
    });

    test('parses plain JSON question arrays by delegating to QuestionTransferService', () {
      const arrayJson = '''
[
  {
    "text": "What does CIA stand for in security?",
    "options": ["Confidentiality, Integrity, Availability", "Control, Identity, Access", "Cipher, Index, Audit", "Code, Input, Auth"],
    "correctIndex": 0,
    "explanation": "The CIA triad is Confidentiality, Integrity, and Availability."
  }
]
''';

      final draft = NotebookLmImportService.parseOutput(arrayJson);

      expect(draft.questions, hasLength(1));
      expect(draft.questions.first.correctIndex, 0);
      expect(draft.warnings, isEmpty);
    });

    test('throws clear error on truncated JSON block', () {
      const broken = '```json\n{"title": "Cut off"';
      expect(() => NotebookLmImportService.parseOutput(broken), throwsFormatException);
    });

    test('rejects unstructured plain prose without recognised headings or questions', () {
      const prose = '1/2 + 1/4 = 3/4. Here are my raw notes pasted without using the prompt.';
      expect(
        () => NotebookLmImportService.parseOutput(prose),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('No questions found'),
          ),
        ),
      );
    });

    test('allows notes-only structured Markdown with recognised headings', () {
      const notesOnly = '''
# Fractions Guide

## Summary
Add fractions by converting to a common denominator first.

## Study Notes
- **Common Denominator:** 1/2 equals 2/4, so 2/4 + 1/4 = 3/4.
''';
      final draft = NotebookLmImportService.parseOutput(notesOnly);
      expect(draft.questions, isEmpty);
      expect(draft.notes, hasLength(1));
      expect(draft.summaryMd, contains('common denominator'));
    });
  });

  group('NotebookLmImportService.extractSourceTextFromBytes', () {
    test('loads valid .md and .txt files and rejects .pdf until Slice 2', () {
      final validText = List.filled(10, 'Network security protects confidentiality and integrity. ').join();
      final extracted = NotebookLmImportService.extractSourceTextFromBytes(
        utf8.encode(validText),
        fileName: 'lecture-01.md',
      );
      expect(extracted.length, greaterThanOrEqualTo(NotebookLmImportService.minSourceChars));

      expect(
        () => NotebookLmImportService.extractSourceTextFromBytes(
          utf8.encode(validText),
          fileName: 'slides.pdf',
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('next update'),
          ),
        ),
      );
    });

    test('enforces min and max character bounds', () {
      expect(
        () => NotebookLmImportService.validateSourceText('Too short.'),
        throwsFormatException,
      );
      expect(
        () => NotebookLmImportService.validateSourceText('a' * 16000, maxChars: 15000),
        throwsFormatException,
      );
    });
  });
}
