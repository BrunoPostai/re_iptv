# Phone movie detail — stacked A2

## Intent

On a 411dp phone the movie detail page still uses the desktop two-column shape:
a 120dp poster beside title, plot, genre and cast. That leaves about 198dp for
the text, so the plot becomes a tall narrow ribbon and the Play button is a
small block under the poster. The phone page should read like a phone page.

## Decision

Compact width (below 600dp) uses mockup **A2 — poster first**:

- One vertical column, 16dp side margins, inside a scroll view.
- Poster 240dp wide (capped at `screenWidth - 32`), centred, 2:3, with the
  favourite heart on its corner.
- Title below the poster, 28sp accent.
- Genre directly under the title, 14sp muted. It is not repeated in the info
  rows below.
- Rating / date / duration / quality chips at 12sp.
- Continue-watching bar, if any.
- Full-width Play, 50dp tall, 16sp label.
- Plot at 15sp with 1.55 line height, then director and cast rows at a readable
  size, then the trailer button.
- The whole column scrolls; a long plot must never clip or push content off an
  unscrollable page.

Desktop (600dp and above) keeps the current poster-beside-text layout and the
existing type sizes.

## Non-goals

- Series detail: same treatment later, after this page is checked on the phone.
- Tablet layout and desktop redesign.

## Verification

- Widget tests: genre sits between title and plot; a long plot scrolls until
  the trailer button is reachable; title/plot type sizes are the mobile ones.
- `flutter analyze`, full test suite.
- Install on the Nothing Phone (2) and compare with the mockup.
