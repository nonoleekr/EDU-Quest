import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/app_user.dart';
import '../../models/question.dart';
import '../../models/quiz.dart';
import '../../models/study_guide.dart';
import '../../services/quiz_authoring_service.dart';
import '../../services/scoring_service.dart';
import '../local/demo_store.dart';
import 'auth_repository.dart';
import 'study_guide_repository.dart';

abstract class QuizRepository {
  Future<List<Quiz>> getTeacherQuizzes(String teacherId);

  Future<Quiz> createQuiz({
    required String teacherId,
    required String teacherName,
    required String title,
    required String description,
    required String category,
    required int timeLimitSec,
    bool isPublished = false,
    DateTime? dueAt,
  });

  Future<Quiz> updateQuiz(Quiz quiz);

  Future<void> deleteQuiz(String quizId);

  Future<List<Question>> getQuizQuestions(String quizId);

  Future<Question> saveQuizQuestion(String quizId, Question question);

  /// Adds new questions after the existing ones. Either all are saved or none.
  Future<void> addQuizQuestions(String quizId, List<Question> questions);

  Future<void> deleteQuizQuestion(String quizId, String questionId);

  Future<StudentQuizBundle?> joinQuizByCode(String joinCode);

  /// Sending the same [submissionId] (a UUID) again returns the saved result.
  /// Use a new one for each retake.
  Future<QuizSubmissionResult> submitQuizAttempt({
    required String quizId,
    required String studentId,
    required String studentName,
    required List<int?> selectedIndexes,
    required String submissionId,
  });

  /// Graded attempts only, one per student.
  Future<List<QuizAttemptRecord>> getAttemptsForQuiz(String quizId);

  Future<List<QuizAttemptRecord>> getAttemptsForStudent(String studentId);

  Future<List<AppUser>> getGlobalLeaderboard();
}

/// Quiz repository for local/offline multi-role testing & widget tests.
/// Pre-seeded with one published Teacher quiz (join code: EDU101). With a
/// [store], quizzes and results survive a page refresh.
class LocalQuizRepository implements QuizRepository {
  LocalQuizRepository({this.authRepository, this.store, this.studyGuideRepository}) {
    _seedSampleQuiz();
    _restore();
  }

  static const _storeKey = 'quizzes';

  final AuthRepository? authRepository;
  final DemoStore? store;
  final StudyGuideRepository? studyGuideRepository;
  final Map<String, Quiz> _quizzes = {};
  final Map<String, List<Question>> _questionsByQuiz = {};
  final List<QuizAttemptRecord> _attempts = [];
  final Map<String, QuizSubmissionResult> _submissions = {};

  void _restore() {
    final saved = store?.readJson(_storeKey, (json) => (
          quizzes: [
            for (final quiz in json['quizzes'] as List) Quiz.fromJson(quiz as Map<String, dynamic>),
          ],
          questions: [
            for (final question in json['questions'] as List)
              Question.fromJson(question as Map<String, dynamic>),
          ],
          attempts: [
            for (final attempt in json['attempts'] as List)
              QuizAttemptRecord.fromJson(attempt as Map<String, dynamic>),
          ],
        ));
    if (saved == null) return;
    _quizzes
      ..clear()
      ..addAll({for (final quiz in saved.quizzes) quiz.id: quiz});
    _questionsByQuiz
      ..clear()
      ..addAll({
        for (final id in _quizzes.keys)
          id: [
            for (final question in saved.questions)
              if (question.quizId == id) question,
          ],
      });
    _attempts.addAll(saved.attempts);
  }

  Future<void> _save() async => store?.writeJson(_storeKey, {
        'quizzes': [for (final quiz in _quizzes.values) quiz.toJson()],
        'questions': [
          for (final MapEntry(key: quizId, value: questions) in _questionsByQuiz.entries)
            for (final question in questions)
              {
                ...question.toSupabaseJson(quizId),
                'id': question.id,
                'category': question.category,
              },
        ],
        'attempts': [for (final attempt in _attempts) attempt.toJson()],
      });

