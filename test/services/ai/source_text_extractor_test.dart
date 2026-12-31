import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:eduquest/services/ai/source_text_extractor.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _buildMinimalPdf(String contentStream, {bool compress = false}) {
  final streamBytes = latin1.encode(contentStream);
  final payload = compress ? const ZLibEncoder().encode(streamBytes) : streamBytes;
  final filter = compress ? '/Filter /FlateDecode ' : '';

  final header = latin1.encode(
    '%PDF-1.4\n'
    '1 0 obj\n'
    '<< $filter/Length ${payload.length} >>\n'
    'stream\n',
  );
  final footer = latin1.encode('\nendstream\nendobj\n%%EOF\n');

  return Uint8List.fromList([...header, ...payload, ...footer]);
}

void main() {
  group('SourceTextExtractor', () {
    test('extracts selectable text from FlateDecode-compressed PDF with TJ kerning', () {
      final content = '''
BT
/F1 12 Tf
72 720 Td
[(Network) -200 (Security) -200 (Fundamentals)] TJ
T*
(Confidentiality ensures only authorized parties can read sensitive data.) Tj
T*
(Integrity protects messages against unauthorized tampering during transit.) Tj
T*
(Availability guarantees reliable access for legitimate users and services.) Tj
ET
''';
      final pdfBytes = _buildMinimalPdf(content, compress: true);

      final text = SourceTextExtractor.extractFromBytes(
        pdfBytes,
        fileName: 'lecture-notes.pdf',
      );

      expect(text, contains('Network Security Fundamentals'));
      expect(text, contains('Confidentiality ensures only authorized parties'));
      expect(text, contains('Availability guarantees reliable access'));
    });

    test('rejects scanned / image-only PDFs with no selectable text', () {
      final emptyPdf = _buildMinimalPdf('q 100 0 0 100 0 0 cm /Im0 Do Q', compress: false);

      expect(
        () => SourceTextExtractor.extractFromBytes(emptyPdf, fileName: 'scanned.pdf'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('No selectable text'),
          ),
        ),
      );
    });

    test('rejects files larger than 5 MB', () {
      final oversized = Uint8List(SourceTextExtractor.maxFileBytes + 1);
      expect(
        () => SourceTextExtractor.extractFromBytes(oversized, fileName: 'huge.txt'),
        throwsA(
          isA<FormatException>().having((e) => e.message, 'message', contains('5 MB')),
        ),
      );
    });

    test('still supports .txt and .md files seamlessly', () {
      final content = List.filled(
        6,
        'Firewalls filter inbound and outbound network traffic based on security rules. ',
      ).join();
      final text = SourceTextExtractor.extractFromBytes(
        Uint8List.fromList(utf8.encode(content)),
        fileName: 'notes.md',
      );
      expect(text, contains('Firewalls filter inbound'));
    });
  });
}
