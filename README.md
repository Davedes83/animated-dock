<a href='https://ko-fi.com/O3N726LJT4' target='_blank'><img height='36' style='border:0px;height:36px;' src='https://storage.ko-fi.com/cdn/kofi5.png?v=6' border='0' alt='Buy Me a Coffee at ko-fi.com' /></a>

<img width="1600" height="1300" alt="Animated Dock: the dock and matching taskbar, its settings window, app grid, right-click menu and a folder" src="preview.png" />
Like the plugin? ♥️ it on the Omarchy Marketplace to help others find it.

# Animated Dock

A fisheye dock for the Omarchy shell with macOS-style icon magnification, smooth animations, intelligent hide/reveal, window cycling, and full customization all in a Quickshell plugin.

The core feature is the continuous magnifier: as your pointer moves, icons scale up
around the pointer with a smooth falloff, held under your cursor without chasing it.
The falloff is a bell-curve Gaussian by default, or the quadratic fishbowl macOS
uses — pick the curve from the settings window. From there it adds:

- **Four edges** with flexible positioning (start / center / end), optionally full length
- **Smart hide**: a pressure-reveal hotspot, optional intelli-hide (the dock
  stays up until a window covers it), and it stays out of the way of
  fullscreen games and videos
- **Reserves screen space**: an always-visible dock keeps tiled and maximized
  windows clear of it (toggle off to let windows sit underneath)
- **Window controls**: scroll to cycle an app's windows, click to minimize / focus /
  launch, middle-click (or Ctrl-click) for a new window
- **Running indicators**, a running-apps section, and per-app window counts —
  optionally only for the current workspace or monitor
- **Window previews**: hover an open app to see its windows live, then click
  one to switch to it or close it; the same thumbnails sit in the right-click menu
- **Omarchy theme icons**: optionally use the theme-coloured icons from the
  app menu
- **Notification badges**: unread-notification counts on app icons
- **Attention and launch feedback**: an icon bounces when its window wants
  you, and pulses after a click until the app's window opens
- **Fits any screen**: icons shrink when the dock would run off the edge, and
  the dock can live on every monitor, the focused one, or the ones you name
- **Edit pins in place**: rename, change icon, and add or remove dividers from
  the right-click menu
- **App grid with drag-to-pin**: the Menu icon opens a searchable grid of
  every app; drag one onto the dock to pin it exactly where it lands
- **Folders**: rest one icon on another to group them, click to fan them out,
  right-click an app inside to take it out
- **Drop files on an icon** to open them with that app, or on the trash
- **Progress and counts from apps**: a progress bar and unread count on the
  icon, for apps that report them (the Unity launcher API)
- **Media controls** in the hover preview of whatever is playing
- **Keyboard control**: arrows, Enter and 1–9, from a shortcut you choose
- **Profiles**: different apps and looks per monitor or workspace
- **Share your look** as a short code, or paste someone else's
- **Live settings** with undo: the dock follows the slider as you drag
- **One motion**: Calm, Normal or Lively, for everything that moves
- **Drag to reorder**, and drag a running app across the divider to pin it
- **macOS-style glass**: clear Glass, Frosted and Liquid, each light or dark,
  with adjustable opacity
- **Style presets** — Minimal, Classic and Floating — set a whole look
  in one click
- **Hover labels** (three sizes, boxed or plain), themed tiles, icon tinting /
  monochrome, a border glow, a drop shadow, and a trash icon that shows full
  or empty
- **Indicators your way**: a dot, one dot per window, a line or none, in the
  accent or text colour, on either side, with the focused app marked out