  void _seedSampleQuiz() {
    const quizId = 'quiz-sample-101';
    _quizzes[quizId] = Quiz(
      id: quizId,
      teacherId: 'teacher-demo-1',
      teacherName: 'Ms. Ada Lovelace',
      title: 'Python & Computing Basics',
      description: 'Core programming concepts and computer fundamentals.',
      category: 'Computing Basics',
      joinCode: 'EDU101',
      timeLimitSec: 120,
      isPublished: true,
      createdAt: DateTime(2026, 12, 1),
      questionCount: 3,
    );
    _questionsByQuiz[quizId] = [
      Question(
        id: 'q-101-1',
        quizId: quizId,
        category: 'Computing Basics',
        text: 'What is the correct file extension for Python source files?',
        options: const ['.pt', '.py', '.pyt', '.python'],
        correctIndex: 1,
        explanation: 'Python source files use the .py extension.',
        orderIndex: 0,
      ),
      Question(
        id: 'q-101-2',
        quizId: quizId,
        category: 'Computing Basics',
        text: 'Which keyword is used to define a function in Python?',
        options: const ['func', 'def', 'define', 'function'],
        correctIndex: 1,
        explanation: 'Python functions are declared using the def keyword.',
        orderIndex: 1,
      ),
      Question(
        id: 'q-101-3',
        quizId: quizId,
        category: 'Computing Basics',
        text: 'Which data structure follows First-In-First-Out (FIFO) order?',
        options: const ['Stack', 'Queue', 'Tree', 'Graph'],
        correctIndex: 1,
        explanation: 'A queue processes elements in the order they were added.',
        orderIndex: 2,
      ),
    ];
  }

