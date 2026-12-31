import 'dart:convert';
import 'dart:io';

import 'package:eduquest/models/question.dart';
import 'package:eduquest/services/option_shuffle_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('OptionShuffleService', () {
    test('produces identical deterministic order for same date and question id', () {
      const options = ['Alpha', 'Beta', 'Gamma', 'Delta'];
      final seed1 = OptionShuffleService.seedFromStrings(['2026-12-31', 'q-01']);
      final seed2 = OptionShuffleService.seedFromStrings(['2026-12-31', 'q-01']);
      final otherDaySeed = OptionShuffleService.seedFromStrings(['2027-01-01', 'q-01']);

      expect(seed1, seed2);
      expect(
        OptionShuffleService.buildDisplayOrder(options, seed: seed1),
        OptionShuffleService.buildDisplayOrder(options, seed: seed2),
      );
      expect(seed1, isNot(otherDaySeed));
      // Seed stays strictly within unsigned 32-bit range (< 2^53 JS precision limit).
      expect(seed1, inInclusiveRange(0, 0xFFFFFFFF));
    });

    test('does not shuffle questions whose options reference other options by letter', () {
      const letterRef = ['Red', 'Blue', 'Both A and B', 'Green'];
      for (var seed = 1; seed <= 30; seed++) {
        expect(
          OptionShuffleService.buildDisplayOrder(letterRef, seed: seed),
          [0, 1, 2, 3],
        );
      }

      const optionWord = ['Alpha', 'Option A only', 'Gamma', 'Delta'];
      for (var seed = 1; seed <= 20; seed++) {
        expect(
          OptionShuffleService.buildDisplayOrder(optionWord, seed: seed),
          [0, 1, 2, 3],
        );
      }
    });

    test('pins "All of the above" and "None of the above" to the end while shuffling others', () {
      const opts = ['Earth', 'Mars', 'Venus', 'All of the above'];
      final firstPositions = <int>{};
      for (var seed = 1; seed <= 50; seed++) {
        final order = OptionShuffleService.buildDisplayOrder(opts, seed: seed);
        expect(order.last, 3);
        expect(order.toSet(), {0, 1, 2, 3});
        firstPositions.add(order.first);
      }
      expect(firstPositions, containsAll([0, 1, 2]));

      const noneOpts = ['TCP', 'UDP', 'ICMP', 'None of the above'];
      for (var seed = 1; seed <= 20; seed++) {
        expect(OptionShuffleService.buildDisplayOrder(noneOpts, seed: seed).last, 3);
      }
    });

    test('shuffleQuestionCopy updates correctIndex without mutating original Question', () {
      final original = Question(
        id: 'orig-1',
        category: 'Science',
        text: 'Which planet is red?',
        options: ['Venus', 'Mars', 'Saturn', 'Mercury'],
        correctIndex: 1,
        explanation: 'Iron oxide.',
      );

      final copy = OptionShuffleService.shuffleQuestionCopy(original, seed: 123456);
      expect(copy.options[copy.correctIndex], 'Mars');
      // Original remains untouched.
      expect(original.options, ['Venus', 'Mars', 'Saturn', 'Mercury']);
      expect(original.correctIndex, 1);
    });

    test('distributes correct answers roughly evenly (~25% each position) across all bundled questions',
        () {
      final qRaw = jsonDecode(File('assets/data/questions.json').readAsStringSync()) as List;
      final pRaw = jsonDecode(File('assets/data/party_pack.json').readAsStringSync()) as List;
      final all = [
        for (final item in [...qRaw, ...pRaw])
          Question.fromJson(Map<String, dynamic>.from(item as Map)),
      ];
      expect(all.length, 91);

      final positionCounts = [0, 0, 0, 0];
      const trials = 80;
      for (var trial = 0; trial < trials; trial++) {
        for (final q in all) {
          final seed = OptionShuffleService.seedFromStrings(['trial-$trial', q.id]);
          final order = OptionShuffleService.buildDisplayOrder(q.options, seed: seed);
          final displayPos = order.indexOf(q.correctIndex);
          positionCounts[displayPos] += 1;
        }
      }

      final total = all.length * trials;
      for (var pos = 0; pos < 4; pos++) {
        final share = positionCounts[pos] / total;
        expect(
          share,
          inInclusiveRange(0.20, 0.30),
          reason: 'Display position $pos had ${(share * 100).toStringAsFixed(1)}% (counts: $positionCounts)',
        );
      }
    });
  });
}
