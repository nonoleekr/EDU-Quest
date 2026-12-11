import 'package:hive/hive.dart';

class UserProfile extends HiveObject {
  UserProfile({
    required this.name,
    this.xp = 0,
    this.streak = 0,
    this.lastActiveDate,
    this.highScorePercent = 0,
  });

  String name;
  int xp;
  int streak;
  DateTime? lastActiveDate;
  double highScorePercent;
}

class UserProfileAdapter extends TypeAdapter<UserProfile> {
  @override
  final int typeId = 2;

  @override
  UserProfile read(BinaryReader reader) {
    final numFields = reader.readByte();
    final fields = <int, dynamic>{
      for (var i = 0; i < numFields; i++) reader.readByte(): reader.read(),
    };
    return UserProfile(
      name: fields[0] as String,
      xp: fields[1] as int,
      streak: fields[2] as int,
      lastActiveDate: fields[3] as DateTime?,
      highScorePercent: fields[4] as double,
    );
  }

  @override
  void write(BinaryWriter writer, UserProfile obj) {
    writer
      ..writeByte(5)
      ..writeByte(0)
      ..write(obj.name)
      ..writeByte(1)
      ..write(obj.xp)
      ..writeByte(2)
      ..write(obj.streak)
      ..writeByte(3)
      ..write(obj.lastActiveDate)
      ..writeByte(4)
      ..write(obj.highScorePercent);
  }
}
