# SomeShell (rebuild)

A shell where everything happens through one **Island**, and the island changes with the workspace you are on.

> [!info] Status
> Design approved (island mockup, round 2, 2026-11-02). Next: plan the features (section 7), then code. No code yet. The old shell is archived as git tag `archive/shell-v1`; this machine still runs it until the new one is ready.

---

## 1. Why rebuild

The old shell grew feature by feature and the base got messy. Problems to never repeat:
- **Super+Tab sometimes can't switch workspace.**
- **Focus gets lost**: after changing workspace, the window there is sometimes not focused.
- **Blender misbehaves** with the shell running.
- Too many layers (glass, themes, pills, two layouts) built on top of each other, so every fix breaks something else.

The new shell starts from the rules in section 6 (System), so these bugs can't come back.

---

## 2. Look: "editorial monochrome"

Not just flat color. It should feel like a printed poster or a magazine page: ink on paper, made by hand.

The references were engraved, black-and-white posters (a moon with a vertical headline, "Memento mori" layouts, editorial collages) and a white desktop with black tabs hanging from the top edge. The default wallpaper is drawn in that style:

![Poster wallpaper, Moon](shell/assets/wallpapers/poster-moon.png)

What the references have in common, and how it became the shell:

| In the posters | In the shell |
|---|---|
| Black and paper white, strong contrast | Colors come from the wallpaper (matugen): a dark ink and a light paper tone from its palette, and its accent for active things. The poster feel comes from type, lines and layout, not from removing color. |
| Huge headline type (MOON, DECAY) | The clock, the workspace name and the page titles are set big in Mitr SemiBold. |
| Small spaced-out caps (LIFE IS BUT A FLEETING MOMENT) | Labels, metadata and hints: small, uppercase, wide letter spacing, in Mitr. |
| Thin rules, crosshairs `+`, corner marks | Panels get hairline borders and corner marks instead of shadows or glass. Separators are drawn lines. |
| Index numbers, dates, barcodes, MMXXVI | Details that make it feel designed: `01 / 05` on pages, the date in small caps, a barcode-style progress bar. |
| Outlined pills and icon boxes | Buttons are outlined when off and filled ink when on. |

**Shape (from Desktop - 1):** the island is a black tab hanging from the top edge. It's flat against the screen edge with rounded bottom corners. The workspace is a small round badge top-left, and the system tray is another tab top-right. Little else is on screen.

**Motion: like print, not like jelly.**
- Opening: the island grows down from the edge, and its contents are revealed by a wipe, line by line.
- Lines draw themselves (a rule grows from left to right).
- Numbers roll like an odometer (clock, volume, battery).
- Text can type in for short labels (a notification title).
- Hover: an outline appears and the crosshair marks slide in. Press: invert (ink ↔ paper).
- Fast and exact (150–300 ms), with a small spring only where a shape changes size.

**Light and dark:** dark is a dark paper with light ink, light is a light paper with dark ink (like Desktop - 1). Both are first-class, both in the wallpaper's colors.

> [!check] Decided (2026-11-02)
> - Colors follow the wallpaper (matugen), every color, in light and dark.
> - One font for now: Mitr (Light, Regular, Medium, SemiBold).
> - No grain or texture.

---

## 3. The island

Everything is done through the island: control, search, media, all with just the **Super** key.

Design mockup, **approved** 2026-11-02 (round 2): https://claude.ai/artifact/6LrcbPr2QcDrkv24VohiGj

