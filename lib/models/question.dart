import 'package:hive/hive.dart';

class Question extends HiveObject {
  Question({
    required this.id,
    required this.category,
    required this.text,
    required this.options,
    required this.correctIndex,
    required this.explanation,
    this.quizId,
    this.orderIndex = 0,
  });

  final String id;
  final String category;
  final String text;
  final List<String> options;
  final int correctIndex;
  final String explanation;
  final String? quizId;
  final int orderIndex;

  bool isCorrect(int selectedIndex) => selectedIndex == correctIndex;

  Question copyWith({
    String? id,
    String? category,
    String? text,
    List<String>? options,
    int? correctIndex,
    String? explanation,
    String? quizId,
    int? orderIndex,
  }) {
    return Question(
      id: id ?? this.id,
      category: category ?? this.category,
      text: text ?? this.text,
      options: options ?? this.options,
      correctIndex: correctIndex ?? this.correctIndex,
      explanation: explanation ?? this.explanation,
      quizId: quizId ?? this.quizId,
      orderIndex: orderIndex ?? this.orderIndex,
    );
  }

  factory Question.fromJson(Map<String, dynamic> json) {
    return Question(
      id: json['id'] as String,
      category: (json['category'] as String?) ?? 'General Knowledge',
      text: json['text'] as String,
      options: List<String>.from(json['options'] as List),
      correctIndex: (json['correctIndex'] ?? json['correct_index'] ?? -1) as int,
      explanation: (json['explanation'] as String?) ?? '',
      quizId: json['quiz_id'] as String?,
      orderIndex: (json['order_index'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toSupabaseJson(String targetQuizId) => {
        'quiz_id': targetQuizId,
        'text': text,
        'options': options,
        'correct_index': correctIndex,
        'explanation': explanation,
        'order_index': orderIndex,
      };
}

class QuestionAdapter extends TypeAdapter<Question> {
  @override
  final int typeId = 0;

  @override
  Question read(BinaryReader reader) {
    final numFields = reader.readByte();
    final fields = <int, dynamic>{
      for (var i = 0; i < numFields; i++) reader.readByte(): reader.read(),
    };
    return Question(
      id: fields[0] as String,
      category: fields[1] as String,
      text: fields[2] as String,
      options: (fields[3] as List).cast<String>(),
      correctIndex: fields[4] as int,
      explanation: fields[5] as String,
    );
  }

  @override
  void write(BinaryWriter writer, Question obj) {
    writer
      ..writeByte(6)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.category)
      ..writeByte(2)
      ..write(obj.text)
      ..writeByte(3)
      ..write(obj.options)
      ..writeByte(4)
      ..write(obj.correctIndex)
      ..writeByte(5)
      ..write(obj.explanation);
  }
}
