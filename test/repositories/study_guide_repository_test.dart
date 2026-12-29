import 'package:eduquest/data/local/demo_store.dart';
import 'package:eduquest/data/repositories/quiz_repository.dart';
import 'package:eduquest/data/repositories/study_guide_repository.dart';
import 'package:eduquest/models/question.dart';
import 'package:eduquest/models/study_guide.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryStore implements DemoStore {
  final Map<String, String> data = {};

  @override
  String? read(String key) => data[key];

  @override
  Future<void> write(String key, String value) async => data[key] = value;

  @override
  Future<void> clear() async => data.clear();
}

void main() {
  group('LocalStudyGuideRepository', () {
    test('persists local solo guides across restarts and enforces isPublished = false', () async {
      final store = _MemoryStore();
      final repo = LocalStudyGuideRepository(store: store);

      final saved = await repo.saveGuide(
        StudyGuide(
          id: '',
          ownerId: 'student-1',
          title: 'My Exam Notes',
          summaryMd: 'Firewall rules inspect packet headers.',
          notes: const [
            StudyNote(
              heading: 'Stateful Inspection',
              body: 'Tracks active connections.',
              sourceQuote: 'Stateful firewalls maintain a connection state table.',
            ),
          ],
          isPublished: true, // Must be forced false for local-only student guides.
          isLocalOnly: true,
          practiceQuestions: [
            Question(
              id: 'pq-1',
              category: 'Security',
              text: 'What does a stateful firewall track?',
              options: const ['Active connections', 'CPU temperature', 'Disk space', 'Fonts'],
              correctIndex: 0,
              explanation: 'It tracks active session states.',
            ),
          ],
          createdAt: DateTime(2026, 12, 30),
          updatedAt: DateTime(2026, 12, 30),
        ),
      );

      expect(saved.id, isNotEmpty);
      expect(saved.isLocalOnly, isTrue);
      expect(saved.isPublished, isFalse);

      // Re-instantiate repository from same store to verify persistence.
      final reloadedRepo = LocalStudyGuideRepository(store: store);
      final guides = await reloadedRepo.getGuidesForOwner('student-1');
      expect(guides, hasLength(1));
      expect(guides.first.title, 'My Exam Notes');
      expect(guides.first.practiceQuestions, hasLength(1));
      expect(guides.first.notes.first.sourceQuote, contains('state table'));
    });

    test('LocalQuizRepository attaches published study guide on joinQuizByCode and hides drafts',
        () async {
      final guideRepo = LocalStudyGuideRepository();
      final quizRepo = LocalQuizRepository(studyGuideRepository: guideRepo);

      // Draft guide should NOT be returned when joining EDU101.
      final draftGuide = await guideRepo.saveGuide(
        StudyGuide(
          id: '',
          ownerId: 'teacher-demo-1',
          quizId: 'quiz-sample-101',
          title: 'Python Study Tome',
          summaryMd: 'Core Python syntax.',
          isPublished: false,
          createdAt: DateTime(2026, 12, 30),
          updatedAt: DateTime(2026, 12, 30),
        ),
      );

      final beforePublish = await quizRepo.joinQuizByCode('EDU101');
      expect(beforePublish, isNotNull);
      expect(beforePublish!.studyGuide, isNull);

      // Publish the guide -> student joining EDU101 now receives it while answers stay hidden.
      await guideRepo.saveGuide(draftGuide.copyWith(isPublished: true));
      final afterPublish = await quizRepo.joinQuizByCode('EDU101');
      expect(afterPublish, isNotNull);
      expect(afterPublish!.studyGuide?.title, 'Python Study Tome');
      expect(afterPublish.questions.every((q) => q.correctIndex == -1), isTrue);
    });
  });
}
