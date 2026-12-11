import 'package:hive_flutter/hive_flutter.dart';

import '../../models/question.dart';
import '../../models/quiz_attempt.dart';
import '../../models/user_profile.dart';

class HiveBoxes {
  static const String questions = 'questions_box';
  static const String attempts = 'attempts_box';
  static const String profile = 'profile_box';

  static Future<void> init() async {
    await Hive.initFlutter();
    Hive.registerAdapter(QuestionAdapter());
    Hive.registerAdapter(QuizAttemptAdapter());
    Hive.registerAdapter(UserProfileAdapter());

    await Hive.openBox<Question>(questions);
    await Hive.openBox<QuizAttempt>(attempts);
    await Hive.openBox<UserProfile>(profile);
  }
}
