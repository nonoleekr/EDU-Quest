import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../notebooklm_import_service.dart';
import '../question_transfer_service.dart';

typedef PdfTextExtractorFn = String Function(Uint8List bytes);

/// Cross-platform (Web, Desktop, Mobile) source-text extractor for `.txt`,
/// `.md`, and selectable-text `.pdf` files (max 5 MB).
///
/// Uses a pure-Dart MIT/BSD FlateDecode + PDF text-operator parser (zero native
/// binaries or proprietary licenses), with an injectable [pdfExtractorOverride]
/// seam for future upgrades.
class SourceTextExtractor {
  static const int maxFileBytes = 5 * 1024 * 1024; // 5 MB

  static String extractFromBytes(
    Uint8List bytes, {
    required String fileName,
    int maxChars = NotebookLmImportService.freePlanMaxSourceChars,
    PdfTextExtractorFn? pdfExtractorOverride,
  }) {
    if (bytes.isEmpty) {
      throw const FormatException('The selected file is empty.');
    }
    if (bytes.length > maxFileBytes) {
      throw const FormatException(
        'File exceeds the 5 MB limit. Upload a smaller document or paste the relevant section.',
      );
    }

    final lower = fileName.trim().toLowerCase();
    if (lower.endsWith('.txt') || lower.endsWith('.md') || lower.endsWith('.markdown')) {
      final decoded = QuestionTransferService.decode(bytes);
      return NotebookLmImportService.validateSourceText(decoded, maxChars: maxChars);
    }
    if (lower.endsWith('.pdf')) {
      final extracted = (pdfExtractorOverride ?? extractPdfText)(bytes);
      final normalized = _normalizeExtractedText(extracted);
      if (normalized.length < NotebookLmImportService.minSourceChars) {
        throw const FormatException(
          'No selectable text was found in this PDF (it may be scanned images or use an unsupported font). Paste the text or upload a .txt or .md file instead.',
        );
      }
      return NotebookLmImportService.validateSourceText(normalized, maxChars: maxChars);
    }

    throw const FormatException(
      'Unsupported file type. Upload a .txt, .md, or selectable-text .pdf file.',
    );
  }

  /// Pure-Dart selectable-text PDF extractor supporting uncompressed and
  /// `FlateDecode` streams, `ToUnicode` CMaps, and standard `BT`/`ET` text
  /// operators (`Tj`, `TJ`, `'`, `"`).
  static String extractPdfText(Uint8List bytes) {
    final header = latin1.decode(bytes.sublist(0, bytes.length < 16 ? bytes.length : 16));
    if (!header.contains('%PDF-')) {
      throw const FormatException('This file is not a valid PDF document.');
    }

    final raw = latin1.decode(bytes);
    final streams = _extractDecodedStreams(bytes, raw);
    final cmap = _parseToUnicodeCMap(streams);

    final buffer = StringBuffer();
    for (final stream in streams) {
      if (!stream.contains('BT') || !stream.contains('ET')) continue;
      final text = _extractTextFromContentStream(stream, cmap);
      if (text.isNotEmpty) {
        if (buffer.isNotEmpty) buffer.writeln();
        buffer.write(text);
      }
    }

    // Fallback for tiny uncompressed PDFs whose BT/ET is directly visible.
    if (buffer.isEmpty && raw.contains('BT') && raw.contains('ET')) {
      buffer.write(_extractTextFromContentStream(raw, cmap));
    }

    return _normalizeExtractedText(buffer.toString());
  }