> [!check] Decided from the mockup
> - Pages are tabs along the **top** of the open island: icons, and the active one opens to show its number and name. The clock sits at the end of the tab row.
> - **Every page has its own island size**, shaped by its content, and the island reshapes with a spring when the page changes (Search tall and narrow, Notifications narrowest, System wide and short, Media music wide and short, Media video taller). Sub-pages (a tile's details, music vs video) resize too.
> - **Page switch (user, 2026-11-02): slide + wipe.** The old page fades out fast (~90 ms); the new page slides in 24 px from the side you moved toward (Tab or a tab to the right: from the right; Shift+Tab or a tab to the left: from the left) while it is wiped in top to bottom (~240 ms, ease-out). The tab underline slides to the new tab. The size spring settles without a visible bounce.
> - Island shape (tab with ears, plain tab, floating) and island color (always ink, or opposite of the desktop) both become options in Edit desktop. Default: tab with ears, always ink.
> - The mockup is a design reference, not code to copy. Its layouts break (overlap, content outside the island) because every page was drawn at a fixed size and the island was resized around it afterwards.
> - **Mouse wheel switches pages** (user, 2026-11-03): over the tab row, or over a page that has nothing to scroll; a page that scrolls (search results, clipboard, lyrics) keeps the wheel. One step per wheel notch, in the same slide + wipe. Pages with no tab (clipboard, drop, share) switch only over the tab row (user, 2026-11-20: the wheel at the end of the clipboard list left the page).

> [!warning] Lessons from the mockup (2026-11-02)
> - **The content sizes the island, never the other way round.** Each page lays itself out and reports its size; the island animates to that size. No fixed widths or heights for pages.
> - Nothing may draw outside the island or overlap; long text wraps or is cut with "…".
> - **Less motion.** One motion per action, and only where it tells you something changed.

### 3.1 How to call it
- **Super key:** press to open the island on the search page. Arrow keys to move, Enter to choose, Super or Esc again to close.
  > [!check] Decided (user, 2026-11-03): **the open island works fully by keyboard.**
  > - Arrows move a keyboard mark (an accent outline; a calendar day gets the hover fill, since a ring is today's mark) to the nearest thing you can click in that direction: buttons, chips, tiles, rows, calendar days, sliders, the Edit chip.
  > - With nothing marked, Left/Right switch pages as before and Down marks the first thing on the page. Up from the top row takes the mark away again (back to switching pages). Tab / Shift+Tab always switch pages.
  > - **Enter** clicks the marked thing, **Shift+Enter** is a right click (a tile with a page opens it, other tiles start quick edit, a saved network shows its menu, a clipboard entry is removed). Power buttons: hold Enter, like holding the mouse.
  > - A marked slider takes Left/Right: 5% a step (a slider in a tile is marked on its own: Down from the tile).
  > - **Esc** goes back one level: out of quick edit, out of a tile's page, then closes.
  > - Search and clipboard keep their own keys (the typed text and the list); Shift+Enter there is the right click too.
- **Mouse:** move onto the island and it **peeks** (grows a little and shows more). Click it to open fully, click outside to close. When it was opened by hover, moving away closes it.
- **Shortcuts to a page:** e.g. Super+V clipboard, Super+. emoji, Super+A control panel.
- **Keybind list** (user, 2026-12-24: "build keybind list"; the details are Claude's): Super+/ or `/keys`, an island page with no tab. All keybinds at once in columns by group, as many columns as the screen fits; typing filters by action or by key ("super shift"). Read from Hyprland when it opens, never a list written by hand: a bind shows when it has a description ("Group: Action") in `keybinds.lua`. The numbers and the arrows are one row each.

### 3.1b Answers (2026-11-02)
- **Two monitors:** the island follows the mouse to the monitor it is on. It can be turned off, or fixed to one monitor, in settings.
- **Several live things at once:** show them all. Music and recording together are both shown, each in a smaller version than when alone. A notification is short-lived: it shows over them for a few seconds and disappears, then the live things come back.
- **Motion:** fine as designed, except **nothing moves while you edit**. No wiggling tiles or icons in edit mode (control panel, desktop): you can't place things that move.

### 3.2 States
| State | When | Looks like |
|---|---|---|
| Rest | nothing happening | small tab: time, day, date |
| Live | music playing, recording, timer, call | tab grows to the side with a cover or dot, keeps the clock |
| Alert | a notification arrives | drops down for a few seconds, then back to rest |
| Peek | pointer on it | a bit bigger, shows a preview of the page |
| Open | Super or click | full panel with pages |
| Quiet | fullscreen game, do not disturb | shrinks to a thin line or hides |
| Level | a volume, mute, mic or brightness key | one row for a moment, then back |

> [!check] Decided (user, 2026-11-02: "island are not show volume up or down, let design it")
> - **Level** shows for 1.6 s after the last key press (holding a key keeps it), over rest, peek, quiet and alerts (the key press is the newest thing; an alert's own time keeps running). Not while the island is open (the open page already shows it).
> - One row, a little taller than rest: the icon (filled; `volume_off` when muted), a spaced-caps label (SOUND with the output's short name, MIC, BRIGHTNESS), the level as a row of thin bars like the media progress, and the percent rolling on the right. Muted: the bars and number turn to the muted color, the label says MUTED. The mic key shows MIC ON / MIC OFF, no bars.
> - The bars can be dragged or scrolled while it shows; that keeps it up.
> - Volume, mute and brightness keys go through the shell (global shortcuts), with the plain tools as the fallback while the shell is down. Volume steps by 5%; over 100% the bars stay full and the number keeps counting (max 150%).

### 3.3 Changes with the workspace (the main idea)
In the desktop editor (section 4) each workspace can get its own design: a name and what the island shows when resting. This is saved as part of the preset. Examples:
- `01 WORK`: rest shows the clock and next calendar event.
- `02 CODE`: shows the focused project or git branch, and DND on.
- `03 ART`: shows the pen and tablet state and a color picker shortcut, and the dock hidden.
- `04 PLAY`: the island goes quiet, game mode on.
- `05 MEDIA`: shows the playing media large.

Switching workspace animates the island to the new layout, and the workspace name flashes big for a moment like a poster headline.

> [!check] Decided (user, 2026-11-03, workspace designs)
> - **The name flashes in the island**, not on the screen: on a switch to a named workspace the island stretches to show its number and name big (Mitr SemiBold, `02  CODE`) for about 1.2 s, then settles into that workspace's resting layout. No extra window.
> - **What rest shows, for now:** Clock (as today, the default) or Media large. Media large: while something plays, a wider row with the cover ring, the title and the artist; with nothing playing it is the clock. Next event and focused window may come later.
> - **No actions yet** (do not disturb, game mode, dock hidden come later).
> - **By number:** a design belongs to the workspace number 1–10 (the badge's number), the same on every monitor.
>
> Proposed (accepted unless changed):
> - **Store:** `Desktop.workspaces` = `[{ slot, name, rest }]`, only numbers that have a design; it is in presets with the rest of the look. A number without a design: no flash, the clock.
> - **When it flashes:** a workspace change on the island's monitor (key, scroll, click), not when the island only moves to the other monitor with the mouse. A quick run of switches shows only the newest (the timer restarts, nothing stacks). Not while the island is open or quiet (game, fullscreen); a level or an alert shows over it.
> - **Edit mode, Workspaces tab:** the numbers 01–10 as a row of chips (the current workspace marked, named ones show their name); the chosen number has a name field (shown in caps, up to 12 letters) and the rest choice as two small pictures (Clock, Media large). The card's island shows the chosen number's rest; a Flash button plays its name on the real island. Every change goes through Undo.
> - IPC `workspace list|set <slot> <name> <rest>|clear <slot>|flash`.

### 3.4 Pages
Pages in the open island, tabs along the top, switched with Tab or arrows, numbered `01 / 07`:

**Search (first page)**
- Apps, quick math, files maybe later.
- `/` for commands: `/gif`, `/emoji`, `/wall` quick wallpaper change, `/preset` switch preset, `/edit` edit desktop, `/settings`.
- Results as a clean list with big type for the top match.

**Clipboard, Emoji, GIFs (no tabs, side by side)**
  > [!check] Decided (user, 2026-12-24: "improve emoji page to more categories and can navigate via clipboard too"; the details are Claude's)
  > - Emoji and GIFs are island pages of their own beside the clipboard. Three chips at the right of the title go between them, also Ctrl+Tab and Ctrl+Shift+Tab. Super+V, Super+. and `/gif` open one directly (`/emoji cat` and `/gif cat` take the word along); plain Tab goes back to the tab row, as before.
  > - **Emoji:** one long list under 14 headings: Recent, Smileys, Hearts and feelings, Hands and body, People, Animals and plants, Food and drink, Places and travel, Sky and time, Activities, Clothes, Objects, Symbols, Flags. A bar of icons jumps to one and marks the one you are in; PageUp and PageDown do too. Typing searches all of them. The last 30 used are kept after a restart (`~/.local/state/someshell/emoji.json`).
  > - **GIFs:** as decided in section 5; a full folder of saved ones scrolls.

**Clipboard (Super+V)**
  > Decision (user, 2026-11-02): the clipboard history is its own island page, not `/clip` in search. It has no tab and no number (the header shows `Super+V`); only Super+V opens it, Super+V again closes it, Tab or a tab click goes back to the tab row.
  > - A filter field (text only; images show while it is empty), the history newest first (scrolls, up to 200), and the chosen entry in full beside it: the whole text (read with `cliphist decode`) or the picture. Images list their size.
  > - Enter or a click copies it back and closes; Delete or a right click removes it from the history.
  > [!check] Decided (user, 2026-11-20): **Clear** beside the item count empties the whole history (`cliphist wipe` and the cached pictures). The first press turns it into "Clear all?" for 3 s; a second press clears. Also Ctrl+Shift+Delete (twice).
  > [!check] Decided (user, 2026-11-20): **a screenshot in the history knows its file.** The capture tools list each saved shot by the hash of its bytes (`~/.local/state/someshell/shots.tsv`); a clipboard image with the same bytes shows the file name under its picture and **Open**, **Folder** (show in folder), **Path** (copy the path), also Ctrl+O / Ctrl+F / Ctrl+P. A moved or deleted file shows nothing; shots from before this have no file.

**Control panel** (like Android and iOS)
- A snap grid with block sizes **1×1, 2×1, 1×2, 2×2**. Long-press or the pencil enters edit mode: blocks wiggle, drag to move, pull a corner to resize, remove or add from a drawer. The same editor arranges the island and the desktop (section 4).
- Each block is a toggle. Click it to go into its own page, like a phone.
  - **Internet:** Wi-Fi list, connect, forget, Ethernet, edit DNS, IP and proxy.
    > [!check] Decided (user, 2026-11-02): joining and editing Wi-Fi
    > - A new secured network asks inside the island: a password for home networks (WPA/WPA3 personal), a **username and password** for enterprise ones (802.1X: eduroam, a university network; PEAP with MSCHAPv2, the common setup).
    > - While joining the row says "Connecting…"; a failure stays on the form with the reason (wrong password, timeout). A failed new network leaves no broken saved profile behind.
    > - Right-click on a saved network shows **Edit** (enter the password or login again, the profile is kept) and **Forget**. Nothing is deleted by one click: Forget is its own button.
  - **Bluetooth:** pair, connect, rename, switch the audio device.
  - **Brightness → Displays** (user, 2026-11-20): a click or the arrow opens a page with every monitor: its brightness slider (DDC or backlight, each monitor on its own; the tile's slider still sets all), an On/Off button (the last monitor on stays on), and **Extend** / **Mirror <the island's monitor>**. Monitor changes go through Displays with the 15 s countdown: a Keep / Back bar on the page, else it goes back. A Settings button opens Settings → Displays for the rest.
  - **Keep awake:** forever or for a time.
    > [!check] Decided (user, 2026-11-20): the tile turns it on until turned off (or off again); its page chooses **this time** (30 min, 1 h, 2 h, 4 h, until off; ends at a reboot or log out, survives a shell restart) or **Always** (stays on, also after a reboot; `keepAwake.always` in `shell.json`). The tile says Off, On, Until 18:30 or Always.
  - **Battery** (user, 2026-11-21; only on a machine with a battery):
    > [!check] Decided (user, 2026-11-21): the tile shows the percent and the mode; a click turns **Power saver** on or off, the arrow opens the Battery page.
    > - **Mode:** Power saver, Balanced, Performance (only the ones power-profiles-daemon offers; Quickshell `PowerProfiles`).
    > - **Charge limit:** **Stop at** 60 / 70 / 80 / 90 % or Off (100), and **Start again at** a lower percent (5, 10, 20 or 30 below the stop). Kept in `shell.json` (`battery.limit`, `battery.start`) and applied again at every start.
    > - How it is done, found at runtime: the kernel's `charge_control_end_threshold` (and `_start_` where there is one) on the battery; Lenovo **conservation mode** (fixed level, a switch only); else, where a charger has a writable `current_max` (the Pad 6's `pm8150b-charger`), a **software limit**: the shell sets the charger's input current to 0 at the stop level and back at the start level (tested 2026-11-21: the battery then runs the machine, the driver still says "Charging", so the shell keeps the "held" state itself). It works only while the shell runs; the holding process puts the current back when the shell goes away. No method: the page says so.
    > - Root writes: directly when the file is writable, else `sudo -n`; `sudo scripts/charge-access.sh` adds a udev rule that makes just these files writable by `wheel` (for machines where sudo asks for a password).
    > - Later: **bypass charging** on laptops that have it (Legion: power straight from the charger while plugged in, battery untouched; `charge_behaviour` `inhibit-charge` or the vendor's file).
  - **Night light:** on/off, how warm, schedule (sunset to sunrise or set times).
  - **Do not disturb:** no notifications and no island alerts. Until a time, or while a game or screen share runs.
  - Also: sound output and mixer, mic, brightness, dark mode, game mode, screenshot, screen record, color picker, VPN/WARP, Quick Share, battery (laptop).

**Capture (screenshot and text)**
  > [!check] Decided (user, 2026-11-02: "build screen shot engine, can screen shot, text extract, other feature will later"; frozen screen, copy and save, Tesseract with English and Thai)
  > - One picker for every capture tool (screenshot now; text, then Lens, translate and region recording later). Super+Shift+S screenshots, Super+Shift+X copies text, the Control tile screenshots. Print and Ctrl+Print stay whole-monitor shots without the picker.
  > - **Frozen:** the key takes a picture of every monitor at once (`grim`), and a full-screen layer per monitor shows it, dimmed. Hover lights a window's box; a click takes that window, a drag draws a box (its size in spaced caps beside it), Enter takes the whole monitor, Esc or a right click cancels. A box stays on the monitor it started on.
  > - The picture is cut from the frozen copy at full pixel size (ImageMagick), so it is what you saw.
  > - **Screenshot:** copied to the clipboard and saved to `~/Pictures/Screenshots/Screenshot_<date>_<time>.png` (the XDG pictures folder). The island alerts with a small preview; a click on it opens the file.
  > - **Text:** Tesseract reads the box (English and Thai; small boxes are enlarged first), the text is copied and the island shows its start. Nothing read: the island says so and copies nothing.
  > - The picker is loaded only while picking; the frozen pictures live in `$XDG_RUNTIME_DIR` and are deleted after. While the shell is down the keys fall back to `slurp` (as now).
  > [!check] Decided (user, 2026-11-03): **a mode bar in the picker.** Super+Shift+S opens it on Screenshot (the default); a bar of outlined pills at the bottom switches the mode: **Screenshot, Text, Lens, Translate, Color**. Click a pill, Tab / Shift+Tab, or 1–5. The keys for one mode (Super+Shift+X text, Super+Shift+A Lens, Super+Shift+T translate) open the picker on that mode.
  > - **Lens:** the box is uploaded to Google Lens and the result opens in the browser (the picture goes to Google).
  > - **Translate:** Tesseract reads the box, Google Translate's free web endpoint translates it (Thai ↔ English: to English when the text is Thai, else to Thai); the island shows the original and the translation and copies the translation. Nothing opens.
  > - **Color:** the picker shows a loupe at the pointer; a click copies the pixel's hex color and the island shows a swatch with it.
  > [!check] Decided (user, 2026-11-20): **mouse cursor on or off.** A **Cursor** switch at the end of the mode bar (C key), off by default, kept in `shell.json` (`capture.cursor`); PrtSc follows it too. The freeze takes every monitor with and without the cursor, so the switch works while picking; the picker then shows the picture with the cursor (only Screenshot uses it). With hardware cursors (NVIDIA) `grim -c` gets the cursor only right after the mouse moved, so the capture switches Hyprland to a software cursor for that moment and back.

**Media**
- A browser extension (Zen/Firefox, later Chrome) sends the page info to the shell: site, title, full-size cover, and whether it's music.
  - music.youtube.com, Spotify web, SoundCloud → **music**
  - youtube.com, Netflix, other video → **video**
  - Without the extension: normal MPRIS, guessed by the player name.
- **Music design:** peek like a phone lock-screen player (cover, title, artist, progress). Full panel: big cover, synced lyrics, like button, queue, volume for that player.
- **Video design:** peek with a 16:9 thumbnail and progress. Full panel: thumbnail, chapters if any, skip ±10 s, picture-in-picture maybe.
- Poster touch: the track title set big, artist in spaced caps, the year and duration as small metadata.
  > [!check] Decided (user, 2026-11-02: "start build media and extension to fetch metadata"; Rust installed, unsigned install)
  > - Parts, all in `browser/`: the extension (`extension/`, Manifest V2 for Firefox/Zen: its background stays loaded, so the tab list and the helper connection survive; Firefox keeps V2), the native helper `someshell-browser` (`host/`, Rust, standard library only) and `install.sh` (builds the helper, writes the native-messaging manifest, packs the `.xpi`).
  > - Installed **unsigned and permanent**: Zen is built without forced signing, so `xpinstall.signatures.required = false` lets the `.xpi` stay installed. Signing through Mozilla can come later for other Firefox builds.
  > - The path: page script → extension background → native messaging (stdin/stdout) → helper → the shell's socket `$XDG_RUNTIME_DIR/someshell/browser.sock` (a Quickshell `SocketServer`), one JSON object per line. Back the other way for commands (like). The helper connects again when the shell restarts; nothing polls.
  > - Readers: every site through `navigator.mediaSession` (title, artist, album, the largest artwork); own readers where the site has more: YouTube Music (full-size cover, like state, music), YouTube (the full-size thumbnail, video). Each message says the site, the tab's address, music or video, and whether it plays.
  > - The shell matches the message to the browser's MPRIS player by title; when it matches, the extension's cover, site and kind win over the guess. Without the extension, nothing changes (MPRIS only).
  > [!check] Decided (user, 2026-11-02: "cover when island idle should be circle and that circle are duration"; "when peek island while media play, should show the time too")
  > - Resting island: the cover is a small circle, and a thin ring around it fills clockwise from the top as the track plays (the track's progress). The level meter beside it stays.
  > - Peek: under the playing row, the elapsed time, a thin progress line and the length (like a phone lock screen); a click on the line seeks. Left out when the length is unknown (live streams).
  > - The position is read once a second only while something plays and one of these is on screen (MPRIS does not push it), like the clock.
  > - Lyrics come from LRCLIB (not from the site), so songs without lyrics on YouTube still get them.
  > [!check] Decided (user, 2026-11-02: lyrics beside the player, the page grows)
  > - Music page: the cover and controls stay on the left; synced lyrics in a column on the right. The current line is big and bright and sits a third of the way down; the lines before and after are dimmed and scroll up as the song plays. No lyrics found: the page keeps its old width.
  > - Source: LRCLIB search by title and artist, the match whose length is within 3 s of the track, synced lyrics first, plain lyrics (shown as a still, scrollable column marked NOT SYNCED) after. Instrumental tracks say so. Only for music, only while the media page is open.
  > - Titles are cleaned before the search ("(Official Video)", "[MV]", "(Lyrics)"; " - Topic" from the artist).
  > - Cached in `~/.cache/someshell/lyrics/` per track: found lyrics forever, "not found" for a day; offline keeps nothing.
  > - Line changes are timed to the line's start (a one-shot timer to the next line), not to the once-a-second position read.
  > [!check] Decided (user, 2026-11-02: "let build the turn off for wrong match")
  > - A lyrics button (icon `lyrics`) joins the music controls whenever lyrics were found for the song. Lit while they show; a click hides them for this song (the page goes back to its narrow width), a click again brings them back.
  > - Remembered per song (cleaned title and artist, any length) in `~/.local/state/someshell/lyrics-off.json`.

**Notifications**
- Grouped by app, swipe or click to dismiss, reply when the app allows.
- History with "today", "yesterday".

**Calendar**
- Month grid like a printed calendar, today circled.
- Events from a local `.ics` or online calendar (decide later).
  > [!check] Decided (user, 2026-11-02)
  > - Events come from **calendar links**: the private iCal (ICS) address of a Google, Outlook or Apple calendar, listed in `shell.json` (`calendar.feeds`), plus any `.ics` files in `~/.config/someshell/calendar/`. Read only.
  > - A link is downloaded when the page opens and its copy is older than 15 minutes; the copy (`~/.cache/someshell/calendar/`) keeps the page working offline. Nothing runs while the page is closed.
  > - Repeating events: daily, weekly (with weekdays), monthly, yearly, with interval, count, until and skipped dates. Times in a calendar's own zone are shown as local time.
  > - The week starts on **Sunday** (`calendar.weekStart`, "sunday" or "monday").
  > - Layout: the month as a printed grid (month name big, weekday initials, today circled, a dot under days with events), and the chosen day's events beside it (time, title, place). Today is chosen when the page opens; a click picks another day; the mouse wheel, or the ‹ › buttons, change the month.

**Resources**
- CPU, GPU, RAM, temperature, disk, network.
- Drawn as editorial charts: thin lines, big numbers, no gauges.
  > [!check] Decided (user, 2026-11-02: "start step 5 with the system page")
  > - One row of columns, wide and short: **CPU, Memory, GPU, Network, Disk, Battery**. Each column: a spaced-caps label, a big rolling number, a thin line of the last 60 seconds (Disk: a thin bar), and one small line of detail.
  > - CPU: load, temperature, core count. Memory: used, of total. GPU: load where the driver gives it (NVIDIA, AMD); on others (Adreno) the clock against its maximum, labelled as clock; temperature. Network: download speed (line), upload in the detail. Disk: the root disk used, free. Battery (only with one): percent, charging or not, power draw and health when UPower knows them.
  > - A column whose source is missing is left out (no GPU column without a readable GPU, no battery on a desktop).
  > - Sampled once a second by one small script that runs only while the page is open (no process per sample).
  > - The tray's battery opens this page.

**Operation (power)**
- Lock, sleep, log out, restart, shut down.
- Hold to confirm, the button fills like ink.
  > [!check] Decided (user, 2026-11-02: an accidental press of the tablet's power key shut it down; "it should just lock screen and black out light")
  > - The power key locks and turns the screens off, like a phone; pressed again it turns them back on (the lock screen shows). Shutting down stays on the power page.
  > - Hyprland holds logind's power-key block (`systemd-inhibit --what=handle-power-key`) for the session; without a session, logind's own setting applies. No system file changes.

  > [!check] Decided (user, 2026-11-09: "switch to Android" on the power page, only on a device that dual boots Android and Arch through the A/B slots)
  > - An **Android** button between Restart and Shut down, held to confirm like the others. It shows only where `lib/android.sh check` finds `boot_a`, `boot_b`, Android's `userdata` partition and `qbootctl`.
  > - It reads the current slot, sets the other one active with `qbootctl -s` (only if it is marked bootable) and restarts. Root through `sudo -n`; without passwordless sudo it asks for the password in the terminal. Coming back to Linux is done from Android.
  > - Volume keys: raising the volume also unmutes it.
  > [!check] Decided (user, 2026-11-03: the rising fill "look cheap"): **the line draws the edge.** While a button is held, a 2 px line draws itself around its border from the top left, clockwise (like the posters' rules), the corner marks close in, and the caption counts down `RELEASE · 3 · 2 · 1` (rolling digits). At the end the whole button inverts in one snap (ink ↔ paper, the press motion) and the action runs. Letting go early pulls the line back fast (150 ms). The hold stays 0.8 s.

---

## 4. Edit desktop

One edit mode for the whole desktop, like a phone home screen. Open it with `/edit`, a right-click on the desktop, or a long press.
- The desktop zooms out a little and a grid appears.
- **Widgets:** a drawer at the bottom, drag a widget onto the desktop, it snaps to the grid, pull to resize.
- **Island:** choose a style, position (top center, top left…) and what it shows when resting.
- **Dock:** on/off, position, auto-hide, pinned apps (pick one to move it or unpin it), and two optional buttons in either dock bar: the overview (first) and a trash can (last; click opens it, drop files on it, right click twice empties it). The buttons are also switches in Settings → General (user, 2026-11-26).
- **Wallpaper:** swipe through wallpapers right there, the colors update live.
- **Workspaces:** name each workspace and design what its island shows (section 3.3).

**Presets.** After setting up the desktop (wallpaper, workspace designs, widgets, island, dock), save it as a preset, for example "Clean", "Work" or "Stream". Apply any preset any time with `/preset` or from the editor, and the whole desktop changes to it. Editing a preset and saving updates it; "save as new" makes another.

Widget ideas: clock (poster style, huge), now playing, calendar, notes, system, weather, photo frame, quote or text (for poster-like typography on the desktop).

> [!check] Decided (user, 2026-11-02, widgets)
> - **Look: each widget picks bare or card.** Bare is poster type straight on the wallpaper; card is a rounded paper surface. Clock and text start bare; now playing, calendar and system start as cards. Colors from the desktop set (`Theme.paper`), so they follow light and dark.
> - **Interaction where useful:** now playing has its buttons, calendar has ‹ › and a click on a day opens the island's Calendar page, system opens the System page. Clock and text let clicks through to the desktop. A right click anywhere still opens edit mode (on a widget: with it chosen).
>
> Proposed (accepted unless changed):
> - **Grid:** square cells, 12 rows to the screen's height (90 px at 1080, 75 px on the tablet), as many columns as fit, centred. Widgets never overlap; a drop on a taken place goes to the nearest free one. Positions are saved in cells with the monitor's name; a widget whose monitor is missing (another machine) shows on the first one.
> - **Where they draw:** inside the wallpaper window (one surface per monitor, no extra full-screen buffer; the tablet's memory is mostly layer buffers). Unloaded while a game or a fullscreen window is on that monitor.
> - **Edit mode, Widgets tab:** the card shows the grid; drag a widget to move it, its corner to resize (snapped, content follows live), a click chooses it, Delete removes it. With nothing chosen the panel is the drawer: a live preview of each kind, drag one onto the card or click to add it at the first free place. With one chosen, the panel shows its options (card on/off, kind options, remove).
> - **Bare type on the wallpaper** (found in testing: dark type on a dark poster in light mode): bare widgets take light or dark from the wallpaper's own brightness, measured once per wallpaper; cards follow the theme mode.
> - **First kinds:** clock (huge rolling time, date line, alignment), text (fits its box; light, regular or bold; alignment), now playing (cover, title, artist, buttons, progress), calendar (month, today circled, event dots), system (CPU, memory, battery where there is one; `sysmon.sh` every 2 s only while the widget is shown).

> [!check] Decided (user, 2026-11-02, start of step 6)
> - **Order: the engine first.** 1) the desktop store and presets, 2) edit mode itself (zoomed-out desktop, wallpaper, island style, dock, presets), 3) control quick edit, 4) widgets and their drawer, 5) workspace designs.
> - **Island styles: Notch, Plain, Dock.** Notch is today's tab glued to the top edge, curving into it (the old `ears`; the old `tab` reads as Notch). Plain is a pill floating a little below the top edge (the old `float`). Dock moves the island to the bottom edge: one floating bar with the workspace badge, pinned and running apps, the island (clock and live things) and the tray status; it opens upward. With Notch and Plain the dock is a separate bar (on/off, auto-hide, pinned apps); with Dock the two are one.
> - **Control quick edit, like a phone:** an Edit button on the control page (or a long press on a tile). In edit, tiles hold still with a dashed outline, a remove button and a size button; drag a tile to a new place (it lifts and follows the mouse, the others move once on drop); sizes 1x1, 2x1, 2x2 where the tile allows them; removed tiles wait in an "Add tiles" tray below the grid (click or drag back). Done saves. New tiles to pick from: Dark mode, Microphone, Color picker, Clipboard, Next wallpaper, Preset, Lock.
> - Decided (user, 2026-11-20): in edit the tiles keep their full size (they sank a little before, which looked odd); the dashed outline and the buttons alone show edit.
>   - **Changed (user, 2026-11-04: "make animation when edit, drag the tile it will auto adjust; can resize using mouse to resize freely"):** while a tile is dragged the others make room live and glide to their new places (it drops where the gap is); every layout change (move, resize, add, remove) glides instead of jumping, and entering edit fades the outlines and buttons in. The size button becomes a **resize handle** at the bottom right corner: drag it and the tile follows the mouse, snapping to whole cells (1 to 4 wide, 1 to 3 tall, any tile at any size); the others reflow while you drag. With the keyboard, Left/Right on the handle change the width and Enter the height. Tiles still never wiggle.
>   - **WARP tile** (user, 2026-11-04: "add warp tile and build it to can switch mode"; only when `warp-cli` is installed, in Add tiles): a click connects or disconnects; the arrow / right click opens the WARP page: on/off, the status, and the mode (WARP, WARP + DoH, WARP + DoT, DNS only over DoH or DoT, Proxy with its port, Tunnel only). Follows `warp-cli -l status` (events).
>
> Proposed (accepted unless changed):
> - **Store:** the desktop's look lives in `~/.config/someshell/desktop.json` (island style and color, dock, control layout, widgets, workspace designs). A preset is a folder `~/.config/someshell/presets/<name>/` with `preset.json` (desktop.json + wallpaper path + theme mode and scheme) and `thumb.png`. Applying one writes every file through a temporary file and a rename, so the desktop never shows half a preset. `/preset` in search lists them; IPC `preset list|apply|save|saveAs`.
> - **Edit mode** (user, 2026-11-02: "like a zoomed-out desktop, below it the place for editing"): a full-screen overlay on every monitor (only while editing). The desktop zooms down into a live card (~65%) at the top: the real wallpaper, the island in its style, the dock; the grid only in the Widgets tab. A strip on top: the preset name (· edited after a change), Undo, Save, Save as new, Done. Below the card the editing panel with tabs: Wallpaper (thumbnails, a click applies and recolors; light/dark; scheme; the palette as chips), Island (Notch / Plain / Dock as small pictures; color), Dock (on/off, auto-hide, pinned apps: add from a search, remove), Widgets, Workspaces, Presets (cards with thumbnails: apply, rename, delete). A click on a part of the card opens its tab (island → Island, dock → Dock, wallpaper → Wallpaper). Changes apply live to the real desktop too; Undo steps back. Preset thumbnails are taken from the card (no windows in them). One motion only: the zoom in and out. Opened by `/edit`, a right click on an empty desktop, or Ctrl+Super+E (Super+E is the file manager). Esc or Done closes. The panel is as wide as the card, but at least 1080 px (or the screen less 80 px), so the tabs fit on the tablet too.

> [!check] Decided (user, 2026-11-23, wallpaper engine: "support the scene and video files from Wallpaper Engine, make it can config", "I want customizability as much as possible")
> - **Engine in the repo:** somewall (C++/GL, Wayland layer shell; was `/mnt/ssd_backup/program/somewall`) moves into `wall/` with its own `install.sh`, like `share/`. Wallpaper Engine's `assets/` are never committed (not ours): the folder comes from `shell.json` (`wallpaper.assets`) or is found in the usual Steam paths; nothing machine-specific in the code.
> - **Kinds:** pictures (drawn by the shell as before), video files and Wallpaper Engine folders (`project.json` of type `scene` or `video`) drawn by somewall. Application wallpapers are listed but greyed ("not supported"); web ones too until 2026-12-22 (see below).
> - **More formats** (user, 2026-12-22: "order is ok, application wallpapers should left out", "start on web wallpapers first"): web, then puppet warp, the shader gaps and SceneScript, audio response in scenes, particle gaps; 3D models and lights later (order changed by the user the same day: "start on puppet warp first"). Application wallpapers (Windows programs) stay "not supported".
> - **Web wallpapers:** a second helper, `someweb` (`wall/web/`, Qt WebEngine), with somewall's protocol, so the shell only picks which one to start; a separate process, so pictures, videos and scenes never load a browser. It provides Wallpaper Engine's JavaScript API (user and general properties, pause, audio and media listeners, directory files). The pages are code from strangers: only their own folder and the files chosen in their settings can be read, nothing on this computer's servers or the home network is reachable, every permission, popup, download and navigation away is refused, the browser sandbox stays on. Paused = frozen, with the last frame left standing.
> - **Scene scripts** (2026-12-22): QuickJS-ng (modern JavaScript, small, packaged for both architectures) replaces Duktape. Wallpaper Engine's own helper classes are read from its `assets/` at run time, never copied into the repo. Scripts are code from strangers: they get no files, programs or network, a time and a memory limit, and one that never ends is stopped for good. What they save goes to `~/.local/state/someshell/scenes/`, one file per wallpaper, 1 MB at most.
> - **React to music** (user, 2026-12-22: "should have, cause it only react and make visual, not speak"): a wallpaper that asks gets the levels of what the computer plays (`wallpaper.react`, on by default) and the current track; only while it asks, is not paused, and something plays. Nothing is recorded, and wallpapers themselves stay muted.
> - **Monitors, configurable in edit mode:** one wallpaper on every monitor, or each monitor its own (any kind on any monitor). Monitors showing the same animated wallpaper share one somewall; different ones get one each (`--output`). The colors (matugen) come from one monitor's wallpaper, chosen in the tab (default: the first monitor).
> - **No audio:** video and scene sound is never decoded or played (no volume setting).
> - **Pause:** while a fullscreen window or a game is on that monitor (on by default); while windows cover the desktop (off by default); also on battery and while locked as options. Each rule is a switch in the tab; a wallpaper can override them.
> - **Per-wallpaper settings** in `~/.config/someshell/wallpapers.json` (key: workshop id, else the path): the scene's own properties from `project.json` (bool → switch, slider → slider, combo → dropdown, color → chips and a picker, text → field), fit (fill, fit, stretch, centre), playback speed, fps cap, render scale, texture resolution for scenes (full, half, quarter: pictures with a side of 1024 or more are kept smaller in memory, from the file's own mip levels when it has them; added 2026-11-24, user: "add texture resolution setting"), pause overrides; Reset to defaults. Changes apply live and go through Undo; presets keep the wallpapers per monitor and their settings.
> - **Light first:** before the tab is rebuilt, the engine gets hardware video decoding (CPU fallback), video drawn at its own frame rate, the cursor read only when the scene uses it, and the pause rules; CPU and memory measured before and after on each machine (2026-11-23 desktop, 4K60 scene: 118 % CPU, ~480 MB RSS).
>
> Proposed (accepted unless changed):
> - **Wallpaper tab layout** (user, 2026-11-23, mockup https://claude.ai/artifact/JXfEkDPYGFzbhJXkRHpAZJ, option B: "look good, go option B"): in the Wallpaper tab the panel grows to 420 px and is wider than the card (up to 1440 px); the card zooms out further to make room (the same zoom motion, also when switching tabs). Library on the left (monitors, filters, search, sort, a grid of thumbnails, the colors underneath), the chosen wallpaper on the right (preview, title, Reset; sections Properties · Playback · Pause), always beside each other.
> - **Wallpaper tab:** a Monitors row on top (All, or one chip per monitor drawn at its shape; with "each its own" a click picks which monitor the library sets). Library: filter chips All · Pictures · Videos · Scenes, search, sort (name, newest); thumbnails from `preview.*`, a small badge for video and scene. The chosen wallpaper's panel: preview, title, kind, its properties, playback (fit, speed, fps, scale), pause rules. Colors as now (dark/light, scheme, palette), plus "colors from" (the picture, or a Wallpaper Engine `schemecolor`).
> - **Sources** (changed, user, 2026-11-23: "Wallpaper Engine is not supported on Linux, so I import or download with steamcmd; just drop Wallpaper Engine files into the wallpaper folder and our engine takes care of it. Just that"): only the wallpaper folder (`wallpaper.folder`, default `~/Pictures/Wallpapers`, subfolders included). A Wallpaper Engine item is its folder dropped there as it is (`project.json` with its files); no Steam or workshop paths, no extra folders. Nothing inside such a folder is listed on its own. Read from each `project.json` when the list is made.
> - **The card** shows `preview.gif` playing while editing (a local file), else a still frame; the overview, lock and SDDM use the still frame.
> - **Failures:** a wallpaper that fails to load keeps the previous one with an alert; a crashed somewall restarts up to three times, then the still frame is shown.

---

## 5. Other parts (smaller)
- **Workspace badge** (top-left): the workspace number in a circle. Click for overview, scroll to switch.
- **Tray tab** (top-right): system tray and status icons.
  > [!check] Decided (user, 2026-11-02): the tray carries the status
  > - Left to right: app tray icons (Discord and the like, Quickshell `SystemTray`), keyboard layout, network, Bluetooth, battery. Each status icon shows only where the hardware is there (no battery on the desktop, no Bluetooth without an adapter).
  > - Network: Ethernet, Wi-Fi with signal bars, searching, off. Bluetooth: on, connected (with a device), hidden when off. Battery: icon and percentage (rolling digits), a bolt while charging, the error color at 20% and below while discharging.
  > - Click: network → Internet page, Bluetooth → Bluetooth page, layout → next layout, battery → System page.
  > - Battery alerts on the island at 20% and 10% while discharging, once each until it charges again; 10% shows even with Do not disturb.
- **Overview** (Super+Tab): workspaces as a row of "pages" with their names big. It must always switch (see section 6).
  > [!check] Decided (user, 2026-11-03: "it really hard to use now since each monitor has its own 10 workspaces, it should use the same workspaces and build overview"; pulled forward from step 7)
  > Mockup, **approved** 2026-11-03: https://claude.ai/artifact/BHJzWmDpPxBsHxVTisvyRd
  > - **Shared workspaces 1–10:** one set for all monitors. Super+N goes to workspace N; when N is on another monitor, focus and the mouse **jump there** (Hyprland's default). Super+Alt+N sends the window to N. The badge shows the real number; workspace designs (3.3) belong to these numbers. Ctrl+Super+←/→ and the badge's wheel go to the previous/next number (1–10, wrapping), with the same jump. At login each monitor takes the lowest free number, left to right (Hyprland's own rule; no monitor names in the config).
  > - **Overview opens and stays:** Super+Tab (or a click on the badge) opens it on the monitor with the mouse; Esc or Super+Tab again closes. Arrows move between pages, 1–0 pick one, Enter goes.
  > - **Always all 10 pages**, two rows of five, each shaped like its monitor, the wallpaper dimmed behind; windows as boxes at their real place and size with the app icon, app name and title (no live previews). Above a page: its number and design name big, and a pill with the monitor showing it (filled on yours). Below: a short rule and a caption (You are here, Enter: go, n windows).
  > - **Header like a poster:** the current workspace set huge (`02 CODE`), a line of spaced caps (monitor, window count, date, year), the **monitor map** (each monitor laid out like the real ones, showing its workspace), a barcode, `02 / 10` and the keys as outlined pills. Footer: a hairline with crosshairs and the three mouse actions.
  > - **Mouse:** click a page: go there and close. Click a window: go to its workspace, focus it, close. Drag a window onto a page: move it there (the overview stays). **While dragging a window, each page shows a spot per monitor along its bottom: dropping on a spot also shows that workspace on that monitor.** Drag a page onto a monitor in the map: show that workspace there.
  > - States: hover = outline and corner marks; current = a 2 px accent outline; keyboard = corner marks and an outer outline; a hovered window inverts; a drop target is dashed. One motion: a quick fade and scale in.
  > - Every action is a Hyprland dispatch (rule 1); it switches every time (rule 4). The overview takes the keyboard only while open, and is loaded only while open.
  > - **Scratchpad drawer** (user, 2026-11-04: "i forgot about special workspace SUPER+S ... please design"): a wide, short band under the ten pages, on the grid: its label (`SP  SCRATCHPAD`, a caption `Super + S`) where column 1's pages sit, the band across columns 2–5. Inside: the scratchpad's windows as chips (app icon, name, title), most recent first; empty says how to fill it (Super+Alt+S, or drag a window here). On its right a pill like a page's: the monitor showing it (filled on yours) or `Hidden`. Click the band: show it on this monitor and close. Click a chip: show it and focus that window. Drag a window onto the band: send it to the scratchpad; drag a chip onto a page: move it there. Keys: S selects it, Enter shows it. The monitor map tags a monitor that has it open. Same states as a page (hover, keys, drop target dashed).
- **Drop onto the island and Quick Share** (user, 2026-11-03; pulled forward from step 8)
  > [!check] Decided (user, 2026-11-03): **Quick Share is Bluetooth push, send and receive; anything can be dropped on the island, then you choose.** This replaces the earlier "Quick Share helper (Google's protocol)".
  > - **Quick Share = Bluetooth file push (OBEX Object Push through bluez's `obexd`).** Works with any Android phone or computer with Bluetooth, and on the desktop without Wi-Fi; not with iPhones. Slow (about 0.1–2 MB/s): meant for photos and documents. A small Rust helper (`share/`, like `browser/host`) talks to `obexd` over D-Bus: it sends, and it is the agent that answers incoming pushes. It prints events as JSON lines; the shell reads them (events, not polling). Only where a Bluetooth adapter exists.
  > - **Sending:** a device list (paired devices that take files, the connected one first). Pick one: the island shows the transfer on the right of rest (like a recording: a ring that fills and the percent), then an alert "Sent to …" or the error. Several files go one after another; Cancel stops.
  > - **Receiving:** a phone sends to this machine → the island opens a Share page: who, the file name and size, **Accept / Decline** (keyboard too). Accepted files go to `~/Downloads` (settings: `share.folder`), by Quick Share only once they are complete (until then in a hidden folder beside them, so a stopped transfer leaves nothing); a name with a path in it is refused; the alert at the end opens the file or its folder. Pairing stays in the Bluetooth page (a phone must be paired first).
  > - **Fast path: Google's Quick Share protocol** (user, 2026-11-03: "build google quick share with rqs_lib, keep bluetooth as fallback"; Bluetooth gave ~0.2 MB/s, too slow for photos). Through `rqs_lib` (the core library of rquickshare, GPL-3.0: the helper is GPL-3.0 from then on, user's choice) inside the same helper. Local network only (mDNS + TCP; no Wi-Fi Direct): the phone must be on the same network and have Quick Share visibility for "Everyone" (or the same account). The phone's own share sheet → **Quick Share** sends here; incoming files get the same Accept / Decline on the island. Sending: the Share page lists Quick Share devices found on the network first, Bluetooth devices after (the fallback: no network, or a phone without Quick Share). This machine shows up under its host name (rqs_lib takes it from the system; rename the host to change it). A network that keeps its clients apart (many campus and hotel Wi-Fis) blocks it: Bluetooth still works there.
  > - **Pairing a phone** (user, 2026-11-03: "it can't find my phone"; nothing answered bluez's pairing questions, and the tablet was neither pairable nor visible): the helper is also bluez's **pairing agent**. While the Bluetooth page is open, this machine is **visible and pairable** ("Visible as <name>" on the page) and scans; closing the page turns both off again. A pairing that needs a yes (a phone shows a 6-digit code) opens the island's Share page: the device's name, the code in big digits, **Pair / Cancel** (keyboard too). Devices already paired are trusted for file pushes.
  > - **Dragging onto the island:** while something from another app is dragged over the island, it grows a little and says what it holds (`DROP · 1 IMAGE`, `DROP · YOUTUBE LINK`, `DROP · 3 FILES`). Drop it anywhere on the island: the island opens the **Drop page** (a tabless page, like clipboard): a preview (thumbnail or icon, name, size, or the link / text) and the actions for that kind as chips, clickable and by keyboard. Esc closes it.
  > - **Actions by kind:**
  >   - Files (one or more): Share, Open, Show in folder, Copy (as files).
  >   - Image (a file, or dragged from a browser: downloaded with curl first): Share, Copy image, Save to Pictures, Set as wallpaper, Read text (Tesseract, copied), Google Lens.
  >   - Video link (anything `yt-dlp` knows: YouTube and the like): Download video (`~/Videos`), Download audio (`~/Music`, m4a/opus as given), Open, Copy link. Progress on the right of rest, like a transfer; the alert at the end opens the file.
  >   - Other link: Open, Copy, Share (as a small `.url` file).
  >   - Text: Copy, Translate (Thai ↔ English, the capture's translate), Search the web, Save as a note file (`~/Documents/notes/`).
  > - **The Quick Share page** (user, 2026-11-03: "/quickshare should have own panel page: receive/send, on/off the receive, recent file history, send file can browse from folder; right click on the tile goes there too"): a tabless island page, opened by `/quickshare`, the tile's arrow or right click, Share on the Drop page, and incoming offers.
  >   - Top: **Receiving** on/off (a chip; "Visible as <name>" when on) and the views **Send** and **Recent** as chips.
  >   - **Send:** the files to send (from a drop, or **Choose files**), then the devices (Quick Share on the network first, Bluetooth after). Choose files opens a **browser** in the page: places (Home, Downloads, Pictures, Documents, Videos), Up, the folder's entries (folders first; a click opens a folder or ticks a file), "n chosen", **Done**.
  >   - **Recent:** the last 30 transfers, both ways (name, received from / sent to, when, Wi-Fi or Bluetooth); a click opens the file, a right click / Shift+Enter shows it in its folder; **Clear**. Kept in `~/.local/state/someshell/share-history.json`.
  >   - **Receiving off:** not visible on the network, incoming files refused (Wi-Fi and Bluetooth); sending still works; pairing still works. Kept per machine in `shell.json` (`share.receive`, on by default).
  > - **Control tile Quick Share** (not in the default layout: Add tiles): a click turns receiving on or off; the arrow and a right click / Shift+Enter open the Quick Share page.
  > - IPC `share devices|send <device> <path…>|cancel|accept|decline|state`, `drop <text|uri…>` (to test without dragging), `download <url> video|audio`.
- **Lock screen:** big clock in poster style, password dots that pop in and shake when wrong.
  > [!check] Decided (user, 2026-11-04: the hyprlock screen was "too simple and not suit our theme"; mockup 1 had three looks, "all design are good", A is the default, the others become a setting later, "build it for SDDM too")
  > - **Lock styles:** A Headline (default), B Island, C Contents page. Only A is built now; choosing a style (and more styles) comes with the settings step. Mockup: https://claude.ai/artifact/97Ksuz5sk47a8qgGqcRiW7
  > - **A Headline:** the lock is a poster of its own, in the desktop's paper and ink (follows light and dark), no wallpaper. The time runs up the left edge like the MOON headline (rolling digits). Top left: the date in small caps with the month in Roman numerals (`WED · 04 · XI · MMXXVI`) and a barcode. Top right: three short lines (locked at, away for, what waits). Middle: the user's name, the host, then `PASSWORD`, the dots on a hairline that draws itself, and one caption line (`ENTER TO UNLOCK · EN`, `CHECKING`, `WRONG · TRY AGAIN · 02`, `CAPS LOCK IS ON`). Right: a big thin circle that fills with the seconds. Bottom left: status lines like the poster's verses (notifications waiting, battery where there is one, keyboard layout; a click on the layout line switches it). Bottom right: the player while something plays (cover ring, title, artist, previous / play / next). Crosshairs in the corners.
  > - **Motion:** dots pop in; a wrong password shakes the field, the line turns the error color and the caption counts; unlocking wipes the page away before the session opens.
  > - **Shell lock:** Quickshell's session lock with PAM (`login`, as hyprlock). It survives a shell crash: a state file marks the session locked, and the restarted shell locks again (Hyprland's `allow_session_lock_restore`). hyprlock stays the backup, redrawn as style A as far as hyprlock allows (no barcode, no player).
  > - **Styles B and C, and a better A** (user, 2026-12-24: "lock screen styles B and C, and improve style A too if need"; both as in mockup 1, the details are Claude's choice, change anything on request). Chosen in Settings, General, with a Preview button; hyprlock and SDDM stay on A.
  >   - **B Island:** the desktop stays (the monitor's wallpaper, or a live one's still picture) under a veil of paper. The island hangs where it always is, in its own style and color, grown into a big tab: `LOCKED` and the date, the time, the dots centred on their line, the caption and the user. A small tab top right keeps the layout and the battery, the player waits at the bottom as a pill. Unlocking lifts the veil and shrinks the tab back to the resting island. With the Dock style everything is upside down, as the island is at the bottom there.
  >   - **C Contents page:** a masthead (`NO. 358 · MMXXVI`, `LOCKED`, the date), four numbered columns (you, the password, what plays, the machine) and the time huge across the bottom, cut off by the edge, with the seconds small beside it.
  >   - **All three:** a new dot pops in alone (all of them popped again on every key), a password longer than its line keeps its end in view, what you missed is listed by app (names and counts, never the text), and the line being sung shows while a song with synced lyrics plays (`lock.lyrics` in `shell.json`, on by default, a switch in Settings).
  > - **SDDM:** the same A page as an SDDM theme (`sddm/`): user (‹ › with more than one), password, session, and Restart / Shut down / Sleep where the player sits. SDDM cannot read the user's files, so `sddm/install.sh` copies the theme, the Mitr files and the current palette into `/usr/share/sddm/themes/someshell` and selects it in `/etc/sddm.conf.d/someshell.conf` (other themes stay installed). Run it again after a wallpaper change to update the colors.
- **Settings window** (separate window, section 7b):
  > [!check] Decided (user, 2026-11-04: "build setting app to easy config via gui, add ability to config the display too like hz, resolution, second monitor config, like nwg-displays or better"; on mockup 1 (https://claude.ai/artifact/WKBjaqheUCpJkWY18qw3ir): "display page should make it more minimalist, use drop down instead if some config have many value, use icon for easier memorize", "first page should be general")
  > - A normal window inside the shell (Quickshell `FloatingWindow`, loaded only while open): pages listed on the left, the page on the right, in the desktop's paper and ink. Opens from `/settings`, Super+I, IPC `settings open [page]`. Only pages that are built are listed.
  > - **Controls:** a long list of values is a dropdown; a few values are a row of icons (each with its name on hover); on/off is a switch. Rows are a label and the control, few words, no long explanations.
  > - **01 General** (first): mode (light / dark), island style (Notch / Plain / Dock) and color, the separate dock and auto-hide, which monitor the island uses (follow the mouse or one monitor), lock screen style (A now; B and C listed as later), keyboard layouts (add, remove; written to `hypr.json`, applied live).
  > - **02 Displays:** the monitors drawn to scale; drag to arrange (edges snap), Identify shows each number on its screen. Per monitor: on/off, resolution, refresh rate, scale (only the ones Hyprland accepts) and mirror as dropdowns; rotation, adaptive sync (off / games only / always) and color depth as icons; main display (the cursor starts there). **Apply** changes the screens live and counts down 15 s: without **Keep** everything goes back. Kept layouts are saved per set of monitors (by make, model and serial) in `~/.config/someshell/displays.json`, applied again when that set connects, and written to `hypr/generated/monitors.lua` for the next start. Every monitor always gets its own rule (a rule for one monitor moves the others when they are on `auto`).
  > - Later pages, one at a time: Input, Power & lock, Night light, Apps, Sharing, About (mockup 1 lists their contents). All built (2026-12-24); the city for sunset and sunrise comes from the system's time zone table, so nothing is looked up online.
- **Password for apps (polkit)** (user, 2026-11-20: "do 1 and 2", the polkit agent from the plan)
  > [!check] Decided (Claude at the user's request, 2026-11-20; change anything on request): **the shell is the polkit agent; an app asking for the admin password opens the island on a tabless `auth` page.**
  > - Quickshell's `PolkitAgent` (`services/Auth.qml`, started with the shell; it steps aside when another agent already runs). A request opens the island on the page: a lock icon, the app's message, the action in small caps, who you sign in as (‹ › when polkit offers several users), the password field (focused), **Unlock** / **Cancel**.
  > - Enter unlocks; Esc, Cancel or closing the island cancels the request (the app is told it was dismissed). A wrong password: the field shakes, an error line under it, and the page stays for another try.
  > - IPC `auth state|cancel` (tests use `pkexec true`; never a real admin action).
- **Dock:** optional, hidden by default?
- **Touch** (user, 2026-11-17: "fully support touchscreen. if don't have mouse connect but have touch screen, can use touch screen instead"; "can you decide or suggest it")
  > [!check] Decided (Claude at the user's request, 2026-11-17; change anything on request): **a finger is a pointer with no hover; everything has a tap, a long press or a swipe.**
  > - **Pen and touch first (the bug):** touch already works, but sometimes the cursor shows and touch stops. libinput's *touch arbitration* turns the touch screen off (`ignore-rect`) while the pen `NVTCapacitivePen` is near the screen, and the pen moves the cursor (Hyprland log: `touch-arbitration: activated for NVTCapacitivePen<->NVTCapacitiveTouchScreen`). Find what brings the pen near (a real pen, or the panel reporting one) and fix that before anything else: a Pen on/off setting (Settings, Input; `hypr.json` `devices`) for machines with no pen, and touch must come back the moment the pen leaves.
  > - **Only where it helps:** touch parts load only when a touch screen exists (`hyprctl devices`), and gestures work only on the monitor the touch screen maps to. *Touch mode* = the last input was a finger; it shows the on-screen keyboard button and hides the keyboard mark. Sizes do not change between modes (no jumping layouts): every tap target is at least 40 px, with invisible margins where the drawing is smaller.
  > - **Screen edges** (a thin touch-only strip, so a finger starts it and apps keep the rest):
  >   - **Top edge, pull down:** opens the island on **Control** (brightness, sound, Wi-Fi are what a finger wants first; search needs typing). The island follows the finger and opens past a third of its height, otherwise it springs back.
  >   - **Bottom edge, swipe up:** a short swipe shows the dock (Notch and Plain; Dock style already shows its bar); a long swipe that stops opens the **overview**.
  >   - **Left and right edges, swipe across:** switch workspaces, Hyprland's own `gestures.workspace_swipe_touch` (follows the finger, no plugin).
  > - **The island by touch:** a tap at rest opens it (no peek: peek is a hover thing; its contents are on the open pages). A touch-opened island never closes on the hover-leave timer. A tap outside closes it, and so does a swipe up on it. A swipe sideways switches pages (the wheel's job for a mouse). The alert: tap acts, swipe up dismisses.
  > - **Long press = right click**, everywhere a right or middle click does something (Shift+Enter on the keyboard): 500 ms, a small ink ring fills under the finger so it is clear it is coming; letting go early is a tap. Already true for Control tiles and the desktop.
  > - **Dragging and scrolling:** a finger drag on a list or page scrolls it (a mouse drag still never does, as on the settings pages); a finger drag on a control moves the control (sliders, Control quick edit, edit mode widgets, overview windows and pages, Displays boxes). Wheel-only places get a swipe: the badge (sideways = workspaces), calendar months, edit tabs.
  > - **Keyboard-only actions get a button in touch mode:** capture picker (whole monitor, cancel), overview (it opens from the bottom edge).
  > - **On-screen keyboard** (pulled forward from step 8): drawn by the shell in its own style (a bottom layer above apps, ink set, Mitr), sending real key codes through uinput (`ydotool`, already set up), so the active layout decides the letter: US and Thai come for free and Super+Space or the layout key switches. Opens by itself when a shell field (search, Wi-Fi password, settings, lock screen) is focused by a finger; for other apps, from a keyboard button in the tray (touch mode only) or a Control tile, because other apps cannot tell the shell that a field is focused. Windows move up so the field stays visible (Hyprland reserves the space while it shows). Keys: letters, Shift, numbers and symbols page, Backspace with repeat, Enter, layout key, hide.
  > - **Lock screen and SDDM:** a tap wakes the lock page and brings up the keyboard. While locked only the lock surfaces show, so there the same keys are drawn inside the lock page and type into the password field directly (no ydotool); the SDDM theme does the same.
  > - **Changed (user, 2026-12-02: "have a icon in top right island that can click and will appear on screen keyboard, then make it can use in SDDM and Lock-screen too"):** the tray button shows whenever a touch screen exists (not only in touch mode), so it is there with a keyboard and mouse attached too. The keys are a full keyboard (number row, `[ ] \ ; ' , . /`, both Shifts), not a phone's pages: Thai Kedmanee needs every key, and Shift gives the symbols. The keycaps show the active layout's letters (US and Thai; others show US). One component (`shell/components/KeyPad.qml`, plain QtQuick) draws the keys for the shell, the lock page and SDDM (copied by `sddm/install.sh`). A keyboard button on the lock page and on SDDM shows and hides them as well.
  > - **Floating keys** (user, 2026-12-02: "make onscreen keyboard can float and drag"): the shell's keys can float. A key in the bottom row switches between docked (full width along the bottom, windows move up) and floating (a smaller keyboard, about 60% of the screen's width, that reserves no space). A floating keyboard has a grip bar along its top: drag it anywhere on the monitor (kept inside it). Docked or floating and the position are kept in `shell.json` (`osk`) for next time. The lock page and SDDM keep docked keys (nothing behind them to keep visible).
  > - **With a keyboard attached** (user, 2026-12-02: "if keyboard connected, should not auto on-screen keyboard, on screen keyboard should can turn on/off icon in setting"): the keys never come up by themselves (a focused field, a tap on the lock page) while a real keyboard is connected (`Touch.hasKeyboard`: one with letter keys, not ydotool or the volume and power buttons); the tray button, the Control tile and the lock page's button still bring them up. Settings, Input, **Touch screen** (only with a touch screen): "Keyboard button in the tray" on/off (`shell.json` `osk.trayButton`, on by default).
  > - **Overhaul** (user, 2026-12-23: "overhaul on-screen keyboard, arrowkey should have arrow-up/down too"): arrows in an inverted T (Up in the Shift row, right above Down). Alt joins Ctrl and Super; all four are one-shot, or held under one finger while others type, and go with the named keys too (Shift+Left selects). Fn stays on until tapped again: F1–F12 on the numbers, Home/End/Page Up/Page Down on the arrows, Delete on Backspace. Keycaps show what Shift gives in the corner. Keys type as they go down, several fingers at once, and arrows, Backspace, Delete, Page keys and Space repeat while held (five seconds at most). The lock page and SDDM get the same keyboard without the app keys; Space takes their room.
  > - **Ctrl and Super** (user, 2026-12-18: "about on screen keyboard, add ctrl and super button"): the bottom row starts with Ctrl and Super (Ctrl, Super, layout, Esc, Space, ‹ ›, float, hide). Like Shift they are one-shot: a tap arms one (lit) for the next key, which goes with it held (and Shift too when armed), then it lets go; a second tap disarms it. They go with letters and with Space, Enter, Tab, Esc, Backspace and the arrows (Ctrl+Backspace, Super+Tab); a held Backspace repeats the chord. App keys only: the lock page and SDDM have none.
  > - **Power on the lock screen and SDDM** (user, 2026-12-02: "in lock-screen *apply with SDDM too* make it have POWER option like power off, restart, switch to android *only show if have*"): a power button at the bottom right (after the player on the lock) opens a row of captioned buttons: Sleep, Restart, Android (only where `lib/android.sh check` finds the A/B dual boot), Shut down, ×. SDDM shows the same row (its buttons were already there; Android added). Neither can ask for a password, so Android goes through a root service: `sudo android/install.sh` installs `someshell-android.service` (runs a root-owned copy of `android.sh go`), a polkit rule that lets wheel users start only that unit, and for SDDM a path unit on `/run/someshell-sddm/android` (the greeter writes that file; `/run` is emptied at boot, so a leftover flag can never send a later boot to Android).
  > - **Gestures with three and four fingers** (user, 2026-12-23: "three finger swap workspace right/left, swipe down to open overview"; the rest is Claude's choice, change anything on request). Three fingers: sideways = workspaces, following the fingers (Hyprland's own swipe, so it skips empty workspaces like the edge swipe); down = the overview; up = closes the overview, else opens Search; a tap = the on-screen keys. Four fingers: sideways takes the window along to the next or previous workspace; up maximizes it or puts it back. Hyprland's gestures only listen to touchpads and a compositor plugin would break with its updates, so a small helper (`touch/`, Rust) watches the touch screen without grabbing it and hands the sideways swipe on through a virtual touchpad. The price: the app under the fingers sees them too. Fingers that land on the on-screen keys are typing. Off while locked, in edit mode, the capture picker and game mode; a switch in Settings, Input.
  > - **Windows in the hand** (user, 2026-12-23: "resize window and move window too, make float window should can do via touch screen too ... like hold press 4 finger and move"): four fingers. A tap floats the window (60 × 65 %, in the middle) or tiles it again. Hold (0.3 s), then drag, moves it: a floating one stays where it is let go, a tiled one is lifted out and goes back into the tiles beside the window it is dropped on, on that side. Pinch or spread resizes: a floating window around its middle (also while it is dragged), a tiled one by moving its split. A rest without moving changes nothing; a pinch on a maximized window puts it back; fullscreen windows are left alone. A swipe without the hold is still the four-finger swipe.
  > - **Snap and the one-finger handle** (user, 2026-12-23: "build snap to half and the one-finger handle"): a floating window pushed into the left or right edge fills that half when it is let go, into the top it is maximized; an accent area shows where before that. Pulled away again it gets its old size back. A lifted tiled window does not snap: it goes into the tiles. The handle is a small ink bar over the focused floating window, for one finger; it shows only in touch mode, not over a maximized window, and has a switch in Settings, Input.
  > - **Not yet** (user, 2026-12-23): turning the screen by itself.
  > - **The overview by finger:** in touch mode every window has a × that closes it, a tap beside the pages goes back, and the hints name taps and fingers, not keys.
  > - **Settings, Input page:** a Touch screen section (on/off, which monitor, pen on/off) only when one exists; the touch mapping is written with the monitors, not by hand.
- **Capture tools:** done (the picker).
- **GIFs** (user, 2026-12-24: "GIFs"; the details are Claude's): `/gif` in search opens their page (section 3.4).
  - Nothing typed: what is trending; words search Klipy. The user's own key (Settings, Apps; kept in `shell.json`, never in the repo) is needed for both; saved GIFs work without one.
  - A grid of moving previews: small files are downloaded to `~/.cache/someshell/gif` and played from there, so nothing plays from the network. Down past the last row is the next page, Up past the first the one before.
  - **Enter copies the link** (chats show it as the moving GIF); **Shift+Enter copies the file**. **Ctrl+S or a right click saves it** (again: removes it) into the folder chosen in the row above: `~/Pictures/GIFs` and its folders. Typing a name and pressing "New folder" makes one. A saved one is a plain file and keeps its link beside it.
  - Klipy gets the words typed, the page and the content filter, no user id. "Search KLIPY" stands in the empty field, as its rules ask.
- **Game overlay** (user, 2026-12-24: "i really want to add on screen lyrics, on screen region translate, and many more"; the design is Claude's, the user left it open): panels drawn over a game or any window.
  - **Super+G opens the edit view**: a veil over the screen, the panels with handles, a bar at the bottom with one chip per panel (on / off), quick actions (screenshot, record, microphone, do not disturb, game mode) and the chosen panel's options. Drag a panel to place it; Esc, Super+G or a click on the veil closes. Panels that are on stay after it closes, and clicks and keys go through them.
  - **Panels:** Lyrics (the line being sung and the next), Translate (watches a box of one window and shows its text translated beside it), Performance (processor, graphics, memory, temperatures), Clock (time and how long the game has run), Timer (stopwatch or countdown), Crosshair. No frame rate of our own: nothing outside the game knows it honestly; MangoHud does that.
  - **Translate:** the box is remembered per app. A small helper (`watch/`, Rust) captures the *window*, not the screen, so it never reads the overlay itself; it asks for a frame only when the window changed (at most 4 a second), compares only the text-like pixels, and reads when they stand still for 0.3 s, or every 1.5 s when they never do. The text goes to the same Google Translate endpoint as the capture tool, every line once (kept in memory), never to the clipboard. The language on screen is chosen from what tesseract has installed.
  - **Cost:** any layer over a fullscreen game ends direct scanout, so there is a window only on the one monitor, and only while a panel really has something to show (no lyrics, no text: no window). Positions are fractions of the screen (`~/.config/someshell/overlay.json`), so they fit any monitor.
  - Instant replay needs `gpu-screen-recorder` (not on ARM): not now.

---

## 6. System (how it's built)

Rules that fix the old bugs by design:

1. **Hyprland owns windows and focus, the shell never does.** Switching workspace, focusing and moving windows are always Hyprland dispatches. The shell only asks; it never keeps its own idea of which window is focused.
2. **The shell takes keyboard focus only while you type in it.** When the island closes, focus goes straight back to the window under it. No layer keeps `Exclusive` focus. This is the likely cause of "window not focused after switching workspace" and of Blender problems.
3. **Keys stay with apps.** The shell grabs as few global keys as possible. Super alone opens the island only when it's pressed and released with nothing else, so Blender, games and other apps keep every Super+key combo.
4. **Overview is simple and reliable.** Super+Tab always switches. Clicking or pressing Enter on a workspace switches and closes, every time.
5. **Small core, clear parts.** One service per system thing (audio, network, bluetooth, media, notifications, power). Pages only load while open. No polling: everything reacts to events.
6. **Light.** No glass by default, no blur on big areas. A memory and idle-CPU budget checked on every big change.
7. **Settings live in the shell.** Edit mode and the control panel replace most of the separate settings app; a settings page remains only for rare options.
8. **Testable.** Every feature can be triggered from the command line (IPC), so each bug can be reproduced and tested after a fix.

> [!check] Tune-up (user, 2026-12-23: "let optimize our shell"; the choices are Claude's suggestions, agreed by the user; tasks in `docs/plan.md`, "Review and tune-up")
> - The level meter on the resting island moves at 15 frames a second, not at the screen's rate.
> - The strip along the bottom edge (swipe up) is there only in touch mode, so a mouse can click the lowest pixels. The first swipe after using the mouse may not count.
> - **Recording a region** (user, 2026-12-24: "let continue build"; the details are Claude's): Super+Shift+R, a sixth mode "Record" of the capture picker (a box, a window's place, Enter for the whole monitor), with a Sound switch (S) that stays as it was left. A line stands around the box while it records, outside the picture. The same key stops it, as does the island.
> - What comes with a downloaded wallpaper is never run as code in the shell (`shell/lib/condition.js`).

Before building, reproduce each old bug on v1 and write down the cause, so the design really avoids it:
- [ ] Super+Tab not switching workspace: when, and what was focused
- [ ] Window not focused after a workspace change: with keys, mouse or overview?
- [ ] Blender: what goes wrong (shortcuts, menus, focus, tablet)?

> [!check] Scope (decided 2026-11-02)
> Everything is rebuilt fresh: the shell, the Hyprland config (keybinds, rules, look), colors, installer. Nothing is brought back from the old version; it's only read to learn what went wrong.

---

## 7. Features: how each one works

The design is the easy part; features are where the work is. For each feature: where the data comes from, how the shell gets it, and what makes it hard. Difficulty: ● easy, ●● some work, ●●● hard.

Built on Quickshell. It already ships modules for Hyprland, PipeWire audio, media players (MPRIS), notifications, Bluetooth, battery (UPower), the system tray, app list, lock screen and PAM. Everything else talks to a command-line tool or a file.

### 7.1 Foundation
| Feature | Source and method | Hard part | |
|---|---|---|---|
| Workspaces, windows, focus | Quickshell Hyprland module (live events); actions are Hyprland dispatches | Never keep our own copy of focus (rule 1); reread state after a config reload | ●● |
| Super tap opens the island | Hyprland bind on Super release, only if no other key was pressed | Must not fire after Super+key combos (Blender); test that first | ●● |
| Keyboard focus | Island layer takes no keyboard at rest, takes it only while open; an outside click closes it | The old focus bugs came from here: test with Blender, games, fullscreen | ●●● |
| Colors from wallpaper | matugen writes a color file on wallpaper change; the shell watches it; templates for Hyprland, GTK, KDE, terminals, Zen | Light/dark switch and gray wallpapers (scheme-smart) | ● |
| Wallpaper | Shell draws pictures (screen-sized copy for memory); video and Wallpaper Engine scenes with somewall (`wall/`, section 4) | Big images use a lot of memory; an animated wallpaper costs CPU and GPU all the time | ●● |
| Motion parts | Shared pieces: wipe-in, drawn line, rolling digits, typing text, crop marks, press invert, per-page resize | Qt crashes with a spring inside a sequence (known); keep idle CPU at 0 | ●● |
| Island states | One window, one state machine: rest, live, alert, peek, open, quiet | Several live things at once (music + recording + alert): need a priority order | ●● |

### 7.2 Island pages
| Feature | Source and method | Hard part | |
|---|---|---|---|
| Search apps | Quickshell app list (desktop files), fuzzy match, recent apps first | Good ranking | ● |
| Quick math | Own small parser (never `eval`) | Units and currency later | ● |
| Clipboard page (Super+V) | cliphist (stores in the background); read when opened | Image previews: decode once and cache | ●● |
| `/emoji` | Bundled emoji list with names and skin tones | — | ● |
| `/gif` | Klipy API with the user's key; files downloaded, played locally | Network errors, saved GIF folders | ●● |
| `/wall` | Wallpaper folder, cached thumbnails | — | ● |
| Internet | NetworkManager through `nmcli` (live events from `nmcli monitor`) | Asking for a Wi-Fi password inside the island; DNS and IP editing; hidden networks | ●●● |
| Bluetooth | Quickshell Bluetooth module (BlueZ) | Pairing with a PIN; renaming the PC | ●● |
| Sound and mixer | Quickshell PipeWire module: outputs, inputs, per-app volume | Switching output while playing | ●● |
| Brightness | `brightnessctl` on laptops, `ddcutil` for desktop monitors | DDC is slow: queue changes and send only the last | ●● |
| Night light | `hyprsunset` (Hyprland's own) with a temperature; schedule computed in the shell | Sunset times need a location setting | ●● |
| Keep awake | Idle inhibitor (Quickshell) | — | ● |
| Do not disturb | Our own notification server holds alerts | Auto-on during games and screen share | ● |
| Game mode | Hyprland settings off (blur, animations) while a fullscreen game is focused | Telling a game from a fullscreen video | ●● |
| Screenshot, record, color picker | `grim` + own region picker, `gpu-screen-recorder` or `wf-recorder`, `hyprpicker` | Region picker in the new look; NVIDIA encoding | ●● |
| WARP, Quick Share | `warp-cli`; Quick Share = Bluetooth push through `obexd`, a small Rust helper (section 5) | Only when installed; a phone must be paired | ●● |
| Battery (laptop) | Quickshell UPower module | Hidden on a desktop | ● |
| Control layout editing | Snap grid 1×1, 2×1, 1×2, 2×2, saved in the config | Drag and resize feel; the same editor is reused for the desktop (7.3) | ●●● |
| Media | Quickshell MPRIS module: any player | Several players at once: pick the active one | ●● |
| Browser extension | Firefox/Zen extension + a small native helper (Rust) that sends JSON to the shell over a local socket: site, title, full-size cover, like state | Store review and signing for Firefox; each music site needs its own reader; works without it (MPRIS only) | ●●● |
| Music vs video | Site from the extension, or the player's URL in MPRIS | Unknown sites default to video | ● |
| Lyrics | LRCLIB (free, synced lyrics) by title, artist and length; cached | Wrong matches; turn off per track | ●● |
| Notifications | Quickshell notification server; history saved to a file | Actions and inline reply differ per app; images in notifications | ●● |
| Calendar | Month grid (no data needed); events from a local `.ics` first | Online calendars (Google) need sign-in: later | ●● |
| System | `/proc` and `/sys` read once a second **only while the page is open**; GPU from `nvidia-smi` or AMD files | Sampling is polling, so it stops the moment the page closes | ●● |
| Power | `systemctl` suspend, reboot, poweroff; Hyprland exit; own lock | Hold-to-confirm | ● |

### 7.3 Desktop
| Feature | Source and method | Hard part | |
|---|---|---|---|
| Workspace designs | Hyprland workspace events pick the island design; designs stored per workspace in the preset | Switching quickly between workspaces must not stack animations | ●● |
| Edit desktop | Zoomed-out desktop with a grid, widget drawer, island/dock/wallpaper options | The biggest single feature: drag, snap, resize, undo | ●●● |
| Widgets | One file per widget, on the bottom layer, hidden in games | Each widget is its own small feature | ●● each |
| Presets | A preset is one folder: settings file + wallpaper path; apply swaps everything at once | Applying must be atomic (no half-applied desktop) | ●● |
| Lock screen | Quickshell lock + PAM; `hypridle` locks on idle and before sleep | If the shell crashes while locked, Hyprland's fallback must take over | ●●● |
| Overview (Super+Tab) | Workspaces as pages with app icons first, live previews later | Previews cost memory and GPU; must always switch (rule 4) | ●● |
| Workspace badge, tray tab | Hyprland module, Quickshell tray module | Tray menus | ● |
| Dock | Optional | Pinned apps, drag to reorder | ●● |
| Installer | Packages, fonts, links with backups, rollback | Fresh machine test | ●● |

> [!check] Installer (2026-12-22; the user: "start on the installer"; details are my defaults, any can change)
> - One script, `./install.sh`, replaces the manual list in `CLAUDE.md`. It reads the machine first, shows what it found and what it would do, asks once, then works in steps: packages, fonts, machine settings, builds, links, services, colors, login parts, start. Safe to run again: what is done is skipped. `./install.sh <step…>` runs only those steps.
> - `--dry-run` changes nothing and prints each command, `--check` only reports what is missing, `--yes` asks nothing, `--rollback` takes the links away and puts the old configs back.
> - **Nothing is deleted.** A config in the way is moved to `<name>.pre-someshell` and noted in `~/.local/state/someshell/install.tsv`, which rollback reads. This includes the app files matugen writes over (GTK, fuzzel).
> - **Hardware decides the packages:** Bluetooth, battery, external monitors, NVIDIA as the only GPU, a Qualcomm chip. Nothing is chosen by machine name.
> - **Links come after everything that can fail:** the needed packages must be there and the Hyprland config must verify. If Hyprland reports errors after the reload, the links go back.
> - It never installs a GPU driver, a login manager or an AUR helper, never replaces a running network manager, and never turns on a login theme or a group membership without asking.

## 7b. Decisions before code (2026-11-02)

The user answered these; the rest are my proposed defaults, accepted by not changing them. Any can still change.

**From the user**
- Settings: a **separate window** for the rare options (not an island page).
- Dock: **keep it**.
- Keybinds: **keep the same keybinds as v1** (`git show archive/shell-v1:hypr/binds/keybinds.lua`), rewritten fresh in the new config.
- Testing: build the base, then use it and **replace the current shell**.

**Defaults**
- Island: follows the mouse only while closed; workspace badge on every monitor; tray with the island. Fullscreen video hides it like a game (back at the top edge). Opened by hover closes when the mouse leaves; opened by Super stays. Size cap 60% width, 70% height, longer pages scroll inside.
- Several live things: clock in the middle, one on each side; three or more show the two most important plus "+1". Peek or open shows one row per live thing with its own controls.
- Edit mode: tiles get a dashed outline, a remove button and a resize corner, all still; the dragged tile lifts and follows the mouse; others slide aside on drop.
- Look: Material Symbols Rounded, thin outline off, filled on. English UI. Windows: rounded like the island, thin wallpaper-colored border on the focused one, small gaps.
- Hyprland: dwindle tiling; workspaces 1–10 per monitor; Kitty, Zen, Dolphin; touchpad swipe on the laptop; pen mapped to a monitor chosen in settings.
- Search: apps, math, commands; anything else searches the web (Google). Clipboard on Super+V: text and images, 200 items, kept after reboot. Notifications only on the island, queued.
- Lock: hypridle locks after 10 minutes and before sleep; hyprlock is the backup if the shell crashes.
- Night light 20:00–07:00 fixed; calendar from a local `.ics`; extension for Zen/Firefox first; recording with gpu-screen-recorder.
- Memory target: under 300 MB while idle.

## 8. Build order

Each step ends with something that runs and is checked on the desktop. Commits stay local until **base** is done, then everything is pushed.

1. **Hyprland config, fresh.** Keybinds, window rules, look, focus behavior, Super tap. Check the three old bugs are gone (section 6).
2. **Shell skeleton.** Colors from the wallpaper, Mitr, motion parts, the island window with all states, workspace badge, tray tab.
3. **Search and power.** Apps, math, commands, `/clip`, `/emoji`, `/wall`; the power page.
4. **Control, media, notifications.** Tiles in a fixed layout with their detail pages; media through MPRIS; notifications with history.

**→ Base done: push to GitHub.**

5. Browser extension, music layout, lyrics. Calendar and system pages.
6. Edit desktop: grid editor, widgets, presets, workspace designs, control layout editing.
7. Lock screen, overview, dock, installer.
8. Later: GIFs, WARP, capture tools, game overlay, on-screen keyboard.

