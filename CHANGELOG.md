# Release notes

## Unreleased

### New

- **A new look.** On Windows a side menu replaces the grid of tiles, and Home opens on
  what you were watching, your channels with what is on now, and the newest films and
  series. The phone's Home matches it.
- **Live TV on Windows** is a wall of channel cards with the programme on now, beside
  the chosen channel's preview and schedule. On channels with catch-up, **Start over**
  plays the current programme from its beginning.
- **Every other screen has the new look too.** Movies and Series show a row of posters
  for each category, or one grid, and their pages open with a large picture. Live TV on
  the phone lists what each channel is showing. Settings are in groups on Windows as
  well.
- A series' page has **Resume**, which plays the episode you were watching.
- **Resume** and **From the start** on Home play a film without opening its page first.
- A new theme, **Plum**. Choose it under Settings; the blue one is still the default.
- **A new app icon** on Windows and Android: a white R with a play button in it, on
  blue. Inside the app each theme shows it in its own colours.

### Changed

- Home no longer shows films and series from categories hidden behind the PIN.
- Replay lists only programmes that have already started.

### Fixed

- Live channels no longer turn up under **Continue watching**, and watching one no longer
  replaces the saved position of a film that has the same number.
- Episodes keep their pictures, lengths and descriptions when a series is opened again.

## 1.0.6

Updating from 1.0.4 brings everything listed under 1.0.5 as well, so read its "Before
you update" section first.

### Fixed

- The Windows home screen shows a dash, instead of garbled characters, when the
  playlist has no expiry date.

## 1.0.5

### Before you update

- **Install over the existing app, without uninstalling.** Playlists, favourites and
  the PIN are kept, and saved logins are encrypted on the first start.
- **Do not go back to 1.0.4 afterwards.** It cannot read the encrypted logins, and
  adding or removing a playlist in it erases them for good.
- The first launch downloads your playlists once more. Later ones open faster.
- Favourites and resume positions saved for series in **M3U** playlists do not carry
  over, because episodes are now grouped differently. Xtream playlists are unaffected.
- Movie and series categories you hid in the past become hidden again.

### New

- **Backup and restore.** Settings → Backup & Restore moves playlists, favourites,
  watched marks and resume positions between Windows and Android in a
  password-protected file. That password cannot be recovered. The PIN and the settings
  are not in the file.
- **Forgot PIN?** A forgotten parental PIN can be replaced by entering the login of
  every playlist in the app. Nothing is deleted.
- **Encrypted logins.** Playlist logins and the PIN are encrypted on Windows and
  Android. The iOS version still stores them as plain text.
- **Faster start.** The app opens with the saved catalogue and downloads it again only
  when it is 12 hours old, for Xtream and M3U playlists alike. "Refresh content" always
  downloads. On iOS, M3U playlists are still downloaded at every launch.
- **Android has its own icon**, including a themed one for Android 13 and later.

### Fixed

- A provider refusing the account no longer empties the saved playlist, and the app
  says when a refresh fails.
- "Clear cache" keeps favourites, history and resume positions.
- Hidden movie and series categories stay hidden after a restart.
- Movies, episodes, search and catch-up ask for the PIN when the category is hidden. So
  do changing the PIN and editing the hidden categories.
- Favorites, Continue Watching and Recently Viewed show their items instead of opening
  empty.
- On the phone, tabs that were already open follow a switch of playlist.
- Movie and series pages show the new resume position as soon as the player closes.
- A changed stream format applies to the next stream, without a restart.
- Removing the active playlist switches to another one, or to none after the last.
- New episodes appear after a refresh, and a series whose details cannot be fetched no
  longer loads forever.
- M3U playlists sort channels, movies and series correctly.
- Refresh errors no longer show the provider's address, which could contain the password.