  static List<String> _extractDecodedStreams(Uint8List bytes, String raw) {
    final results = <String>[];
    final streamToken = RegExp(r'stream\r?\n');
    var searchPos = 0;

    while (searchPos < raw.length) {
      final startMatch = streamToken.matchAsPrefix(raw, searchPos) ??
          streamToken.firstMatch(raw.substring(searchPos));
      if (startMatch == null) break;

      final matchStart = streamToken.matchAsPrefix(raw, searchPos) != null
          ? startMatch.start
          : searchPos + startMatch.start;
      final dataStart = streamToken.matchAsPrefix(raw, searchPos) != null
          ? startMatch.end
          : searchPos + startMatch.end;

      final endIndex = raw.indexOf('endstream', dataStart);
      if (endIndex < 0) break;

      var dataEnd = endIndex;
      if (dataEnd > dataStart && bytes[dataEnd - 1] == 0x0A) dataEnd--;
      if (dataEnd > dataStart && bytes[dataEnd - 1] == 0x0D) dataEnd--;

      // Inspect preceding dictionary (up to 400 chars back) for FlateDecode / Image.
      final dictStart = matchStart - 400 < 0 ? 0 : matchStart - 400;
      final dict = raw.substring(dictStart, matchStart);
      final isImage = dict.contains('/Subtype /Image') || dict.contains('/Subtype/Image');

      if (!isImage && dataEnd > dataStart) {
        final slice = bytes.sublist(dataStart, dataEnd);
        if (dict.contains('/FlateDecode')) {
          try {
            final inflated = const ZLibDecoder().decodeBytes(slice);
            results.add(latin1.decode(inflated));
          } catch (_) {
            // Skip undecodable compressed streams (e.g., encrypted/XRef/custom filter).
          }
        } else {
          results.add(latin1.decode(slice));
        }
      }

      searchPos = endIndex + 9;
    }

    return results;
  }

