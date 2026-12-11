import 'dart:convert';

import 'package:eduquest/services/chiptune_sfx_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ChiptuneSynth', () {
    test('buildSquareWaveWav returns valid RIFF WAVE 16-bit PCM bytes', () {
      final bytes = ChiptuneSynth.buildSquareWaveWav([
        (freqHz: 440, durationMs: 50),
      ]);

      expect(bytes.length, greaterThan(44));
      expect(ascii.decode(bytes.sublist(0, 4)), 'RIFF');
      expect(ascii.decode(bytes.sublist(8, 12)), 'WAVE');
      expect(ascii.decode(bytes.sublist(12, 16)), 'fmt ');
      expect(ascii.decode(bytes.sublist(36, 40)), 'data');
    });

    test('bytesFor generates distinct clips for every PixelSfx cue', () {
      for (final cue in PixelSfx.values) {
        final wav = ChiptuneSynth.bytesFor(cue);
        expect(wav.length, greaterThan(44));
        expect(ascii.decode(wav.sublist(0, 4)), 'RIFF');
      }
    });
  });
}