  @override
  Future<List<Quiz>> getTeacherQuizzes(String teacherId) async {
    final list = _quizzes.values
        .where((q) => q.teacherId == teacherId)
        .map((q) => q.copyWith(questionCount: _questionsByQuiz[q.id]?.length ?? 0))
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  @override
  Future<Quiz> createQuiz({
    required String teacherId,
    required String teacherName,
    required String title,
    required String description,
    required String category,
    required int timeLimitSec,
    bool isPublished = false,
    DateTime? dueAt,
  }) async {
    final id = 'quiz-${DateTime.now().microsecondsSinceEpoch}';
    String code;
    do {
      code = QuizAuthoringService.generateJoinCode();
    } while (_quizzes.values.any((q) => q.joinCode == code));

    final quiz = Quiz(
      id: id,
      teacherId: teacherId,
      teacherName: teacherName,
      title: title.trim(),
      description: description.trim(),
      category: category.trim().isEmpty ? 'General Knowledge' : category.trim(),
      joinCode: code,
      timeLimitSec: timeLimitSec,
      isPublished: isPublished,
      dueAt: dueAt,
      createdAt: DateTime.now(),
      questionCount: 0,
    );
    _quizzes[id] = quiz;
    _questionsByQuiz[id] = [];
    await _save();
    return quiz;
  }

  @override
  Future<Quiz> updateQuiz(Quiz quiz) async {
    final updated = quiz.copyWith(questionCount: _questionsByQuiz[quiz.id]?.length ?? 0);
    _quizzes[quiz.id] = updated;
    await _save();
    return updated;
  }

  @override
  Future<void> deleteQuiz(String quizId) async {
    _quizzes.remove(quizId);
    _questionsByQuiz.remove(quizId);
    _attempts.removeWhere((a) => a.quizId == quizId);
    await _save();
  }

  @override
  Future<List<Question>> getQuizQuestions(String quizId) async {
    return List<Question>.from(_questionsByQuiz[quizId] ?? const []);
  }

  @override
  Future<Question> saveQuizQuestion(String quizId, Question question) async {
    final list = _questionsByQuiz.putIfAbsent(quizId, () => []);
    final existingIdx = list.indexWhere((q) => q.id == question.id);
    final saved = question.copyWith(
      id: question.id.isEmpty ? 'q-${DateTime.now().microsecondsSinceEpoch}' : question.id,
      quizId: quizId,
      orderIndex: existingIdx >= 0 ? existingIdx : list.length,
    );
    if (existingIdx >= 0) {
      list[existingIdx] = saved;
    } else {
      list.add(saved);
    }
    await _save();
    return saved;
  }

  @override
  Future<void> addQuizQuestions(String quizId, List<Question> questions) async {
    final list = _questionsByQuiz.putIfAbsent(quizId, () => []);
    final stamp = DateTime.now().microsecondsSinceEpoch;
    for (final (index, question) in questions.indexed) {
      list.add(question.copyWith(
        id: 'q-$stamp-$index',
        quizId: quizId,
        orderIndex: list.length,
      ));
    }
    await _save();
  }

  @override
  Future<void> deleteQuizQuestion(String quizId, String questionId) async {
    _questionsByQuiz[quizId]?.removeWhere((q) => q.id == questionId);
    await _save();
  }

  @override
  Future<StudentQuizBundle?> joinQuizByCode(String joinCode) async {
    final normalized = joinCode.trim().toUpperCase();
    final matches = _quizzes.values.where(
      (q) => q.joinCode.toUpperCase() == normalized && q.isPublished,
    );
    if (matches.isEmpty) return null;
    final quiz = matches.first;
    final questions = (_questionsByQuiz[quiz.id] ?? const [])
        .map((q) => q.copyWith(correctIndex: -1, explanation: ''))
        .toList();
    final studyGuide = await studyGuideRepository?.getGuideForQuiz(
      quiz.id,
      publishedOnly: true,
    );
    return StudentQuizBundle(
      quiz: quiz.copyWith(questionCount: questions.length),
      questions: questions,
      studyGuide: studyGuide,
    );
  }

  @override
  Future<QuizSubmissionResult> submitQuizAttempt({
    required String quizId,
    required String studentId,
    required String studentName,
    required List<int?> selectedIndexes,
    required String submissionId,
  }) async {
    final saved = _submissions[submissionId];
    if (saved != null) return saved;
    final dueAt = _quizzes[quizId]?.dueAt;
    if (dueAt != null && dueAt.isBefore(DateTime.now())) {
      throw Exception('This quiz closed on its due date.');
    }
    final isGraded = !_attempts.any((a) => a.quizId == quizId && a.studentId == studentId);
    final realQuestions = _questionsByQuiz[quizId] ?? const [];
    final score = ScoringService.calculate(
      questions: realQuestions,
      selectedIndexes: selectedIndexes,
    );
    final xp = isGraded ? score.correct * 20 : 0;
    final record = QuizAttemptRecord(
      id: submissionId,
      quizId: quizId,
      studentId: studentId,
      studentName: studentName,
      answers: List<int?>.from(selectedIndexes),
      correct: score.correct,
      incorrect: score.incorrect,
      skipped: score.skipped,
      total: score.total,
      xpEarned: xp,
      completedAt: DateTime.now(),
      isGraded: isGraded,
    );
    _attempts.add(record);
    await _save();

    return _submissions[submissionId] = QuizSubmissionResult(
      attemptId: submissionId,
      correct: score.correct,
      incorrect: score.incorrect,
      skipped: score.skipped,
      total: score.total,
      percent: score.percent,
      xpEarned: xp,
      feedback: score.feedback,
      isGraded: isGraded,
      reviews: [
        for (final q in realQuestions)
          QuestionReview(
            questionId: q.id,
            correctIndex: q.correctIndex,
            explanation: q.explanation,
          ),
      ],
    );
  }

  @override
  Future<List<QuizAttemptRecord>> getAttemptsForQuiz(String quizId) async {
    final list = _attempts.where((a) => a.quizId == quizId && a.isGraded).toList()
      ..sort((a, b) {
        final byScore = b.correct.compareTo(a.correct);
        return byScore != 0 ? byScore : b.completedAt.compareTo(a.completedAt);
      });
    return list;
  }

  @override
  Future<List<QuizAttemptRecord>> getAttemptsForStudent(String studentId) async {
    final list = _attempts.where((a) => a.studentId == studentId).toList()
      ..sort((a, b) => b.completedAt.compareTo(a.completedAt));
    return list;
  }

  @override
  Future<List<AppUser>> getGlobalLeaderboard() async {
    final users = authRepository?.getAllUsersSync() ?? const <AppUser>[];
    final students = users.where((u) => u.isStudent).toList()
      ..sort((a, b) => b.xp.compareTo(a.xp));
    return students;
  }
}

/// Cloud-backed quiz repository using Supabase PostgreSQL tables and RPCs.
class SupabaseQuizRepository implements QuizRepository {
  SupabaseQuizRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<List<Quiz>> getTeacherQuizzes(String teacherId) async {
    final rows = await _client
        .from('quizzes')
        .select('*, questions(count)')
        .eq('teacher_id', teacherId)
        .order('created_at', ascending: false);

    return (rows as List).map((raw) {
      final map = Map<String, dynamic>.from(raw as Map);
      final qCountList = map['questions'] as List?;
      final count = (qCountList != null && qCountList.isNotEmpty)
          ? ((qCountList.first as Map)['count'] as num?)?.toInt() ?? 0
          : 0;
      map['question_count'] = count;
      return Quiz.fromJson(map);
    }).toList();
  }