- **Light when idle**: about 25 MB of extra memory and no measurable
  processor time at rest (see [Performance](#performance))
- **Follows reduced motion**: with Omarchy's animations off (or a
  software-rendered session) the dock stops animating too
- **Taskbar sync**: give the Omarchy taskbar the dock's look, including its glass,
  colours, opacity, corner shape and border glow

Videos:

https://youtu.be/LbPPyJSI1Dk?si=OWGd8sd5LZsrOqJ6

V1.2 new features 
https://youtu.be/fYIZ8h-PBu8?si=ceX1hQusIalt-ys2

## Screenshots

**The dock**

<img alt="The dock along the bottom edge" src="screenshots/dock.png" />

**Taskbar sync** — the taskbar takes on the dock's glass, corners and glow;
turn it on in **Settings → Taskbar**

<img alt="The taskbar matching the dock, with the Taskbar settings between them" src="screenshots/taskbar-sync.png" />

**Right-click menu** — the app's name and status, then its actions

<img alt="Right-click menu for a pinned app" src="screenshots/right-click-menu.png" />

**Folder** — rest one icon on another to make one

<img alt="An open folder with three apps" src="screenshots/folder.png" />

**App grid** — open it from the Menu icon, then drag an app onto the dock to pin it

<img alt="The app grid" src="screenshots/app-grid.png" />

**Welcome** — shown once, on a first install

<img alt="The welcome window, picking a look" src="screenshots/welcome.png" />

**Settings window**

<img alt="The Dock Settings window" src="screenshots/settings.png" />

## Requirements

- Omarchy (Hyprland + the Quickshell-based `omarchy-shell`)
- `jq` — used by the configurator
- `flock` (util-linux) — serialises the configurator's writes to shell.json
- `python3` — only if you turn on a taskbar-sync setting, which patches your own
  copy of the taskbar (see [Sync taskbar styling](#sync-taskbar-styling--automatic-setup))
- `curl` and ImageMagick — album art in the media controls; Omarchy ships both. Art is
  fetched and shrunk outside the shell, up to 8 MiB and 10 seconds; anything
  over that shows a music note instead

## Install

```bash
omarchy plugin add https://github.com/Davedes83/animated-dock --enable
```

That's the whole install: the repo root is the plugin. On its first run the
dock seeds itself with a starter set matched to your machine — the Omarchy
Menu, a file manager, your default terminal, and your default browser — plus
your running apps. (`omarchy plugin add` only clones and enables the plugin,
so this first-load seed is what plays the part install.sh plays in a checkout;
`omarchy-dock-config seed-defaults` does the same by hand, and never touches
an entry that already has items.)
Two optional extras the plugin manager doesn't do:
It starts on the Minimal look, and a short welcome lets you pick a position, a
look and your apps.

- **Blur behind the dock** — copy [hypr/dock.lua](hypr/dock.lua) to
  `~/.config/hypr/dock.lua` and add
  `pcall(require, "hypr.dock")` to `~/.config/hypr/hyprland.lua`. It works
  like Omarchy's own Glassy bar toggle: a layer rule blurs only the dock card,
  using Omarchy's shared glass settings, and leaves your windows' blur alone
  (blur stays off on a software-rendered session, as it does for the Glassy
  bar). Remove the line to turn it off again.
- **The configurator on your PATH** — the dock always runs its bundled
  copy, but for terminal use link it:
  `ln -s ~/.config/omarchy/plugins/animated.dock/bin/omarchy-dock-config ~/.local/bin/`

### From a checkout

```bash
git clone https://github.com/Davedes83/animated-dock ~/src/animated-dock
cd ~/src/animated-dock
./install.sh
```

`install.sh` is idempotent, backs up anything real it displaces, and takes
`--dry-run` if you want to see the plan first. Everything except
`shell.json` is a symlink back into this checkout; the dock's entry in
`shell.json` is merged in, staged through a temp file and only swapped in
once `jq` confirms the result still parses. An existing dock entry is never
overwritten unless you pass `--replace-config`.

## Configure

```bash
omarchy-dock-config --help      # or right-click the dock
```

The configurator writes straight into the dock's entry in `shell.json`, which
the shell re-reads on save — changes show up immediately, no restart.

Settings on the plugin entry:

| Key | Meaning |
|-----|---------|
| `items` | The pinned section; `{"spacer": true}` draws a divider |
| `edge` | Screen edge: `"bottom"` (default), `"top"`, `"left"`, or `"right"` — left/right give a vertical dock |
| `align` | Placement along that edge: `"center"` (default), `"start"`, or `"end"` |
| `iconSize` | Icon edge length in px |
| `zoom` | Fisheye strength (0–1; 0.48 default) |
| `gaussianZoom` | Use a bell-curve (Gaussian) falloff instead of the quadratic fishbowl (default true) |
| `zoomRaise` | How much of its growth an icon lifts out of the bar (0.5 default) |
| `magnify` | The continuous lens (default true) |
| `motion` | How everything moves: `"calm"`, `"normal"` (default) or `"lively"` |
| `mediaControls` | Play, pause and skip in the hover preview of a playing app (default true) |
| `appProgress` | Progress bars and counts that apps report themselves (default true) |
| `profiles`, `profile` | Named sets of items and looks, and the one to use always; unset picks by workspace, then monitor (see below) |
| `shortcut` | The dock's keyboard shortcut, `{"keys": "SUPER + ALT + D"}`; pick it in settings (default none) |
| `welcomed`, `settingsAdvanced` | Whether the first-run welcome was shown, and whether settings opens with advanced options |
| `animation` | Reflow animation length, ms (default 110) |
| `spacing`, `padding` | In the card |
| `backgroundOpacity` | Card opacity (0–1) |
| `iconOpacity` | Icon/foreground opacity (0–1; 1.0 default) |
| `matchBarOpacity` | Give the taskbar the dock's look: glass, blur, colours and `backgroundOpacity` (default `false`). Installed automatically on first use (see below) |
| `matchBarCorners` | Sync the taskbar's corner shape to the dock's (default `false`). Same automatic install (see below) |
| `matchBarGlow` | Sync the taskbar's border glow to the dock's (default `false`). Same automatic install (see below) |
| `glyphScale` | Nerd Font glyph ink as a fraction of the slot |
| `tiles`, `tileRadius`, `tileInset`, `tileOpacity` | Draw items as themed tiles |
| `border`, `cornerShape`, `cornerRadius` | Card chrome — `cornerShape` is `"rounded"`/`"square"`/`"pill"`; `cornerRadius` (px) applies when rounded |
| `glow` | Border glow halo (default `false`) |
| `glowAmount` | Glow strength, 0–1 (default 0.5) |
| `glowFocus` | How the halo is weighted: `"full"` (default) all round, `"bottom"` pushed toward the docked edge, or `"top"` the other way |
| `autohide` | `false` keeps the dock always visible (default true) |
| `reserveSpace` | Keep tiled and maximized windows clear of an always-visible dock by reserving its edge in the compositor (default true; no effect while `autohide` is on) |
| `dodge` | Don't reveal the dock over a fullscreen window — a game or video — when the edge is brushed (default true; a maximized window doesn't count, and IPC `show` still works) |
| `intellihide` | Keep the dock up on the monitor in use until a window covers it, then slide it away; the edge still reveals it (default false; needs `autohide`) |
| `pressure` | Reveal delay collapses to zero on the edge hotspot (default true) |
| `revealDelay`, `hideDelay` | Hover-in and hover-out delays, ms |
| `hotspotFullWidth`, `hotspotHeight` | Size of the trigger zone on the edge |
| `showWhenEmpty` | Keep the card up on empty workspaces — on the monitor in use only, so idle secondary monitors still auto-hide |
| `runningIndicator` | `"dot"` (default), `"dots"` (one per window, up to three), `"line"`, or `"none"` |
| `indicatorColor` | `"accent"` (default) or `"text"` |
| `indicatorPosition` | `"edge"` (default, the side facing the screen edge) or `"inner"` |
| `focusHighlight` | How the focused app stands out: `"subtle"` (default, a brighter indicator), `"indicator"` (a longer one), `"tile"` (a faint tile behind its icon), or `"both"` |
| `badgeStyle`, `badgeColor` | Notification badge as a `"count"` (default) or a `"dot"`, in the `"urgent"` (default) or `"accent"` colour |
| `labelSize`, `labelStyle` | Hover label `"small"` / `"normal"` (default) / `"large"`, as a `"pill"` (default) or `"plain"` outlined text |
| `zoomSpread` | How far the magnifier reaches along the row, 0.5–2 (default 1) |
| `shadow`, `shadowStrength` | Soft drop shadow round the dock (default off; strength 0–1, default 0.5) |
| `revealStyle` | How the dock appears: `"slide"` (default), `"fade"`, or `"slideFade"` |
| `glass`, `glassTone` | Glass material: `"clear"`, `"frosted"` or `"liquid"` (unset = plain card), in `"dark"` (default) or `"light"`. `backgroundOpacity` sets how strongly it is tinted |
| `appsMenu` | What the Menu icon opens: `"dock"` — the dock's app grid (default) — or `"omarchy"` for the shell's app menu |
| `animateIcons` | Running apps' icons grow in and shrink away as apps open and close (default true) |
| `showRunning` | The running-apps section (default true) |
| `isolate` | Which windows count as running: `"none"` (default, all of them), `"workspace"` (the active workspace of the dock's monitor) or `"monitor"` (any workspace on that monitor). Affects the running section, the dots and counts, and clicks: an app with no window in scope launches a new one |
| `monitors` | Where the dock lives: `"all"` (default), `"focused"` (the monitor with keyboard focus), or a list of outputs such as `["DP-1"]`. A list naming no connected output falls back to all, so a stale name never loses the dock |
| `fitToScreen` | Shrink the icons when the dock would be longer than the screen (default true) |
| `hoverPreviews` | Live window thumbnails when the pointer rests on an open app (default true) |
| `previews` | Live window thumbnails in the right-click menu (default true) |
| `notificationBadges` | Unread-notification count on each app's icon (default true; see below) |
| `attention` | Bounce an icon while one of its windows wants attention (default true) |
| `launchFeedback` | Pulse a launched app's icon until its first window appears (default true) |
| `labels` | Label pill beside the hovered item (default true) |
| `themedIcons` | Use Omarchy's theme-coloured icons, as its app menu does; apps without one keep their own (default false) |
| `tintIcons`, `tintRunning`, `monochrome` | Icon colorization (defaults false / true / false) |
| `tooltips` | Show the icon's name on hover (default true) |
| `glyphColor` | `"accent"` or the default text color |
| `fullWidth` | Span the whole edge |
| `edgeGap` | How far the dock floats off the screen edge, in px (default: the theme's gap) |

Item forms in `items[]`:

- `{ "desktop": "kitty" }` — launch a desktop entry
- `{ "exec": "cmd", "icon": "…", "label": "…" }` — run any command
- `{ "exec": "cmd", "glyph": "NICON" }` — a Nerd Font glyph instead of an icon
- `{ "showApps": true }` — the Menu icon: opens the app grid (see `appsMenu`)
- `{ "trash": true }` — open the trash in the file manager (its icon shows
  full or empty)
- `{ "spacer": true }` — divider rule
- `{ "when": "<cmd>" }` — show only while the command exits 0 (re-checked
  every few seconds). Keep it to one simple command such as
  `test -f /path` or `pgrep -x steam`: a condition containing shell
  metacharacters (`; & | $` and backticks, brackets, braces, parentheses,
  redirections, globs, `~ # % ^ \`) is treated as false

### Folders

A folder is an item with items of its own:
`{"folder": true, "label": "Media", "items": [{"desktop": "mpv"}, {"desktop": "spotify"}]}`.
On the dock, drag an icon onto another and hold for a moment until both light
up. A folder left with one app turns back into that app.

### Keyboard

Open **Settings → Keyboard**, click **Choose keys** and press the combination
you want. If something else already uses it, the dock says what and leaves it
alone. The dock registers the shortcut with Hyprland while it runs, so your
Hyprland config is never edited.

To bind it by hand instead, add a line to `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + ALT + D", "Dock", "omarchy-shell animated.dock focus")
```

Arrows (or H J K L) move, Enter opens, 1–9 go straight to an icon, M opens its
menu and Escape leaves.

### Profiles

A profile has its own items and look; every other setting is shared. Make one
in **Settings → Profiles**, then pick the monitors or workspaces it takes over
on. A workspace wins over a monitor, and choosing a profile by hand wins over
both. Changes made while a profile is showing go to that profile. The taskbar
sync always follows the main dock.

### Sharing a look

**Settings → Style → Copy code** puts the current look on the clipboard as one
line of text; **Paste code** saves and applies one. A code can only carry
appearance settings, and each value is checked before it is used.

### Performance

Measured in a separate test session: the shell with the dock enabled and
hidden, against the same shell without it, over 15 seconds.

| Idle | Without the dock | With the dock |
| --- | --- | --- |
| Memory (PSS) | 249.5 MB | 274.1 MB |
| Processor time | 0.01 s | 0.01 s |
| Wake-ups | 25 | 43 |

One run on one laptop, so expect your own numbers to differ. Battery use was
not measured directly.

### Settings window

Right-click the Menu icon and pick **Settings**. A window opens in the middle
of the screen, with the dock still in view so you can watch it change.
Categories are down the left (click, or use the Up and Down keys); Escape or a
click outside closes it.

Type to search every setting. Each page shows the essentials; **Show advanced
options** at the foot brings out the rest.

- **Style** — presets, glass with its tone and opacity, and your own saved
  styles
- **Background** — opacity, corner shape, border, glow and drop shadow
- **Icons** — size, fit to screen, Omarchy theme icons, magnification, and
  the opening, launch and attention animations
- **Position** — screen edge, full length, alignment, how far the dock floats
  off the edge, its thickness, and which monitors to show on (only with more
  than one)
- **Hiding** — auto-hide, intelli-hide, staying hidden over fullscreen apps,
  hide delay, and how the dock appears
- **Apps & windows** — window previews on hover and in the right-click menu,
  running apps and where they come from, and what the Menu icon opens
- **Indicators** — running marks, the focused app, notification badges and
  name labels
- **Keyboard** — setting up a shortcut, and every key
- **Profiles** — different apps and looks by monitor or workspace
- **Taskbar** — give the Omarchy bar the dock's look (glass, colours and
  opacity), corners and glow
- **About** — version, Ko-fi, the welcome tour, and reset to defaults (click twice; pinned items
  and taskbar sync choices are kept)

Every control writes through the configurator, so changes apply instantly,
and the sync toggles auto-install taskbar support the first time they are
used (see below).

A few finer settings are left out of the window: `pressure`, `revealDelay`,
`hotspotHeight`, `tileInset` / `tileOpacity` / `tileRadius`, `tintIcons` /
`tintRunning`, `glyphScale` and `glyphColor`. They are keys in the table above,
set with `omarchy-dock-config set <key> <json>`.

### Glass

Settings → **Style** gives the dock a macOS-style material:

- **Glass** — a thin, clear pane; what is behind it stays sharp
- **Frosted** — the classic macOS dock: a blurred backdrop under an even tint
- **Liquid** — blurred and almost untinted, with a thick edge that catches light

**Glass tone** switches between light and dark (the Menu icon, dividers and
indicators change ink to match), and the **Glass opacity** slider sets the
tint, from clear to solid (light glass always keeps a trace of white, so its
dark ink stays readable).

Frosted and Liquid ask the compositor to blur behind the dock, so they need no
Hyprland rule, only blur switched on (`decoration:blur`). Its strength is the
desktop-wide setting. If you installed `hypr/dock.lua`, its rule blurs clear
Glass too. The Liquid edge is shaded like a lens: Wayland doesn't let the dock
read the pixels behind it, so it can't bend them the way macOS does.

### Your own styles

Under the presets, **Save current…** names the dock's current look and adds
it to **Your styles**; click a name to switch to it (the one the dock matches
right now is highlighted), and **Delete…** forgets one. A style holds how the
dock looks — size, magnification, opacity, corners, border, glow, shadow,
tiles, tinting, indicators, badges, labels, spacing and the reveal style —
but not where it sits or how it behaves, so switching never moves the dock to
another edge or turns auto-hide on or off. A style that leaves a setting
alone puts it back to its default when applied, so switching is exact. With
taskbar sync on, the taskbar follows. Styles live in the dock's entry in
shell.json (`savedStyles`) and survive `reset`.

### App grid

The Menu icon at the start of the dock opens a grid of every installed app
(the same set Omarchy's launcher shows). Type to search; the arrow keys,
Tab and Page Up/Down move the selection, Enter launches it, and Escape clears
the search, then closes the grid. Click an app to launch it.

**Drag an app out of the grid onto the dock to pin it there.** The grid
steps aside while you drag, the dock opens a gap where the app will land,
and dropping it pins the app at that spot — or moves it there, if it is
already pinned. Let go anywhere else and nothing changes. A dot marks the
apps already in the dock. The grid matches Omarchy's own (size, theme-tinted
icons, scrolling), and a keybinding can open it too:

```
omarchy-shell animated.dock apps
```

Set `appsMenu` to `"omarchy"` (Settings → Apps & windows → Menu icon opens) to
have the Menu icon open the shell's app menu instead. New installs start
with the Menu icon and a divider ahead of the default apps.

### Right-click menu

An app's menu opens with its name and, with `previews` on, a live thumbnail of
each of its windows (up to six): click one to focus it, or use its corner
button (or a middle-click) to close it. Below come the app's own actions, **New
window**, **Keep in dock** (ticked while it is pinned) and **Close window**.
Pinned items end with three tiles: **Rename**, **Icon** and **Divider**, which
adds or removes a divider after the item. Rename and Icon ask with Omarchy's own
text prompt; an icon can be a theme icon name, a file path, a Nerd Font glyph,
or `default` for the app's own.

### Hover previews

Rest the pointer on an app that is open and its windows appear above the icon.
Move along the dock to switch apps, or into the preview to click a window or
close it. Turn it off with **Preview on hover** in Settings, or
`omarchy-dock-config set hoverPreviews false`.

### Notification badges

The shell's notification daemon keeps its cards in
`~/.local/state/omarchy/notifications/`; the dock watches those files (no
polling). A badge counts an app's notifications that are still on screen,
plus any that timed out without being read since the dock started.
Clicking the app's icon or focusing one of its windows clears it, and
notifications you dismissed or clicked never count. Matching is by the
notification's app name against the item's label, desktop entry name and
window class, so an app that names itself something else in its
notifications won't get a badge.

### Keyboard launching

`omarchy-shell animated.dock launch <slot>` clicks the dock's Nth icon
(1-based, counting dividers, in the order you see), and `toggle` / `show` /
`hide` drive the reveal. Omarchy already uses Super+1–9, Super+Shift+1–9 and
Super+Alt+1–9, so Super+Ctrl+Alt is free for the dock. In
`~/.config/hypr/bindings.lua`:

```lua
for slot = 1, 9 do
  o.bind("SUPER + CTRL + ALT + code:" .. tostring(slot + 9),
    "Dock slot " .. slot, "omarchy-shell animated.dock launch " .. slot)
end
o.bind("SUPER + CTRL + ALT + K", "Toggle dock", "omarchy-shell animated.dock toggle")
```

Desktop entries are looked up in every XDG data directory (`$XDG_DATA_HOME`,
`$XDG_DATA_DIRS`, and the Flatpak export dirs), so pinning a Flatpak or Snap
app pins its launcher too.

### Programmatic CLI

The pin badge, context menu, and drag-to-reorder all persist through
`omarchy-dock-config` subcommands — one validated writer for shell.json
(indices 0-based). Every write is atomic and takes a lock, and the previous
state is kept at `shell.json.bak` with a short rolling history beside it
(`shell.json.bak.<stamp>`, newest five), so a bad edit is always recoverable:

```
omarchy-dock-config pin <appId> [index]
omarchy-dock-config unpin <index>
omarchy-dock-config move <from> <to>
omarchy-dock-config set-item <index> <json>
omarchy-dock-config add <json> [index]
omarchy-dock-config rename <index> <label>   # "" clears the label
omarchy-dock-config set-icon <index> <icon>  # icon name, path, glyph, or "default"
omarchy-dock-config preset <name>        # minimal | classic | floating
omarchy-dock-config preset <glass> [tone] # glass | frosted | liquid, light | dark
omarchy-dock-config style-save <name>    # save the current look (same name replaces)
omarchy-dock-config style-apply <name>   # switch to a saved look
omarchy-dock-config style-delete <name>
omarchy-dock-config style-list
omarchy-dock-config reset                # settings to defaults; items and sync choices kept
omarchy-dock-config set <key> <json>     # dock-level; null unsets
omarchy-dock-config opacity <n>          # dock bg opacity (0.35 or 35); also mirrors taskbar when sync is on
omarchy-dock-config corner-shape <square|pill|rounded>  # dock shape; also mirrors taskbar when sync is on
omarchy-dock-config bar-opacity <n>      # taskbar opacity only: 0.35 or 35
omarchy-dock-config matchbar-opacity <true|false>
omarchy-dock-config bar-corner             # re-mirror dock corner shape to taskbar
omarchy-dock-config matchbar-corners <true|false>
omarchy-dock-config glow <true|false>    # dock border glow; also mirrors taskbar when sync is on
omarchy-dock-config glow-amount <n>      # dock glow strength (0.5 or 50); also mirrors taskbar when sync is on
omarchy-dock-config glow-focus <full|top|bottom>  # dock glow emphasis; also mirrors taskbar when sync is on
omarchy-dock-config matchbar-glow <true|false>
omarchy-dock-config ensure-bar           # idempotent taskbar support install
omarchy-dock-config seed-defaults        # seed the starter items; no-op if items exist
omarchy-dock-config default-items        # print the starter items; changes nothing
```

`set` only accepts keys the dock actually reads — a typo is an error, not a
dead key in shell.json.

### Sync taskbar styling — automatic setup

Turning on **"Sync look"**, **"Sync corners"** or
**"Sync glow"** makes the taskbar mirror the dock: opacity as opaque
as the dock's `backgroundOpacity`, corners shaped like the dock's
`cornerShape` / `cornerRadius`, and the dock's border glow (`glow` /
`glowAmount` / `glowFocus`). The dock writes those as `bar.backgroundOpacity`,
`bar.cornerShape` / `bar.cornerRadius`, and `bar.glow` / `bar.glowAmount` /
`bar.glowFocus` in `shell.json` — but only a taskbar that reads them reacts,
and stock `omarchy.bar` does not. So the first time a sync setting (or any of
the mirroring subcommands with sync on) runs, the configurator installs the
support itself:

1. If the active taskbar is the stock one, it clones it into
   `~/.config/omarchy/plugins/<user>.bar` and switches to it — the same
   `omarchy plugin clone` flow.
2. It **refreshes that clone from the current stock bar** whenever Omarchy has
   updated the bar since the clone was made. Only the bar implementation files
   (`Bar.qml` and `BarModel.js`) are refreshed; `widgets/`, `indicators/`, the
   manifest and any other local customisation are left alone. The new files are
   staged and patched beside the clone and then moved into place, so a failure
   cannot leave a half-written clone. The old files are backed up to
   `Bar.qml.pre-animated-dock-refresh.XXXXXX` (and the same for
   `BarModel.js`) while the swap happens; the `BarModel.js` backup is kept
   afterwards if it differs from the new copy. A marker file (`.animated-dock-source`) records the stock
   bar's hash so an up-to-date clone is left untouched, and a
   `.animated-dock-generated` hash means a hand-edited `Bar.qml` is never
   overwritten. This is what keeps the clone from freezing at the
   bar version that existed when you first enabled sync — a frozen clone loses
   new bar sections (for example `centerBegin` / `centerEnd`) and the widgets
   placed in them.
3. It adds a `backgroundOpacity` property, a `barCornerRadius`/`setBarCorners()`
   pair, and a `barGlow*`/`setBarGlow()` group to that *user-owned* copy's
   `Bar.qml`, verified against exact anchors, backed up to `Bar.qml.bak`, and
   brace-checked; it refuses to touch an unrecognized bar rather than corrupt
   it.
4. It restarts the shell once so your cloned taskbar loads the new code with
   the setting applied.

That first run needs the one restart; from then on the toggles, sliders, and
pickers are instant, unless the stock bar has changed — then the next sync
change refreshes the clone and restarts once. The dock also re-checks on load
(`refresh-bar`), but only when a sync toggle is on and only for a clone the dock
itself created — so if an Omarchy update replaced the bar while sync was on, the
clone is rebuilt from the current bar automatically (one restart) instead of the
frozen clone failing to load and taking the whole taskbar with it. With sync off,
or while any other custom bar is active, the on-load check does nothing: the
dock never edits a bar it did not create, and nothing in the built-in taskbar is
ever touched.

You can run `omarchy-dock-config ensure-bar` by hand any time to check or
re-run the install — it is idempotent and does nothing when support is
already present.

## Development

The shell watches `~/.config/omarchy/plugins`, but `inotifywait -r` does not
traverse symlinks — with the plugin directory linked into a checkout, apply
QML edits by hand with:

```bash
omarchy restart shell
```

(`omarchy-shell shell rescanPlugins` notices the change but keeps serving the
previously loaded QML from the engine's cache, so a restart is what actually
loads edited QML.)

Edits to `shell.json` need none of this — the shell hot-reloads that on save.

The configurator is the only writer of `shell.json`, so it is the part with
tests. They run against a throwaway `$HOME` with a synthetic config and assert
on the results: the right keys change, everything else is left alone, the file
stays valid JSON with its permissions intact, and a rejected input changes
nothing.

```bash
./tests/config-test.sh
```

CI additionally runs `shellcheck` and `shfmt -i 2 -ci` over the shell scripts,
validates the JSON, and checks that the manifest's entry point exists and that
every key the configurator accepts is one the dock actually reads.

## Layout

```
./          the shell plugin itself (manifest.json + Dock.qml at the root,
            so the repo installs directly via `omarchy plugin add`)
bin/        omarchy-dock-config, the programmatic configurator
tests/      config-test.sh — behaviour tests for the configurator
hypr/       dock.lua — blur and layer rules for Hyprland
config/     shell.dock.json — the dock entry's style defaults for shell.json
            (the starter items — Menu, Files, the default terminal and
            browser — are resolved per user by `omarchy-dock-config
            seed-defaults`, which the dock runs on its first load)
```

The heat is in `Dock.qml`: a 16 ms loop eases each cell's scale toward the
lens targets (a narrow quadratic or Gaussian zoom about `pointerMain`,
reported by each dock window's `HoverHandler`, mapped to row coordinates)
while keeping positions, the card and the border frozen.  `DockItem.qml`
places and dresses each cell.
`RunningModel.qml` derives the running section, `ContextMenu.qml` the
right-click menu, and `DockSettings.qml` the settings window, built from
`SettingsSection.qml` cards and `DockToggle.qml` rows; `AppGrid.qml` is the
Menu icon's app grid and its drag-to-pin.

## Uninstall

```bash
./uninstall.sh                 # keeps your dock settings in shell.json
./uninstall.sh --purge-config  # drops them too
```

It only removes symlinks that point back into this checkout, so anything you
installed another way is left alone.

## License

MIT
