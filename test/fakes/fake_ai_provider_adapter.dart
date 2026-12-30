import 'package:eduquest/models/question.dart';
import 'package:eduquest/models/study_guide.dart';
import 'package:eduquest/services/ai/ai_provider_adapter.dart';

/// Deterministic in-memory [AiProviderAdapter] for unit and widget tests.
class FakeAiProviderAdapter implements AiProviderAdapter {
  FakeAiProviderAdapter({
    this.providerMode = StudyProviderMode.byokGemini,
    this.displayName = 'Fake AI Engine',
    this.maxInputChars = 15000,
    this.privacyNotice = 'Test adapter — no network requests are made.',
    this.nextDraft,
    this.nextError,
    this.connectionResult = true,
  });

  @override
  final String providerMode;

  @override
  final String displayName;

  @override
  final int maxInputChars;

  @override
  final String privacyNotice;

  StudyPackDraft? nextDraft;
  AiGenerationException? nextError;
  bool connectionResult;

  final List<StudyPackRequest> recordedRequests = [];

  @override
  Future<StudyPackDraft> generateStudyPack(StudyPackRequest request) async {
    recordedRequests.add(request);
    if (nextError != null) throw nextError!;
    return nextDraft ?? _defaultDraft();
  }

  @override
  Future<bool> testConnection() async {
    if (nextError != null) throw nextError!;
    return connectionResult;
  }

  StudyPackDraft _defaultDraft() => StudyPackDraft(
        title: 'Sample Grounded Study Pack',
        summaryMd: 'Concise overview grounded in the uploaded material.',
        notes: const [
          StudyNote(
            heading: 'Core Concept',
            body: 'Key takeaway extracted from the source.',
            sourceQuote: 'Verbatim quote from the source.',
          ),
        ],
        citations: const [
          StudyCitation(
            label: 'Core Concept',
            quote: 'Verbatim quote from the source.',
          ),
        ],
        questions: [
          Question(
            id: '',
            category: 'Study',
            text: 'Which statement matches the source material?',
            options: const ['Grounded answer', 'Distractor B', 'Distractor C', 'Distractor D'],
            correctIndex: 0,
            explanation: 'Directly supported by the source quote.',
          ),
        ],
        warnings: const [],
        providerMode: providerMode,
      );
}