  @override
  Future<Quiz> createQuiz({
    required String teacherId,
    required String teacherName,
    required String title,
    required String description,
    required String category,
    required int timeLimitSec,
    bool isPublished = false,
    DateTime? dueAt,
  }) async {
    final code = QuizAuthoringService.generateJoinCode();
    final inserted = await _client
        .from('quizzes')
        .insert({
          'teacher_id': teacherId,
          'title': title.trim(),
          'description': description.trim(),
          'category': category.trim().isEmpty ? 'General Knowledge' : category.trim(),
          'join_code': code,
          'time_limit_sec': timeLimitSec,
          'is_published': isPublished,
          'due_at': dueAt?.toIso8601String(),
        })
        .select()
        .single();
    return Quiz.fromJson(inserted).copyWith(teacherName: teacherName);
  }

  @override
  Future<Quiz> updateQuiz(Quiz quiz) async {
    final updated = await _client
        .from('quizzes')
        .update({
          'title': quiz.title.trim(),
          'description': quiz.description.trim(),
          'category': quiz.category.trim(),
          'time_limit_sec': quiz.timeLimitSec,
          'is_published': quiz.isPublished,
          'due_at': quiz.dueAt?.toIso8601String(),
        })
        .eq('id', quiz.id)
        .select()
        .single();
    return Quiz.fromJson(updated).copyWith(
      teacherName: quiz.teacherName,
      questionCount: quiz.questionCount,
    );
  }

  @override
  Future<void> deleteQuiz(String quizId) async {
    await _client.from('quizzes').delete().eq('id', quizId);
  }

  @override
  Future<List<Question>> getQuizQuestions(String quizId) async {
    final rows = await _client
        .from('questions')
        .select()
        .eq('quiz_id', quizId)
        .order('order_index', ascending: true);
    return (rows as List)
        .map((raw) => Question.fromJson(Map<String, dynamic>.from(raw as Map)))
        .toList();
  }

  @override
  Future<Question> saveQuizQuestion(String quizId, Question question) async {
    final payload = question.toSupabaseJson(quizId);
    if (question.id.isEmpty) {
      final inserted = await _client.from('questions').insert(payload).select().single();
      return Question.fromJson(inserted);
    } else {
      final updated = await _client
          .from('questions')
          .update(payload)
          .eq('id', question.id)
          .select()
          .single();
      return Question.fromJson(updated);
    }
  }

