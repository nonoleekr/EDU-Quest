import 'dart:math';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/preferences_provider.dart';

enum PixelSfx { tap, correct, wrong, victory, levelUp }

/// Pure-Dart 8-bit square-wave PCM WAV synthesizer so chiptune feedback
/// requires zero external audio files and works offline.
class ChiptuneSynth {
  static Uint8List buildSquareWaveWav(
    List<({double freqHz, int durationMs})> notes, {
    int sampleRate = 22050,
    double volume = 0.22,
  }) {
    final samples = <int>[];
    final maxAmp = (32767 * volume.clamp(0.0, 1.0)).round();

    for (final note in notes) {
      final count = max(1, (sampleRate * note.durationMs) ~/ 1000);
      for (var i = 0; i < count; i++) {
        // Quick linear envelope decay at tail to avoid clicks
        final fade = i > count - 120 ? (count - i) / 120.0 : 1.0;
        final t = i / sampleRate;
        final wave = note.freqHz <= 0 ? 0.0 : (sin(2 * pi * note.freqHz * t) >= 0 ? 1.0 : -1.0);
        samples.add((wave * maxAmp * fade).round().clamp(-32768, 32767));
      }
    }

    final dataBytes = samples.length * 2;
    final byteData = ByteData(44 + dataBytes);

    void writeAscii(int offset, String value) {
      for (var i = 0; i < value.length; i++) {
        byteData.setUint8(offset + i, value.codeUnitAt(i));
      }
    }

    writeAscii(0, 'RIFF');
    byteData.setUint32(4, 36 + dataBytes, Endian.little);
    writeAscii(8, 'WAVE');
    writeAscii(12, 'fmt ');
    byteData.setUint32(16, 16, Endian.little); // PCM chunk size
    byteData.setUint16(20, 1, Endian.little); // PCM format
    byteData.setUint16(22, 1, Endian.little); // Mono
    byteData.setUint32(24, sampleRate, Endian.little);
    byteData.setUint32(28, sampleRate * 2, Endian.little); // Byte rate
    byteData.setUint16(32, 2, Endian.little); // Block align
    byteData.setUint16(34, 16, Endian.little); // Bits per sample
    writeAscii(36, 'data');
    byteData.setUint32(40, dataBytes, Endian.little);

    for (var i = 0; i < samples.length; i++) {
      byteData.setInt16(44 + i * 2, samples[i], Endian.little);
    }
    return byteData.buffer.asUint8List();
  }

  static Uint8List bytesFor(PixelSfx sfx) {
    switch (sfx) {
      case PixelSfx.tap:
        return buildSquareWaveWav([(freqHz: 520, durationMs: 35)]);
      case PixelSfx.correct:
        return buildSquareWaveWav([
          (freqHz: 523.25, durationMs: 70),
          (freqHz: 659.25, durationMs: 90),
          (freqHz: 783.99, durationMs: 120),
        ]);
      case PixelSfx.wrong:
        return buildSquareWaveWav([
          (freqHz: 240, durationMs: 90),
          (freqHz: 175, durationMs: 140),
        ]);
      case PixelSfx.victory:
        return buildSquareWaveWav([
          (freqHz: 523.25, durationMs: 80),
          (freqHz: 659.25, durationMs: 80),
          (freqHz: 783.99, durationMs: 80),
          (freqHz: 1046.5, durationMs: 180),
        ]);
      case PixelSfx.levelUp:
        return buildSquareWaveWav([
          (freqHz: 440, durationMs: 65),
          (freqHz: 554.37, durationMs: 65),
          (freqHz: 659.25, durationMs: 65),
          (freqHz: 880, durationMs: 160),
        ]);
    }
  }
}

class ChiptuneSfxService {
  ChiptuneSfxService(this._ref);

  final Ref _ref;
  AudioPlayer? _player;
  final Map<PixelSfx, Uint8List> _cache = {};

  Future<void> play(PixelSfx sfx) async {
    if (!_ref.read(sfxEnabledProvider)) return;
    try {
      _player ??= AudioPlayer();
      final bytes = _cache.putIfAbsent(sfx, () => ChiptuneSynth.bytesFor(sfx));
      await _player!.stop();
      await _player!.play(BytesSource(bytes));
    } catch (_) {
      // Ignore audio plugin errors in headless test or restricted environments.
    }
  }

  void dispose() {
    _player?.dispose();
  }
}

final sfxServiceProvider = Provider<ChiptuneSfxService>((ref) {
  final service = ChiptuneSfxService(ref);
  ref.onDispose(service.dispose);
  return service;
});
