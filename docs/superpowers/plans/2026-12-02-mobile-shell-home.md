# Phone Shell and Home Implementation Plan (Phase 1)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Replace the pushed-tile home with a four-tab shell and an H1 home (continue-watching hero + shelves).

**Architecture:** `AppShell` owns the four tabs and the bottom bar, building each tab on first visit. `MainShell` wires the real screens and the More menu. `AppTitleBar` gains an `onMenu` variant. `HomeContent` renders the hero and shelves from repository data; `HomeScreen` loads and passes it.

**Tech Stack:** Flutter, Dart, widget tests.

**Spec:** `docs/superpowers/specs/2026-12-02-mobile-app-redesign-design.md`

## Global Constraints

- Four tabs only: Home, Live, Movies, Series; all icons and labels visible.
- More is a top-left menu holding Replay, Search, Playlists, Settings, Account.
- Compact breakpoint 600dp; desktop layouts unchanged.
- Tabs load lazily; opening the app must not fetch live, movie and series catalogues at once.
- Phone margins 16dp; hero and shelves from the existing repositories; no new dependencies.

## Review Focus

- A fresh install with no playlist: the shell must still open, and Home must show an empty state rather than throw.
- Switching to Live before the playlist sync finishes: the tab must show its existing loading state, not a blank page.
- A playlist with no continue-watching entries: Home shows the latest movies/series instead of an empty hero.
- A very long movie name in a shelf: it must ellipsize, not overflow.
- Desktop width: `MainShell` must not replace the desktop layouts.

---

### Task 1: AppShell tabs

**Files:**
- Create: `app/lib/features/shell/app_shell.dart`
- Test: `app/test/app_shell_test.dart`

**Interfaces:**
- Produces: `AppShell({required List<WidgetBuilder> builders, required VoidCallback onMore, int initialIndex = 0})`; exactly four builders.

- [ ] **Step 1: Write the failing test** — four builders returning `Text('page N')`; tap the Live tab and expect page 1; assert builders 2 and 3 were not called until visited; tap More and expect the callback.
- [ ] **Step 2: Run it and confirm it fails** (no `AppShell`).
- [ ] **Step 3: Implement `AppShell`**: a `Scaffold` with a lazy `IndexedStack`, a custom 4-column bottom bar (icon + label, accent for the active tab), and the More icon supplied by the caller's title bar (not the bottom bar).
- [ ] **Step 4: Run the test and the suite.**
- [ ] **Step 5: Commit** — `Add the four-tab app shell`.

### Task 2: More menu

**Files:**
- Create: `app/lib/features/shell/more_menu.dart`
- Test: `app/test/more_menu_test.dart`

**Interfaces:**
- Produces: `enum MoreDestination { replay, search, playlists, settings, account }`; `Future<MoreDestination?> showMoreMenu(BuildContext context)`.

- [ ] **Step 1: Write the failing test** — open the sheet from a test button, tap Replay, expect `MoreDestination.replay`.
- [ ] **Step 2: Run it and confirm it fails.**
- [ ] **Step 3: Implement the sheet**: Replay, Search, Playlists, Settings, Account rows with icons, `Navigator.pop` returning the enum.
- [ ] **Step 4: Run the test.**
- [ ] **Step 5: Commit** — `Add the More menu`.

### Task 3: Wire the shell

**Files:**
- Create: `app/lib/features/shell/main_shell.dart`
- Modify: `app/lib/features/splash/splash_screen.dart` (navigate to `MainShell`)
- Modify: `app/lib/widgets/title_bar.dart` (`onMenu`)
- Modify: `app/lib/features/home_screen.dart`, `live/live_screen.dart`, `content/content_browser.dart` (`onMenu` parameter, suppress back when embedded)
- Test: `app/test/title_bar_menu_test.dart`

**Interfaces:**
- Produces: `MainShell`; `AppTitleBar({VoidCallback? onMenu})` shows `Icons.menu` at the left when set and suppresses the back button.

- [ ] **Step 1: Write the failing test** — an `AppTitleBar(onMenu: ...)` shows a menu icon, tapping calls the callback, and no back arrow is shown.
- [ ] **Step 2: Run it and confirm it fails.**
- [ ] **Step 3: Implement `MainShell`**: `AppShell` builders returning the four screens with `onMenu: () => _more(context)`, where `_more` calls `showMoreMenu` and pushes Replay/Search/Playlist/Settings. Account opens Settings for now.
- [ ] **Step 4: Wire splash to `MainShell`; add `onMenu` to the three embedded screens; keep back on pushed routes.**
- [ ] **Step 5: Run the test, suite and analyze; install on the phone and switch tabs.**
- [ ] **Step 6: Commit** — `Open the app in the four-tab shell`.

### Task 4: Home H1

**Files:**
- Create: `app/lib/features/home/home_content.dart`
- Modify: `app/lib/features/home_screen.dart`
- Test: `app/test/home_content_test.dart`

**Interfaces:**
- Produces: `HomeContent({required List<WatchProgress> progress, required List<Movie> movies, required List<Series> series, required ValueChanged<WatchProgress> onProgress, required ValueChanged<Movie> onMovie, required ValueChanged<Series> onSeries})`.

- [ ] **Step 1: Write the failing tests** — with one progress entry, a movie and a series, the hero shows the progress title and percentage, the Movies shelf shows the movie, and tapping either calls its callback; with no progress, the hero shows the latest movie instead.
- [ ] **Step 2: Run them and confirm they fail.**
- [ ] **Step 3: Implement `HomeContent`**: 16dp padding, one hero card (poster backdrop, title, progress bar, Continue), then “Continue watching”, “Movies” and “Series” horizontal shelves with ellipsized titles.
- [ ] **Step 4: Rework `HomeScreen`**: load `continueWatching` for movies and series plus `movies()` and `series()`, sort progress by `updatedAt`, pass to `HomeContent`, and open `MovieDetailScreen`/`SeriesDetailScreen`. Keep the existing empty/error handling.
- [ ] **Step 5: Run tests, suite, analyze; install and compare with the H1 mockup.**
- [ ] **Step 6: Commit** — `Show the phone home as a hero and shelves`.

### Task 5: Phase 1 phone check

- [ ] Build arm64 APK, install on the Nothing Phone (2).
- [ ] Check: app opens on Home, tabs switch, More opens Replay/Search/Playlists/Settings, desktop build still opens the old layout.
- [ ] Update `TODO.md` with the result.
