# Phone Movie Detail Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Make the phone movie detail page a stacked, full-width page with larger text, genre under the title, and a scrollable long plot.

**Architecture:** A new `MovieDetailMobileBody` widget renders the compact layout and is used only when `WindowClass.isCompact`. `AccentButton` gains a `large` variant for the full-width Play. Desktop keeps its existing row.

**Tech Stack:** Flutter, Dart, widget tests.

**Spec:** `docs/superpowers/specs/2026-12-02-mobile-movie-detail-design.md`

## Global Constraints

- Compact breakpoint is width below 600dp (`WindowClass.compact`).
- Desktop layout must not change.
- Side margins 16dp; poster 240dp capped at screen width minus 32.
- Title 28sp; genre 14sp directly under the title and not repeated; plot 15sp, height 1.55; Play 50dp tall, 16sp label.
- The whole compact column scrolls.

## Review Focus

- A plot longer than the screen: it must scroll, with the trailer and cast still reachable.
- A movie with no genre: the title must not leave an empty gap.
- A 360dp-wide phone: the 240dp poster and full-width Play must not overflow.
- An empty poster path: the fallback card must still fill the 2:3 frame.
- Desktop width: the compact body must not be used.

---

### Task 1: Large accent button

**Files:**
- Modify: `app/lib/widgets/common.dart` (`AccentButton`)
- Test: `app/test/accent_button_test.dart` (create)

**Interfaces:**
- Produces: `AccentButton({bool large = false})`; when `large`, the label is 16sp, the icon 20, and the minimum height 50.

- [ ] **Step 1: Write the failing test** — pump an `AccentButton(label: 'Play', large: true)` and assert its minimum height is at least 50 and its label style is 16sp.
- [ ] **Step 2: Run it and confirm it fails** (unknown `large` parameter).
- [ ] **Step 3: Add `large`** to `AccentButton`, defaulting to false, leaving the existing sizes untouched.
- [ ] **Step 4: Run the test and the suite.**
- [ ] **Step 5: Commit** — `Add a large accent button for the phone detail page`.

### Task 2: Stacked phone movie page

**Files:**
- Modify: `app/lib/features/movies/movie_detail_screen.dart`
- Test: `app/test/movie_detail_mobile_test.dart` (create)

**Interfaces:**
- Produces: `MovieDetailMobileBody({required Movie movie, required bool favorite, required WatchProgress? progress, required VoidCallback onPlay, required VoidCallback onToggleFavorite, required VoidCallback? onTrailer})`.
- Consumes: `AccentButton(large: true)`, `SmartImage`, `InfoRow`, the existing `_Chip` / `_SectionLabel` in the same file.

- [ ] **Step 1: Write the failing tests** — a movie with a long plot, at 411x911:
  - genre's top is below the title's bottom and above the `PLOT` label;
  - `Documentário` appears exactly once;
  - the title is 28sp and the plot 15sp;
  - scrolling the `SingleChildScrollView` brings the trailer button into view.
- [ ] **Step 2: Run them and confirm they fail** (`MovieDetailMobileBody` does not exist).
- [ ] **Step 3: Implement `MovieDetailMobileBody`** in `movie_detail_screen.dart` and return it from `build` when `compact`, keeping the current branch otherwise.
- [ ] **Step 4: Run the tests, full suite, and analyze.**
- [ ] **Step 5: Commit** — `Stack the phone movie page and let a long plot scroll`.

### Task 3: Phone check

- [ ] Build the arm64 APK, install on the Nothing Phone (2), open a movie, and compare against mockup A2.
- [ ] Mark TODO §33 checked with what was seen.
