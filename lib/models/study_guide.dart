import 'question.dart';

/// Identifies which engine or import flow produced a study guide or draft.
class StudyProviderMode {
  static const String notebooklmImport = 'notebooklm_import';
  static const String freePlan = 'free_plan';
  static const String byokGemini = 'byok_gemini';
  static const String byokOpenRouter = 'byok_openrouter';

  static const Set<String> all = {
    notebooklmImport,
    freePlan,
    byokGemini,
    byokOpenRouter,
  };
}

class StudyNote {
  const StudyNote({
    required this.heading,
    required this.body,
    this.sourceQuote,
  });

  final String heading;
  final String body;
  final String? sourceQuote;

  StudyNote copyWith({
    String? heading,
    String? body,
    String? sourceQuote,
  }) {
    return StudyNote(
      heading: heading ?? this.heading,
      body: body ?? this.body,
      sourceQuote: sourceQuote ?? this.sourceQuote,
    );
  }

  factory StudyNote.fromJson(Map<String, dynamic> json) {
    final rawQuote = (json['sourceQuote'] ?? json['source_quote']) as String?;
    final trimmedQuote = rawQuote?.trim();
    return StudyNote(
      heading: ((json['heading'] ?? json['title']) as String? ?? '').trim(),
      body: ((json['body'] ?? json['content'] ?? json['text']) as String? ?? '').trim(),
      sourceQuote: trimmedQuote != null && trimmedQuote.isNotEmpty ? trimmedQuote : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'heading': heading,
        'body': body,
        if (sourceQuote != null && sourceQuote!.isNotEmpty) 'source_quote': sourceQuote,
      };
}

class StudyCitation {
  const StudyCitation({
    required this.label,
    required this.quote,
  });

  final String label;
  final String quote;

  factory StudyCitation.fromJson(Map<String, dynamic> json) {
    return StudyCitation(
      label: ((json['label'] ?? json['source']) as String? ?? 'Source').trim(),
      quote: ((json['quote'] ?? json['text']) as String? ?? '').trim(),
    );
  }

