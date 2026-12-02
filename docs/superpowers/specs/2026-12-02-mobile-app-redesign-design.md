# Phone app redesign — agreed direction

## Intent

The app was drawn for a 1024px desktop window and then squeezed onto a phone.
This pass gives every screen a phone-first shape while leaving the desktop
layout intact. The reference device is the Nothing Phone (2): 411dp wide,
Android 16.

## Decisions

| Screen | Chosen shape |
|---|---|
| Shell | Bottom tabs: Home, Live, Movies, Series. Top-left **More** opens Replay, Search, Playlists, Settings, Account. |
| Home | H1: one large continue-watching hero, then horizontal shelves for Movies and Series. |
| Movie detail | A2: stacked poster (240dp), title 28sp, genre under the title, full-width 50dp Play, 15sp plot, whole page scrolls. |
| Catalogue (Movies/Series) | C2: category shelves with horizontal posters; “See all” opens the full grid. |
| Series detail | S1: compact poster/title header, season picker, full-width Play first episode, episode rows. |
| Search | Q3: empty state with recent queries and Browse entry points; results grouped by kind as you type. |
| Live TV | L2: selected channel's muted preview and guide fixed above the channel list. |
| Replay | R3: one archive channel at a time, with a vertical timeline of its last seven days. |
| Player | Netflix-style N1: title across the top, 10s/play/10s in the centre, one scrubber with the time at the right, “Audio & Subtitles” opens a sheet (Audio, Subtitles, Speed). Theme accent, not Netflix red. |
| Settings | G2: grouped list — Appearance, Playback, Security, Content. |
| Playlists | P2: radio rows for the playlists, “Add playlist” as a row, account summary below. |

## Global rules

- Compact means width below 600dp (`WindowClass.compact`). Desktop keeps its
  current layouts.
- Phone side margins 16dp; primary type sizes: title 28sp, body/plot 15sp,
  secondary 13–14sp, chips 12sp. Primary actions 50dp tall.
- Every phone page scrolls; long plots and long episode lists must never clip.
- The player stays landscape on phones (`setLandscape(true)` already does this).
- No new dependencies.

## Non-goals

- Redesigning the desktop window layout.
- New features, new data sources, or a different playlist protocol.
- iOS-specific layout work.

## Verification

- Widget tests for the shell (tab switching, More menu), Home hero/shelves,
  movie detail stacking, and the player overlay.
- `flutter analyze` and the full suite green.
- Every batch installed on the Nothing Phone (2) and compared with its mockup.