  static Map<int, String> _parseToUnicodeCMap(List<String> streams) {
    final map = <int, String>{};
    final bfCharBlock = RegExp(r'beginbfchar([\s\S]*?)endbfchar');
    final bfCharEntry = RegExp(r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>');
    final bfRangeBlock = RegExp(r'beginbfrange([\s\S]*?)endbfrange');
    final bfRangeEntry = RegExp(r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>');

    for (final stream in streams) {
      if (!stream.contains('beginbfchar') && !stream.contains('beginbfrange')) continue;

      for (final block in bfCharBlock.allMatches(stream)) {
        for (final entry in bfCharEntry.allMatches(block.group(1)!)) {
          final src = int.tryParse(entry.group(1)!, radix: 16);
          final dst = _decodeUtf16Hex(entry.group(2)!);
          if (src != null && dst.isNotEmpty) map[src] = dst;
        }
      }

      for (final block in bfRangeBlock.allMatches(stream)) {
        for (final entry in bfRangeEntry.allMatches(block.group(1)!)) {
          final start = int.tryParse(entry.group(1)!, radix: 16);
          final end = int.tryParse(entry.group(2)!, radix: 16);
          final dstStart = int.tryParse(entry.group(3)!, radix: 16);
          if (start != null && end != null && dstStart != null && end - start <= 512) {
            for (var code = start; code <= end; code++) {
              map[code] = String.fromCharCode(dstStart + (code - start));
            }
          }
        }
      }
    }
    return map;
  }

  static String _extractTextFromContentStream(String stream, Map<int, String> cmap) {
    final out = StringBuffer();
    final btEt = RegExp(r'\bBT\b([\s\S]*?)\bET\b');
    final tokenPattern = RegExp(
      r'\[((?:[^\[\]]|\([^)]*\))*)\]\s*TJ|'
      r'\(((?:\\.|[^\\()])*)\)\s*(?:Tj|' "'" r'|")|'
      r'<([0-9A-Fa-f]+)>\s*Tj|'
      r'\b(?:T\*|Td|TD)\b',
    );

    for (final block in btEt.allMatches(stream)) {
      final body = block.group(1)!;
      final blockBuf = StringBuffer();

      for (final match in tokenPattern.allMatches(body)) {
        final tjArray = match.group(1);
        final literal = match.group(2);
        final hex = match.group(3);

        if (tjArray != null) {
          blockBuf.write(_decodeTjArray(tjArray, cmap));
        } else if (literal != null) {
          blockBuf.write(_unescapePdfLiteral(literal));
        } else if (hex != null) {
          blockBuf.write(_decodeHexString(hex, cmap));
        } else {
          // Td / TD / T* moves text position — separate words/lines cleanly.
          if (blockBuf.isNotEmpty && !blockBuf.toString().endsWith('\n')) {
            blockBuf.write('\n');
          }
        }
      }

      final cleaned = blockBuf.toString().trim();
      if (cleaned.isNotEmpty) {
        if (out.isNotEmpty) out.writeln();
        out.write(cleaned);
      }
    }

    return out.toString();
  }

  static String _decodeTjArray(String arrayBody, Map<int, String> cmap) {
    final out = StringBuffer();
    final itemPattern = RegExp(r'\(((?:\\.|[^\\()])*)\)|<([0-9A-Fa-f]+)>|(-?\d+(?:\.\d+)?)');
    for (final item in itemPattern.allMatches(arrayBody)) {
      final lit = item.group(1);
      final hex = item.group(2);
      final numStr = item.group(3);
      if (lit != null) {
        out.write(_unescapePdfLiteral(lit));
      } else if (hex != null) {
        out.write(_decodeHexString(hex, cmap));
      } else if (numStr != null) {
        // Large negative kerning offsets in PDF TJ arrays represent word spaces.
        final kern = double.tryParse(numStr) ?? 0;
        if (kern <= -150) out.write(' ');
      }
    }
    return out.toString();
  }

  static String _unescapePdfLiteral(String literal) {
    final out = StringBuffer();
    for (var i = 0; i < literal.length; i++) {
      final ch = literal[i];
      if (ch == '\\' && i + 1 < literal.length) {
        final next = literal[++i];
        switch (next) {
          case 'n':
            out.write('\n');
          case 'r':
            out.write('\r');
          case 't':
            out.write('\t');
          case 'b':
            out.write('\b');
          case 'f':
            out.write('\f');
          case '(':
          case ')':
          case '\\':
            out.write(next);
          case '\r':
            if (i + 1 < literal.length && literal[i + 1] == '\n') i++;
          case '\n':
            break;
          default:
            if (next.codeUnitAt(0) >= 48 && next.codeUnitAt(0) <= 55) {
              var oct = next;
              for (var k = 0; k < 2 && i + 1 < literal.length; k++) {
                final c = literal[i + 1].codeUnitAt(0);
                if (c >= 48 && c <= 55) {
                  oct += literal[++i];
                } else {
                  break;
                }
              }
              final code = int.tryParse(oct, radix: 8);
              if (code != null) out.writeCharCode(code);
            } else {
              out.write(next);
            }
        }
      } else {
        out.write(ch);
      }
    }
    return out.toString();
  }

  static String _decodeHexString(String hex, Map<int, String> cmap) {
    final padded = hex.length.isOdd ? '${hex}0' : hex;
    final out = StringBuffer();
    if (cmap.isNotEmpty && padded.length % 4 == 0) {
      for (var i = 0; i < padded.length; i += 4) {
        final code = int.tryParse(padded.substring(i, i + 4), radix: 16);
        if (code != null) {
          out.write(cmap[code] ?? (code >= 32 && code <= 126 ? String.fromCharCode(code) : ''));
        }
      }
      return out.toString();
    }
    for (var i = 0; i < padded.length; i += 2) {
      final code = int.tryParse(padded.substring(i, i + 2), radix: 16);
      if (code != null) {
        out.write(cmap[code] ?? (code >= 32 && code <= 126 ? String.fromCharCode(code) : ''));
      }
    }
    return out.toString();
  }

  static String _decodeUtf16Hex(String hex) {
    final padded = hex.length.isOdd ? '${hex}0' : hex;
    final units = <int>[];
    for (var i = 0; i < padded.length; i += 4) {
      final end = i + 4 <= padded.length ? i + 4 : padded.length;
      final unit = int.tryParse(padded.substring(i, end), radix: 16);
      if (unit != null && unit > 0) units.add(unit);
    }
    return String.fromCharCodes(units);
  }

  static String _normalizeExtractedText(String text) {
    return text
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]'), '')
        .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }
}
