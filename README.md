# EduQuest

[![Live Demo](https://img.shields.io/badge/Live%20Demo-eduquest--quiz--2026.web.app-3B4CCA?style=for-the-badge&logo=firebase&logoColor=white)](https://eduquest-quiz-2026.web.app)
[![CI](https://github.com/nonoleekr/EDU-Quest/actions/workflows/ci.yml/badge.svg)](https://github.com/nonoleekr/EDU-Quest/actions/workflows/ci.yml)
[![Flutter](https://img.shields.io/badge/Flutter-Cross--Platform-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Supabase](https://img.shields.io/badge/Supabase-Postgres%20%2B%20RLS-3ECF8E?logo=supabase&logoColor=white)](https://supabase.com)

A **16-bit Cozy Classroom RPG** education quiz platform built with **Flutter**, **Riverpod**, **go_router**, **Hive**, and **Supabase**. Teachers author and publish quizzes with 6-character join codes and inspect student analytics, while students join teacher quizzes or practice offline by category to earn XP, daily streaks, and pixel achievement crests.

> **Try it live:** https://eduquest-quiz-2026.web.app

![EduQuest Student Quest Board](docs/screenshots/student-dashboard.png)

---

## Screenshots

| Role-Based Auth (Cloud Mode) | Active Battle Quiz & Explanations |
| :---: | :---: |
| ![Auth Screen](docs/screenshots/auth-screen.png) | ![Student Quiz Screen](docs/screenshots/student-quiz.png) |

| Teacher Quest Forge (`My Quizzes`) | Dungeon Night (Dark Mode) Character Sheet |
| :---: | :---: |
| ![Teacher Dashboard](docs/screenshots/teacher-dashboard.png) | ![Dark Mode Profile](docs/screenshots/dark-mode-profile.png) |

---

## Key Features

### For Teachers (Quest Makers)
- **Quiz Authoring & Lifecycle:** Create, edit, publish/unpublish (Draft by default), and delete quizzes with configurable countdown timers and auto-generated 6-character join codes.
- **Question Manager:** Add, search, edit, and delete multiple-choice questions with case-insensitive duplicate prevention and mobile keyboard-safe editing sheets.
- **Question Import & Export:** Paste spreadsheet rows or choose a CSV/JSON file (up to 500 questions, four options each), preview them with bad rows and duplicates skipped, and copy any quiz's questions back out as CSV or JSON.
- **Analytics & Gradebook Export:** Per-quiz KPI tiles (submissions, average score, best score), per-question accuracy progress bars, student submission ledger, and one-click CSV gradebook copy.
- **Role-Tailored Workspace:** Dedicated Teacher Profile (`Quizzes`, `Published`, `Questions`) and Student Global XP Rankings view.

### For Students (Challengers)
- **Join Teacher Quizzes by Code:** Enter a 6-character code (e.g., `EDU101` in Local Demo Mode) → review the Pre-Quiz Briefing Card → answer with Previous/Next navigation → get server-side graded results and full Answer Review.
- **Offline Solo Practice:** Pick a specific category (*Computing Basics, Technology, Science, Mathematics, General Knowledge*) or launch a 10-question mixed quiz backed by Hive local storage.
- **RPG Gamification:** Persistent XP, levels, calendar-based daily streaks, Global XP & personal attempt leaderboards, and 6 pixel achievement crests (*First Steps, Perfect Score, 3-Day Streak, 7-Day Streak, Quiz Veteran, Category Explorer*).

### Design & Security Highlights
- **16-Bit Pixel RPG Design System ([docs/DESIGN.md](docs/DESIGN.md)):** Daylight Scroll (Light) & Dungeon Night (Dark) `ThemeExtension` tokens, bundled `Silkscreen` + `Plus Jakarta Sans` typography, custom `CustomPainter` pixel sprites, adaptive Navigation Rail (desktop) / Bottom Nav (mobile), and pure-Dart synthesized 8-bit chiptune SFX toggle.
- **Anti-Cheat Server-Side Grading:** Row Level Security (RLS) prevents students from reading `questions.correct_index` or unpublished quizzes directly; `get_quiz_for_student` and `submit_quiz_attempt` Postgres RPCs handle quiz delivery and grading securely.
- **Zero-Setup Local Demo Mode:** Runs out of the box without cloud keys using pre-seeded Demo Teacher, Demo Student, and sample quiz `EDU101`. Your demo accounts, quizzes, and results stay on your device after a refresh. Passwords are never saved. Use **Reset demo data** on the login screen to start again.

---

## Tech Stack

| Layer | Technology |
| :--- | :--- |
| **Client** | Flutter (Web, Windows, Android, iOS, macOS, Linux) |
| **State & Routing** | Riverpod (`flutter_riverpod`) + `go_router` role-based redirects |
| **Backend & Auth** | Supabase (Auth, PostgreSQL, Row Level Security, RPC functions, DB triggers) |
| **Offline Persistence** | Hive (`hive` / `hive_flutter`) |
| **Audio** | Pure-Dart 8-bit square-wave PCM WAV synthesizer + `audioplayers` |
| **Hosting & CI** | Firebase Hosting + GitHub Actions (`flutter analyze` + `flutter test`) |

---

## Project Structure

```text
EduQuest/
├── lib/
│   ├── main.dart                     # Hive init, solo bank seed, optional Supabase init
│   ├── app/                          # EduQuestApp (MaterialApp.router) + role-based router
│   ├── theme/                        # PixelThemeTokens (Daylight Scroll / Dungeon Night)
│   ├── models/                       # AppUser, Quiz, Question, QuizAttempt, LeaderboardEntry
│   ├── data/
│   │   ├── local/                    # Hive boxes + TypeAdapters
│   │   └── repositories/             # AuthRepository & QuizRepository (Local + Supabase)
│   ├── services/                     # Scoring, QuizSession, QuizAuthoring, Streak, Gamification, ChiptuneSfx
│   ├── providers/                    # Riverpod auth, quiz, profile, attempts, badges, preferences
│   ├── views/
│   │   ├── auth/                     # Sign In / Create Account with Teacher & Student role picker
│   │   ├── teacher/                  # My Quizzes, Quiz Editor, Question Manager, Analytics
│   │   └── ...                       # Student Dashboard, Battle Quiz, Leaderboard, Profile
│   └── widgets/pixel/                # PixelPanel, PixelButton, PixelBadge, PixelProgressBar, PixelSprites
├── supabase/migrations/              # PostgreSQL schema, RLS, RPCs, profile trigger & grants
├── docs/                             # DESIGN.md + README screenshots
├── test/                             # Unit & widget E2E tests
└── .github/workflows/ci.yml          # Automated analyze + test CI
```

---

## Getting Started

Requires the [Flutter SDK](https://docs.flutter.dev/get-started/install) with Dart 3.12.1 or newer (tested with Flutter 3.44.1). Run `flutter --version` to check yours.

### 1. Run Locally in Demo Mode (No Setup Required)

```bash
git clone https://github.com/nonoleekr/EDU-Quest.git
cd EDU-Quest
flutter pub get
flutter run -d chrome
```

Click **Demo Teacher** or **Demo Student** on the login screen (sample join code: `EDU101`).

### 2. Run Connected to Supabase (Cloud Mode)

1. Create a [Supabase](https://supabase.com) project and apply the SQL migrations in `supabase/migrations/` in order (`001` → `002` → `003` → `004` → `005` → `006` → `007` → `008` → `009` → `010`). When updating an existing deployment, publish the app before applying `004` or `010`; [How EduQuest keeps scores fair](docs/learn/fair-scoring.md) explains why.
2. Run with your project URL and publishable key (see [.env.example](.env.example)):

```bash
flutter run -d chrome \
  --dart-define=SUPABASE_URL="https://YOUR_PROJECT_ID.supabase.co" \
  --dart-define=SUPABASE_ANON_KEY="YOUR_SUPABASE_PUBLISHABLE_KEY"
```

### 3. Build & Deploy Web Release (Firebase Hosting)

```bash
flutter build web --release \
  --dart-define=SUPABASE_URL="https://YOUR_PROJECT_ID.supabase.co" \
  --dart-define=SUPABASE_ANON_KEY="YOUR_SUPABASE_PUBLISHABLE_KEY"

firebase deploy --only hosting
```

---

## Testing

```bash
flutter analyze
flutter test
```

The test suite covers pure-Dart domain services (`ScoringService`, `QuizSessionService`, `QuizAuthoringService`, `StreakService`, `GamificationService`, `ChiptuneSynth`) and full widget flows (Auth validation, Student solo & `EDU101` join-by-code quizzes, Teacher dashboard & profile, Light/Dark theme toggle, SFX toggle, and `390×844` / `1280×800` responsive layouts).

---

## Future Plans (v3.0 Roadmap)

- **Live Classroom Mode (Kahoot-Style):** Real-time teacher-hosted sessions via Supabase Realtime (Presence lobby + Broadcast synced question timers, speed-bonus scoring, and live podium).
- **Classes, Rosters & Deadlines:** Persistent teacher classrooms, scheduled quiz open/due windows, and attempt limits per student.
- **Expanded Gamification:** Unlockable pixel avatar cosmetics, spaced-repetition review of missed questions, and quiz-specific class leaderboards.
- **Native Store Releases:** Packaged Android (APK/AAB), iOS, and Windows desktop installers alongside the Firebase Web deployment.
