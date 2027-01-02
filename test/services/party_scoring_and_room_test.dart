import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:eduquest/data/repositories/live_room_repository.dart';
import 'package:eduquest/models/live_room.dart';
import 'package:eduquest/models/question.dart';
import 'package:eduquest/services/party_scoring_service.dart';
import 'package:flutter_test/flutter_test.dart';

List<Question> _samplePartyQuestions() => [
      Question(
        id: 'p1',
        category: 'Gaming & Esports',
        text: 'Which plumber stars in Super Mario?',
        options: const ['Mario', 'Sonic', 'Link', 'Kirby'],
        correctIndex: 0,
        explanation: 'Mario debuted in 1981.',
      ),
      Question(
        id: 'p2',
        category: 'Malaysia & SEA',
        text: 'Which dish is Malaysia\'s national dish?',
        options: const ['Satay', 'Nasi Lemak', 'Roti Canai', 'Laksa'],
        correctIndex: 1,
        explanation: 'Nasi Lemak is cooked in coconut milk.',
      ),
    ];

void main() {
  group('PartyScoringService', () {
    test('calculates base + speed + streak bonus and Boss 2x multiplier', () {
      // Fast answer (0ms), streak 1, normal -> 1000 + 500 + 0 = 1500
      expect(
        PartyScoringService.calculatePoints(
          isCorrect: true,
          responseMs: 0,
          timeLimitSec: 20,
          nextStreak: 1,
          isBossQuestion: false,
        ),
        1500,
      );

      // Half-time (10s/20s -> +250), streak 3 (+200), Boss 2x -> (1000+250+200)*2 = 2900
      expect(
        PartyScoringService.calculatePoints(
          isCorrect: true,
          responseMs: 10000,
          timeLimitSec: 20,
          nextStreak: 3,
          isBossQuestion: true,
        ),
        2900,
      );

      // Wrong answer always scores 0.
      expect(
        PartyScoringService.calculatePoints(
          isCorrect: false,
          responseMs: 500,
          timeLimitSec: 20,
          nextStreak: 0,
          isBossQuestion: true,
        ),
        0,
      );
    });

    test('computes Fastest Fingers, Streak Master, and Sharpshooter superlatives', () {
      const players = [
        LivePlayer(
          userId: 'u1',
          displayName: 'Speedy',
          avatarId: 'flame',
          score: 3000,
          streak: 2,
          bestStreak: 2,
          correctCount: 2,
          totalResponseMs: 4000,
        ),
        LivePlayer(
          userId: 'u2',
          displayName: 'Ace',
          avatarId: 'crown',
          score: 4200,
          streak: 3,
          bestStreak: 3,
          correctCount: 3,
          totalResponseMs: 18000,
        ),
      ];
      final awards = PartyScoringService.computeSuperlatives(players);
      expect(awards.map((a) => a.title), containsAll(['Fastest Fingers', 'Streak Master', 'Sharpshooter']));
      expect(awards.firstWhere((a) => a.title == 'Fastest Fingers').winnerName, 'Speedy');
      expect(awards.firstWhere((a) => a.title == 'Streak Master').winnerName, 'Ace');
      expect(awards.firstWhere((a) => a.title == 'Sharpshooter').winnerName, 'Ace');
    });
  });

  group('LocalLiveRoomRepository', () {
    test('runs full multi-player lifecycle with Boss 2x, vote counts, rematch, and host claim',
        () async {
      final repo = LocalLiveRoomRepository(random: Random(42));
      final created = await repo.createRoom(
        hostUserId: 'host-1',
        hostDisplayName: 'Ada',
        hostAvatarId: 'crown',
        title: 'Friday Party',
        sourceType: LiveSourceType.pack,
        questions: _samplePartyQuestions(),
        timeLimitSec: 20,
        bossFinal2x: true,
      );
      expect(created.pin.length, 6);
      expect(created.status, LiveRoomStatus.lobby);
      expect(created.players, hasLength(1));

      final joined = await repo.joinRoomByPin(
        userId: 'guest-2',
        pin: created.pin,
        displayName: 'Alex',
        avatarId: 'studentAvatar',
      );
      expect(joined.players, hasLength(2));

      // Non-host cannot advance.
      expect(
        () => repo.advanceRoom(
          roomId: created.id,
          userId: 'guest-2',
          nextStatus: LiveRoomStatus.question,
        ),
        throwsStateError,
      );

      // Host starts Q1: revealData must stay null during question phase.
      final q1 = await repo.advanceRoom(
        roomId: created.id,
        userId: 'host-1',
        nextStatus: LiveRoomStatus.question,
      );
      expect(q1.status, LiveRoomStatus.question);
      expect(q1.revealData, isNull);
      expect(q1.currentQuestion?.isBoss, isFalse);

      // Both players answer Q1 (host right: 0, guest wrong: 2).
      await repo.submitAnswer(
        roomId: created.id,
        userId: 'host-1',
        questionIndex: 0,
        selectedIndex: 0,
      );
      // Duplicate tap is ignored.
      await repo.submitAnswer(
        roomId: created.id,
        userId: 'host-1',
        questionIndex: 0,
        selectedIndex: 3,
      );
      await repo.submitAnswer(
        roomId: created.id,
        userId: 'guest-2',
        questionIndex: 0,
        selectedIndex: 2,
      );

      final reveal1 = await repo.advanceRoom(
        roomId: created.id,
        userId: 'host-1',
        nextStatus: LiveRoomStatus.reveal,
      );
      expect(reveal1.revealData?.correctIndex, 0);
      expect(reveal1.revealData?.optionCounts, [1, 0, 1, 0]);

      await repo.advanceRoom(
        roomId: created.id,
        userId: 'host-1',
        nextStatus: LiveRoomStatus.leaderboard,
      );

      // Q2 is Final Boss 2x!
      final q2 = await repo.advanceRoom(
        roomId: created.id,
        userId: 'host-1',
        nextStatus: LiveRoomStatus.question,
      );
      expect(q2.currentIndex, 1);
      expect(q2.currentQuestion?.isBoss, isTrue);

      await repo.submitAnswer(
        roomId: created.id,
        userId: 'guest-2',
        questionIndex: 1,
        selectedIndex: 1,
      );

      await repo.advanceRoom(
        roomId: created.id,
        userId: 'host-1',
        nextStatus: LiveRoomStatus.reveal,
      );
      await repo.advanceRoom(
        roomId: created.id,
        userId: 'host-1',
        nextStatus: LiveRoomStatus.leaderboard,
      );
      final podium = await repo.advanceRoom(
        roomId: created.id,
        userId: 'host-1',
        nextStatus: LiveRoomStatus.podium,
      );
      expect(podium.status, LiveRoomStatus.podium);
      // Guest got Boss 2x (>= 2000 pts) vs Host Q1 (~1500 pts).
      expect(podium.players.first.displayName, 'Alex');
      expect(podium.players.first.score, greaterThanOrEqualTo(2000));

      // Rematch resets scores back to 0 in lobby.
      final rematch = await repo.advanceRoom(
        roomId: created.id,
        userId: 'host-1',
        nextStatus: LiveRoomStatus.lobby,
      );
      expect(rematch.status, LiveRoomStatus.lobby);
      expect(rematch.players.every((p) => p.score == 0), isTrue);

      // Non-host cannot take over host without permission.
      await expectLater(
        () => repo.transferHost(
          roomId: created.id,
          currentHostUserId: 'guest-2',
          newHostUserId: 'guest-2',
        ),
        throwsA(isA<StateError>()),
      );

      // Current host transfers host permission cleanly to a joined player.
      final transferred = await repo.transferHost(
        roomId: created.id,
        currentHostUserId: 'host-1',
        newHostUserId: 'guest-2',
      );
      expect(transferred.hostId, 'guest-2');

      // Cannot transfer host to someone not in the room.
      await expectLater(
        () => repo.transferHost(
          roomId: created.id,
          currentHostUserId: 'guest-2',
          newHostUserId: 'stranger-99',
        ),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('Bundled Party Trivia Pack asset', () {
    test('assets/data/party_pack.json contains 60 valid 4-option questions across 6 categories',
        () {
      final raw = File('assets/data/party_pack.json').readAsStringSync();
      final decoded = jsonDecode(raw) as List;
      expect(decoded.length, 60);

      final categories = <String>{};
      final ids = <String>{};
      for (final item in decoded) {
        final q = Question.fromJson(Map<String, dynamic>.from(item as Map));
        expect(ids.add(q.id), isTrue, reason: 'Duplicate party question id: ${q.id}');
        expect(q.text.trim(), isNotEmpty);
        expect(q.options.length, 4);
        expect(q.options.toSet().length, 4);
        expect(q.correctIndex, inInclusiveRange(0, 3));
        categories.add(q.category);
      }
      expect(categories.length, 6);
    });
  });
}
