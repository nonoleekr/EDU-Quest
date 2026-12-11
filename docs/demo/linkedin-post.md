# EduQuest — LinkedIn Post Drafts

Attach video: `docs/demo/eduquest-linkedin-demo.mp4` (1280×720 HD, H.264 MP4, ~34s with visible cursor walkthrough)

---

## Option 1 — Product Story & Live Demo (Recommended)

What started as a simple Python terminal quiz project just evolved into **EduQuest** — a full-stack, **16-bit Cozy Classroom RPG** quiz platform for teachers and students.

I wanted to build an education app that actually feels fun to use, without sacrificing readability or real classroom workflows:

- **For Teachers (Quest Makers):** Create quizzes as Drafts, manage multiple-choice questions with duplicate detection, publish a 6-character join code (like `EDU101`), inspect per-question accuracy bars, and copy CSV gradebooks in one click.
- **For Students (Challengers):** Join a teacher's quiz by code with a pre-quiz briefing, navigate freely before submitting, get instant answer reviews, or practice offline by category to earn XP, daily streaks, and pixel achievement crests.
- **Built for Real UX & Security:**
  - Custom **16-bit Pixel RPG Design System** with Daylight Scroll (Light) & Dungeon Night (Dark) modes, custom `CustomPainter` pixel sprites, adaptive desktop/mobile layouts, and synthesized 8-bit chiptune SFX.
  - **Anti-cheat server-side grading** on Supabase (PostgreSQL + Row Level Security + RPCs so students never receive answer keys before submission).
  - Full CI/CD checks (34 unit & widget tests, 0 analyzer warnings) and live deployment on Firebase Hosting.
- **What's Next (v3.0 Roadmap):** Live Kahoot-style classroom sessions (Supabase Realtime), bulk JSON/CSV question import, persistent teacher classrooms & deadlines, and unlockable pixel avatars.

Try it live: https://eduquest-quiz-2026.web.app
Source code: https://github.com/nonoleekr/EDU-Quest

Would love your feedback—especially from teachers, students, or fellow Flutter & Supabase builders!

#Flutter #Supabase #Firebase #FullStackDevelopment #EdTech #UIUXDesign #PixelArt #SoftwareEngineering #BuildInPublic

---

## Option 2 — Concise Builder / Technical Highlight

Shipped **EduQuest** — a 16-bit RPG quiz platform where teachers publish timed quizzes via join codes and students level up with XP, streaks, and pixel achievement crests.

**Stack & Architecture:**
- **Frontend:** Flutter (Web / Desktop / Mobile) + Riverpod + `go_router` role-based routing + Hive offline solo practice
- **Backend:** Supabase Auth + PostgreSQL + Row Level Security + server-side `get_quiz_for_student` / `submit_quiz_attempt` RPCs
- **UI/UX:** Custom `ThemeExtension` design system (Daylight Scroll light + Dungeon Night dark), `CustomPainter` pixel sprites, and pure-Dart synthesized 8-bit WAV SFX
- **Quality & Hosting:** GitHub Actions CI (34 tests passing) + Firebase Hosting

Live demo: https://eduquest-quiz-2026.web.app
GitHub: https://github.com/nonoleekr/EDU-Quest

#FlutterDev #Supabase #FirebaseHosting #EdTech #IndieDev #PixelArt #PortfolioProject
