import 'question.dart';
import 'study_guide.dart';

class Quiz {
  const Quiz({
    required this.id,
    required this.teacherId,
    required this.teacherName,
    required this.title,
    this.description = '',
    this.category = 'General Knowledge',
    required this.joinCode,
    this.timeLimitSec = 120,
    this.isPublished = false,
    this.dueAt,
    required this.createdAt,
    this.questionCount = 0,
  });

  final String id;
  final String teacherId;
  final String teacherName;
  final String title;
  final String description;
  final String category;
  final String joinCode;
  final int timeLimitSec;
  final bool isPublished;
  final DateTime? dueAt;
  final DateTime createdAt;
  final int questionCount;

  Quiz copyWith({
    String? id,
    String? teacherId,
    String? teacherName,
    String? title,
    String? description,
    String? category,
    String? joinCode,
    int? timeLimitSec,
    bool? isPublished,
    DateTime? dueAt,
    DateTime? createdAt,
    int? questionCount,
  }) {
    return Quiz(
      id: id ?? this.id,
      teacherId: teacherId ?? this.teacherId,
      teacherName: teacherName ?? this.teacherName,
      title: title ?? this.title,
      description: description ?? this.description,
      category: category ?? this.category,
      joinCode: joinCode ?? this.joinCode,
      timeLimitSec: timeLimitSec ?? this.timeLimitSec,
      isPublished: isPublished ?? this.isPublished,
      dueAt: dueAt ?? this.dueAt,
      createdAt: createdAt ?? this.createdAt,
      questionCount: questionCount ?? this.questionCount,
    );
  }

  factory Quiz.fromJson(Map<String, dynamic> json) {
    return Quiz(
      id: json['id'] as String,
      teacherId: json['teacher_id'] as String,
      teacherName: (json['teacher_name'] as String?) ?? 'Teacher',
      title: json['title'] as String,
      description: (json['description'] as String?) ?? '',
      category: (json['category'] as String?) ?? 'General Knowledge',
      joinCode: json['join_code'] as String,
      timeLimitSec: (json['time_limit_sec'] as num?)?.toInt() ?? 120,
      isPublished: (json['is_published'] as bool?) ?? false,
      dueAt: json['due_at'] != null ? DateTime.tryParse(json['due_at'] as String) : null,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'] as String) ?? DateTime.now()
          : DateTime.now(),
      questionCount: (json['question_count'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toInsertJson() => {
        'teacher_id': teacherId,
        'title': title,
        'description': description,
        'category': category,
        'join_code': joinCode,
        'time_limit_sec': timeLimitSec,
        'is_published': isPublished,
        'due_at': dueAt?.toIso8601String(),
      };

  /// Everything [Quiz.fromJson] reads, for saving on the device.
  Map<String, dynamic> toJson() => {
        ...toInsertJson(),
        'id': id,
        'teacher_name': teacherName,
        'created_at': createdAt.toIso8601String(),
      };
}

class StudentQuizBundle {
  const StudentQuizBundle({
    required this.quiz,
    required this.questions,
    this.studyGuide,
  });

  final Quiz quiz;
  final List<Question> questions;
  final StudyGuide? studyGuide;
}

class QuestionReview {
  const QuestionReview({
    required this.questionId,
    required this.correctIndex,
    required this.explanation,
  });

  final String questionId;
  final int correctIndex;
  final String explanation;

  factory QuestionReview.fromJson(Map<String, dynamic> json) {
    return QuestionReview(
      questionId: json['question_id'] as String,
      correctIndex: (json['correct_index'] as num).toInt(),
      explanation: (json['explanation'] as String?) ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'question_id': questionId,
        'correct_index': correctIndex,
        'explanation': explanation,
      };
}

class QuizSubmissionResult {
  const QuizSubmissionResult({
    required this.attemptId,
    required this.correct,
    required this.incorrect,
    required this.skipped,
    required this.total,
    required this.percent,
    required this.xpEarned,
    required this.feedback,
    required this.reviews,
    this.isGraded = true,
  });

  final String attemptId;
  final int correct;
  final int incorrect;
  final int skipped;
  final int total;
  final double percent;
  final int xpEarned;
  final String feedback;
  final List<QuestionReview> reviews;

  /// Only a student's first attempt is graded. Later ones are practice.
  final bool isGraded;
}

class QuizAttemptRecord {
  const QuizAttemptRecord({
    required this.id,
    required this.quizId,
    required this.studentId,
    required this.studentName,
    required this.answers,
    required this.correct,
    required this.incorrect,
    required this.skipped,
    required this.total,
    required this.xpEarned,
    required this.completedAt,
    this.isGraded = true,
  });

  final String id;
  final String quizId;
  final String studentId;
  final String studentName;
  final List<int?> answers;
  final int correct;
  final int incorrect;
  final int skipped;
  final int total;
  final int xpEarned;
  final DateTime completedAt;
  final bool isGraded;

  factory QuizAttemptRecord.fromJson(Map<String, dynamic> json) {
    return QuizAttemptRecord(
      id: json['id'] as String,
      quizId: json['quiz_id'] as String,
      studentId: json['student_id'] as String,
      studentName: json['student_name'] as String,
      answers: List<int?>.from(json['answers'] as List),
      correct: json['correct'] as int,
      incorrect: json['incorrect'] as int,
      skipped: json['skipped'] as int,
      total: json['total'] as int,
      xpEarned: json['xp_earned'] as int,
      completedAt: DateTime.parse(json['completed_at'] as String),
      isGraded: json['is_graded'] as bool,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'quiz_id': quizId,
        'student_id': studentId,
        'student_name': studentName,
        'answers': answers,
        'correct': correct,
        'incorrect': incorrect,
        'skipped': skipped,
        'total': total,
        'xp_earned': xpEarned,
        'completed_at': completedAt.toIso8601String(),
        'is_graded': isGraded,
      };

  double get percent => total == 0 ? 0 : (correct / total) * 100;
}