  @override
  Future<void> addQuizQuestions(String quizId, List<Question> questions) async {
    if (questions.isEmpty) return;
    final last = await _client
        .from('questions')
        .select('order_index')
        .eq('quiz_id', quizId)
        .order('order_index', ascending: false)
        .limit(1)
        .maybeSingle();
    final start = ((last?['order_index'] as num?)?.toInt() ?? -1) + 1;
    // One insert statement, so a failure cannot leave half an import behind.
    await _client.from('questions').insert([
      for (final (index, question) in questions.indexed)
        question.copyWith(orderIndex: start + index).toSupabaseJson(quizId),
    ]);
  }

  @override
  Future<void> deleteQuizQuestion(String quizId, String questionId) async {
    await _client.from('questions').delete().eq('id', questionId);
  }

  @override
  Future<StudentQuizBundle?> joinQuizByCode(String joinCode) async {
    final result = await _client.rpc(
      'get_quiz_for_student',
      params: {'p_join_code': joinCode.trim().toUpperCase()},
    );
    if (result == null) return null;
    final map = Map<String, dynamic>.from(result as Map);
    final quiz = Quiz.fromJson(Map<String, dynamic>.from(map['quiz'] as Map));
    final questions = (map['questions'] as List)
        .map((q) => Question.fromJson(Map<String, dynamic>.from(q as Map)))
        .toList();
    final rawGuide = map['study_guide'];
    final studyGuide = rawGuide is Map
        ? StudyGuide.fromJson(Map<String, dynamic>.from(rawGuide))
        : null;
    return StudentQuizBundle(
      quiz: quiz.copyWith(questionCount: questions.length),
      questions: questions,
      studyGuide: studyGuide,
    );
  }

  @override
  Future<QuizSubmissionResult> submitQuizAttempt({
    required String quizId,
    required String studentId,
    required String studentName,
    required List<int?> selectedIndexes,
    required String submissionId,
  }) async {
    final params = {'p_quiz_id': quizId, 'p_answers': selectedIndexes};
    dynamic result;
    try {
      result = await _client.rpc(
        'submit_quiz_attempt',
        params: {...params, 'p_submission_id': submissionId},
      );
    } on PostgrestException catch (e) {
      // Before migration 004 the function takes no submission id.
      if (e.code != 'PGRST202') rethrow;
      result = await _client.rpc('submit_quiz_attempt', params: params);
    }
    final map = Map<String, dynamic>.from(result as Map);
    final percent = (map['percent'] as num).toDouble();
    final reviews = (map['review'] as List)
        .map((r) => QuestionReview.fromJson(Map<String, dynamic>.from(r as Map)))
        .toList();

    return QuizSubmissionResult(
      attemptId: map['attempt_id'] as String,
      correct: (map['correct'] as num).toInt(),
      incorrect: (map['incorrect'] as num).toInt(),
      skipped: (map['skipped'] as num).toInt(),
      total: (map['total'] as num).toInt(),
      percent: percent,
      xpEarned: (map['xp_earned'] as num).toInt(),
      feedback: ScoringService.feedbackFor(percent),
      reviews: reviews,
      isGraded: map['is_graded'] as bool? ?? true,
    );
  }

