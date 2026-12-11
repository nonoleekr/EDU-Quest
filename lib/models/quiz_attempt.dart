import 'package:hive/hive.dart';

class QuizAttempt extends HiveObject {
  QuizAttempt({
    required this.id,
    required this.date,
    required this.category,
    required this.correct,
    required this.incorrect,
    required this.skipped,
    required this.total,
    required this.xpEarned,
  });

  final String id;
  final DateTime date;
  final String category;
  final int correct;
  final int incorrect;
  final int skipped;
  final int total;
  final int xpEarned;

  double get percent => total == 0 ? 0 : (correct / total) * 100;
}

class QuizAttemptAdapter extends TypeAdapter<QuizAttempt> {
  @override
  final int typeId = 1;

  @override
  QuizAttempt read(BinaryReader reader) {
    final numFields = reader.readByte();
    final fields = <int, dynamic>{
      for (var i = 0; i < numFields; i++) reader.readByte(): reader.read(),
    };
    return QuizAttempt(
      id: fields[0] as String,
      date: fields[1] as DateTime,
      category: fields[2] as String,
      correct: fields[3] as int,
      incorrect: fields[4] as int,
      skipped: fields[5] as int,
      total: fields[6] as int,
      xpEarned: fields[7] as int,
    );
  }

  @override
  void write(BinaryWriter writer, QuizAttempt obj) {
    writer
      ..writeByte(8)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.date)
      ..writeByte(2)
      ..write(obj.category)
      ..writeByte(3)
      ..write(obj.correct)
      ..writeByte(4)
      ..write(obj.incorrect)
      ..writeByte(5)
      ..write(obj.skipped)
      ..writeByte(6)
      ..write(obj.total)
      ..writeByte(7)
      ..write(obj.xpEarned);
  }
}
