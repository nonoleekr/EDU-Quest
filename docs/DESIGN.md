# EduQuest — 16-Bit Cozy Classroom RPG Design System

## 1. Visual Direction & Principles

EduQuest uses a **16-Bit Cozy Classroom RPG** aesthetic inspired by handheld RPG menus (*Pokémon Emerald*, *Stardew Valley*, *Chrono Trigger* dialogue frames).

- **Warm & Inviting (Not Generic Dark Arcade):** Defaults to **Daylight Scroll (Light)** parchment (`#F6F1DF`) with a top-bar toggle to **Dungeon Night (Dark)** (`#181625`).
- **Readable Hybrid Typography:** `Silkscreen` (pixel display) is used strictly for HUD titles, XP/timer numerals, join codes, and badge labels. `PlusJakartaSans` is used for multi-line quiz questions, answer options, explanations, and teacher forms (`< 80 chars` per line).
- **Intentional Pixel Geometry:** `4px` stepped notched corners, `2px` solid ink borders, and `4px` offset solid drop shadows (`Offset(4, 4)` with zero blur).
- **Above-the-Fold CTA First:** Primary actions (**Join Quiz**, **Start Quiz**, **New Quiz**, **Sign In**) sit inside the initial viewport on both `1280 × 800` desktop and `390 × 844` mobile.
- **Cross-Platform Crisp Pixel Art:** Custom `CustomPainter` pixel matrices (`isAntiAlias = false`) scaled cleanly on the `4px` grid — no OS emojis that render inconsistently across Windows/Web/Mobile.

---

## 2. Color Tokens (`PixelThemeTokens`)

All pairs target WCAG AA contrast (`>= 4.5:1` body text, `>= 3:1` large text & UI controls).

| Semantic Token | Daylight Scroll (Light) | Dungeon Night (Dark) | Role |
| :--- | :--- | :--- | :--- |
| `canvas` | `#F6F1DF` | `#181625` | Scaffold / page background |
| `surface` | `#FFFDF5` | `#252238` | Dialog boxes, cards, text inputs |
| `surfaceAlt` | `#EDE6CE` | `#312D4A` | Secondary insets, inactive segments |
| `ink` | `#1E1B2E` | `#F2ECD8` | Primary text |
| `mutedInk` | `#5A5570` | `#B4ADC9` | Subtitles, secondary labels |
| `border` | `#1E1B2E` | `#5E568A` | `2px` stepped pixel frame outline |
| `shadow` | `#1E1B2E` | `#0B0912` | `4px` hard pixel drop shadow |
| `primary` | `#3B4CCA` | `#6B7CFF` | Primary CTAs, active nav, selected choice |
| `onPrimary` | `#FFFFFF` | `#0F0D1A` | Text/icons on primary fill |
| `gold` | `#F2B705` | `#FFD147` | XP coins, badges, join code plates, 1st place |
| `onGold` | `#1E1B2E` | `#181625` | Text/icons on gold fill |
| `success` | `#2D9B59` | `#47C978` | Correct answers, published status |
| `danger` | `#D64545` | `#FF6B6B` | Incorrect answers, low timer, destructive CTA |
| `flame` | `#EA6A20` | `#FF944D` | Daily streak badge |

---

## 3. Spacing, Touch Targets & Optical Alignment

- **Base Grid:** `4px` micro / `8px` standard (`4, 8, 12, 16, 24, 32`).
- **Touch Targets:** Minimum `48 × 48 dp` for buttons, answer options (`>= 52dp`), and AppBar/nav controls, with `>= 8px` spacing between choices.
- **Optical Alignment for Pixel Plates (`PixelBadge`):**
  - `height: 36px` (or `32px` compact), `4px` stepped corners.
  - Leading sprite inset `12px`, sprite-to-label gap `8px`, text-only horizontal inset `14px`.
- **Responsive Breakpoints (`PixelBreakpoint`):**
  - **Wide (`>= 1024px`, 12 cols):** Max content width `1120px`, `32px` outer margin, `24px` gutter; left `PixelNavigationRail` (`>= 840px`).
  - **Medium (`600–1023px`, 8 cols):** `24px` outer margin, `16px` gutter; 2-column grids.
  - **Narrow (`< 600px`, 4 cols):** `16px` outer margin, `16px` gutter; bottom `PixelBottomNav` in thumb zone; IME-safe scrollable bottom sheet for Teacher question editor.

---

## 4. Audio & Motion Rules

- **Reduced Motion:** `MediaQuery.disableAnimationsOf(context)` disables press-shift translation and low-timer pulsing while keeping all states crisp and legible.
- **Optional 8-Bit SFX:** Enabled by default (`sfxEnabledProvider = true`) with a visible AppBar pixel speaker toggle to mute/unmute anytime. Every SFX cue is paired with visual feedback and `HapticFeedback`.
