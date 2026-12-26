enum UserRole {
  teacher,
  student;

  String get value => name;

  String get label => this == UserRole.teacher ? 'Teacher' : 'Student';

  static UserRole fromString(String? value) {
    if (value?.toLowerCase() == 'teacher') return UserRole.teacher;
    return UserRole.student;
  }
}

class AppUser {
  const AppUser({
    required this.id,
    required this.email,
    required this.displayName,
    required this.role,
    this.xp = 0,
    this.streak = 0,
    this.lastActiveDate,
    this.highScorePercent = 0,
    this.isGuest = false,
  });

  final String id;
  final String email;
  final String displayName;
  final UserRole role;
  final int xp;
  final int streak;
  final DateTime? lastActiveDate;
  final double highScorePercent;
  final bool isGuest;

  bool get isTeacher => role == UserRole.teacher;
  bool get isStudent => role == UserRole.student;

  AppUser copyWith({
    String? id,
    String? email,
    String? displayName,
    UserRole? role,
    int? xp,
    int? streak,
    DateTime? lastActiveDate,
    double? highScorePercent,
    bool? isGuest,
  }) {
    return AppUser(
      id: id ?? this.id,
      email: email ?? this.email,
      displayName: displayName ?? this.displayName,
      role: role ?? this.role,
      xp: xp ?? this.xp,
      streak: streak ?? this.streak,
      lastActiveDate: lastActiveDate ?? this.lastActiveDate,
      highScorePercent: highScorePercent ?? this.highScorePercent,
      isGuest: isGuest ?? this.isGuest,
    );
  }

  factory AppUser.fromJson(Map<String, dynamic> json, {String email = ''}) {
    return AppUser(
      id: json['id'] as String,
      email: (json['email'] as String?) ?? email,
      displayName: (json['display_name'] as String?) ?? 'Learner',
      role: UserRole.fromString(json['role'] as String?),
      xp: (json['xp'] as num?)?.toInt() ?? 0,
      streak: (json['streak'] as num?)?.toInt() ?? 0,
      lastActiveDate: json['last_active_date'] != null
          ? DateTime.tryParse(json['last_active_date'] as String)
          : null,
      highScorePercent: (json['high_score_percent'] as num?)?.toDouble() ?? 0,
      isGuest: (json['is_guest'] as bool?) ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'email': email,
        'display_name': displayName,
        'role': role.value,
        'xp': xp,
        'streak': streak,
        'last_active_date': lastActiveDate?.toIso8601String(),
        'high_score_percent': highScorePercent,
        'is_guest': isGuest,
      };
}
