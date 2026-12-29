import 'package:hive_flutter/hive_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/study_guide.dart';
import '../local/demo_store.dart';

/// Persists on-device study guides (student solo-practice guides in Cloud Mode,
/// and all guides in Local Demo Mode) using a resilient Hive JSON box.
class HiveStudyGuideStore implements DemoStore {
  HiveStudyGuideStore._(this._box);

  final Box<String> _box;

  static Future<HiveStudyGuideStore> open() async =>
      HiveStudyGuideStore._(await Hive.openBox<String>('study_guides_box'));

  @override
  String? read(String key) => _box.get(key);

  @override
  Future<void> write(String key, String value) => _box.put(key, value);

  @override
  Future<void> clear() => _box.clear();
}

abstract class StudyGuideRepository {
  Future<List<StudyGuide>> getGuidesForOwner(String ownerId);

  Future<StudyGuide?> getGuideForQuiz(String quizId, {bool publishedOnly = false});

  Future<StudyGuide> saveGuide(StudyGuide guide);

  Future<void> deleteGuide(String guideId);
}

/// On-device study guide repository. With [store], guides persist in Hive across
/// app restarts and web refreshes; without [store], stays in-memory for tests.
class LocalStudyGuideRepository implements StudyGuideRepository {
  LocalStudyGuideRepository({this.store}) {
    _restore();
  }

  static const _storeKey = 'guides';

  final DemoStore? store;
  final Map<String, StudyGuide> _guides = {};

  void _restore() {
    final saved = store?.readJson(_storeKey, (json) => [
          for (final item in json['guides'] as List)
            StudyGuide.fromJson(Map<String, dynamic>.from(item as Map)),
        ]);
    if (saved == null) return;
    _guides
      ..clear()
      ..addAll({for (final guide in saved) guide.id: guide});
  }

  Future<void> _save() async => store?.writeJson(_storeKey, {
        'guides': [for (final guide in _guides.values) guide.toJson()],
      });

  @override
  Future<List<StudyGuide>> getGuidesForOwner(String ownerId) async {
    final list = _guides.values.where((g) => g.ownerId == ownerId).toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  @override
  Future<StudyGuide?> getGuideForQuiz(String quizId, {bool publishedOnly = false}) async {
    for (final guide in _guides.values) {
      if (guide.quizId == quizId && (!publishedOnly || guide.isPublished)) {
        return guide;
      }
    }
    return null;
  }

  @override
  Future<StudyGuide> saveGuide(StudyGuide guide) async {
    final now = DateTime.now();
    final id = guide.id.isEmpty ? 'guide-${now.microsecondsSinceEpoch}' : guide.id;

    // Preserve one companion study guide per quiz, matching DB unique index.
    if (guide.quizId != null) {
      for (final entry in _guides.entries.toList()) {
        if (entry.key != id && entry.value.quizId == guide.quizId) {
          _guides[entry.key] = entry.value.copyWith(clearQuizId: true, updatedAt: now);
        }
      }
    }

    final saved = guide.copyWith(
      id: id,
      isPublished: guide.isLocalOnly ? false : guide.isPublished,
      updatedAt: now,
    );
    _guides[id] = saved;
    await _save();
    return saved;
  }

  @override
  Future<void> deleteGuide(String guideId) async {
    _guides.remove(guideId);
    await _save();
  }
}

/// Cloud-backed repository for teacher-authored study guides in Supabase.
/// Student solo-practice guides (`isLocalOnly == true`) stay in [LocalStudyGuideRepository].
class SupabaseStudyGuideRepository implements StudyGuideRepository {
  SupabaseStudyGuideRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<List<StudyGuide>> getGuidesForOwner(String ownerId) async {
    final rows = await _client
        .from('study_guides')
        .select()
        .eq('owner_id', ownerId)
        .order('updated_at', ascending: false);

    return (rows as List)
        .map((raw) => StudyGuide.fromJson(Map<String, dynamic>.from(raw as Map)))
        .toList();
  }

  @override
  Future<StudyGuide?> getGuideForQuiz(String quizId, {bool publishedOnly = false}) async {
    var query = _client.from('study_guides').select().eq('quiz_id', quizId);
    if (publishedOnly) {
      query = query.eq('is_published', true);
    }
    final row = await query.maybeSingle();
    if (row == null) return null;
    return StudyGuide.fromJson(Map<String, dynamic>.from(row));
  }

  @override
  Future<StudyGuide> saveGuide(StudyGuide guide) async {
    if (guide.isLocalOnly) {
      throw StateError(
        'Local-only solo study guides must be saved to LocalStudyGuideRepository.',
      );
    }
    if (guide.id.isEmpty) {
      final inserted = await _client
          .from('study_guides')
          .insert(guide.toSupabaseInsertJson())
          .select()
          .single();
      return StudyGuide.fromJson(Map<String, dynamic>.from(inserted));
    }

    final updated = await _client
        .from('study_guides')
        .update(guide.toSupabaseUpdateJson())
        .eq('id', guide.id)
        .select()
        .single();
    return StudyGuide.fromJson(Map<String, dynamic>.from(updated));
  }

  @override
  Future<void> deleteGuide(String guideId) async {
    await _client.from('study_guides').delete().eq('id', guideId);
  }
}