  @override
  Future<List<QuizAttemptRecord>> getAttemptsForQuiz(String quizId) async {
    final query =
        _client.from('quiz_attempts').select('*, profiles(display_name)').eq('quiz_id', quizId);
    List<Map<String, dynamic>> rows;
    try {
      // Filter in the database: it returns a limited number of rows, and
      // high-scoring retakes would push graded attempts out of the list.
      rows = await query
          .eq('is_graded', true)
          .order('correct', ascending: false)
          .order('completed_at', ascending: false);
    } on PostgrestException catch (e) {
      // Before migration 004 there is no is_graded column.
      if (e.code != '42703') rethrow;
      rows = await query
          .order('correct', ascending: false)
          .order('completed_at', ascending: false);
    }

    return rows.map((map) {
      final profile = map['profiles'] as Map?;
      final answersList = (map['answers'] as List?)
              ?.map((e) => e == null ? null : (e as num).toInt())
              .toList() ??
          const <int?>[];
      return QuizAttemptRecord(
        id: map['id'] as String,
        quizId: map['quiz_id'] as String,
        studentId: map['student_id'] as String,
        studentName: (profile?['display_name'] as String?) ?? 'Student',
        answers: answersList,
        correct: (map['correct'] as num).toInt(),
        incorrect: (map['incorrect'] as num).toInt(),
        skipped: (map['skipped'] as num).toInt(),
        total: (map['total'] as num).toInt(),
        xpEarned: (map['xp_earned'] as num).toInt(),
        completedAt: DateTime.tryParse(map['completed_at'] as String? ?? '') ?? DateTime.now(),
        isGraded: map['is_graded'] as bool? ?? true,
      );
    }).toList();
  }

  @override
  Future<List<QuizAttemptRecord>> getAttemptsForStudent(String studentId) async {
    final rows = await _client
        .from('quiz_attempts')
        .select('*, profiles(display_name)')
        .eq('student_id', studentId)
        .order('completed_at', ascending: false);

    return (rows as List).map((raw) {
      final map = Map<String, dynamic>.from(raw as Map);
      final profile = map['profiles'] as Map?;
      final answersList = (map['answers'] as List?)
              ?.map((e) => e == null ? null : (e as num).toInt())
              .toList() ??
          const <int?>[];
      return QuizAttemptRecord(
        id: map['id'] as String,
        quizId: map['quiz_id'] as String,
        studentId: map['student_id'] as String,
        studentName: (profile?['display_name'] as String?) ?? 'Student',
        answers: answersList,
        correct: (map['correct'] as num).toInt(),
        incorrect: (map['incorrect'] as num).toInt(),
        skipped: (map['skipped'] as num).toInt(),
        total: (map['total'] as num).toInt(),
        xpEarned: (map['xp_earned'] as num).toInt(),
        completedAt: DateTime.tryParse(map['completed_at'] as String? ?? '') ?? DateTime.now(),
        isGraded: map['is_graded'] as bool? ?? true,
      );
    }).toList();
  }

  /// Parses a privacy-safe row from `get_global_leaderboard` (which omits
  /// user UUIDs, emails, roles, and activity timestamps) into an [AppUser].
  static AppUser leaderboardRowToAppUser(
    Map<String, dynamic> map,
    int fallbackRank,
  ) {
    final rank = (map['rank'] as num?)?.toInt() ?? fallbackRank;
    return AppUser(
      id: (map['id'] as String?) ?? 'leaderboard-$rank',
      email: '',
      displayName: (map['display_name'] as String?) ?? 'Learner',
      role: UserRole.student,
      xp: (map['xp'] as num?)?.toInt() ?? 0,
      streak: (map['streak'] as num?)?.toInt() ?? 0,
      highScorePercent: (map['high_score_percent'] as num?)?.toDouble() ?? 0,
    );
  }

  @override
  Future<List<AppUser>> getGlobalLeaderboard() async {
    try {
      final rows = await _client.rpc(
        'get_global_leaderboard',
        params: {'p_limit': 25},
      );
      final list = rows as List? ?? const [];
      return [
        for (var i = 0; i < list.length; i++)
          leaderboardRowToAppUser(
            Map<String, dynamic>.from(list[i] as Map),
            i + 1,
          ),
      ];
    } on PostgrestException catch (e) {
      // Fallback only before migration 010 installs `get_global_leaderboard`.
      if (e.code != '42883' && e.code != 'PGRST202') rethrow;
      final rows = await _client
          .from('profiles')
          .select('id, display_name, role, xp, streak, high_score_percent')
          .eq('role', 'student')
          .order('xp', ascending: false)
          .limit(25);

      return (rows as List)
          .map((raw) => AppUser.fromJson(Map<String, dynamic>.from(raw as Map)))
          .toList();
    }
  }
}
