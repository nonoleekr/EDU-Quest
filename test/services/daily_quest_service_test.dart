import 'package:eduquest/models/daily_quest.dart';
import 'package:eduquest/models/question.dart';
import 'package:eduquest/services/daily_quest_service.dart';
import 'package:eduquest/services/discord/discord_activity_bridge.dart';
import 'package:flutter_test/flutter_test.dart';

List<Question> _sampleBank() => [
      for (var i = 0; i < 12; i++)
        Question(
          id: 'q-${i.toString().padLeft(2, '0')}',
          category: i.isEven ? 'Technology' : 'Science',
          text: 'Daily bank question $i?',
          options: const ['Alpha', 'Beta', 'Gamma', 'Delta'],
          correctIndex: i % 4,
          explanation: 'Explanation $i',
        ),
    ];

void main() {
  group('DailyQuestService', () {
    test('uses Asia/Kuala_Lumpur (UTC+8) rollover and quest numbering', () {
      // 16:30 UTC on Dec 30 = 00:30 MYT on Dec 31 -> Daily Quest #31
      final utcTime = DateTime.utc(2026, 12, 30, 16, 30, 0);
      final dateYmd = DailyQuestService.mytDateString(utcTime);
      expect(dateYmd, '2026-12-31');
      expect(DailyQuestService.questNumberForDate(dateYmd), 31);

      final remaining = DailyQuestService.timeUntilNextQuestMyt(utcTime);
      expect(DailyQuestService.formatCountdown(remaining), '23:30:00');
    });

    test('builds deterministic 5-stage gauntlet regardless of input order', () {
      final bank = _sampleBank();
      final q1 = DailyQuestService.buildDeterministicDailyQuest(
        dateYmd: '2026-12-31',
        bank: bank,
      );
      final q2 = DailyQuestService.buildDeterministicDailyQuest(
        dateYmd: '2026-12-31',
        bank: bank.reversed.toList(),
      );
      final nextDay = DailyQuestService.buildDeterministicDailyQuest(
        dateYmd: '2027-01-01',
        bank: bank,
      );

      expect(q1.questions, hasLength(5));
      expect(
        q1.questions.map((e) => e.question.id).toList(),
        q2.questions.map((e) => e.question.id).toList(),
      );
      expect(
        q1.questions.map((e) => e.question.id).toList(),
        isNot(nextDay.questions.map((e) => e.question.id).toList()),
      );
      expect(q1.questions[3].stage, DailyStage.speed);
      expect(q1.questions[3].timeLimitSec, 12);
      expect(q1.questions[4].stage, DailyStage.boss);
      expect(q1.questions[4].multiplier, 2);
    });

    test('scores speed tiers (G/Y/R/S) and Boss 2x multiplier accurately', () {
      final fast = DailyQuestService.scoreAnswer(
        isCorrect: true,
        isSkipped: false,
        elapsedMs: 4000,
        stage: DailyStage.warmup,
      );
      expect(fast.tile, DailyTile.fastCorrect);
      expect(fast.points, 1400);

      final slow = DailyQuestService.scoreAnswer(
        isCorrect: true,
        isSkipped: false,
        elapsedMs: 16000,
        stage: DailyStage.medium,
      );
      expect(slow.tile, DailyTile.correct);
      expect(slow.points, 1100);

      final boss = DailyQuestService.scoreAnswer(
        isCorrect: true,
        isSkipped: false,
        elapsedMs: 0,
        stage: DailyStage.boss,
      );
      expect(boss.tile, DailyTile.fastCorrect);
      expect(boss.points, 3000);

      final wrong = DailyQuestService.scoreAnswer(
        isCorrect: false,
        isSkipped: false,
        elapsedMs: 3000,
        stage: DailyStage.hard,
      );
      expect(wrong.tile, DailyTile.wrong);
      expect(wrong.points, 0);

      final skipped = DailyQuestService.scoreAnswer(
        isCorrect: false,
        isSkipped: true,
        elapsedMs: 12000,
        stage: DailyStage.speed,
      );
      expect(skipped.tile, DailyTile.skipped);
      expect(skipped.points, 0);
    });

    test('tracks daily streaks across consecutive days, same day, and gaps', () {
      var stats = const DailyQuestStats();
      stats = DailyQuestService.nextStreakStats(stats, '2026-12-30');
      expect(stats.currentStreak, 1);
      expect(stats.bestStreak, 1);

      // Same day does not double-count.
      stats = DailyQuestService.nextStreakStats(stats, '2026-12-30');
      expect(stats.currentStreak, 1);
      expect(stats.totalCompleted, 1);

      // Next day increments streak.
      stats = DailyQuestService.nextStreakStats(stats, '2026-12-31');
      expect(stats.currentStreak, 2);
      expect(stats.bestStreak, 2);

      // Skipping a day resets currentStreak while preserving bestStreak.
      stats = DailyQuestService.nextStreakStats(stats, '2027-01-03');
      expect(stats.currentStreak, 1);
      expect(stats.bestStreak, 2);
    });

    test('builds spoiler-free Wordle share text', () {
      final result = DailyQuestResult(
        questDate: '2026-12-31',
        questNumber: 31,
        title: 'Daily Quest #31',
        tiles: const [
          DailyTile.fastCorrect,
          DailyTile.correct,
          DailyTile.wrong,
          DailyTile.skipped,
          DailyTile.fastCorrect,
        ],
        correct: 3,
        total: 5,
        score: 5500,
        elapsedMs: 24000,
        streakAfter: 4,
        completedAt: DateTime.utc(2026, 12, 31),
      );
      final text = DailyQuestService.buildShareText(result);
      expect(text, contains('EduQuest Daily #31 — 3/5 (5,500 pts)'));
      expect(text, contains('🟩🟨🟥⬛🟩'));
      expect(text, contains('4-day streak'));
      expect(text, contains('https://eduquest-quiz-2026.web.app/daily'));
    });
  });

  group('DiscordActivityBridge', () {
    test('rewrites Supabase URL through proxyOrigin only when embedded in Discord', () {
      const configured = 'https://wuqgrzezlwomiatxhzrv.supabase.co';
      expect(
        DiscordActivityBridge.resolveSupabaseUrl(
          configured,
          DiscordActivityContext.standalone,
        ),
        configured,
      );

      const embedded = DiscordActivityContext(
        isEmbedded: true,
        instanceId: 'inst-123',
        proxyOrigin: 'https://1234567890.discordsays.com/',
      );
      expect(
        DiscordActivityBridge.resolveSupabaseUrl(configured, embedded),
        'https://1234567890.discordsays.com/supabase',
      );
    });
  });
}