  Map<String, dynamic> toJson() => {
        'label': label,
        'quote': quote,
      };
}

class StudyGuide {
  const StudyGuide({
    required this.id,
    required this.ownerId,
    this.quizId,
    required this.title,
    this.sourceLabel = '',
    this.summaryMd = '',
    this.notes = const [],
    this.citations = const [],
    this.providerMode = StudyProviderMode.notebooklmImport,
    this.isPublished = false,
    this.isLocalOnly = false,
    this.practiceQuestions = const [],
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String ownerId;
  final String? quizId;
  final String title;
  final String sourceLabel;
  final String summaryMd;
  final List<StudyNote> notes;
  final List<StudyCitation> citations;
  final String providerMode;
  final bool isPublished;

  /// True for student solo-practice guides kept strictly on-device in Hive.
  final bool isLocalOnly;

  /// Local-only solo practice MCQs (never written to Supabase study_guides).
  final List<Question> practiceQuestions;

  final DateTime createdAt;
  final DateTime updatedAt;

  StudyGuide copyWith({
    String? id,
    String? ownerId,
    String? quizId,
    bool clearQuizId = false,
    String? title,
    String? sourceLabel,
    String? summaryMd,
    List<StudyNote>? notes,
    List<StudyCitation>? citations,
    String? providerMode,
    bool? isPublished,
    bool? isLocalOnly,
    List<Question>? practiceQuestions,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return StudyGuide(
      id: id ?? this.id,
      ownerId: ownerId ?? this.ownerId,
      quizId: clearQuizId ? null : (quizId ?? this.quizId),
      title: title ?? this.title,
      sourceLabel: sourceLabel ?? this.sourceLabel,
      summaryMd: summaryMd ?? this.summaryMd,
      notes: notes ?? this.notes,
      citations: citations ?? this.citations,
      providerMode: providerMode ?? this.providerMode,
      isPublished: isPublished ?? this.isPublished,
      isLocalOnly: isLocalOnly ?? this.isLocalOnly,
      practiceQuestions: practiceQuestions ?? this.practiceQuestions,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory StudyGuide.fromJson(Map<String, dynamic> json) {
    final rawNotes = (json['notes_json'] ?? json['notes']) as List? ?? const [];
    final rawCitations = (json['citations_json'] ?? json['citations']) as List? ?? const [];
    final rawPractice = json['practice_questions'] as List? ?? const [];

    return StudyGuide(
      id: (json['id'] as String?) ?? '',
      ownerId: (json['owner_id'] as String?) ?? '',
      quizId: json['quiz_id'] as String?,
      title: (json['title'] as String?) ?? 'Study Guide',
      sourceLabel: (json['source_label'] as String?) ?? '',
      summaryMd: (json['summary_md'] as String?) ?? '',
      notes: [
        for (final item in rawNotes)
          if (item is Map) StudyNote.fromJson(Map<String, dynamic>.from(item)),
      ],
      citations: [
        for (final item in rawCitations)
          if (item is Map) StudyCitation.fromJson(Map<String, dynamic>.from(item)),
      ],
      providerMode: StudyProviderMode.all.contains(json['provider_mode'])
          ? json['provider_mode'] as String
          : StudyProviderMode.notebooklmImport,
      isPublished: (json['is_published'] as bool?) ?? false,
      isLocalOnly: (json['is_local_only'] as bool?) ?? false,
      practiceQuestions: [
        for (final item in rawPractice)
          if (item is Map) Question.fromJson(Map<String, dynamic>.from(item)),
      ],
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'] as String) ?? DateTime.now()
          : DateTime.now(),
      updatedAt: json['updated_at'] != null
          ? DateTime.tryParse(json['updated_at'] as String) ?? DateTime.now()
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toSupabaseInsertJson() => {
        'owner_id': ownerId,
        'quiz_id': quizId,
        'title': title.trim(),
        'source_label': sourceLabel.trim(),
        'summary_md': summaryMd.trim(),
        'notes_json': [for (final note in notes) note.toJson()],
        'citations_json': [for (final citation in citations) citation.toJson()],
        'provider_mode': StudyProviderMode.all.contains(providerMode)
            ? providerMode
            : StudyProviderMode.notebooklmImport,
        'is_published': isPublished,
      };

  Map<String, dynamic> toSupabaseUpdateJson() => {
        'quiz_id': quizId,
        'title': title.trim(),
        'source_label': sourceLabel.trim(),
        'summary_md': summaryMd.trim(),
        'notes_json': [for (final note in notes) note.toJson()],
        'citations_json': [for (final citation in citations) citation.toJson()],
        'provider_mode': StudyProviderMode.all.contains(providerMode)
            ? providerMode
            : StudyProviderMode.notebooklmImport,
        'is_published': isPublished,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };

  /// Full JSON representation for local on-device Hive persistence.
  Map<String, dynamic> toJson() => {
        ...toSupabaseInsertJson(),
        'id': id,
        'is_local_only': isLocalOnly,
        'practice_questions': [
          for (final q in practiceQuestions)
            {
              'id': q.id,
              'category': q.category,
              'text': q.text,
              'options': q.options,
              'correctIndex': q.correctIndex,
              'explanation': q.explanation,
              'order_index': q.orderIndex,
            },
        ],
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };
}

/// Validated, review-ready study pack produced by NotebookLM import or an AI adapter.
class StudyPackDraft {
  const StudyPackDraft({
    required this.title,
    required this.summaryMd,
    required this.notes,
    required this.citations,
    required this.questions,
    required this.warnings,
    required this.providerMode,
  });

  final String title;
  final String summaryMd;
  final List<StudyNote> notes;
  final List<StudyCitation> citations;
  final List<Question> questions;
  final List<String> warnings;
  final String providerMode;

  bool get hasStudyContent => summaryMd.trim().isNotEmpty || notes.isNotEmpty;
  bool get hasQuestions => questions.isNotEmpty;

  StudyGuide toStudyGuide({
    required String ownerId,
    String? quizId,
    String sourceLabel = '',
    bool isPublished = false,
    bool isLocalOnly = false,
    List<Question>? practiceQuestions,
  }) {
    final now = DateTime.now();
    return StudyGuide(
      id: '',
      ownerId: ownerId,
      quizId: quizId,
      title: title,
      sourceLabel: sourceLabel,
      summaryMd: summaryMd,
      notes: notes,
      citations: citations,
      providerMode: providerMode,
      isPublished: isLocalOnly ? false : isPublished,
      isLocalOnly: isLocalOnly,
      practiceQuestions: isLocalOnly ? (practiceQuestions ?? questions) : const [],
      createdAt: now,
      updatedAt: now,
    );
  }
}
