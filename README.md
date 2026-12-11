# EduQuest

EduQuest is a **16-bit Cozy Classroom RPG** education quiz platform built with Flutter, Riverpod, `go_router`, Hive, and Supabase. It supports both **Teachers** (authoring quizzes, publishing 6-character join codes, viewing student results & CSV exports) and **Students** (joining teacher quizzes by code, taking timed quizzes with server-side grading, solo offline practice, XP/levels, daily streaks, achievement crests, and global rankings).

## Features

- **Dual Roles (Teacher & Student):**
  - **Teacher:** Create/edit quizzes (Draft/Published), manage MCQs with duplicate-question prevention, copy join codes, inspect per-question accuracy analytics, and copy CSV gradebooks.
  - **Student:** Join teacher quizzes via 6-character code (with pre-quiz briefing, Previous/Next navigation, and server-side anti-cheat grading) or practice offline by category.
- **16-Bit Pixel RPG Visual Design ([docs/DESIGN.md](docs/DESIGN.md)):**
  - **Daylight Scroll (Light)** default theme + **Dungeon Night (Dark)** mode toggle.
  - Bundled `Silkscreen` + `Plus Jakarta Sans` typography, custom `CustomPainter` pixel sprites, adaptive Navigation Rail (desktop) / Bottom Nav (mobile), and optional 8-bit synthesized chiptune SFX toggle.
- **Dual Runtime Modes:**
  - **Local Demo Mode (zero setup):** Pre-seeded with Demo Teacher, Demo Student, and sample quiz `EDU101`.
  - **Supabase Cloud Mode:** PostgreSQL + Auth + Row Level Security (RLS) + server-side `get_quiz_for_student` and `submit_quiz_attempt` RPCs (`supabase/migrations/`).

## Architecture

```text
lib/
├── main.dart                     # Initializes Hive, seeds solo bank, optionally initializes Supabase
├── app/                          # EduQuestApp (MaterialApp.router) + role-based go_router
├── theme/                        # PixelThemeTokens (Daylight Scroll / Dungeon Night)
├── models/                       # AppUser, Quiz, Question, QuizAttempt, LeaderboardEntry
├── data/
│   ├── local/                    # Hive box setup + adapters
│   └── repositories/             # AuthRepository, QuizRepository (Local + Supabase), Hive repos
├── services/                     # ScoringService, QuizSessionService, QuizAuthoringService,
│                                   StreakService, GamificationService, ChiptuneSfxService
├── providers/                    # Riverpod auth, quiz, profile, attempts, badges, preferences
├── views/
│   ├── auth/                     # Sign In / Create Account with role selector
│   ├── teacher/                  # My Quizzes, Quiz Editor, Question Manager, Analytics
│   └── ...                       # Student Dashboard, QuizView, Leaderboard, Profile
└── widgets/pixel/                # PixelPanel, PixelButton, PixelBadge, PixelProgressBar, PixelSprites
```

## Getting Started

Requires the [Flutter SDK](https://docs.flutter.dev/get-started/install).

### 1. Local Demo Mode (Works Immediately)

```bash
flutter pub get
flutter run -d chrome
```

Use **Demo Teacher** or **Demo Student** on the login screen (sample join code: `EDU101`).

### 2. Supabase Cloud Mode

1. Apply the SQL migrations in `supabase/migrations/` (`001_initial_schema.sql` and `002_auto_create_profile_trigger.sql`).
2. Run with your project URL and publishable key (see `.env.example`):

```bash
flutter run -d chrome \
  --dart-define=SUPABASE_URL="https://YOUR_PROJECT_ID.supabase.co" \
  --dart-define=SUPABASE_ANON_KEY="YOUR_SUPABASE_PUBLISHABLE_KEY"
```

### 3. Production Web Build

```bash
flutter build web --release \
  --dart-define=SUPABASE_URL="https://YOUR_PROJECT_ID.supabase.co" \
  --dart-define=SUPABASE_ANON_KEY="YOUR_SUPABASE_PUBLISHABLE_KEY"
```

## Testing & Verification

```bash
flutter analyze
flutter test
```

CI runs `flutter analyze` and `flutter test` automatically via `.github/workflows/ci.yml`.
