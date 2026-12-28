import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Qt.labs.folderlistmodel
import Quickshell.Services.Mpris
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Animated Dock — a fisheye-magnifying auto-hidden dock for the Omarchy
// shell, functionally equivalent to dash2dock-lite.
//
// The signature behaviour is the *continuous* magnifier: every pointer move
// inside the dock re-flows the icons in a lens around the pointer (dash2dock
// calls this the "magnify" animator). Each icon's scale is a falloff from
// the pointer's position — quadratic by default, or a bell-curve Gaussian
// with `gaussianZoom`; the layout is anchored on the most
// magnified icon so the pointer never chases a target, and the icons lift
// out of the dock as they grow. The flow animates through Behaviour
// bindings rather than a manual loop, so a stationary pointer settles and a
// moving one chases smoothly.
//
// Also on the dash2dock feature list: all four edges with alignment, the
// edge-pressure reveal plus intelli-hide from overlapping windows ("dodge"),
// scroll-to-cycle windows, click-to-toggle-minimize, running indicators,
// pinned + running sections split by a divider, drag-to-reorder /
// drag-to-pin, icon tinting and mono, multi-monitor support, and an IPC
// surface for summoning.
//
// The window parks just past its screen edge and slides back in, exactly as
// the parent dock does: keeping the layer surface and its scene graph alive
// makes a reveal a margin change instead of a surface rebuild.
//
// Configuration is this plugin's own entry in ~/.config/omarchy/shell.json,
// which the shell re-reads on save, so edits apply live:
//
//   {
//     "id": "animated.dock",
//     "edge": "bottom", "align": "center", "iconSize": 44, "zoom": 0.48,
//     "magnify": true, "spacing": 4, "padding": 8,
//     "autohide": true, "dodge": true, "pressure": true,
//     "border": true, "borderOpacity": 1.0, "glow": false,
//     "glowAmount": 0.5, "glowFocus": "full",
//     "items": [ { "desktop": "kitty" }, { "desktop": "steam" } ]
//   }
//
// Item forms:
//   { "desktop": "chromium" }          launch a desktop entry
//   { "exec": "cmd", "icon": "...", "label": "..." }  run any command
//   { "exec": "cmd", "glyph": "NICON" } a Nerd Font glyph instead of an icon
//   { "showApps": true }               the shell app menu
//   { "trash": true }                  open the trash in the file manager
//   { "spacer": true }                 divider rule
//   { "when": "<cmd>" }                conditional presence
//
// Colors, radii, fonts and spacings come from the shell's Color/Style
// singletons, so the dock re-themes with `omarchy theme set` live.
Item {
  id: root

  // ============================================================ CONSTANTS
  // All magic numbers extracted here for maintainability and tuning.
  // Fisheye lens parameters
  readonly property real lensReachFactor: 1.9          // T = slot * lensReachFactor
  readonly property real gaussianSigmaDivisor: 3.0     // sigma = T / gaussianSigmaDivisor
  readonly property real gaussianClampThreshold: 0.01  // g > threshold to apply boost
  readonly property real easingFactor: 0.3              // per-frame easing toward targets
  readonly property real idleScaleEpsActive: 0.001    // sub-pixel threshold when lens active
  readonly property real idleMoveEpsActive: 0.001     // sub-pixel threshold when lens active
  readonly property real idleScaleEpsIdle: 0.012      // "close enough" when lens inactive
  readonly property real idleMoveEpsIdle: 0.5         // 0.5px when lens inactive
  // Reveal animation
  readonly property int revealSlideDuration: 190       // ms, slide in/out
  // Label flash
  readonly property int labelFlashDuration: 900        // ms, hovered label timeout
  // Hover magnify (when fisheye off)
  readonly property real hoverScale: 1.12               // 12% pop on hover
  // Drag
  readonly property real dragGapFactor: 1.0            // gap multiplier for dragged cell
  // Icon lift
  readonly property real zoomRaiseDefault: 0.5         // dash2dock ANIM_ICON_RAISE
  // Glyph normalization
  readonly property real glyphInkTargetDefault: 0.58  // fraction of slot for glyph ink
  readonly property real glyphFallbackScale: 0.66      // fallback glyph size fraction
  // Tile defaults
  readonly property real tileRadiusFactor: 0.23        // tileRadius = slot * factor
  readonly property real tileInsetDefault: 0.76        // artwork inset inside tile
  readonly property real tileOpacityDefault: 0.16      // tile background opacity
  // Pin badge
  readonly property real pinBadgeSizeFactor: 0.4      // pin badge = slot * factor
  readonly property real pinBadgeMarginFactor: 0.2    // negative margin = size * factor
  // Count badge
  readonly property real countBadgeHeightFactor: 0.32 // count badge height = slot * factor
  readonly property real countBadgeFontFactor: 0.68   // count badge font = height * factor
  // Glow
  readonly property int glowRoomBase: 10               // glow room in theme spaces
  readonly property var glowStrokeOpacities: [0.50, 0.32, 0.18, 0.10] // per-layer opacity
  // Hotspot
  readonly property int hotspotHeightDefault: 2        // theme spaces
  // Edge gap
  readonly property int edgeGapMin: 4                  // theme spaces minimum
  // Label band
  readonly property int labelBandVerticalBase: 220    // theme spaces for vertical label band
  // Window slack
  readonly property int labelSlackHorizontal: 240      // px for horizontal label overflow
  // Settle timer (DragSlider)
  readonly property int settleWatchdogMs: 5000         // max wait for config reload

  // Injected by the shell's panel loader.
  property var shell: null
  property var manifest: null
  // "v2.0.0", for the settings window's title bar.
  readonly property string version: manifest && manifest.version ? "v" + String(manifest.version) : ""

  readonly property string pluginId: manifest && manifest.id ? String(manifest.id) : "animated.dock"

  // The bundled configurator is the one writer for shell.json. Resolve the
  // binary next to this QML file (Omarchy 4.0.3 strips __sourceDir from the
  // manifest handed to third-party plugins).
  readonly property string configBin: manifest && manifest.__sourceDir
    ? Util.shellQuote(String(manifest.__sourceDir) + "/bin/omarchy-dock-config")
    : Util.shellQuote(String(Qt.resolvedUrl("bin/omarchy-dock-config")).replace(/^file:\/\//, ""))

  readonly property string homeDir: Quickshell.env("HOME")

  // Omarchy 4.0.3 hardened the plugin host: the injected `shell` facade no
  // longer exposes shellConfig, so this plugin's own entry in
  // ~/.config/omarchy/shell.json is not reachable through it. Watch the file
  // directly and read the entry from there instead. Once the shell restores
  // shellConfig, the primary path below wins again.
  property var fallbackConfig: ({})

  function parseFallbackConfig(raw) {
    try {
      var parsed = JSON.parse(String(raw || ""))
      var list = parsed && Array.isArray(parsed.plugins) ? parsed.plugins : []
      for (var i = 0; i < list.length; i++) {
        var entry = list[i]
        if (Util.isPlainObject(entry) && String(entry.id || "") === root.pluginId) {
          root.fallbackConfig = entry
          return
        }
      }
    } catch (e) {
      console.warn("animated.dock: shell.json read failed:", e)
    }
    root.fallbackConfig = ({})
  }

  // This plugin's entry in shell.json plugins[]. Reading shell.shellConfig
  // here is what makes the binding re-evaluate on every shell.json save; the
  // FileView fallback keeps it live under the 4.0.3 facade.
  readonly property var storedConfig: {
    var list = shell && shell.shellConfig && Array.isArray(shell.shellConfig.plugins)
      ? shell.shellConfig.plugins
      : []
    for (var i = 0; i < list.length; i++) {
      var entry = list[i]
      if (Util.isPlainObject(entry) && String(entry.id || "") === root.pluginId) return entry
    }
    return root.fallbackConfig
  }

  // `omarchy plugin add` clones the repo but never runs install.sh (the one
  // thing that resolved the per-user starter apps), so a brand-new shell.json
  // entry lands with no `items` array: no pinned apps, and no Omarchy Menu
  // icon — which is also the only right-click path to the Settings window.
  // Seed the starter set exactly once, in the background, as soon as the
  // entry is known to lack one. The write goes through the configurator (the
  // single writer for shell.json); the shell hot-reloads on save and the four
  // default apps appear live. Deliberately leaving an empty pinned section
  // (items: []) is respected — only a missing key is ever seeded.
  // ------------------------------------------------------------- profiles
  // A profile is another set of items and looks (every other setting is
  // shared). The one chosen by hand wins, then a workspace rule, then a
  // monitor rule; with none the dock is its plain self. The dock only ever
  // shows on one screen at a time, so following that screen gives each
  // monitor its own dock.
  readonly property var profiles: Util.isPlainObject(storedConfig.profiles) ? storedConfig.profiles : ({})
  readonly property var profileNames: Object.keys(profiles).sort()
  readonly property string activeProfile: {
    var names = profileNames
    if (names.length === 0) return ""
    var fixed = String(storedConfig.profile || "")
    if (names.indexOf(fixed) >= 0) return fixed
    var screen = root.targetScreen
    var mon = screen !== "" ? root.hyprMonitor(screen) : Hyprland.focusedMonitor
    var ws = mon && mon.activeWorkspace ? String(mon.activeWorkspace.name || mon.activeWorkspace.id) : ""
    function has(list, value) { return Array.isArray(list) && value !== "" && list.indexOf(value) >= 0 }
    var i
    for (i = 0; i < names.length; i++) if (has(profiles[names[i]].workspaces, ws)) return names[i]
    for (i = 0; i < names.length; i++)
      if (has(profiles[names[i]].monitors, mon ? String(mon.name || "") : "")) return names[i]
    return ""
  }
  // Every edit goes to the profile on show.
  readonly property string configCmd: activeProfile === "" ? configBin
    : configBin + " --profile " + Util.shellQuote(activeProfile)

  readonly property var profiledConfig: {
    var c = root.storedConfig
    var p = root.activeProfile !== "" ? root.profiles[root.activeProfile] : null
    if (!Util.isPlainObject(p)) return c
    var out = {}
    var k
    for (k in c) if (root.styleKeys.indexOf(k) < 0) out[k] = c[k]
    if (Util.isPlainObject(p.look))
      for (k in p.look) if (root.styleKeys.indexOf(k) >= 0) out[k] = p.look[k]
    out.items = Array.isArray(p.items) ? p.items : []
    return out
  }

  // --------------------------------------------------------- live settings
  // Values from a slider that is being dragged, laid over the saved config so
  // the dock follows the pointer. Nothing is written until the drag ends; a
  // value then stays here until the save shows up, so the dock never jumps
  // back to the old one in between.
  property var live: ({})
  property string liveHeld: ""   // the key under the pointer
  readonly property bool tuning: Object.keys(live).length > 0
  readonly property var config: {
    if (!root.tuning) return root.profiledConfig
    var out = {}
    var k
    for (k in root.profiledConfig) out[k] = root.profiledConfig[k]
    for (k in root.live) out[k] = root.live[k]
    return out
  }
  function setLive(key, value) {
    root.liveHeld = key
    var next = {}
    for (var k in root.live) next[k] = root.live[k]
    next[key] = value
    root.live = next
    liveExpiry.stop()
  }
  function commitLive() {
    root.liveHeld = ""
    liveExpiry.restart()
    root.settleLive()
  }
  function settleLive() {
    if (!root.tuning) return
    var next = {}
    for (var k in root.live)
      if (k === root.liveHeld || !(Math.abs(Number(root.profiledConfig[k]) - root.live[k]) < 0.0001))
        next[k] = root.live[k]
    if (Object.keys(next).length !== Object.keys(root.live).length) root.live = next
  }
  onProfiledConfigChanged: settleLive()
  // The save never landed (configurator missing, file read-only).
  Timer { id: liveExpiry; interval: 4000; onTriggered: root.live = ({}) }

  // ----------------------------------------------------------------- undo
  // What the dock looked like before the last sweeping change.
  property var undoState: null   // { label, command }
  function offerUndo(label) {
    var snap = {}
    for (var k in root.profiledConfig)
      if (["id", "items", "savedStyles", "profiles"].indexOf(k) < 0) snap[k] = root.profiledConfig[k]
    root.undoState = { label: label, command: root.configCmd + " restore " + Util.shellQuote(JSON.stringify(snap)) }
    undoTimer.restart()
  }
  function undo() {
    var u = root.undoState
    root.undoState = null
    if (u) Util.execDetached(u.command)
  }
  Timer { id: undoTimer; interval: 8000; onTriggered: root.undoState = null }
  function applyPreset(name) {
    root.offerUndo("Style changed")
    Util.execDetached(root.configCmd + " preset " + Util.shellQuote(name))
  }
  function resetSettings() {
    root.offerUndo("Settings reset")
    Util.execDetached(root.configCmd + " reset")
  }

  property bool seedStarted: false

  function maybeSeedDefaults() {
    if (root.seedStarted) return
    var c = root.storedConfig
    if (!Util.isPlainObject(c) || String(c.id || "") !== root.pluginId) return
    if (Array.isArray(c.items)) return
    root.seedStarted = true
    Util.execDetached(configBin + " seed-defaults")
  }

  // Keep the taskbar clone from freezing at a pre-update bar. The dock's sync
  // support lives in a clone of omarchy.bar; when Omarchy updates the bar (e.g.
  // a Quickshell release drops a type the old Bar.qml referenced) the clone
  // keeps loading its stale copy and the whole bar fails to load. `refresh-bar`
  // rebuilds the clone from the current bar and restarts the shell once if it
  // changed anything.
  //
  // Strictly opt-in: this runs only when the user has turned on at least one
  // "Sync taskbar ..." toggle. With sync off there is no dock-managed clone to
  // keep current, so the dock must never touch whatever bar happens to be
  // active. The configurator re-checks the same condition (and verifies clone
  // ownership) before it writes anything. Idempotent: a current clone is a
  // silent no-op.
  property bool barRefreshStarted: false

  function syncEnabled() {
    var c = root.storedConfig
    return c && (c.matchBarOpacity === true ||
                 c.matchBarCorners === true ||
                 c.matchBarGlow === true)
  }

  function maybeRefreshBar() {
    if (root.barRefreshStarted) return
    var c = root.storedConfig
    if (!Util.isPlainObject(c) || String(c.id || "") !== root.pluginId) return
    if (!root.syncEnabled()) return
    root.barRefreshStarted = true
    Util.execDetached(configBin + " refresh-bar")
  }

  // Fires once the entry shows up, whether via shell.shellConfig or the
  // FileView fallback; the seedStarted / barRefreshStarted guards keep each to
  // one attempt.
  onStoredConfigChanged: {
    root.maybeSeedDefaults()
    root.maybeRefreshBar()
  }

  FileView {
    id: dockConfigFile
    path: root.homeDir + "/.config/omarchy/shell.json"
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: root.parseFallbackConfig(text())
    onLoadFailed: function(error) {
      console.warn("animated.dock: could not watch shell.json: " + error)
    }
    onFileChanged: reload()
  }

  function num(key, fallback) {
    var n = Number(root.config[key])
    return isFinite(n) && n > 0 ? n : fallback
  }

  function flag(key, fallback) {
    var v = root.config[key]
    return typeof v === "boolean" ? v : fallback
  }

  // Like num(), but zero is a legitimate value — icons packed edge to edge
  // is a real choice, so spacing and padding accept it.
  function num0(key, fallback) {
    var n = Number(root.config[key])
    return isFinite(n) && n >= 0 ? n : fallback
  }

  // A 0–1 fraction, but anything above 1 is read as a percentage. "90" is a
  // far more natural thing to type than "0.9".
  function fraction(key, fallback) {
    var n = Number(root.config[key])
    if (!isFinite(n) || n < 0) return fallback
    if (n > 1) n = n / 100
    return Math.min(1, n)
  }

  // ----------------------------------------------------------- edge terms
  //
  // `edge` is the screen edge the dock lives on; `align` places it along
  // that edge. Everything below is written in terms of a *main* axis (along
  // the edge: the flow of icons) and a *cross* axis (out from the edge:
  // card thickness, label band, reveal slide), so a vertical dock is the
  // same layout rotated.
  readonly property string edge: {
    var e = String(config.edge || "").toLowerCase()
    return (e === "top" || e === "left" || e === "right") ? e : "bottom"
  }
  readonly property string align: {
    var a = String(config.align || "").toLowerCase()
    if (a === "left" || a === "top") return "start"
    if (a === "right" || a === "bottom") return "end"
    return (a === "start" || a === "end") ? a : "center"
  }
  readonly property bool vertical: edge === "left" || edge === "right"
  // On left/top the screen edge is at the window's origin, so the edge-gap
  // strip comes *before* the card in window coordinates.
  readonly property bool edgeFirst: edge === "left" || edge === "top"

  // The same array object for as long as the items read the same: every save
  // hands over a fresh copy of the config, and a new array would rebuild every
  // icon on the dock each time a setting changed.
  property var itemsMemo: ({ key: "[]", list: [] })
  readonly property var items: {
    var list = Array.isArray(config.items) ? config.items : []
    var key = JSON.stringify(list)
    var memo = root.itemsMemo
    if (memo.key !== key) { memo.key = key; memo.list = list }
    return memo.list
  }

  readonly property bool autohide: flag("autohide", true)
  readonly property bool dodge: flag("dodge", true)
  // Edge-pressure reveal: with `pressure` on, the reveal delay collapses to
  // zero so merely brushing the edge snaps the dock out — dash2dock's
  // "pressure sense". Off, the reveal waits the configured revealDelay.
  readonly property bool pressure: flag("pressure", true)

  readonly property bool showRunning: flag("showRunning", true)
  readonly property string runningIndicator: indicatorStyle

  // "dots" draws one dot per window, up to three.
  readonly property string indicatorStyle:
    (config.runningIndicator === "line" || config.runningIndicator === "none" || config.runningIndicator === "dots")
      ? String(config.runningIndicator) : "dot"
  // Indicator ink: the theme accent (default) or the text colour.
  readonly property color indicatorColor: String(config.indicatorColor || "") === "text"
    ? cardInk : Commons.Color.accent
  // Which side of the icon it sits on: "edge" (default, toward the screen
  // edge) or "inner" (toward the desktop).
  readonly property bool indicatorInner: String(config.indicatorPosition || "") === "inner"
  // How the focused app stands out from the merely running ones:
  // "subtle" (default) only brightens its indicator, "indicator" also
  // stretches it, "tile" lays a faint tile behind its icon, "both" does both.
  readonly property string focusHighlight: {
    var v = String(config.focusHighlight || "")
    return (v === "indicator" || v === "tile" || v === "both") ? v : "subtle"
  }
  // Notification badge: "count" (default) or a plain "dot"; in the theme's
  // "urgent" colour (default) or its "accent".
  readonly property bool badgeDot: String(config.badgeStyle || "") === "dot"
  readonly property color badgeColor: String(config.badgeColor || "") === "accent"
    ? Commons.Color.accent : Commons.Color.urgent
  // Running-section icons grow in when an app opens and shrink away when it
  // closes, instead of popping (`animateIcons`, default on; never with
  // reduced motion).
  readonly property bool animateIcons: flag("animateIcons", true) && !Style.reduceMotion

  // Omarchy's own theme-coloured icon files, as its app menu shows them.
  readonly property bool themedIcons: flag("themedIcons", false)
  readonly property bool tintIcons: flag("tintIcons", false)
  readonly property bool tintRunning: flag("tintRunning", true)
  readonly property bool monochrome: flag("monochrome", false)

  readonly property bool labels: flag("labels", true)
  readonly property bool magnify: flag("magnify", true)
  readonly property bool showWhenEmpty: flag("showWhenEmpty", false)
  readonly property bool hotspotFullWidth: flag("hotspotFullWidth", false)
  readonly property int hotspotHeight: Math.max(1, Style.space(num("hotspotHeight", hotspotHeightDefault)))
  readonly property int revealDelay: pressure ? 0 : Math.round(num("revealDelay", 90))
  readonly property int hideDelay: Math.round(num("hideDelay", 300))

  // Fisheye tunables.
  readonly property real zoom: fraction("zoom", 0.48)
  // Bell-curve lens: swap the quadratic fishbowl falloff for a Gaussian
  // one (scale = 1 + zoom·e^(−d²/2σ²)).
  readonly property bool gaussianZoom: flag("gaussianZoom", true)
  // How much of its growth an icon "lifts" out of the bar (dash2dock
  // ANIM_ICON_RAISE is 0.5).
  readonly property real zoomRaise: fraction("zoomRaise", zoomRaiseDefault)
  // Animation length of the reflow, ms.
// ---- One motion for everything that moves: magnifying, sliding in, making
  // room for a drag, icons arriving. Calm glides, Normal settles with a hint
  // of spring, Lively bounces.
  readonly property string motion: {
    var v = String(config.motion || "")
    return (v === "calm" || v === "lively") ? v : "normal"
  }
  readonly property real motionPace: motion === "calm" ? 1.6 : motion === "lively" ? 1.5 : 1.1
  readonly property real motionBounce: Style.reduceMotion || motion === "calm" ? 0 : motion === "lively" ? 1.9 : 0.6
  readonly property real springRate: motion === "calm" ? 20 : 34         // rad/s
  readonly property real springDamping: motion === "calm" ? 1 : motion === "lively" ? 0.55 : 0.85

    readonly property int animMs: Style.duration(Math.round(num0("animation", 110) * motionPace))
  // Short fades and glides (opacity, colour, hover pop). Like animMs they
  // drop to 0 when Omarchy's animations are off (Appearance > Animations, or
  // a software-rendered session): Style.duration() follows Hyprland's own
  // animations:enabled, so the dock moves exactly when the desktop does.
  readonly property int fadeMs: Style.duration(140)
  readonly property int slideMs: Style.duration(Math.round(revealSlideDuration * motionPace))
  // How the dock appears and goes: "slide" (default) slides it in from the
  // edge with a quick fade, "fade" fades it in place, "slideFade" slides
  // and fades together over the whole slide.
  readonly property string revealStyle: {
    var v = String(config.revealStyle || "")
    return (v === "fade" || v === "slideFade") ? v : "slide"
  }
  readonly property int revealFadeMs: revealStyle === "slide" ? fadeMs
    : Style.duration(revealStyle === "fade" ? 220 : revealSlideDuration)

  // The slider's 0–1 override is applied on top of the theme's border color
  // (RGB preserved, alpha forced), so the label matches what renders.
  readonly property real borderOpacity: fraction("borderOpacity", 1.0)
  readonly property var dockBorder: flag("border", true)
    ? (root.borderOpacity < 1
      ? withBorderOpacity(Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2))), root.borderOpacity)
      : Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2))))
    : Border.none()
  readonly property var tipBorder: Border.surfaceSpec("tooltip", "border", Commons.Color.tooltip.border, Math.max(1, Style.space(1)))

  // Border glow. A halo drawn behind the card from the border's own ring, in
  // the theme's opaque popup border colour (so it survives `borderOpacity`
  // and even stands alone when the hairline is off). `glowFocus` picks how
  // the halo is weighted: "full" shows it evenly all round, "bottom" pushes
  // the extra bloom onto the side of the border that faces the screen edge —
  // an underglow look for a dock, strongest at the docked edge, normal up
  // top — and "top" shifts it the other way. Off by default.
  // How far the magnifier reaches along the row, as a multiple of the
  // built-in reach: 0.5 grows only the icon under the pointer and its
  // nearest neighbours, 2 swells a wide stretch. The icons grow in place,
  // so a wider lens never needs more room at the card's ends.
  readonly property real zoomSpread: Math.max(0.5, Math.min(2.0, num("zoomSpread", 1.0)))

  // Drop shadow: a soft dark bloom round the card, cut out under the card
  // itself so a translucent dock doesn't turn muddy. Separates the dock
  // from a light theme or a busy wallpaper, where a glow can't. It shares
  // the glow's room in the window. Off by default.
  readonly property bool shadowEnabled: flag("shadow", false)

  // Glass material for the card (GlassSurface): "clear", "frosted" or
  // "liquid", light or dark; anything else is the plain theme-coloured card.
  // `backgroundOpacity` is the tint's strength either way, so the slider,
  // saved styles and taskbar sync need no second opacity.
  readonly property string glass: {
    var v = String(config.glass || "")
    return (v === "clear" || v === "frosted" || v === "liquid") ? v : ""
  }
  readonly property bool glassLight: String(config.glassTone || "") === "light"
  // Ink for what is drawn straight on the card. Glass has its own light or
  // dark tone, so the theme's text colour may not be readable on it.
  readonly property color cardInk: glass === "" ? Commons.Color.popups.text
    : glassLight ? "#1d1d1f" : "#f5f5f7"

  readonly property real shadowStrength: fraction("shadowStrength", 0.5)

  readonly property bool glowEnabled: flag("glow", false)
  readonly property real glowStrength: fraction("glowAmount", 0.5)
  // "bottom" pushes the halo toward the docked edge (the underglow look),
  // "top" toward the opposite side; anything else keeps it evenly all round.
  readonly property real glowShift: String(config.glowFocus || "") === "bottom" ? 1
    : String(config.glowFocus || "") === "top" ? -1 : 0
  readonly property color glowColor: Border.color(
    Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2))))
  // How far past the card the halo may bloom; the window reserves this much
  // room so the glow is never clipped by the surface edge.
  readonly property int glowRoom: (glowEnabled || shadowEnabled) ? Math.max(1, Style.space(glowRoomBase)) : 0
  // Extra room along the edge: both flanks for a centred card, one (the
  // non-corner side) for start/end. A full-width card ends at the screen
  // corners, so any extra would be off-screen — none.
  readonly property int glowMainExtra: (glowRoom === 0 || fullWidth) ? 0
    : (align === "center" ? glowRoom * 2 : glowRoom)
  // Inward room on the cross axis (the side that faces the desktop). The
  // docked-edge side already has the edge strip to glow across.
  readonly property int glowCrossExtra: glowRoom
  readonly property real glowShiftX: vertical ? (edge === "right" ? glowShift : -glowShift) : 0
  readonly property real glowShiftY: vertical ? 0 : (edge === "bottom" ? glowShift : -glowShift)

  // Re-index the spec's colours with a forced alpha on the flat fill; a
  // gradient keeps its stops, each tinted to the same opacity. Rectangle.border
  // in Qt6 renders sub-opaque border colours correctly, so the spec is left on
  // the cheap native path.
  function withBorderOpacity(spec, opacity) {
    var color = Util.alpha(Border.color(spec), opacity)
    if (spec.gradient && spec.gradient.enabled) {
      var stops = []
      for (var i = 0; i < spec.gradient.colors.length; i++)
        stops.push(Util.alpha(spec.gradient.colors[i], opacity))
      return { color: color, widths: spec.widths, gradient: { colors: stops, angle: spec.gradient.angle, enabled: true } }
    }
    return { color: color, widths: spec.widths, gradient: spec.gradient }
  }

  RunningModel {
    id: running
    dock: root
    pinnedItems: root.items
  }

  ContextMenu {
    id: contextMenu
    dock: root
  }

  DockSettings {
    id: settingsWindow
    dock: root
  }

  AppGrid {
    id: appGrid
    dock: root
  }

  HoverPreview {
    id: hoverPreview
    dock: root
  }

  Welcome {
    id: welcome
    dock: root
  }
  // A dock that was just installed says hello, once.
  readonly property bool wantsWelcome: storedConfig.welcomed === false && Array.isArray(storedConfig.items)
  Timer {
    interval: 900
    running: root.wantsWelcome && !welcome.open && !root.welcomeSeen
    onTriggered: root.openWelcome()
  }
  property bool welcomeSeen: false
  function openWelcome() {
    root.welcomeSeen = true
    hoverPreview.close()
    contextMenu.close()
    welcome.start(root.targetScreen || (Hyprland.focusedMonitor ? String(Hyprland.focusedMonitor.name || "") : ""))
  }

  FolderPopup {
    id: folderPopup
    dock: root
  }

  readonly property bool menuOpen: contextMenu.open
  readonly property bool settingsOpen: settingsWindow.open
  readonly property int menuIndex: menuOpen && contextMenu.anchorCell ? contextMenu.anchorCell.index : -1
  // Anything that holds the dock revealed while it's up.
  readonly property bool popupOpen: menuOpen || settingsOpen || appGrid.open || hoverPreview.open || folderPopup.open || welcome.open || keyNav

  // -------------------------------------------------------------- keyboard
  // `omarchy-shell animated.dock focus`, bound to a shortcut, hands the
  // keyboard to the dock: arrows move, Enter opens, 1-9 go straight to an
  // icon, M opens its menu, Escape gives the keyboard back.
  readonly property alias shortcut: dockShortcut
  DockShortcut {
    id: dockShortcut
    saved: Util.isPlainObject(root.config.shortcut) ? root.config.shortcut : null
  }
  property bool keyNav: false
  property int keyIndex: -1   // display index
  readonly property var keyStops: {
    var out = []
    for (var i = 0; i < displayItems.length; i++) {
      var it = displayItems[i]
      if (Util.isPlainObject(it) && !it.spacer && !it.__divider) out.push(i)
    }
    return out
  }
  function beginKeys() {
    if (root.keyNav) { root.endKeys(); return }
    if (root.keyStops.length === 0) return
    hoverPreview.close()
    contextMenu.close()
    settingsWindow.close()
    appGrid.close()
    root.open()
    root.keyNav = true
    root.keyTo(root.keyStops[0])
  }
  function endKeys() {
    if (!root.keyNav) return
    root.keyNav = false
    root.keyIndex = -1
    root.hoveredLabel = ""
    keyIdle.stop()
    folderPopup.close()
    root.popupReleased()
  }
  function keyTo(index) {
    root.keyIndex = index
    root.pointerMain = root.baseCenters[index] || 0
    root.wakeFish()
    var cell = root.shownCell(index)
    if (cell) {
      root.hoveredLabel = cell.label
      var c = cell.mapToItem(null, cell.width / 2, cell.height / 2)
      root.hoveredCenter = vertical ? c.y : c.x
    }
  }
  // cellAt() on the screen the dock is up on.
  function shownCell(index) {
    for (var i = 0; i < cells.length; i++) {
      var w = cells[i].QsWindow ? cells[i].QsWindow.window : null
      if (cells[i].index === index && w && (root.targetScreen === "" || String(w.screenName || "") === root.targetScreen))
        return cells[i]
    }
    return root.cellAt(index)
  }
  function keyRun(index) {
    var item = displayItems[index]
    if (!item) return
    if (root.isFolder(item)) { root.keyTo(index); root.openFolder(item); return }
    root.endKeys()
    root.activate(item, item.__running === true ? item.__entry || null : root.desktopEntry(item))
  }
  function keyPressed(event) {
    keyIdle.restart()
    event.accepted = true
    var k = event.key
    if (folderPopup.open) { folderPopup.keyPressed(event); return }
    var at = keyStops.indexOf(keyIndex)
    var last = keyStops.length - 1
    if (k === Qt.Key_Escape) root.endKeys()
    else if (k === Qt.Key_Right || k === Qt.Key_Down || k === Qt.Key_Tab || k === Qt.Key_L || k === Qt.Key_J)
      root.keyTo(keyStops[at >= last ? 0 : at + 1])
    else if (k === Qt.Key_Left || k === Qt.Key_Up || k === Qt.Key_Backtab || k === Qt.Key_H || k === Qt.Key_K)
      root.keyTo(keyStops[at <= 0 ? last : at - 1])
    else if (k === Qt.Key_Home) root.keyTo(keyStops[0])
    else if (k === Qt.Key_End) root.keyTo(keyStops[last])
    else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) root.keyRun(keyIndex)
    else if (k >= Qt.Key_1 && k <= Qt.Key_9) { if (k - Qt.Key_1 <= last) root.keyRun(keyStops[k - Qt.Key_1]) }
    else if (k === Qt.Key_M || k === Qt.Key_Menu) {
      var cell = root.shownCell(keyIndex)
      root.endKeys()
      if (cell) root.openMenu(cell)
    }
  }
  // Walked away from: give the keyboard back.
  Timer { id: keyIdle; interval: 12000; onTriggered: root.endKeys() }

  function openMenu(cell) {
    if (!cell || cell.isRule) return
    hoverPreview.close()
    if (menuOpen && cell.index === menuIndex) {
      contextMenu.close()
      return
    }
    folderPopup.close()
    contextMenu.openFor(cell)
  }

  function closeMenu() { contextMenu.close() }

  // After a click-and-hold opens the menu, continued motion across the
  // card's inward face is a menu gesture, not a drag — the cell disables its
  // DragHandler for the rest of the press.
  function menuSweep(cell, window, wx, wy) {
    var across = vertical ? wx : wy
    return edgeFirst ? across > cardInnerFace : across < cardInnerFace
  }

  // Icon hover while a popup is up: moving onto another icon dismisses the
  // menu, so the pointer never has to leave the dock to get out of a menu it
  // opened by mistake.
  function onIconHovered(cell) {
    if (dragging || !cell || cell.isRule) return
    if (menuOpen) {
      if (cell.index !== menuIndex) closeMenu()
    }
    if (hoverPreviews && !menuOpen && !settingsOpen && !appGrid.open && !folderPopup.open) hoverPreview.enter(cell)
  }

  function onIconLeft(cell) { hoverPreview.leave(cell) }

  // A popup holds the dock open the same way IPC show() does.
  function holdForPopup() {
    held = true
    hideTimer.stop()
  }

  function releasePopup() {
    if (popupOpen) return
    held = false
    if (!wantOpen) hideTimer.restart()
  }

  // ContextMenu.close() calls this after dropping `open`, so the popup hold
  // releases on the same tick the menu goes away. DockSettings.close() does
  // the same.
  function menuReleased() { releasePopup() }
  function popupReleased() { releasePopup() }

  // A settings UI writes through the bundled configurator, which stages a
  // mutation of shell.json and applies it atomically; the shell hot-reloads
  // on save, so the change lands live. Values must be valid JSON literals.
  function applySetting(key, jsonValue) {
    Util.execDetached(configCmd + " set " + Util.shellQuote(key) + " " + Util.shellQuote(String(jsonValue)))
  }

  // Same references in the same order.
  function sameWindows(a, b) {
    if (a.length !== b.length) return false
    for (var i = 0; i < a.length; i++) if (a[i] !== b[i]) return false
    return true
  }

  property var cells: []
  function registerCell(cell) { cells.push(cell) }
  function unregisterCell(cell) {
    var i = cells.indexOf(cell)
    if (i >= 0) cells.splice(i, 1)
    hoverPreview.forget(cell)
    folderPopup.forget(cell)
  }
  function cellAt(index) {
    for (var i = 0; i < cells.length; i++)
      if (cells[i].index === index) return cells[i]
    return null
  }

  // --------------------------------------------------------------- pinning

  // The cell showing `item` on the screen the dock is up on.
  function cellFor(item) {
    var any = null
    // By content: what a cell holds is Qt's copy of the item (its keys in
    // another order), and callers have one or the other.
    var want = JSON.stringify(item)
    for (var i = 0; i < cells.length; i++) {
      if (JSON.stringify(displayItems[cells[i].index]) !== want
          && JSON.stringify(cells[i].modelData) !== want) continue
      any = cells[i]
      var w = cells[i].QsWindow ? cells[i].QsWindow.window : null
      if (w && (root.targetScreen === "" || String(w.screenName || "") === root.targetScreen)) return cells[i]
    }
    return any
  }

  function requestPin(item) {
    if (!item || item.__running !== true) return
    var idx = items.length
    Util.execDetached(configCmd + " pin " + Util.shellQuote(String(item.appId)) + " " + idx)
  }

  function requestUnpin(item) {
    var idx = items.indexOf(item)
    if (idx < 0) return
    Util.execDetached(configCmd + " unpin " + idx)
  }

  // --------------------------------------------------------- saved styles
  //
  // The user's own named looks (configurator style-save / style-apply). The
  // key list mirrors the configurator's STYLE_KEYS.
  readonly property var styleKeys: ["animation", "backgroundOpacity", "badgeColor", "badgeStyle",
    "border", "borderOpacity", "cornerRadius", "cornerShape", "edgeGap", "focusHighlight",
    "gaussianZoom", "glass", "glassTone", "glow", "glowAmount", "glowFocus", "glyphColor", "glyphScale", "iconOpacity",
    "iconSize", "indicatorColor", "indicatorPosition", "labelSize", "labelStyle", "labels",
    "magnify", "monochrome", "motion", "padding", "revealStyle", "runningIndicator", "shadow",
    "shadowStrength", "spacing", "themedIcons", "tileInset", "tileOpacity", "tileRadius", "tiles", "tintIcons",
    "tintRunning", "tooltips", "zoom", "zoomRaise", "zoomSpread"]
  readonly property var savedStyles: Util.isPlainObject(config.savedStyles) ? config.savedStyles : ({})
  readonly property var savedStyleNames: Object.keys(savedStyles).sort(function(a, b) {
    return a.toLowerCase() < b.toLowerCase() ? -1 : a.toLowerCase() > b.toLowerCase() ? 1 : 0
  })
  // The saved style the dock looks like right now, if any.
  readonly property string activeStyle: {
    var names = savedStyleNames
    for (var i = 0; i < names.length; i++) {
      var st = savedStyles[names[i]]
      if (!Util.isPlainObject(st)) continue
      var same = true
      for (var k = 0; k < styleKeys.length && same; k++)
        same = JSON.stringify(config[styleKeys[k]]) === JSON.stringify(st[styleKeys[k]])
      if (same) return names[i]
    }
    return ""
  }

  function newProfilePrompt() {
    Util.execDetached('v=$(omarchy-menu-input "Name this profile" --width 440) || exit 0\n'
      + '[ -n "$v" ] || exit 0\n'
      + root.configCmd + ' profile-save "$v" || omarchy-notification-send -g 󰍹 "Profile names: letters, digits, spaces, . _ -"')
  }
  function deleteProfile(name) {
    Util.execDetached(root.configBin + " profile-delete " + Util.shellQuote(name))
  }
  function ruleHas(list, value) { return !!list && Array.prototype.slice.call(list).indexOf(value) >= 0 }
  // Giving a profile a place also lets places decide again.
  function toggleRule(name, kind, list, value) {
    var next = Array.prototype.slice.call(list || [])
    var at = next.indexOf(value)
    if (at >= 0) next.splice(at, 1)
    else next.push(value)
    Util.execDetached(root.configBin + " profile-rule " + Util.shellQuote(name) + " " + kind + " " + Util.shellQuote(JSON.stringify(next))
      + (at < 0 && storedConfig.profile !== undefined ? " && " + root.configBin + " set profile null" : ""))
  }
  function saveStylePrompt() {
    Util.execDetached('v=$(omarchy-menu-input "Name this style (a used name is replaced)" --width 440) || exit 0\n'
      + '[ -n "$v" ] || exit 0\n'
      + root.configCmd + ' style-save "$v" || omarchy-notification-send -g 󰏘 "Style names: letters, digits, spaces, . _ -"')
  }

  function applyStyle(name) {
    root.offerUndo("Style changed")
    Util.execDetached(root.configCmd + " style-apply " + Util.shellQuote(name))
  }

  // Undo here means saving it again: the look itself is not in use.
  function deleteStyle(name) {
    var st = savedStyles[name]
    Util.execDetached(root.configCmd + " style-delete " + Util.shellQuote(name))
    if (!Util.isPlainObject(st)) return
    root.undoState = { label: "Style deleted", command: root.configBin + " style-put " + Util.shellQuote(name)
      + " " + Util.shellQuote(JSON.stringify(st)) }
    undoTimer.restart()
  }
  function copyStyleCode() {
    var name = root.activeStyle
    Util.execDetached(root.configCmd + " style-export " + Util.shellQuote(name) + " | tr -d '\\n' | wl-copy")
  }
  function pasteStyleCode() {
    root.offerUndo("Style changed")
    Util.execDetached('out=$(' + root.configCmd + ' style-import "$(wl-paste -n -t text 2>/dev/null | head -c 5000)" 2>&1 >/dev/null)'
      + ' || omarchy-notification-send -g 󰏘 "No style code to paste" "${out#error: }"')
  }

  // ---- The presets as looks, for the picker. The configurator applies them;
  // these are the keys `preset` writes there, and tests/config-test.sh checks
  // the two against each other.
  readonly property var presetLooks: [
    { key: "minimal", label: "Minimal", look: { border: false, shadow: false, tiles: false, runningIndicator: "line", indicatorColor: "text", focusHighlight: "indicator", labelStyle: "plain", badgeStyle: "dot", backgroundOpacity: 0.35, cornerShape: "rounded" } },
    { key: "classic", label: "Classic", look: { border: true, borderOpacity: 1, shadow: true, shadowStrength: 0.5, tiles: true, runningIndicator: "dot", indicatorColor: "accent", focusHighlight: "tile", labelStyle: "pill", badgeStyle: "count", backgroundOpacity: 0.9, cornerShape: "rounded" } },
    { key: "floating", label: "Float", look: { border: true, borderOpacity: 0.55, shadow: true, shadowStrength: 0.6, tiles: false, edgeGap: 12, runningIndicator: "dots", indicatorColor: "accent", focusHighlight: "indicator", labelStyle: "pill", badgeStyle: "count", backgroundOpacity: 0.75, cornerShape: "pill" } },
    { key: "glass", label: "Glass", look: { glass: "clear", border: false, shadow: true, shadowStrength: 0.35, tiles: false, cornerRadius: 22, runningIndicator: "dot", indicatorColor: "text", focusHighlight: "subtle", labelStyle: "pill", badgeStyle: "count", backgroundOpacity: 0.2, cornerShape: "rounded" } },
    { key: "frosted", label: "Frosted", look: { glass: "frosted", border: false, shadow: true, shadowStrength: 0.35, tiles: false, cornerRadius: 22, runningIndicator: "dot", indicatorColor: "text", focusHighlight: "subtle", labelStyle: "pill", badgeStyle: "count", backgroundOpacity: 0.5, cornerShape: "rounded" } },
    { key: "liquid", label: "Liquid", look: { glass: "liquid", border: false, shadow: true, shadowStrength: 0.35, tiles: false, cornerRadius: 22, runningIndicator: "dot", indicatorColor: "text", focusHighlight: "subtle", labelStyle: "pill", badgeStyle: "count", backgroundOpacity: 0.12, cornerShape: "rounded" } }
  ]
  // The preset in use: glass by its material, the rest by every key matching.
  readonly property string activePreset: {
    if (root.activeStyle !== "") return ""
    if (root.glass !== "") return root.glass === "clear" ? "glass" : root.glass
    for (var i = 0; i < presetLooks.length; i++) {
      var look = presetLooks[i].look
      var same = look.glass === undefined
      for (var k in look) if (same) same = JSON.stringify(root.config[k]) === JSON.stringify(look[k])
      if (same) return presetLooks[i].key
    }
    return ""
  }

  // ---------------------------------------------------------- pin editing
  //
  // Rename… / Change icon… ask with Omarchy's own text prompt
  // (omarchy-menu-input) and write through the configurator. The typed text
  // only ever reaches the configurator as a positional argument ("$v"),
  // never as shell code. A cancelled or empty prompt changes nothing.
  function promptThenRun(prompt, subcommand, idx) {
    var script = 'v=$(omarchy-menu-input ' + Util.shellQuote(prompt) + ' --width 420) || exit 0\n'
      + '[ -n "$v" ] || exit 0\n'
      + root.configCmd + ' ' + subcommand + ' ' + idx + ' "$v"'
    Util.execDetached(script)
  }

  function renameItem(item) {
    var idx = items.indexOf(item)
    if (idx >= 0) promptThenRun("Rename (empty = keep)", "rename", idx)
  }

  function changeIcon(item) {
    var idx = items.indexOf(item)
    if (idx >= 0) promptThenRun("Icon name, file path or glyph (\"default\" resets)", "set-icon", idx)
  }

  function nextIsSpacer(item) {
    var idx = items.indexOf(item)
    var next = idx >= 0 ? items[idx + 1] : null
    return Util.isPlainObject(next) && next.spacer === true
  }

  function addDividerAfter(item) {
    var idx = items.indexOf(item)
    if (idx >= 0) Util.execDetached(configCmd + " add '{\"spacer\":true}' " + (idx + 1))
  }

  function removeDividerAfter(item) {
    var idx = items.indexOf(item)
    if (idx >= 0 && nextIsSpacer(item)) Util.execDetached(configCmd + " unpin " + (idx + 1))
  }

  // The Apps (showApps) icon's Settings row: open the dock's own settings
  // window, on the monitor of the icon that summoned it.
  function openSettings(cell) {
    if (!cell) return
    if (settingsOpen && settingsWindow.anchorCell === cell) {
      settingsWindow.close()
      return
    }
    settingsWindow.openFor(cell)
  }

  function windowsFor(item) { return running.windowsFor(item) }

  // ------------------------------------------------- icon in/out animation
  //
  // A running-section app that closes stays in the row a moment as a
  // "leaving" ghost (__leaving) that shrinks away before the row closes up;
  // one that opens grows in (DockItem). Ghosts keep the slot they had.
  property var shownExtras: []
  property var leavingExtras: []   // [{ item, until }]
  property var seenRunning: ({})   // itemKey -> true, for grow-in
  property bool iconAnimReady: false
  Timer { interval: 1500; running: true; onTriggered: root.iconAnimReady = true }

  function extrasKey(it) { return root.itemKey(it) }

  // Called by DockItem when a running-section icon is created: true the
  // first time this app shows up after start-up, so only real arrivals grow.
  function claimArrival(item) {
    var k = root.itemKey(item)
    if (!k || root.seenRunning[k]) return false
    root.seenRunning[k] = true
    return root.iconAnimReady && root.animateIcons
  }

  Connections {
    target: running
    function onExtrasChanged() { root.syncExtras() }
  }

  function syncExtras() {
    var now = running.extras
    var nowKeys = now.map(root.extrasKey)
    var prev = root.shownExtras
    var leaving = root.leavingExtras.filter(function(l) {
      return nowKeys.indexOf(root.extrasKey(l.item)) < 0
    })
    if (root.animateIcons && root.iconAnimReady) {
      for (var i = 0; i < prev.length; i++) {
        var k = root.extrasKey(prev[i])
        if (prev[i].__leaving || nowKeys.indexOf(k) >= 0) continue
        if (leaving.some(function(l) { return root.extrasKey(l.item) === k })) continue
        var ghost = {}
        for (var f in prev[i]) ghost[f] = prev[i][f]
        ghost.__leaving = true
        leaving.push({ item: ghost, index: i })
      }
    }
    // A closed app may come back; forget it so it grows in again.
    for (var key in root.seenRunning)
      if (nowKeys.indexOf(key) < 0 && !leaving.some(function(l) { return root.extrasKey(l.item) === key }))
        delete root.seenRunning[key]
    root.leavingExtras = leaving
    var merged = now.slice()
    for (var j = 0; j < leaving.length; j++)
      merged.splice(Math.min(leaving[j].index, merged.length), 0, leaving[j].item)
    root.dropFishCells(prev, merged)
    root.shownExtras = merged
    if (leaving.length > 0) leaveTimer.restart()
  }

  // The easing state is by index: take out the cells of icons that are gone,
  // so the ones after them glide on from where they are drawn.
  function dropFishCells(prev, next) {
    var start = shownItems.length + 1   // past the divider
    if (!showRunning || prev.length === 0 || fishPosCur.length !== start + prev.length) return
    var keep = next.map(root.extrasKey)
    function kept(v, i) {
      if (i < start - 1) return true
      if (i === start - 1) return next.length > 0
      return keep.indexOf(root.extrasKey(prev[i - start])) >= 0
    }
    fishScaleCur = fishScaleCur.filter(kept)
    fishPosCur = fishPosCur.filter(kept)
    fishScaleVel = fishScaleVel.filter(kept)
    fishPosVel = fishPosVel.filter(kept)
  }

  Timer {
    id: leaveTimer
    interval: Math.max(1, root.animMs + 120)
    onTriggered: {
      root.leavingExtras = []
      root.syncExtras()
    }
  }

  readonly property var displayItems: {
    var out = shownItems.slice()
    if (showRunning) {
      var ex = root.shownExtras
      if (ex.length > 0) {
        out.push({ __divider: true })
        out = out.concat(ex)
      }
    }
    return out
  }

  // ---------------------------------------------------- conditional items
  //
  // An item may carry a `when` command; it occupies a slot only while that
  // command exits 0. Conditions are evaluated in a single batched
  // subprocess, one line of output per condition.

  readonly property var conditionIndices: {
    var out = []
    for (var i = 0; i < items.length; i++) {
      var it = items[i]
      if (Util.isPlainObject(it) && typeof it.when === "string" && it.when.trim() !== "") out.push(i)
    }
    return out
  }

  property var conditionResults: ({})

  function conditionMet(index) {
    var v = conditionResults[index]
    return v === undefined ? true : v === true
  }

  readonly property var shownItems: {
    if (conditionIndices.length === 0) return items
    var out = []
    for (var i = 0; i < items.length; i++) if (conditionMet(i)) out.push(items[i])
    return out
  }

  readonly property bool active: displayItems.length > 0

  // Evaluations run in a batched subprocess, one line of output per
  // condition. The indices being evaluated are snapshotted when the run
  // starts and every run carries a generation: a config reload (or a timer
  // tick) that changes the set mid-run bumps the generation, and the
  // completion handler drops any run whose snapshot is no longer current
  // instead of mapping stale stdout onto a different item.
  //
  // Trust boundary: `when` commands come from user config (shell.json).
  // We sanitize by rejecting commands containing shell metacharacters that
  // could escape the `if { ... ; }` wrapper, and we enforce a hard timeout.
  property int conditionGeneration: 0
  readonly property int conditionTimeoutMs: 3000

  function sanitizeCondition(cmd) {
    // Reject commands that could break out of the if { ... ; } wrapper.
    // Allowed: alphanum, underscore, dash, dot, slash, colon, equals, space.
    // This is intentionally restrictive — conditions are meant to be simple
    // checks like `test -f /path` or `systemctl is-active --quiet foo`.
    var s = String(cmd || "").trim()
    if (s === "") return ""
    // Disallow: ; & | $ ` ( ) < > { } [ ] * ? ~ # % ^ \ newline
    if (/[;&|$`()<>[\]{}*?~#%^\\]/.test(s)) return ""
    if (/\n|\r/.test(s)) return ""
    return s
  }

  function evaluateConditions() {
    if (conditionIndices.length === 0) return
    // One run at a time: assigning `running = true` to a process that is
    // already running does nothing, so a second request would otherwise be
    // lost (or, worse, the running batch's output would be read against the
    // newer item set). Ask for a fresh run once this one finishes instead.
    if (conditionProc.running) {
      conditionProc.rerun = true
      return
    }
    var idx = conditionIndices.slice()
    conditionGeneration++
    conditionProc.generation = conditionGeneration
    conditionProc.pendingIndices = idx
    conditionProc.pending = []
    var lines = []
    for (var i = 0; i < idx.length; i++) {
      var cmd = sanitizeCondition(items[idx[i]].when)
      if (cmd === "") {
        // Unsafe or empty condition — treat as false (item hidden).
        lines.push("echo 0")
      } else {
        lines.push("if { " + cmd + " ; } >/dev/null 2>&1; then echo 1; else echo 0; fi")
      }
    }
    // Plain (non-login) bash, so the user's whole profile is not re-sourced
    // every few seconds for as long as any `when` item exists. The PATH a
    // login shell would have (tools a user's .bashrc adds) is read once at
    // startup instead and handed to every run.
    if (root.loginPath !== "") conditionProc.environment = { PATH: root.loginPath }
    conditionProc.command = ["bash", "-c", lines.join("\n")]
    conditionProc.running = true
    // Hard backstop: kill the process if it exceeds the timeout.
    conditionKillTimer.restart()
  }

  onConditionIndicesChanged: evaluateConditions()

  Process {
    id: conditionProc
    // Snapshot of the items[] indices this run answers for, plus the
    // generation of the evaluateConditions() call that started it.
    property var pendingIndices: []
    property int generation: 0
    property var pending: []
    property bool rerun: false

    stdout: SplitParser {
      onRead: function(line) {
        conditionProc.pending.push(String(line).trim() === "1")
      }
    }

    stderr: SplitParser {
      onRead: function(line) {
        console.warn("animated.dock: condition stderr:", String(line).trim())
      }
    }

    onRunningChanged: {
      // Qualified on purpose: a bare `running` here resolves to the dock's
      // RunningModel (id: running), which is always truthy, and used to make
      // this handler return before any result was applied, so `when` items
      // were never hidden.
      if (conditionProc.running) return
      conditionKillTimer.stop()
      // A newer evaluateConditions() superseded this run; its stdout maps to
      // a previous item set and must not touch the current results.
      if (conditionProc.generation !== root.conditionGeneration) return
      if (conditionProc.rerun) {
        conditionProc.rerun = false
        Qt.callLater(root.evaluateConditions)
        return
      }
      var idx = conditionProc.pendingIndices
      for (var i = 0; i < idx.length; i++) {
        var resolved = conditionProc.pending.length > i ? conditionProc.pending[i] : true
        if (root.conditionResults[idx[i]] !== resolved) {
          var next = {}
          for (var k in root.conditionResults) next[k] = root.conditionResults[k]
          next[idx[i]] = resolved
          root.conditionResults = next
        }
      }
    }
  }

  // The login shell's PATH, read once (see evaluateConditions).
  property string loginPath: ""
  Process {
    running: true
    command: ["bash", "-lc", "printf '%s' \"$PATH\""]
    stdout: StdioCollector {
      onStreamFinished: {
        var p = String(text || "").trim()
        if (p !== "" && p.indexOf("\n") < 0) root.loginPath = p
      }
    }
  }

  Timer {
    id: conditionKillTimer
    interval: root.conditionTimeoutMs
    repeat: false
    onTriggered: {
      if (conditionProc.running) {
        console.warn("animated.dock: condition evaluation timed out, killing process")
        conditionProc.running = false
      }
    }
  }

  Timer {
    running: root.conditionIndices.length > 0
    interval: 5000
    repeat: true
    triggeredOnStart: true
    onTriggered: root.evaluateConditions()
  }// ----------------------------------------------------------------- drag
  //
  // Cells are positioned by cellPos rather than a Row/Column, so the layout
  // can open a live gap at the insertion point while something is dragged.
  // All drag coordinates are main-axis: x on a horizontal dock, y on a
  // vertical one. Dragging disables the fisheye — dash2dock's _dragging
  // noAnimation mode — so the dragged cell glues to the pointer while the
  // others slide aside over the base flow.

  property int dragIndex: -1

  // Folders. Rest a dragged app on another icon and the two light up as a
  // folder; let go there and they become one.
  property int folderTarget: -1     // display index lit up
  property int folderCandidate: -1  // display index being rested on
  function isFolder(item) { return Util.isPlainObject(item) && item.folder === true }
  function groupable(item) {
    return Util.isPlainObject(item) && !(item.spacer || item.__divider || item.showApps || item.trash || item.folder)
  }
  // Where the drag would land: how many of the other icons sit before the
  // gap. It moves on only once the dragged icon has clearly passed over the
  // icon as drawn, so there is time to rest on one and make a folder.
  // `center` is the dragged icon's middle along the row, `skip` its own index
  // (-1 when it comes from the app grid), `item` what is being dragged.
  property int dropIndex: -1
  function trackDrop(center, skip, item) {
    var shift = (skip >= 0 ? cellSize(displayItems[skip]) : slot) + gap
    var flow = []
    var x = 0
    var i
    for (i = 0; i < displayItems.length; i++) {
      if (i === skip) continue
      var w = cellSize(displayItems[i])
      var it = displayItems[i]
      flow.push({ index: i, mid: x + w / 2,
        joins: groupable(item) && items.indexOf(it) >= 0 && (groupable(it) || isFolder(it)) })
      x += w + gap
    }
    var d = dropIndex
    if (d < 0) {
      d = 0
      if (skip >= 0) d = skip
      else while (d < flow.length && flow[d].mid < center) d++
    }
    // Past the middle for an icon that can be joined, on touching it otherwise.
    function forward(f) { return f.mid + (f.joins ? shift + slot * 0.3 : shift * 0.7) }
    function back(f) { return f.mid + (f.joins ? -slot * 0.3 : shift * 0.3) }
    while (d < flow.length && center > forward(flow[d])) d++
    while (d > 0 && center < back(flow[d - 1])) d--
    dropIndex = d

    var found = -1
    for (i = 0; i < flow.length && found < 0; i++)
      if (flow[i].joins && Math.abs(center - flow[i].mid - (i >= d ? shift : 0)) <= slot * 0.3) found = flow[i].index
    if (found !== folderTarget) folderTarget = -1
    if (found !== folderCandidate) {
      folderCandidate = found
      if (found >= 0) folderDwell.restart()
      else folderDwell.stop()
    }
  }
  function endFolderTracking() {
    folderDwell.stop()
    folderCandidate = -1
    folderTarget = -1
    dropIndex = -1
  }
  Timer {
    id: folderDwell
    interval: 320
    onTriggered: root.folderTarget = root.folderCandidate
  }
  function takeFromFolder(item, index) {
    var idx = items.indexOf(item)
    if (idx >= 0) Util.execDetached(configCmd + " folder-take " + idx + " " + index)
  }
  function ungroup(item) {
    var idx = items.indexOf(item)
    if (idx >= 0) Util.execDetached(configCmd + " ungroup " + idx)
  }
  function openFolder(item) {
    var cell = root.cellFor(item)
    if (!cell) return
    hoverPreview.close()
    contextMenu.close()
    folderPopup.toggleFor(cell)
  }
  property real dragPointer: 0
  property real dragGrabD: 0
  readonly property bool dragging: dragIndex >= 0

  function mainCoord(cell, sceneX, sceneY) {
    var p = cell.parent.mapFromItem(null, sceneX, sceneY)
    return vertical ? p.y : p.x
  }

  function beginDrag(cell, sceneX, sceneY) {
    hoverPreview.close()
    contextMenu.close()
    folderPopup.close()
    settingsWindow.close()
    // Measured from where the button went down: the drag only starts some
    // pixels later, and the icon must not lag by that much.
    var r = mainCoord(cell, sceneX, sceneY)
    dragGrabD = r - (vertical ? cell.y : cell.x)
    dragPointer = r
    dropIndex = cell.index
    dragIndex = cell.index
    hoveredLabel = ""
  }

  function updateDrag(cell, sceneX, sceneY) {
    dragPointer = mainCoord(cell, sceneX, sceneY)
    trackDrop(dragPointer - dragGrabD + cellSize(displayItems[dragIndex]) / 2, dragIndex, displayItems[dragIndex])
  }

  // Main-axis offset for every cell: cumulative flow positions, with a
  // dragged-cell-sized gap held open at dropIndex.
  readonly property var cellPos: {
    var xs = new Array(displayItems.length)
    var x = 0
    var flow = 0
    var dw = dragging ? cellSize(displayItems[dragIndex]) + gap
      : extDragNear ? slot + gap : 0
    for (var i = 0; i < displayItems.length; i++) {
      if (i === dragIndex) { xs[i] = 0; continue }
      xs[i] = x + (dw > 0 && flow >= dropIndex ? dw : 0)
      x += cellSize(displayItems[i]) + gap
      flow++
    }
    return xs
  }

  function endDrag() {
    if (!dragging) return
    var s = dragIndex
    var t = dropIndex
    var onto = folderTarget >= 0 ? items.indexOf(displayItems[folderTarget]) : -1
    endFolderTracking()
    dragIndex = -1

    var item = displayItems[s]
    if (!Util.isPlainObject(item)) return
    if (onto >= 0) {
      var own = items.indexOf(item)
      if (own >= 0) Util.execDetached(configCmd + " group " + own + " " + onto)
      else if (item.__running === true)
        Util.execDetached(configCmd + " group-app " + Util.shellQuote(String(item.appId)) + " " + onto)
      return
    }

    // Zone boundary: how many un-dragged cells are pinned items.
    var pinnedFlow = 0
    for (var i = 0; i < displayItems.length; i++) {
      if (i === s) continue
      if (items.indexOf(displayItems[i]) >= 0) pinnedFlow++
    }

    var insertAt = items.length
    var flow = 0
    for (var j = 0; j < displayItems.length; j++) {
      if (j === s) continue
      if (flow === t) {
        var idx = items.indexOf(displayItems[j])
        if (idx >= 0) insertAt = idx
        break
      }
      flow++
    }

    var from = items.indexOf(item)
    if (from >= 0) {
      // Dragging a folder off would drop every app in it; it moves instead.
      if (t > pinnedFlow && !isFolder(item)) {
        Util.execDetached(configCmd + " unpin " + from)
      } else {
        var to = insertAt > from ? insertAt - 1 : insertAt
        if (to !== from)
          Util.execDetached(configCmd + " move " + from + " " + to)
      }
    } else if (item.__running === true && t <= pinnedFlow) {
      Util.execDetached(configCmd + " pin "
        + Util.shellQuote(String(item.appId)) + " " + insertAt)
    }
  }

  function cancelDrag() { endFolderTracking(); dragIndex = -1 }

  // ------------------------------------------------- drag in from app grid
  //
  // AppGrid holds the pointer while an app is dragged out of it and reports
  // the pointer in global layout coordinates. Near the dock on that output,
  // the row opens a slot-sized gap at the insertion point (the same dropIndex
  // and cellPos as an in-dock drag); a drop there pins the app at that spot,
  // or moves it there when it is already pinned.

  property bool extDragActive: false
  property bool extDragNear: false
  property real extPointer: 0
  // The row's origin measured before the gap opened. A centred dock grows
  // both ways as the gap opens, so measuring it afresh would shift the
  // pointer half a slot along the row and make the gap jump back and forth.
  property var extOrigin: null
  property string extOriginScreen: ""
  onCellPosChanged: {
    root.ensureFishState()
    if (root.tuning && !root.dragging) {
      // A slider is resizing the dock: icons stay glued to their places.
      root.fishPosCur = root.cellPos.slice()
      root.fishPosVel = root.cellPos.map(function() { return 0 })
    }
    root.fishSmoothing = true
  }

  readonly property string appsMenu: String(config.appsMenu || "").toLowerCase() === "omarchy" ? "omarchy" : "dock"

  // The Menu (showApps) icon: the dock's own app grid by default, or the
  // shell's app menu when `appsMenu` is "omarchy".
  function openApps(screenName) {
    if (root.appsMenu === "omarchy") { Util.execDetached("omarchy menu summon apps"); return }
    hoverPreview.close()
    contextMenu.close()
    folderPopup.close()
    settingsWindow.close()
    var name = String(screenName || "") || root.targetScreen
    if (!name && Hyprland.focusedMonitor) name = String(Hyprland.focusedMonitor.name || "")
    appGrid.toggleOn(name)
  }

  // The grid keeps the dock up as the place to drop on.
  function appGridOpened() { root.open() }
  function appGridClosed() { root.popupReleased() }

  function desktopKey(id) {
    return String(id || "").replace(/\.desktop$/, "").toLowerCase()
  }

  function pinnedIndexOfDesktop(id) {
    var want = root.desktopKey(id)
    if (!want) return -1
    for (var i = 0; i < items.length; i++) {
      var it = items[i]
      if (Util.isPlainObject(it) && it.desktop && root.desktopKey(it.desktop) === want) return i
    }
    return -1
  }

  function isPinnedDesktop(id) {
    if (root.pinnedIndexOfDesktop(id) >= 0) return true
    var want = root.desktopKey(id)
    return items.some(function(it) {
      return root.isFolder(it) && (it.items || []).some(function(a) { return a && a.desktop && root.desktopKey(a.desktop) === want })
    })
  }

  // The row's origin on an output, in global layout coordinates: the card's
  // screen rect, less the card's offset within its window, plus the row's
  // offset within that window (read off any cell drawn there).
  function rowOriginOn(screenName) {
    var rect = root.cardScreenRect(screenName)
    if (!rect) return null
    for (var i = 0; i < cells.length; i++) {
      var c = cells[i]
      var w = c && c.QsWindow ? c.QsWindow.window : null
      if (!w || String(w.screenName || "") !== screenName || !c.parent) continue
      var o = c.parent.mapToItem(null, 0, 0)
      if (vertical) return { x: rect.x, y: rect.y - w.cardOffset + o.y }
      return { x: rect.x - w.cardOffset + o.x, y: rect.y }
    }
    return null
  }

  function externalDragBegin() {
    hoverPreview.close()
    contextMenu.close()
    folderPopup.close()
    settingsWindow.close()
    hoveredLabel = ""
    extDragActive = true
    extDragNear = false
    root.open()
  }

  function externalDragMove(screenName, gx, gy) {
    if (!extDragActive) return
    var rect = root.cardScreenRect(screenName)
    if (!extDragNear || !extOrigin || extOriginScreen !== screenName) {
      extOrigin = root.rowOriginOn(screenName)
      extOriginScreen = screenName
    }
    var origin = extOrigin
    if (!rect || !origin) { extDragNear = false; return }
    // Over the card, or within a slot of it on any side.
    var reach = slot
    var near = gx >= rect.x - reach && gx <= rect.x + rect.width + reach
      && gy >= rect.y - reach && gy <= rect.y + rect.height + reach
    extPointer = vertical ? gy - origin.y : gx - origin.x
    extDragNear = near
    if (near) trackDrop(extPointer, -1, { desktop: "app" })
    else endFolderTracking()
  }

  // Returns true when the app landed on the dock.
  function externalDragDrop(screenName, gx, gy, desktopId) {
    externalDragMove(screenName, gx, gy)
    var near = extDragNear
    var t = dropIndex
    var onto = folderTarget >= 0 ? items.indexOf(displayItems[folderTarget]) : -1
    externalDragEnd()
    var key = String(desktopId || "").replace(/\.desktop$/, "")
    if (!near || !key || t < 0) return false
    if (onto >= 0) {
      var own = root.pinnedIndexOfDesktop(key)
      if (own === onto) return false
      if (own >= 0) Util.execDetached(configCmd + " group " + own + " " + onto)
      else Util.execDetached(configCmd + " group-app " + Util.shellQuote(key) + " " + onto)
      return true
    }

    // Where among the pinned items: before the pinned item at flow slot t,
    // or at the end when t falls on the divider or the running section.
    var insertAt = items.length
    if (t < displayItems.length) {
      var idx = items.indexOf(displayItems[t])
      if (idx >= 0) insertAt = idx
    }

    var from = root.pinnedIndexOfDesktop(key)
    if (from >= 0) {
      var to = insertAt > from ? insertAt - 1 : insertAt
      if (to !== from) Util.execDetached(configCmd + " move " + from + " " + to)
    } else {
      Util.execDetached(configCmd + " pin " + Util.shellQuote(key) + " " + insertAt)
    }
    return true
  }

  function externalDragEnd() {
    endFolderTracking()
    extDragActive = false
    extDragNear = false
    extOrigin = null
    if (!appGrid.open) root.popupReleased()
  }

  // -------------------------------------------------------------- fisheye
  //
  // The lens. Every mouse move inside the dock reports the pointer's
  // main-axis position in *row coordinates* (each dock window maps it through
  // its own row, and every row is laid out identically, so the number is
  // shared). From that position each cell gets a scale:
  //
  //     quadratic:  scale = 1 + zoom * p²,   p = 1 - |distance| / T
  //     gaussian:   scale = 1 + zoom * e^(−|distance|² / 2σ²)
  //
  // the quadratic a falloff out to T ≈ 2.2 slots (σ = T/3 for the Gaussian,
  // so its effective reach matches T and the two look equivalent — it has
  // no hard edge, so cells past the reach are clamped to scale 1). The
  // layout is anchored on the most magnified cell — it keeps its resting
  // centre — and each neighbour is pushed away by half its own grown extent
  // plus the gap, so no two icons ever overlap. When the pointer leaves, the
  // same bindings that draped the icons out fold them back, animated by the
  // Behaviour on each cell.

  property real pointerMain: 0
  property bool pointerInside: false
  readonly property bool fisheyeActive: magnify && (pointerInside || keyNav) && !dragging && !extDragActive && revealed

  // The lens never applies its targets directly. Every cell holds a current
  // scale and position that a 16 ms loop eases toward the computed targets.
  // This kills the sawtooth re-easing of a Behaviour restarting on every
  // pointer move. The loop is demand-driven: it runs while something is
  // actually moving (wakeFish) and parks itself again the moment the cells
  // reach their targets, so a pointer resting on the dock costs nothing.

  property bool fishSmoothing: false   // the frame loop is winding down or up

  // Current (animated) per-cell scale and left edge. Lazily filled so a
  // freshly mounted cell reads the base layout before its first tick.
  property var fishScaleCur: []
  property var fishPosCur: []
  property var fishScaleVel: []
  property var fishPosVel: []

  // Icon-row length at rest. A pure derivation of the item set so the card
  // always wraps exactly the icons on screen — no property writes, so it can
  // never go stale when the running section grows or shrinks. The lens
  // leaves it alone entirely; the border only resizes when items settle.
  readonly property int contentLength: baseContentLength

  function smoothScale(i) {
    return fishScaleCur && i < fishScaleCur.length && fishScaleCur[i] > 0 ? fishScaleCur[i] : 1.0
  }

  function smoothPos(i) {
    return fishPosCur && i < fishPosCur.length ? fishPosCur[i] : (cellPos[i] || 0)
  }

  // A cell's visual extent along the main axis at a given scale. Rules stay
  // their thin width regardless.
  function extentAt(i, scales) {
    var it = displayItems[i]
    if (Util.isPlainObject(it) && (it.spacer === true || it.__divider === true)) return ruleWidth
    return slot * (scales[i] || 1)
  }

  // Resting centre of each cell, in row coordinates.
  readonly property var baseCenters: {
    var list = displayItems
    var out = []
    var x = 0
    for (var i = 0; i < list.length; i++) {
      var w = cellSize(list[i])
      out.push(x + w / 2)
      x += w + gap
    }
    return out
  }

  // The instantaneous lens targets: every cell scales in place about its own
  // base centre, and nothing else moves. The kernel is a narrow quadratic
  // (peak span about one slot each way) so a hovered icon grows over its
  // neighbours — the classic fishbowl — while cells further out sit at
  // exact scale 1 and their base position.
  //
  // With `magnify` off the lens is not merely inactive, it is *absent*: the
  // boost is 0, so every target is scale 1. (Gating only `fisheyeActive`
  // used to leave the easing loop chasing a real zoom with nothing to show
  // it, which popped the icons on every hover.)
  //
  // The border stays where it is for the whole hover: the row's resting
  // length is a dartboard already, and the lens reserves the card's pad
  // and the 240 px of label slack instead of asking the window to grow.
  // contentLength (hence windowMain and cardMain) is a pure derivation of
  // the item set, so the card always wraps exactly the icons on screen;
  // while the pointer is over the dock the card — and everything in it —
  // is frozen in place.
  function computedTargets() {
    var n = displayItems.length
    if (n === 0) return { scales: [], positions: [], length: 0 }

    var centers = baseCenters
    var T = slot * lensReachFactor * zoomSpread
    // Gaussian width: σ = T/gaussianSigmaDivisor puts the falloff at ~1.1% of its peak when a
    // cell's centre sits on the quadratic's cut-off distance, so the bell
    // curve's asymptotic tail wears out inside the same reach.
    var sigma = T / gaussianSigmaDivisor
    var boost = magnify ? zoom : 0
    var scales = new Array(n)
    var i
    for (i = 0; i < n; i++) {
      var it = displayItems[i]
      if (Util.isPlainObject(it) && (it.spacer === true || it.__divider === true)) { scales[i] = 1; continue }
      if (!centers[i]) { scales[i] = 1; continue }
      var d = Math.abs(root.pointerMain - centers[i])
      var s = 1
      if (gaussianZoom) {
        // Bell-curve falloff (Wikipedia: f(x) = a·e^(−(x−b)²/2c²)); the
        // centre and peak are the pointer and zoom, so this is
        // scale = 1 + zoom·e^(−d²/2σ²). Cells past the reach clamp to 1.
        var g = Math.exp(-(d * d) / (2 * sigma * sigma))
        if (g > gaussianClampThreshold) s = 1 + boost * g
      } else {
        var p = 1.0 - d / T
        if (p > 0) {
          s = 1 + boost * p * p   // quadratic fishbowl, macOS-style
          if (s < 1) s = 1
        }
      }
      scales[i] = s
    }

    var pos = new Array(n)
    for (i = 0; i < n; i++) pos[i] = cellPos[i] || 0

    return { scales: scales, positions: pos, length: rowLength(pos, scales) }
  }

  function rowLength(pos, scales) {
    var n = pos.length
    var len = 0
    for (var i = 0; i < n; i++) {
      var right = pos[i] + extentAt(i, scales)
      if (right > len) len = right
    }
    return len
  }

  // One easing frame toward the computed targets — dash2dock's continuous
  // zoom damping. When the pointer leaves and nothing moves, snap cleanly onto
  // the base layout and stop; while the pointer is still inside, simply stop
  // once the cells have reached their targets (the lens keeps holding them
  // there, and the next pointer move wakes the loop again).
  function fishStep(elapsed) {
    var n = displayItems.length
    if (n === 0) { fishSmoothing = false; return }
    var targets = computedTargets()
    ensureFishState()
    var s = new Array(n), p = new Array(n), sv = new Array(n), pv = new Array(n)
    // A damped spring per icon, stepped finely enough to stay stable on a
    // slow frame.
    var dt = Math.max(0.001, Math.min(0.034, elapsed || 0.016))
    var steps = Math.ceil(dt / 0.004)
    var h = dt / steps
    var k = springRate * springRate
    var c = 2 * springDamping * springRate
    var scaleEps = fisheyeActive ? idleScaleEpsActive : idleScaleEpsIdle
    var moveEps = fisheyeActive ? idleMoveEpsActive : idleMoveEpsIdle
    var resting = true
    for (var i = 0; i < n; i++) {
      var ts = targets.scales[i] || 1
      var tp = targets.positions[i] !== undefined ? targets.positions[i] : (cellPos[i] || 0)
      var x = fishScaleCur[i], v = fishScaleVel[i] || 0
      var y = fishPosCur[i], w = fishPosVel[i] || 0
      if (Style.reduceMotion) { x = ts; y = tp; v = w = 0 }
      else for (var q = 0; q < steps; q++) {
        v += (k * (ts - x) - c * v) * h
        x += v * h
        w += (k * (tp - y) - c * w) * h
        y += w * h
      }
      if (x < 1) { x = 1; v = Math.max(0, v) }
      s[i] = x; sv[i] = v; p[i] = y; pv[i] = w
      if (Math.abs(ts - x) > scaleEps || Math.abs(v) * dt > scaleEps
          || Math.abs(tp - y) > moveEps || Math.abs(w) * dt > moveEps) resting = false
    }
    if (resting) {
      for (var j = 0; j < n; j++) {
        sv[j] = pv[j] = 0
        if (!fisheyeActive) { s[j] = 1; p[j] = cellPos[j] || 0 }
      }
      fishSmoothing = false
    }
    fishScaleVel = sv
    fishPosVel = pv
    fishScaleCur = s
    fishPosCur = p
  }


  // Size the easing state to the current slots, keeping any in-flight value.
  function ensureFishState() {
    var n = displayItems.length
    if (fishScaleCur.length === n && fishPosCur.length === n) return
    var s = new Array(n)
    var p = new Array(n)
    for (var i = 0; i < n; i++) {
      s[i] = fishScaleCur && i < fishScaleCur.length && fishScaleCur[i] > 0 ? fishScaleCur[i] : 1
      p[i] = fishPosCur && i < fishPosCur.length ? fishPosCur[i] : (cellPos[i] || 0)
    }
    fishScaleCur = s
    fishPosCur = p
    fishScaleVel = new Array(n).fill(0)
    fishPosVel = new Array(n).fill(0)
  }

  // Start chasing; called whenever the lens might need to move. With the
  // lens off (`magnify: false`) there is nothing to chase: every target is
  // scale 1, so the loop would only burn frames rewriting the same numbers.
  function wakeFish() {
    if (!magnify) return
    if (!fishSmoothing) { ensureFishState(); fishSmoothing = true }
  }

  FrameAnimation {
    running: root.fishSmoothing
    onTriggered: root.fishStep(frameTime)
  }

  // Every source that can change a lens target restarts the loop. The
  // pointer move is the important one: the loop parks itself once the cells
  // reach their targets, so without this a settled dock would never notice
  // the next move.
  onPointerInsideChanged: if (root.pointerInside) root.wakeFish()
  onFisheyeActiveChanged: if (root.fisheyeActive) root.wakeFish()
  onPointerMainChanged: if (root.fisheyeActive) root.wakeFish()
  onDisplayItemsChanged: root.wakeFish()

  // Resting content length (scale 1 everywhere).
  readonly property int baseContentLength: {
    var total = 0
    var list = displayItems
    for (var i = 0; i < list.length; i++) total += cellSize(list[i])
    // An app dragged in from the app grid holds a slot open for itself.
    if (extDragNear) total += slot + (list.length > 0 ? gap : 0)
    return total + Math.max(0, list.length - 1) * gap
  }

  // -------------------------------------------------------------- sizing

  // The configured icon size, before fitToScreen has had its say.
  readonly property int baseSlot: Style.space(num("iconSize", 44))
  readonly property int pad: Style.space(num0("padding", 8))
  readonly property int gap: Style.space(num0("spacing", 6))
  readonly property int ruleWidth: Math.max(1, Style.space(1))

  // ------------------------------------------------------- fit to screen
  //
  // Nothing else caps the dock's length: pin enough apps (on a side edge, a
  // small laptop panel or a portrait monitor especially) and the card used
  // to run off the screen. With `fitToScreen` (default on) the icons shrink,
  // as macOS does, until the whole card — padding, rules, gaps and the lens
  // reserve at its ends — fits the shortest monitor the dock appears on.
  readonly property bool fitToScreen: flag("fitToScreen", true)
  readonly property int minSlot: Math.max(16, Style.space(16))

  // Usable length along the edge on the shortest allowed monitor: its
  // logical size minus whatever the bar reserves on the perpendicular sides.
  readonly property int availableMain: {
    var screens = Quickshell.screens || []
    var best = 0
    for (var i = 0; i < screens.length; i++) {
      var sc = screens[i]
      var name = String(sc.name || "")
      if (!root.screenAllowed(name)) continue
      var hm = root.hyprMonitor(name)
      var r = hm && hm.lastIpcObject ? hm.lastIpcObject.reserved : null
      var res = (r && r.length === 4) ? [Number(r[0]), Number(r[1]), Number(r[2]), Number(r[3])] : [0, 0, 0, 0]
      if (!res.every(isFinite)) res = [0, 0, 0, 0]
      var len = vertical ? sc.height - res[1] - res[3] : sc.width - res[0] - res[2]
      if (len > 0 && (best === 0 || len < best)) best = len
    }
    return best
  }

  // The largest slot whose card fits availableMain. cardMain is linear in the
  // slot except for the lens reserve, max(0, slot·zoom/2 − pad) per end, so
  // solve both pieces and keep whichever is consistent.
  readonly property int fittedSlot: {
    if (!fitToScreen || availableMain <= 0) return baseSlot
    var list = displayItems
    var icons = 0, rules = 0
    for (var i = 0; i < list.length; i++) {
      var it = list[i]
      if (Util.isPlainObject(it) && (it.spacer === true || it.__divider === true)) rules++
      else icons++
    }
    if (icons === 0) return baseSlot
    var borders = vertical ? Border.top(dockBorder) + Border.bottom(dockBorder)
                           : Border.left(dockBorder) + Border.right(dockBorder)
    var avail = availableMain - edgeGap * 2 - glowMainExtra
    var fixed = borders + pad * 2 + rules * ruleWidth + Math.max(0, list.length - 1) * gap
    var z = magnify ? zoom : 0
    var s = (avail - fixed) / icons
    if (z > 0 && s * z / 2 > pad) s = (avail - fixed + 2 * pad) / (icons + z)
    s = Math.floor(s)
    return Math.max(minSlot, Math.min(baseSlot, s))
  }
  readonly property int slot: fittedSlot
  // True while the icons are shrunk to fit; the settings window says so.
  readonly property bool fitted: slot < baseSlot

  // ------------------------------------------------------------ monitors
  //
  // `monitors`: "all" (default) puts a hotspot and a dock on every output;
  // "focused" only on the monitor with keyboard focus; an array of output
  // names (["DP-1"]) only on those. An array naming no connected output falls
  // back to all of them, so a stale name can never make the dock vanish.
  readonly property var monitorsSetting: storedConfig.monitors
  function screenAllowed(name) {
    var m = root.monitorsSetting
    if (Array.isArray(m)) {
      var wanted = m.map(function(x) { return String(x) })
      var screens = Quickshell.screens || []
      var anyConnected = false
      for (var i = 0; i < screens.length; i++)
        if (wanted.indexOf(String(screens[i].name || "")) >= 0) { anyConnected = true; break }
      return !anyConnected || wanted.indexOf(name) >= 0
    }
    if (String(m || "") === "focused") {
      var f = Hyprland.focusedMonitor
      return !f || String(f.name || "") === name
    }
    return true
  }

  // Glyph ink is normalized to this fraction of the slot (see DockItem).
  readonly property real glyphInkTarget: fraction("glyphScale", glyphInkTargetDefault) > 0 ? fraction("glyphScale", glyphInkTargetDefault) : glyphInkTargetDefault

  readonly property bool tiles: flag("tiles", false)
  readonly property int tileRadiusPx: Math.round(root.slot * fraction("tileRadius", tileRadiusFactor))
  readonly property real tileInset: fraction("tileInset", tileInsetDefault)
  readonly property real tileOpacity: fraction("tileOpacity", tileOpacityDefault)
  readonly property real backgroundOpacity: fraction("backgroundOpacity", 1.0)
  // When on, the taskbar's background opacity is kept equal to the dock's
  // `backgroundOpacity` setting (written as `bar.backgroundOpacity` in
  // shell.json). The background-opacity slider's `opacity` subcommand applies
  // both in one atomic write; there is deliberately no config-reactive
  // binding here, so writes never feed back into the reload loop.
  readonly property bool matchBarOpacity: flag("matchBarOpacity", false)
  // When on, the taskbar's corner shape tracks the dock's cornerShape /
  // cornerRadius (written as bar.cornerShape / bar.cornerRadius in
  // shell.json). The shape picker's `corner-shape` subcommand applies both in
  // one atomic write. Same user-driven only pattern as matchBarOpacity.
  readonly property bool matchBarCorners: flag("matchBarCorners", false)
  // One-time acknowledgement that the dock may install/refresh its taskbar
  // clone. The settings window requires this before the first "Sync taskbar ..."
  // toggle takes effect; the configurator refuses to touch any bar without it.
  readonly property bool barSyncConsent: flag("barSyncConsent", false)
  readonly property real iconOpacity: fraction("iconOpacity", 1.0)

  readonly property color glyphColor: root.config.glyphColor === "accent" ? Commons.Color.accent : root.cardInk

  // Corner rounding for the card: "rounded" (theme rounding, or an explicit
  // cornerRadius px value), "square" (sharp, radius 0) or "pill" (fully
  // rounded ends).
  readonly property string cornerShape: {
    var s = String(config.cornerShape || "").toLowerCase()
    return (s === "square" || s === "pill") ? s : "rounded"
  }

  readonly property int cardRadius: {
    if (cornerShape === "square") return 0
    if (cornerShape === "pill") return Math.max(1, Math.round(cardCross / 2))
    // An explicit cornerRadius overrides the theme rounding. `radius` is a
    // dead key from the original seed config and is deliberately ignored —
    // its bogus `100` value would clamp every card into a pill, making
    // "rounded" indistinguishable from "pill".
    return root.config.cornerRadius !== undefined
      ? Style.space(num0("cornerRadius", 0))
      : Style.cornerRadius
  }

  // A cell's extent along the main axis.
  function cellSize(item) {
    return Util.isPlainObject(item) && (item.spacer === true || item.__divider === true)
      ? root.ruleWidth : root.slot
  }

  readonly property bool fullWidth: flag("fullWidth", false)
  // The lens grows every cell in place about its own base centre, so the
  // first and last cells can reach half their growth past the row's ends —
  // straight through the card's padding and over its border. `pad` absorbs
  // that; this is the part it doesn't, reserved on both main flanks. It is
  // derived from the config alone (slot, zoom, pad), never from the pointer,
  // so the card still doesn't move while the lens runs. At low zoom it is 0
  // and the resting card is exactly as before.
  readonly property int lensOverflowMain: magnify
    ? Math.max(0, Math.round(slot * zoom / 2) - pad) : 0
  readonly property int cardMain: Math.round(
    (vertical ? Border.top(dockBorder) : Border.left(dockBorder))
    + pad + contentLength + lensOverflowMain * 2 + pad
    + (vertical ? Border.bottom(dockBorder) : Border.right(dockBorder)))
  readonly property int cardCross: Math.round(
    (vertical ? Border.left(dockBorder) : Border.top(dockBorder)) + pad + slot + pad
    + (vertical ? Border.right(dockBorder) : Border.bottom(dockBorder)))
  readonly property int cardWidth: vertical ? cardCross : cardMain
  readonly property int cardHeight: vertical ? cardMain : cardCross

  // The label pill sits in a band on the inward side of the card. Grown
  // fisheye icons lift into that same band, so the cross dimension grows by
  // the maximum lift too — the largest scaled icon plus its rise.
  readonly property int zoomOverflow: Math.round(slot * zoom * (0.5 + zoomRaise)) + Style.space(4)
  // Hover label: `labelSize` "small" / "normal" (default) / "large", and
  // `labelStyle` "pill" (default, a boxed label) or "plain" (bare text
  // with an outline, for a lighter look).
  readonly property int labelFont: {
    var v = String(config.labelSize || "")
    return v === "small" ? Style.font.caption : v === "large" ? Style.font.body : Style.font.bodySmall
  }
  readonly property bool labelPlain: String(config.labelStyle || "") === "plain"
  readonly property int labelHeight: Math.round(labelFont + Style.spacing.sm * 2 + Style.space(2))
  readonly property int labelBand: !labels ? zoomOverflow
    : vertical ? Style.space(labelBandVerticalBase) + Style.spacing.sm + zoomOverflow
               : labelHeight + Style.spacing.sm + zoomOverflow

  // Gap between card and screen edge. The window still reaches the edge —
  // the strip between card and edge is live hover area, so the reveal never
  // drops from a stray pixel. Left unset it tracks the theme's edge gap.
  readonly property int edgeGap: root.config.edgeGap !== undefined
    ? Style.space(num0("edgeGap", 0))
    : Math.max(Style.gapsOut, Style.space(edgeGapMin))

  // Window extents. Cross: edge strip + card + label band. Main: the card
  // plus slack for a label centred on an end icon to spill into.
  readonly property int iconSizeMax: 96
  readonly property int windowCross: labelBand + cardCross + edgeGap + glowCrossExtra
  // Glow room rides along on the main axis too (whichever flanks need it).
  readonly property int windowMain: cardMain + (labels && !vertical ? Style.space(240) : 0) + glowMainExtra
  // The surface always spans the shortest monitor, whatever the card's length:
  // resizing it with the card makes the compositor re-centre it a frame before
  // the dock repaints, which throws the whole dock sideways as an icon comes
  // or goes. The length around the card is click-through (see `mask`).
  readonly property int windowMainCapped: availableMain > 0
    ? Math.max(cardMain, availableMain)
    : windowMain
  readonly property int windowWidth: vertical ? windowCross : windowMainCapped
  readonly property int windowHeight: vertical ? windowMainCapped : windowCross

  // Where along the cross axis, in window coordinates, the card's edge
  // strip and the card itself begin. Pillars against the first edge sit at
  // the top/left as usual; pillars against the last edge are pinned to the
  // bottom/right of the *window buffer* (their docked edge).
  readonly property int crossAxisLen: vertical ? windowWidth : windowHeight
  readonly property int cardCrossLen: cardCross
  readonly property int hitCross: edgeFirst ? 0 : Math.max(0, crossAxisLen - edgeGap - cardCrossLen)
  // The inward face of the card: where popups hang off.
  readonly property int cardInnerFace: edgeFirst ? edgeGap + cardCross : labelBand

  // Popups hang off the card's inward face, centred on the icon along the
  // edge. Gravity is the direction the popup grows in from its 1×1 anchor.
  readonly property int popupGravity: edge === "bottom" ? (Edges.Top | Edges.Right)
                                    : edge === "top"    ? (Edges.Bottom | Edges.Right)
                                    : edge === "left"   ? (Edges.Right | Edges.Bottom)
                                    :                     (Edges.Left | Edges.Bottom)

  // The side of a popup that faces the dock, for its opening animation.
  readonly property int popupOrigin: edge === "bottom" ? Item.Bottom : edge === "top" ? Item.Top
                                   : edge === "left" ? Item.Left : Item.Right

  // `room` is the popup's transparent shadow margin: it may overlap the dock
  // and the window's ends, so the visible card sits where it should.
  function popupAnchorPoint(target, window, popupW, popupH, room) {
    var pos = window.contentItem.mapFromItem(target, 0, 0)
    var gapIn = Style.spacing.sm
    var across = edgeFirst ? cardInnerFace + gapIn - room : cardInnerFace - gapIn + room
    if (vertical) {
      var y = Math.round(pos.y + target.height / 2 - popupH / 2)
      return { x: across, y: Math.max(-room, Math.min(y, window.height - popupH + room)) }
    }
    var x = Math.round(pos.x + target.width / 2 - popupW / 2)
    return { x: Math.max(-room, Math.min(x, window.width - popupW + room)), y: across }
  }

  // Main-axis offset of a card of the given length inside a window of the
  // given length, per `align`.
  function cardMainOffset(winLen, cardLen) {
    if (align === "start") return 0
    if (align === "end") return winLen - cardLen
    return Math.round((winLen - cardLen) / 2)
  }

  // ---------------------------------------------------------- reveal state

  // Hover is tallied rather than assigned: moving between the hotspot and
  // the dock can deliver the enter before the leave, and a plain assignment
  // would strand the dock closed.
  property int hotspotHovers: 0
  property int dockHovers: 0
  property int fileHovers: 0   // a file is being dragged over the edge or the dock
  property string activeScreen: ""
  property bool revealed: false

  property string hoveredLabel: ""
  // Main-axis centre of the hovered icon, in window coordinates.
  property real hoveredCenter: 0

  readonly property bool wantOpen: !autohide
    || (active && !dodgeBlocked && (hotspotHovers > 0 || dockHovers > 0 || fileHovers > 0))

  // True when the named output's active workspace holds no windows.
  function screenEmpty(name) {
    var monitors = Hyprland.monitors.values || []
    for (var i = 0; i < monitors.length; i++) {
      if (String(monitors[i].name || "") !== name) continue
      var ws = monitors[i].activeWorkspace
      if (!ws || !ws.toplevels) return false
      return (ws.toplevels.values || []).length === 0
    }
    return false
  }

  // Which monitor the dock belongs to right now. Hovering an edge names it
  // outright; a summon over IPC has no pointer to go on, so it falls back to
  // the focused monitor.
  readonly property string targetScreen: {
    if (root.activeScreen !== "") return root.activeScreen
    var focused = Hyprland.focusedMonitor
    var name = focused ? String(focused.name || "") : ""
    // A focused monitor the dock is not allowed on (see `monitors`) names no
    // target, so a summon shows the dock on the monitors it does live on.
    return name !== "" && root.screenAllowed(name) ? name : ""
  }

  // Held open by IPC rather than by the pointer.
  property bool held: false

  onWantOpenChanged: {
    if (wantOpen) {
      if (!root.popupOpen) held = false
      hideTimer.stop()
      revealTimer.restart()
    } else {
      revealTimer.stop()
      hideTimer.restart()
    }
  }

  onRevealedChanged: {
    if (revealed) {
      evaluateConditions()
    } else {
      hoveredLabel = ""
      pointerInside = false
      endKeys()
      // The pointer is gone from the dock, so the monitor it named is no
      // longer a fact about "where the dock belongs". Left set, it would
      // stick for the rest of the session and keep every other output's
      // showWhenEmpty pin (and any IPC summon) aimed at the last monitor
      // the pointer happened to touch.
      activeScreen = ""
      hoverPreview.close()
      contextMenu.close()
      folderPopup.close()
      settingsWindow.close()
    }
  }

  Timer {
    id: revealTimer
    interval: root.revealDelay
    onTriggered: root.revealed = true
  }

  Timer {
    id: hideTimer
    interval: root.hideDelay
    onTriggered: if (!root.held) root.revealed = false
  }

  // --------------------------------------------------------- intelli-hide
  //
  // "dodge": while the target monitor's active workspace is showing a
  // fullscreen window (a game, a video), brushing the screen edge does not
  // pop the dock over it. An IPC summon (`show` / `toggle`) still works.
  //
  // This is deliberately event-driven rather than a geometry poll.
  // HyprlandWorkspace.hasFullscreen is kept current by Hyprland's own event
  // stream, and is also true for a *maximized* window (Hyprland fullscreen
  // mode 1). A maximized window only covers the work area, so it must not
  // lock the dock out: each toplevel's IPC `fullscreen` field tells the two
  // apart (bit 2 = real fullscreen). lastIpcObject is only refreshed on
  // request, so a `fullscreen` event asks for a refresh; until it lands
  // (or when the field is unknown) the workspace flag alone decides, which
  // errs toward staying out of the way.
  readonly property bool dodgeBlocked: {
    if (!root.dodge || !root.autohide) return false
    var m = root.hyprMonitor(root.targetScreen)
    var ws = m ? m.activeWorkspace : null
    if (!ws || !ws.hasFullscreen) return false
    var tops = ws.toplevels ? (ws.toplevels.values || []) : []
    if (tops.length === 0) return true
    for (var i = 0; i < tops.length; i++) {
      var ipc = tops[i].lastIpcObject
      var fs = ipc ? ipc.fullscreen : undefined
      // Older Hyprland reported a bare boolean; newer an enum bitmask.
      if (fs === undefined || fs === null || fs === true) return true
      if (typeof fs === "number" && (fs & 2) !== 0) return true
    }
    return false
  }

  // Window geometry and fullscreen state come from each toplevel's
  // lastIpcObject, which Hyprland only re-sends when asked. Events that can
  // move a window over (or off) the dock ask for a refresh, debounced so a
  // burst of them (a workspace switch fires several) costs one request.
  readonly property var ipcRefreshEvents: ({
    openwindow: true, closewindow: true, movewindow: true, movewindowv2: true,
    changefloatingmode: true, fullscreen: true, workspace: true, workspacev2: true,
    focusedmon: true, focusedmonv2: true, activewindowv2: true, monitoradded: true,
    monitorremoved: true, togglegroup: true, moveintogroup: true, moveoutofgroup: true
  })

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (!event) return
      if (event.name === "fullscreen" && root.dodge) ipcRefresh.restart()
      else if (root.intelliHideOn && root.ipcRefreshEvents[event.name] === true) ipcRefresh.restart()
    }
  }

  Timer {
    id: ipcRefresh
    interval: 60
    onTriggered: Hyprland.refreshToplevels()
  }

  // ----------------------------------------------------------- intelli-hide
  //
  // `intellihide` (opt-in): the dash-to-dock behaviour. With auto-hide on,
  // the dock stays up on the monitor in use while no window on its workspace
  // covers the dock's area, slides away as soon as one does, and the edge
  // still reveals it on demand. A fullscreen or maximized window always
  // counts as covering it.
  readonly property bool intellihide: flag("intellihide", false)
  readonly property bool intelliHideOn: intellihide && autohide && active

  // Hyprland sends no event while a floating window is dragged or resized,
  // so a slow poll backs up the events above. Paused while the pointer is on
  // the dock (it is open regardless) and whenever the feature is off. The
  // monitor refresh keeps the reserved area (the bar) current.
  Timer {
    interval: 1000
    repeat: true
    running: root.intelliHideOn && !root.pointerInside
    triggeredOnStart: true
    onTriggered: {
      Hyprland.refreshToplevels()
      Hyprland.refreshMonitors()
    }
  }

  // The dock card's on-screen rect on a named output, edge strip included,
  // in global layout units. Mirrors how the layer surface lands: inside the
  // area other surfaces (the bar) have not reserved, offset along the edge
  // per `align` / `fullWidth`.
  function cardScreenRect(name) {
    var m = root.screenRect(name)
    if (!m) return null
    var hm = root.hyprMonitor(name)
    var r = hm && hm.lastIpcObject ? hm.lastIpcObject.reserved : null
    // IPC lists arrive as Qt sequence wrappers, not JS arrays (Array.isArray
    // is false for them), so test the shape rather than the type.
    var res = (r && r.length === 4) ? [Number(r[0]), Number(r[1]), Number(r[2]), Number(r[3])] : [0, 0, 0, 0]
    if (!res.every(isFinite)) res = [0, 0, 0, 0]
    var ax = m.x + res[0], ay = m.y + res[1]
    var aw = m.width - res[0] - res[2], ah = m.height - res[1] - res[3]
    var mainLen = root.vertical ? ah : aw
    var thick = root.edgeGap + root.cardCross
    var len = root.fullWidth ? Math.max(root.cardMain, mainLen - root.edgeGap * 2) : root.cardMain
    var off = root.fullWidth ? Math.round((mainLen - len) / 2)
      : root.align === "start" ? root.edgeGap
      : root.align === "end" ? mainLen - root.edgeGap - len
      : Math.round((mainLen - len) / 2)
    if (root.edge === "bottom") return { x: ax + off, y: ay + ah - thick, width: len, height: thick }
    if (root.edge === "top")    return { x: ax + off, y: ay, width: len, height: thick }
    if (root.edge === "right")  return { x: ax + aw - thick, y: ay + off, width: thick, height: len }
    return                             { x: ax, y: ay + off, width: thick, height: len }
  }

  // True when a window on the output's active workspace overlaps the dock.
  function screenCovered(name) {
    var rect = root.cardScreenRect(name)
    var hm = root.hyprMonitor(name)
    var ws = hm ? hm.activeWorkspace : null
    if (!rect || !ws) return false
    if (ws.hasFullscreen) return true
    var tops = ws.toplevels ? (ws.toplevels.values || []) : []
    for (var i = 0; i < tops.length; i++) {
      var ipc = tops[i].lastIpcObject
      if (!ipc || ipc.hidden === true || ipc.mapped === false) continue
      var at = ipc.at, size = ipc.size
      if (!at || !size || at.length < 2 || size.length < 2) continue
      var x = Number(at[0]), y = Number(at[1]), w = Number(size[0]), h = Number(size[1])
      if (!(w > 0 && h > 0)) continue
      if (x < rect.x + rect.width && x + w > rect.x && y < rect.y + rect.height && y + h > rect.y)
        return true
    }
    return false
  }

  function hyprMonitor(name) {
    var monitors = Hyprland.monitors.values || []
    for (var i = 0; i < monitors.length; i++)
      if (String(monitors[i].name || "") === name) return monitors[i]
    return null
  }

  // Logical (scale-adjusted) geometry of a named output, in the global
  // compositor-layout units that layer surfaces and window positions use.
  // HyprlandMonitor.width/height are the *physical* mode, which on a scaled
  // display (1.25x, 2x...) would put every derived rect off-screen; the
  // ShellScreen for the same output carries the logical size.
  function screenRect(name) {
    var screens = Quickshell.screens || []
    for (var i = 0; i < screens.length; i++) {
      var s = screens[i]
      if (String(s.name || "") === name) return { x: s.x, y: s.y, width: s.width, height: s.height }
    }
    return null
  }

  // Logical monitor rect for a named output, for sizing the settings window.
  function monitorRect(name) { return root.screenRect(name) }

  // The card's thickness at a given icon slot (i.e. its extent on the cross
  // axis, the direction it reaches in from the screen edge). The slider can
  // grow the card to iconSizeMax, so the settings window keeps clear of that.
  function maxCardThickness(sv) {
    var s = sv !== undefined ? sv : Style.space(iconSizeMax)
    return (vertical ? Border.left(dockBorder) + Border.right(dockBorder)
                     : Border.top(dockBorder) + Border.bottom(dockBorder))
         + 2 * pad + s
  }

  onDodgeBlockedChanged: {
    if (dodgeBlocked && revealed && !held && !popupOpen) {
      revealed = false
      hoveredLabel = ""
      contextMenu.close()
    }
  }

  function open() {
    revealTimer.stop()
    hideTimer.stop()
    held = true
    revealed = true
  }

  function close() {
    revealTimer.stop()
    hideTimer.stop()
    held = false
    revealed = false
  }

  // ------------------------------------------------------- launch feedback
  //
  // A click that launches an app gets no answer until its window maps, which
  // for a slow starter is long enough to click again and get two windows.
  // The launched item pulses until a window of it appears (DockItem clears
  // the mark) or launchTimeoutMs passes. `launchFeedback: false` turns it off.
  readonly property bool launchFeedback: flag("launchFeedback", true)
  // Live window thumbnails in the right-click menu (see ContextMenu).
  readonly property bool previews: flag("previews", true)
  // The same thumbnails on hovering an open app (see HoverPreview).
  readonly property bool hoverPreviews: flag("hoverPreviews", true)
  readonly property int launchTimeoutMs: 15000
  property var launching: ({})   // itemKey -> Date.now() at launch

  function itemKey(item) {
    if (!Util.isPlainObject(item)) return ""
    if (item.desktop) return "d:" + String(item.desktop).replace(/\.desktop$/, "").toLowerCase()
    if (item.appId !== undefined) return "a:" + JSON.stringify(item.appId).toLowerCase()
    if (item.exec) return "e:" + String(item.exec)
    return ""
  }

  function markLaunching(item) {
    if (!root.launchFeedback) return
    var key = root.itemKey(item)
    if (!key) return
    var next = {}
    for (var k in root.launching) next[k] = root.launching[k]
    next[key] = Date.now()
    root.launching = next
  }

  function clearLaunching(item) {
    var key = root.itemKey(item)
    if (!key || root.launching[key] === undefined) return
    var next = {}
    for (var k in root.launching) if (k !== key) next[k] = root.launching[k]
    root.launching = next
  }

  function isLaunching(item) {
    var key = root.itemKey(item)
    return key !== "" && root.launching[key] !== undefined
  }

  Timer {
    interval: 1000
    repeat: true
    running: Object.keys(root.launching).length > 0
    onTriggered: {
      var now = Date.now()
      var next = {}
      var changed = false
      for (var k in root.launching) {
        if (now - root.launching[k] < root.launchTimeoutMs) next[k] = root.launching[k]
        else changed = true
      }
      if (changed) root.launching = next
    }
  }

  // ---------------------------------------------------------------- urgent
  //
  // A window that asks for attention (Hyprland's urgent flag: a terminal bell,
  // a chat ping on an unfocused window) makes its icon bounce, like the macOS
  // dock. `attention: false` turns it off.
  readonly property bool attention: flag("attention", true)

  // Hyprland's `urgent` event, tracked here: Quickshell 0.3's own
  // HyprlandToplevel.urgent never turns on for it. An address stays urgent
  // until that window is focused or closes. Addresses are kept without the
  // 0x prefix, as the events carry them.
  property var urgentAddrs: ({})
  function normAddr(a) { return String(a || "").replace(/^0x/, "").toLowerCase() }
  function setUrgent(addr, on) {
    addr = normAddr(addr)
    if (!addr || (root.urgentAddrs[addr] === true) === on) return
    var next = {}
    for (var k in root.urgentAddrs) if (k !== addr) next[k] = true
    if (on) next[addr] = true
    root.urgentAddrs = next
  }
  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (!event) return
      var n = event.name
      if (n === "urgent") root.setUrgent(String(event.data || ""), true)
      else if (n === "activewindowv2" || n === "closewindow")
        root.setUrgent(String(event.data || "").split(",")[0], false)
    }
  }

  readonly property var urgentWindows: {
    if (!root.attention) return []
    var addrs = root.urgentAddrs
    var out = []
    var hts = Hyprland.toplevels.values || []
    for (var i = 0; i < hts.length; i++) {
      var ht = hts[i]
      if (ht.wayland && (ht.urgent === true || addrs[root.normAddr(ht.address)] === true)) out.push(ht.wayland)
    }
    return out
  }

  function anyUrgent(wins) {
    if (!wins || wins.length === 0 || root.urgentWindows.length === 0) return false
    for (var i = 0; i < wins.length; i++)
      if (root.urgentWindows.indexOf(wins[i]) >= 0) return true
    return false
  }

  // ---------------------------------------------------- notification badges
  //
  // The shell's notification daemon keeps its state in
  // ~/.local/state/omarchy/notifications/: live.json (cards on screen) and
  // history.json (closed ones, with why they closed). A badge counts, per
  // app, the cards still on screen plus the ones that timed out unread,
  // since the dock started or since that app was last focused — whichever is
  // later. Dismissed or clicked notifications were seen, so they never
  // count. Matching is by the notification's app name or icon against the
  // item's label, desktop entry name, desktop id and window class.
  // `notificationBadges: false` turns it off.
  readonly property bool notificationBadges: flag("notificationBadges", true)
  readonly property string notifDir: root.homeDir + "/.local/state/omarchy/notifications"
  readonly property real startedAt: Date.now() / 1000
  property var notifLive: []
  property var notifHistory: []
  property var notifSeen: ({})   // canonical app key -> seconds

  function parseNotif(raw) {
    try {
      var v = JSON.parse(String(raw || "[]"))
      return Array.isArray(v) ? v : []
    } catch (e) {
      return []
    }
  }

  FileView {
    path: root.notificationBadges ? root.notifDir + "/live.json" : ""
    watchChanges: true
    printErrors: false
    onLoaded: root.notifLive = root.parseNotif(text())
    onFileChanged: reload()
  }

  FileView {
    path: root.notificationBadges ? root.notifDir + "/history.json" : ""
    watchChanges: true
    printErrors: false
    onLoaded: root.notifHistory = root.parseNotif(text())
    onFileChanged: reload()
  }

  // ------------------------------------------- progress and counts from apps
  // Apps can report a progress bar and an unread count for their icon over the
  // session bus (com.canonical.Unity.LauncherEntry, the signal most Linux
  // docks listen for). Listening is one small busctl process.
  readonly property bool appProgress: flag("appProgress", true)
  property var launcherState: ({})   // desktop key -> { progress, count, seen, hadWindow }
  function readLauncherSignal(line) {
    var m
    try { m = JSON.parse(line) } catch (e) { return }
    var data = m && m.payload ? m.payload.data : null
    if (m.member !== "Update" || !Array.isArray(data) || data.length < 2 || !Util.isPlainObject(data[1])) return
    var key = root.desktopKey(String(data[0]).replace(/^application:\/\//, ""))
    if (!key || key.length > 200) return
    function val(name) { var v = data[1][name]; return v && v.data !== undefined ? v.data : undefined }
    var old = root.launcherState[key] || { progress: 0, showProgress: false, count: 0, showCount: false }
    // An update may carry only what changed.
    function pick(name, was) { var v = val(name); return v === undefined ? was : v }
    var next = {}
    for (var k in root.launcherState) next[k] = root.launcherState[k]
    next[key] = {
      progress: Math.max(0, Math.min(1, Number(pick("progress", old.progress)) || 0)),
      showProgress: pick("progress-visible", old.showProgress) === true,
      count: Math.max(0, Math.round(Number(pick("count", old.count)) || 0)),
      showCount: pick("count-visible", old.showCount) === true,
      seen: Date.now(), hadWindow: old.hadWindow === true
    }
    root.launcherState = next
  }
  // An app that closes takes its numbers with it, whether or not it said so;
  // one with no window is forgotten when it has been silent for a while.
  function pruneLauncherState() {
    var next = {}
    var changed = false
    for (var k in root.launcherState) {
      var st = root.launcherState[k]
      var open = root.windowsFor({ desktop: k }).length > 0
      if (!open && (st.hadWindow || Date.now() - st.seen > 600000)) { changed = true; continue }
      if (open) st.hadWindow = true
      next[k] = st
    }
    if (changed) root.launcherState = next
  }
  Connections {
    target: running
    function onGroupsChanged() { if (Object.keys(root.launcherState).length > 0) root.pruneLauncherState() }
  }
  Timer {
    interval: 60000
    repeat: true
    running: Object.keys(root.launcherState).length > 0
    onTriggered: root.pruneLauncherState()
  }
  onAppProgressChanged: if (!appProgress) launcherState = ({})
  Process {
    id: launcherListener
    property int failures: 0
    running: root.appProgress
    command: ["busctl", "--user", "monitor", "--json=short",
      "--match=type='signal',interface='com.canonical.Unity.LauncherEntry'"]
    stdout: SplitParser { onRead: function(line) { root.readLauncherSignal(line) } }
    onExited: if (root.appProgress && ++failures <= 3) launcherRetry.restart()
  }
  Timer {
    id: launcherRetry
    interval: 5000
    onTriggered: if (root.appProgress) launcherListener.running = true
  }
  function launcherEntry(item, entry) {
    if (!Util.isPlainObject(item)) return null
    var st = root.launcherState
    return st[root.desktopKey(item.desktop)] || (entry ? st[root.desktopKey(entry.id)] : null)
      || (typeof item.appId === "string" ? st[root.desktopKey(item.appId)] : null) || null
  }
  // 0..1, or -1 for nothing to show.
  function progressOf(item, entry) {
    if (!Util.isPlainObject(item)) return -1
    if (item.folder === true) {
      for (var i = 0; i < (item.items || []).length; i++) {
        var p = root.progressOf(item.items[i], root.desktopEntry(item.items[i]))
        if (p >= 0) return p
      }
      return -1
    }
    var st = root.launcherEntry(item, entry)
    return st && st.showProgress ? st.progress : -1
  }

  // ---------------------------------------------------------------- media
  // The player belonging to an app, if it is one: whatever is playing first,
  // then whatever is paused with something loaded.
  readonly property bool mediaControls: flag("mediaControls", true)
  function playerFor(item, entry) {
    if (!root.mediaControls || !Util.isPlainObject(item) || item.folder === true) return null
    var names = root.itemNames(item, entry)
    var list = Mpris.players.values || []
    var paused = null
    for (var i = 0; i < list.length; i++) {
      var p = list[i]
      if (!p || !p.trackTitle) continue
      var keys = [p.desktopEntry, p.identity].map(root.canonKey)
      if (!keys.some(function(k) { return k !== "" && names.indexOf(k) >= 0 })) continue
      if (p.isPlaying) return p
      if (!paused) paused = p
    }
    return paused
  }

  function canonKey(s) { return String(s || "").trim().toLowerCase() }

  // Unread notifications as [{ keys: [app, icon], ts }]: cards still on
  // screen (unless their app was focused after they arrived), plus cards
  // that timed out unread after the dock started and after their app was
  // last focused.
  readonly property var notifUnread: {
    if (!root.notificationBadges) return []
    var seen = root.notifSeen
    var out = []
    function take(e, timedOutOnly) {
      if (!e || typeof e !== "object") return
      if (timedOutOnly && e.closed_reason !== "expired") return
      var keys = []
      var a = root.canonKey(e.app), ic = root.canonKey(e.appIcon)
      if (a) keys.push(a)
      if (ic && ic !== a) keys.push(ic)
      if (keys.length === 0) return
      var ts = Number(e.ts) || 0
      var since = timedOutOnly ? root.startedAt : 0
      for (var j = 0; j < keys.length; j++)
        if (seen[keys[j]] !== undefined && seen[keys[j]] > since) since = seen[keys[j]]
      if (ts <= since) return
      out.push({ keys: keys, ts: ts })
    }
    var i
    for (i = 0; i < root.notifLive.length; i++) take(root.notifLive[i], false)
    for (i = 0; i < root.notifHistory.length; i++) take(root.notifHistory[i], true)
    return out
  }

  // The names a notification might use for this item.
  function itemNames(item, entry) {
    var names = []
    function push(v) {
      var c = root.canonKey(v)
      if (c && names.indexOf(c) < 0) names.push(c)
      var tail = c.lastIndexOf(".") >= 0 ? c.slice(c.lastIndexOf(".") + 1) : ""
      if (tail && names.indexOf(tail) < 0) names.push(tail)
    }
    if (!Util.isPlainObject(item)) return names
    if (item.label) push(item.label)
    if (item.desktop) push(String(item.desktop).replace(/\.desktop$/, ""))
    if (item.appId !== undefined) {
      var ids = Array.isArray(item.appId) ? item.appId : [item.appId]
      for (var i = 0; i < ids.length; i++) push(ids[i])
    }
    if (entry) {
      push(entry.name)
      push(String(entry.id || "").replace(/\.desktop$/, ""))
      if (entry.startupClass) push(entry.startupClass)
      if (entry.icon && String(entry.icon).charAt(0) !== "/") push(entry.icon)
    }
    return names
  }

  function badgeCount(item, entry) {
    if (!root.notificationBadges || !Util.isPlainObject(item)) return 0
    if (item.spacer === true || item.__divider === true || item.showApps === true || item.trash === true) return 0
    if (item.folder === true) {
      var sum = 0
      for (var f = 0; f < (item.items || []).length; f++)
        sum += root.badgeCount(item.items[f], root.desktopEntry(item.items[f]))
      return sum
    }
    // What the app itself says, when it says so.
    var own = root.launcherEntry(item, entry)
    if (own && own.showCount) return own.count
    var unread = root.notifUnread
    if (unread.length === 0) return 0
    var names = root.itemNames(item, entry)
    var total = 0
    for (var i = 0; i < unread.length; i++) {
      var keys = unread[i].keys
      for (var k = 0; k < keys.length; k++)
        if (names.indexOf(keys[k]) >= 0) { total++; break }
    }
    return total
  }

  function markSeen(names) {
    if (!names || names.length === 0) return
    var now = Date.now() / 1000
    var next = {}
    for (var k in root.notifSeen) next[k] = root.notifSeen[k]
    for (var i = 0; i < names.length; i++) next[names[i]] = now
    root.notifSeen = next
  }

  // Focusing an app reads its notifications.
  Connections {
    target: ToplevelManager
    function onActiveToplevelChanged() {
      var t = ToplevelManager.activeToplevel
      if (!t || !root.notificationBadges) return
      var id = String(t.appId || "")
      if (!id) return
      root.markSeen(root.itemNames({ appId: id, label: "" }, running.entryFor(id)))
    }
  }

  // ----------------------------------------------------------------- trash
  //
  // The trash item shows full or empty, watched live through the XDG trash
  // folder rather than polled.
  readonly property bool hasTrashItem: {
    for (var i = 0; i < items.length; i++)
      if (Util.isPlainObject(items[i]) && items[i].trash === true) return true
    return false
  }

  FolderListModel {
    id: trashFolder
    folder: root.hasTrashItem ? "file://" + root.homeDir + "/.local/share/Trash/files" : ""
    showDirs: true
    showDotAndDotDot: false
    showHidden: true
    showFiles: true
  }

  readonly property bool trashFull: root.hasTrashItem && trashFolder.count > 0

  // --------------------------------------------------- running-app scope
  //
  // `isolate`: "none" (default) counts every window; "workspace" only those
  // on the active workspace of the monitor the dock is on; "monitor" only
  // those on any workspace of that monitor. Applies to the running section,
  // the running dots and window counts, and to what a click focuses — so an
  // app with no window here launches a new one, as dash-to-dock does.
  readonly property string isolate: {
    var v = String(config.isolate || "").toLowerCase()
    return (v === "workspace" || v === "monitor") ? v : "none"
  }

  // ------------------------------------------------------------ app helpers

  function desktopEntry(item) {
    if (!Util.isPlainObject(item)) return null
    var want = String(item.desktop || "").replace(/\.desktop$/, "")
    if (!want) return null
    var values = (DesktopEntries.applications && DesktopEntries.applications.values) || []
    for (var i = 0; i < values.length; i++) {
      var entry = values[i]
      if (entry && String(entry.id || "").replace(/\.desktop$/, "") === want) return entry
    }
    return null
  }

  function appLabel(item, entry) {
    if (!Util.isPlainObject(item)) return ""
    if (item.label) return String(item.label)
    if (entry && entry.name) return String(entry.name)
    if (item.desktop) return String(item.desktop)
    if (item.showApps === true) return "Apps"
    if (item.folder === true) return "Folder"
    if (item.trash === true) return "Trash"
    return ""
  }

  // What the hover label shows: an explicit `label` always wins, then the
  // entry's name.
  function itemLabel(item, entry) {
    if (!Util.isPlainObject(item)) return ""
    if (item.label) return String(item.label)
    return root.appLabel(item, entry)
  }

  function itemIcon(item, entry) {
    var name = Util.isPlainObject(item) && item.icon
      ? String(item.icon)
      : (entry && entry.icon ? String(entry.icon) : "")
    if (root.themedIcons) return appGrid.iconSource(name)
    var library = root.shell ? root.shell.appLibrary : null
    if (library) return library.iconSource(name)
    if (name.charAt(0) === "/") return Util.fileUrl(name)
    return Quickshell.iconPath(name || "application-x-executable", true)
  }

  // dash2dock activate(): a running and focused app toggles to minimize; a
  // running but unfocused one focuses its most-recently-used window; not
  // running launches.
  // Files dropped on an icon open with that app; on the trash they go there.
  function acceptsFiles(item, entry) {
    if (!Util.isPlainObject(item) || item.showApps || item.folder || item.spacer || item.__divider) return false
    return item.trash === true || entry !== null
  }
  function dropFiles(item, entry, urls) {
    var trash = item.trash === true
    var args = []
    for (var i = 0; i < urls.length && i < 100; i++) {
      var u = String(urls[i])
      if (/^file:\/\//.test(u) || (!trash && /^https?:\/\//.test(u))) args.push(u)
    }
    if (args.length === 0 || !root.acceptsFiles(item, entry)) return false
    if (trash) Quickshell.execDetached({ command: ["gio", "trash"].concat(args) })
    else {
      if (root.windowsFor(item).length === 0) root.markLaunching(item)
      Quickshell.execDetached({ command: ["uwsm-app", "--", "gtk-launch",
        String(entry.id || "").replace(/\.desktop$/, "") + ".desktop"].concat(args) })
    }
    return true
  }

  function itemTinted(item) {
    var t = Util.isPlainObject(item) ? item.tint : undefined
    if (typeof t === "boolean") return t
    if (root.monochrome) return true
    if (root.themedIcons) return false   // already in the theme's colours
    return Util.isPlainObject(item) && item.__running === true ? root.tintRunning : root.tintIcons
  }

  function activate(item, entry) {
    if (!Util.isPlainObject(item)) return
    hoverPreview.close()

    if (item.showApps === true) { root.openApps(); return }
    if (item.folder === true) { root.openFolder(item); return }
    if (item.trash === true) { Util.execDetached("xdg-open trash:///"); return }

    root.markSeen(root.itemNames(item, entry))
    var wins = root.windowsFor(item)
    if (wins.length > 0) {
      var act = ToplevelManager.activeToplevel
      if (act && wins.indexOf(act) >= 0) {
        act.setMinimized(!act.minimized)
        return
      }
      wins[0].activate()
      return
    }
    launchNew(item, entry)
  }

  function launchNew(item, entry) {
    if (!Util.isPlainObject(item)) return
    if (item.showApps === true) { root.openApps(); return }
    if (item.folder === true) { root.openFolder(item); return }
    if (item.trash === true) { Util.execDetached("xdg-open trash:///"); return }
    root.markLaunching(item)
    if (item.exec) { Util.execDetached(String(item.exec)); return }
    if (entry && root.shell && root.shell.appLibrary) {
      root.shell.appLibrary.launch(entry.id, entry.name)
      return
    }
    if (item.desktop) {
      var id = String(item.desktop).replace(/\.desktop$/, "")
      Util.execDetached("uwsm-app -- gtk-launch " + Util.shellQuote(id + ".desktop"))
    }
  }

  // The context menu's New Window. An entry that ships a new-window desktop
  // action runs that action's command; anything else launches plainly.
  function launchNewWindow(item, entry) {
    var action = root.newWindowAction(entry)
    if (!action) {
      launchNew(item, entry)
      return
    }
    runDesktopAction(entry, action)
  }

  function runDesktopAction(entry, action) {
    if (!action || !action.command || action.command.length < 1) return
    if (entry) root.markLaunching({ desktop: String(entry.id || "") })
    var argv = ["uwsm-app", "--"]
    for (var i = 0; i < action.command.length; i++) argv.push(String(action.command[i]))
    var spec = { command: argv }
    if (entry && entry.workingDirectory) spec.workingDirectory = String(entry.workingDirectory)
    Quickshell.execDetached(spec)
  }

  function isNewWindowAction(action) {
    var id = String(action && action.id || "").toLowerCase().replace(/_/g, "-")
    return id === "new-window" || id === "newwindow"
  }

  function desktopActions(entry) {
    if (!entry || entry.runInTerminal || !entry.actions) return []
    var out = []
    var list = entry.actions
    for (var i = 0; i < list.length; i++) {
      var a = list[i]
      if (!a || !a.command || a.command.length < 1) continue
      out.push(a)
    }
    return out
  }

  function newWindowAction(entry) {
    var list = root.desktopActions(entry)
    for (var i = 0; i < list.length; i++)
      if (root.isNewWindowAction(list[i])) return list[i]
    return null
  }

  // Every action except the new-window one, for the menu's app section.
  function menuActions(entry) {
    return root.desktopActions(entry).filter(function (a) { return !root.isNewWindowAction(a) })
  }

  // Whether any of the item's windows is the current active toplevel.
  function hasActiveWindow(item) {
    var wins = root.windowsFor(item)
    if (wins.length === 0) return false
    var act = ToplevelManager.activeToplevel
    if (!act) return false
    for (var i = 0; i < wins.length; i++) if (wins[i] === act) return true
    return false
  }

  // Scroll-to-cycle windows. steps are whole wheel steps accumulated by the
  // cell; the next window in MRU order activates, and the label flashes its
  // title like a mini window-switcher.
  function cycleWindows(cell, steps) {
    if (!cell || cell.isRule || steps === 0) return
    var wins = cell.wins
    if (wins.length === 0) {
      if (steps > 0) activate(cell.modelData, cell.entry)
      return
    }
    var act = ToplevelManager.activeToplevel
    var idx = wins.indexOf(act)
    var target
    if (idx >= 0) {
      target = wins[(idx + steps + wins.length) % wins.length]
    } else {
      target = steps > 0 ? wins[0] : wins[wins.length - 1]
    }
    target.activate()
    hoveredLabel = String(target.title || (cell && cell.label) || "")
    labelFlash.restart()
  }

  Timer {
    id: labelFlash
    interval: labelFlashDuration
    onTriggered: if (root.hoveredLabel !== "") root.hoveredLabel = ""
  }// ---------------------------------------------------------- reveal zone
  //
  // A sliver along the dock's edge, sized to the dock by default so the
  // reveal zone is exactly where the dock will appear. Lives on the Top
  // layer; the dock itself is on Overlay, so where the two overlap the dock
  // wins the pointer and the hotspot never steals a click.
  Variants {
    model: Quickshell.screens

    delegate: PanelWindow {
      id: hotspotWindow
      required property var modelData

      screen: modelData
      visible: root.active && root.screenAllowed(String(modelData.name || ""))
      color: "transparent"
      // Reserve nothing, but respect what others reserve: the bar's
      // exclusive zone pushes the zone (and the dock) off the bar, so a
      // top or vertical dock lands beside it rather than under it.
      exclusionMode: ExclusionMode.Normal
      exclusiveZone: 0
      WlrLayershell.namespace: "omarchy-animated-dock-hotspot"
      WlrLayershell.layer: WlrLayer.Top
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

      // A full-length dock gets a full-length trigger zone regardless of
      // the hotspot setting — a centred sliver under a monitor-wide card
      // would be a guessing game. Otherwise the zone follows the card's
      // alignment: anchored to the same side, offset by the same edge gap.
      readonly property bool span: root.hotspotFullWidth || root.fullWidth
      anchors {
        bottom: root.edge === "bottom" || (root.vertical && (span || root.align === "end"))
        top:    root.edge === "top"    || (root.vertical && (span || root.align === "start"))
        left:   root.edge === "left"   || (!root.vertical && (span || root.align === "start"))
        right:  root.edge === "right"  || (!root.vertical && (span || root.align === "end"))
      }
      margins {
        left:   (!root.vertical && !span && root.align === "start") ? root.edgeGap : 0
        right:  (!root.vertical && !span && root.align === "end")   ? root.edgeGap : 0
        top:    (root.vertical  && !span && root.align === "start") ? root.edgeGap : 0
        bottom: (root.vertical  && !span && root.align === "end")   ? root.edgeGap : 0
      }

      implicitWidth:  root.vertical ? root.hotspotHeight : (span ? modelData.width : root.cardMain)
      implicitHeight: root.vertical ? (span ? modelData.height : root.cardMain) : root.hotspotHeight
      // Sized through implicitWidth/implicitHeight only: Quickshell 0.3
      // deprecates setting a window's width/height (one warning per window
      // per change) and re-reads implicit sizes live, so the zone still hugs
      // the card as it grows or shrinks. When the zone spans, it takes the
      // output's own length, which the two side anchors agree with anyway.

      // The handler needs an Item to attach to; a pointer handler parented
      // straight to the window never receives anything.
      Item {
        anchors.fill: parent

        HoverHandler {
          id: hotspotHover
          property bool counted: false

          onHoveredChanged: {
            if (hovered === counted) return
            counted = hovered
            root.hotspotHovers += hovered ? 1 : -1
            if (hovered) root.activeScreen = String(hotspotWindow.modelData.name || "")
          }

          // Unplugging a monitor destroys its hotspot without a leave event,
          // which would strand the tally and hold the dock open for good.
          Component.onDestruction: if (counted) root.hotspotHovers -= 1
        }
        FileHover { dock: root; screenName: String(hotspotWindow.modelData.name || "") }
      }
    }
  }

  // ----------------------------------------------------------------- dock

  Variants {
    model: Quickshell.screens

    delegate: PanelWindow {
      id: dockWindow
      required property var modelData

      readonly property string screenName: String(modelData.name || "")

      // Asks about the workspace on *this* output, not the focused one. The
      // pin only applies to the monitor being used: with several monitors an
      // idle secondary output still auto-hides under its own empty workspace,
      // while the empty workspace you actually engage keeps its launcher up.
      readonly property bool onTarget: root.targetScreen === "" || root.targetScreen === screenName
      // Intelli-hide: up while nothing covers the dock on this output.
      readonly property bool intelliOpen: root.intelliHideOn && onTarget
        && !root.screenCovered(screenName)
      readonly property bool pinnedOpen: (root.showWhenEmpty
        && root.screenEmpty(screenName) && onTarget) || intelliOpen

      // With several monitors the dock appears only on the one being asked
      // for; the empty-target case means we could not tell, so show it here
      // rather than nowhere.
      readonly property bool shown: pinnedOpen
        || (root.revealed && (root.targetScreen === "" || root.targetScreen === screenName))

      screen: modelData
      visible: root.active && root.screenAllowed(screenName)
      color: "transparent"
      exclusionMode: ExclusionMode.Normal
      exclusiveZone: 0
      WlrLayershell.namespace: "omarchy-animated-dock"
      WlrLayershell.layer: WlrLayer.Overlay
      readonly property bool keyed: root.keyNav && onTarget
      WlrLayershell.keyboardFocus: keyed ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
      onKeyedChanged: if (keyed) keyCatcher.forceActiveFocus()
      Item {
        id: keyCatcher
        focus: true
        Keys.onPressed: function(event) { if (root.keyNav) root.keyPressed(event) }
      }

      // Anchored to its edge. Along the edge, layer-shell centres a surface
      // on any axis it is not anchored to — the `center` alignment for
      // free; start/end anchor that side and offset by the edge gap so the
      // card sits as far from the corner as it does from the edge.
      // Full-length anchors both sides instead, and the card takes the
      // monitor's length minus the edge gap on either flank.
      readonly property bool anchorStart: root.fullWidth || root.align === "start"
      readonly property bool anchorEnd: root.fullWidth || root.align === "end"
      anchors.bottom: root.edge === "bottom" || (root.vertical && anchorEnd)
      anchors.top:    root.edge === "top"    || (root.vertical && anchorStart)
      anchors.left:   root.edge === "left"   || (!root.vertical && anchorStart)
      anchors.right:  root.edge === "right"  || (!root.vertical && anchorEnd)

      // Card length along the edge, and its offset within the window.
      readonly property int winMain: root.vertical ? dockWindow.height : dockWindow.width
      readonly property int cardLen: root.fullWidth
        ? Math.max(root.cardMain, winMain - root.edgeGap * 2)
        : root.cardMain
      readonly property int cardOffset: root.fullWidth
        ? Math.round((winMain - cardLen) / 2)
        : root.cardMainOffset(winMain, cardLen)
      // Where a card of length `len` sits in the hit area while it animates.
      // Placed in the window and rounded once, or an odd length lands 1px off.
      function cardShift(len) {
        return root.fullWidth ? 0 : root.cardMainOffset(winMain, len) - cardOffset
      }

      // On-screen card size for this window. The cross size is fixed by the
      // slot; the card reflows along the edge as the fisheye lens slides.
      readonly property int cardW: root.vertical ? root.cardCross : cardLen
      readonly property int cardH: root.vertical ? cardLen : root.cardCross

      implicitWidth: root.windowWidth
      implicitHeight: root.windowHeight
      // Implicit size only, as for the hotspot: it tracks every
      // contentLength change live without the deprecated width/height.

      // Input is confined to the card and the strip between it and the
      // edge. The label band and the empty length either side of the card
      // stay click-through. Bound to explicit bounds rather than `item:` —
      // an item-shaped region never picked up hitArea's geometry.
      mask: Region {
        x: hitArea.x
        y: hitArea.y
        width: hitArea.width
        height: hitArea.height
      }

      // 0 = docked, 1 = parked off-screen. With revealStyle "fade" the card
      // fades where it stands: the window parks in one step, but only once
      // the fade-out has finished (and docks at once before a fade-in), so
      // the dock is never caught half-way off the edge.
      property bool fadeParked: !dockWindow.shown
      onShownChanged: {
        if (dockWindow.shown) { fadeParkTimer.stop(); dockWindow.fadeParked = false }
        else fadeParkTimer.restart()
      }
      Timer {
        id: fadeParkTimer
        interval: root.revealFadeMs + 20
        onTriggered: dockWindow.fadeParked = !dockWindow.shown
      }
      property real slide: (root.revealStyle === "fade" ? fadeParked : !dockWindow.shown) ? 1 : 0
      Behavior on slide {
        enabled: root.revealStyle !== "fade"
        NumberAnimation { duration: root.slideMs; easing.type: Easing.OutBack; easing.overshoot: root.motionBounce }
      }

      // Parked = pushed out past its own edge. The start/end margins keep
      // the card an edge gap away from the corner it's aligned to.
      readonly property int park: -Math.round(dockWindow.slide * (root.windowCross + Style.space(6)))
      readonly property int sideGap: (root.fullWidth || root.align === "center") ? 0 : root.edgeGap
      margins {
        bottom: root.edge === "bottom" ? park : (root.vertical  && root.align === "end"   ? sideGap : 0)
        top:    root.edge === "top"    ? park : (root.vertical  && root.align === "start" ? sideGap : 0)
        left:   root.edge === "left"   ? park : (!root.vertical && root.align === "start" ? sideGap : 0)
        right:  root.edge === "right"  ? park : (!root.vertical && root.align === "end"   ? sideGap : 0)
      }

      // The card and the strip of edge gap outside it are one subtree, so
      // the whole reveal region hovers as a unit. The dock can reveal from
      // the strip alone — the fisheye only engages over the card itself,
      // and the strip is where a wrist prods the screen edge.
      Item {
        id: hitArea
        x: root.vertical ? root.hitCross : dockWindow.cardOffset
        y: root.vertical ? dockWindow.cardOffset : root.hitCross
        width:  root.vertical ? root.cardCross + root.edgeGap : dockWindow.cardW
        height: root.vertical ? dockWindow.cardH : root.cardCross + root.edgeGap

        HoverHandler {
          id: dockHover
          property bool counted: false

          onHoveredChanged: {
            if (hovered === counted) return
            counted = hovered
            root.dockHovers += hovered ? 1 : -1
            root.pointerInside = hovered
            if (hovered) {
              root.activeScreen = dockWindow.screenName
            } else if (root.dockHovers === 0 && root.hotspotHovers === 0) {
              // Last hover of either surface gone: nothing on screen is
              // asking for this monitor any more, so stop naming it (the
              // dock closing clears it too — this is the path for a pointer
              // that walks off the screen while the dock is still open).
              root.activeScreen = ""
            }
          }

          // The lens's input: every move inside the strip reports the
          // pointer's main-axis position in row coordinates. Rows are laid
          // out identically in every window, so the root's single
          // pointerMain is well-defined whichever window is showing.
          onPointChanged: {
            var p = hitArea.mapToItem(row, point.position.x, point.position.y)
            if (!root.keyNav) root.pointerMain = root.vertical ? p.y : p.x
          }

          Component.onDestruction: if (counted) root.dockHovers -= 1
        }
        FileHover { dock: root; screenName: dockWindow.screenName }

        // Border glow. Plain translucent ring strokes stacked one pixel beyond
        // the card's border, each fainter than the last — no effect passes,
        // no texture sampling. Every stroke is a Rectangle bound to the
        // same card size and animated with the same duration, so the glow
        // is always identical to the dock border: same width, height,
        // position and radius, tracking icon add/remove reflows in lockstep
        // instead of lagging behind them. The first stroke is centred on
        // the border line itself, so the light reads as coming FROM the
        // outline rather than sitting detached behind the card.
        // Drop shadow (see shadowEnabled). Built like the glow: hollow 1px
        // rings stepping out from the card's edge into the reserved room,
        // each fainter than the last on a quadratic falloff — a soft shadow
        // with no effect pass, and nothing drawn under the (translucent)
        // card itself. Nudged a little toward the screen edge.
        Item {
          id: shadowLayers
          readonly property int pad: root.glowRoom
          readonly property int nudge: Math.max(1, Style.space(2))
          visible: root.shadowEnabled && dockWindow.shown && pad > 0
          z: -2
          x: card.x + (root.vertical ? (root.edge === "right" ? nudge : -nudge) : 0)
          y: card.y + (!root.vertical ? (root.edge === "bottom" ? nudge : -nudge) : 0)
          width: card.width
          height: card.height
          opacity: card.opacity

          Repeater {
            model: shadowLayers.pad

            Rectangle {
              required property int index
              readonly property real fall: 1 - index / shadowLayers.pad
              x: -1 - index
              y: -1 - index
              width: parent.width + 2 + index * 2
              height: parent.height + 2 + index * 2
              radius: Math.max(0, root.cardRadius + 1 + index)
              color: "transparent"
              border.width: 1
              border.color: Qt.rgba(0, 0, 0, Math.min(1, root.shadowStrength) * 0.65 * fall * fall)
            }
          }
        }

        Item {
          id: glowLayers
          visible: root.glowEnabled && dockWindow.shown
          z: -1
          x: card.x
          y: card.y
          width: dockWindow.cardW
          height: dockWindow.cardH
          Behavior on width {
            NumberAnimation { duration: root.tuning ? 0 : root.animMs; easing.type: Easing.OutBack; easing.overshoot: root.motionBounce }
          }
          Behavior on height {
            NumberAnimation { duration: root.tuning ? 0 : root.animMs; easing.type: Easing.OutBack; easing.overshoot: root.motionBounce }
          }
          opacity: card.opacity
          Behavior on opacity {
            NumberAnimation { duration: root.fadeMs; easing.type: Easing.OutCubic }
          }

          // One 2px stroke per pixel-envelope step. `step` moves the ring
          // edge outward; the stroke-half inside each edge is what hugs the
          // border: step 0 is centred exactly on the border line, and the
          // envelope grows 1px a layer to a 4px fade. `glowFocus` "bottom"
          // nudges the whole stack one pixel toward the docked edge.
          Repeater {
            model: [0, 1, 2, 3]

            Rectangle {
              required property int index
              // Declaring `index` required stops QML injecting the implicit
              // delegate context, so modelData must be declared too — otherwise
              // it resolves to the enclosing screen delegate's modelData.
              required property int modelData
              readonly property int step: modelData
              x: -1 - step + root.glowShiftX
              y: -1 - step + root.glowShiftY
              width: parent.width + (2 + step * 2)
              height: parent.height + (2 + step * 2)
              radius: Math.max(0, root.cardRadius + 1 + step)
              color: "transparent"
              border.width: 2
              border.color: Util.alpha(root.glowColor,
                root.glowStrength * glowStrokeOpacities[step])
            }
          }
        }

        BorderSurface {
          id: card
          // Inside the hit area the card sits away from the edge strip:
          // after it on left/top, before it on right/bottom. Along the edge
          // it keeps its alignment while its length animates.
          x: root.vertical ? (root.edgeFirst ? root.edgeGap : 0)
            : dockWindow.cardShift(width)
          y: !root.vertical ? (root.edgeFirst ? root.edgeGap : 0)
            : dockWindow.cardShift(height)
          width: dockWindow.cardW
          height: dockWindow.cardH
          // The card length animates with the lens so the grown row is
          // always wrapped, never clipped. With the settings window open the
          // card instead snaps to the new size: an animated edge sweeping
          // under the popup's translucent margin reads as ghosting next to
          // its border.
          Behavior on width {
            NumberAnimation { duration: root.tuning ? 0 : root.animMs; easing.type: Easing.OutBack; easing.overshoot: root.motionBounce }
          }
          Behavior on height {
            NumberAnimation { duration: root.tuning ? 0 : root.animMs; easing.type: Easing.OutBack; easing.overshoot: root.motionBounce }
          }
          radius: root.cardRadius
          // The popup surface, not the raw palette background: a theme that
          // tints its popups should tint the dock the same way.
          color: root.glass !== "" ? "transparent"
            : Util.alpha(Commons.Color.popups.background, root.backgroundOpacity)
          borderSpec: root.dockBorder

          opacity: dockWindow.shown ? 1 : 0
          Behavior on opacity {
            NumberAnimation { duration: root.revealFadeMs; easing.type: Easing.OutCubic }
          }

          Loader {
            anchors.fill: parent
            active: root.glass !== ""
            sourceComponent: GlassSurface {
              material: root.glass
              light: root.glassLight
              tint: root.backgroundOpacity
              radius: Math.min(root.cardRadius, card.width / 2, card.height / 2)
            }
          }

          // Clear glass stays sharp; the other two blur the backdrop. Dropped
          // as the card fades out, so no blurred patch outlives it.
          Loader {
            id: glassBlur
            readonly property bool wanted: root.glass === "frosted" || root.glass === "liquid"
            active: wanted
            source: wanted ? Qt.resolvedUrl("GlassBlur.qml") : ""
            onLoaded: {
              item.card = card
              item.radius = Qt.binding(function() {
                return Math.round(Math.min(root.cardRadius, card.width / 2, card.height / 2))
              })
              item.active = Qt.binding(function() { return card.opacity > 0.4 })
              item.window = dockWindow
            }
          }

          // The dock's own background dismisses the menu (the dock sits
          // inside the menu's focus grab, so the grab won't dismiss for us
          // here). Passive gesture policy, so it coexists with the per-icon
          // tap handlers rather than stealing their presses.
          TapHandler {
            acceptedButtons: Qt.LeftButton
            onTapped: root.closeMenu()
          }

          // Not a Row/Column: cells place themselves from root.cellPos /
          // smoothPos so a drag can hold a gap open while the rest of the
          // layout stays put behind it.
          Item {
            id: row
            anchors.centerIn: parent
            width:  root.vertical ? root.slot : root.contentLength
            height: root.vertical ? root.contentLength : root.slot
            // In step with the card, so the icons glide along with its edges.
            Behavior on width {
              NumberAnimation { duration: root.tuning ? 0 : root.animMs; easing.type: Easing.OutBack; easing.overshoot: root.motionBounce }
            }
            Behavior on height {
              NumberAnimation { duration: root.tuning ? 0 : root.animMs; easing.type: Easing.OutBack; easing.overshoot: root.motionBounce }
            }

            Repeater {
              model: root.displayItems

              // The slot itself lives in DockItem.qml; Repeater fills
              // modelData/index, the root comes along explicitly.
              delegate: DockItem { dock: root }
            }
          }
        }
      }

      BorderSurface {
        id: tip
        visible: root.labels && root.flag("tooltips", true) && dockWindow.shown && root.hoveredLabel !== "" && !root.dragging && !hoverPreview.open
        height: root.labelHeight
        width: Math.round(tipText.implicitWidth + Style.spacing.xxl * 2)
        // Centred on the hovered icon along the edge, clamped so a label
        // near either end of the dock stays inside the window; on the cross
        // axis it hangs off the card's inward face, in the label band.
        readonly property int along: Math.round(Math.max(Style.spacing.sm,
          Math.min((root.vertical ? dockWindow.height - height : dockWindow.width - width) - Style.spacing.sm,
                   root.hoveredCenter - (root.vertical ? height : width) / 2)))
        readonly property int across: root.edgeFirst
          ? root.cardInnerFace + Style.spacing.sm
          : root.labelBand - Style.spacing.sm - (root.vertical ? width : height)
        x: root.vertical ? across : along
        y: root.vertical ? along : across
        radius: Math.min(root.cardRadius, Math.round(root.labelHeight / 2))
        color: root.labelPlain ? "transparent" : Util.alpha(Commons.Color.background, 0.97)
        borderSpec: root.labelPlain ? Border.none() : root.tipBorder

        Text {
          id: tipText
          anchors.centerIn: parent
          text: root.hoveredLabel

          // The window title (`hoveredLabel`) is remote/untrusted content —
          // e.g. a browser tab name. Force plain text so title markup can
          // never be interpreted as rich text (no image/resource loading
          // from an injected <img src=…>).
          textFormat: Text.PlainText

          color: Commons.Color.tooltip.text
          font.family: Style.font.resolvedFamily
          font.pixelSize: root.labelFont
          font.bold: root.labelPlain
          style: root.labelPlain ? Text.Outline : Text.Normal
          styleColor: Util.alpha(Commons.Color.background, 0.9)
        }
      }
    }
  }

  // ------------------------------------------------------------------ ipc
  //
  // Lets a keybinding summon the dock without reaching for the edge, and
  // makes the reveal state inspectable when something misbehaves.
  //   omarchy-shell animated.dock toggle
  IpcHandler {
    target: "animated.dock"

    function show(): string { root.open(); return "ok" }
    // The dock's app grid (or the shell's app menu, with appsMenu "omarchy").
    function apps(): string { root.openApps(""); return "ok" }
    function appsClose(): string { appGrid.close(); return "ok" }
    function appsState(): string {
      return JSON.stringify({ open: appGrid.open, screen: appGrid.screenName, query: appGrid.query,
        count: appGrid.apps.length, selected: appGrid.selectedIndex,
        first: appGrid.apps.slice(0, 5).map(function(a) { return a.id }) })
    }
    function focus(): string { root.beginKeys(); return "ok" }
    // Start picking a shortcut on the settings' Keyboard page.
    function shortcutPick(): string { settingsWindow.recordShortcut(); return "ok" }
    function hide(): string { root.close(); return "ok" }
    function toggle(): string { if (root.revealed) root.close(); else root.open(); return "ok" }

    // Fire a slot without the pointer, so a keybinding can reach one. Slots are
    // 1-based over the *visible* row — displayItems, rules and the derived
    // running section included, in the same order and on the same indices the
    // context menu's `menu` uses, so "slot 3" means the same icon to a
    // keybinding as it does to the eye. (A `when`-hidden item takes no slot,
    // which is what the user sees too.)
    function launch(slot: string): string {
      var i = Math.round(Number(slot)) - 1
      if (!(i >= 0 && i < root.displayItems.length)) return "no such slot"
      var item = root.displayItems[i]
      if (!Util.isPlainObject(item) || item.spacer === true || item.__divider === true)
        return "no such slot"
      root.activate(item, root.desktopEntry(item))
      return "ok"
    }

    // Open the context menu on a display slot (1-based, counting rules),
    // so a test or keybinding can reach it without the pointer.
    function menu(slot: string): string {
      var i = Math.round(Number(slot)) - 1
      if (!(i >= 0 && i < root.displayItems.length)) return "no such slot"
      var cell = root.cellAt(i)
      if (!cell) return "no cell"
      root.open()
      root.openMenu(cell)
      return "ok"
    }

    // The hover preview of a slot, and the settings window at a page
    // (style, background, icons, position, hiding, apps, indicators,
    // taskbar, about), without the pointer.
    function preview(slot: string): string {
      var cell = root.cellAt(Math.round(Number(slot)) - 1)
      if (!cell || cell.isRule) return "no such slot"
      if (root.windowsFor(cell.modelData).length === 0) return "no windows"
      root.open()
      hoverPreview.openFor(cell)
      return "ok"
    }
    function folder(slot: string): string {
      var cell = root.cellAt(Math.round(Number(slot)) - 1)
      if (!cell || !root.isFolder(cell.modelData)) return "not a folder"
      root.open()
      root.openFolder(cell.modelData)
      return "ok"
    }
    function folderClose(): string { folderPopup.close(); return "ok" }
    function openWith(slot: string, url: string): string {
      var cell = root.cellAt(Math.round(Number(slot)) - 1)
      if (!cell) return "no such slot"
      return root.dropFiles(cell.modelData, cell.entry, [url]) ? "ok" : "not accepted"
    }
    function previewClose(): string { hoverPreview.close(); return "ok" }
    function settings(page: string): string {
      var cell = root.cellAt(0)
      if (!cell) return "no cell"
      root.open()
      settingsWindow.openFor(cell)
      return settingsWindow.showPage(page) ? "ok" : "no such page"
    }
    // What dragging a slider does: `tune` shows a value without saving it,
    // `tuneEnd` lets go of it.
    function tune(key: string, value: string): string {
      if (root.styleKeys.indexOf(key) < 0 || !isFinite(Number(value))) return "not a tunable setting"
      root.setLive(key, Number(value))
      return "ok"
    }
    function tuneEnd(): string { root.live = ({}); return "ok" }
    function preset(name: string): string { root.applyPreset(name); return "ok" }
    function undo(): string {
      if (!root.undoState) return "nothing to undo"
      root.undo()
      return "ok"
    }
    function settingsSearch(text: string): string {
      settingsWindow.query = text
      return JSON.stringify(settingsWindow.results.map(function(r) { return r.place + " > " + r.label }))
    }
    function welcome(): string { root.openWelcome(); return "ok" }
    function welcomeStep(step: string): string { welcome.step = Math.max(0, Math.min(2, Number(step) || 0)); return "ok" }
    function welcomeClose(): string { welcome.finish(); return "ok" }
    function settingsClose(): string { settingsWindow.close(); return "ok" }

    function menuClose(): string { root.closeMenu(); return "ok" }

    // Tap a row of the open menu by 0-based index (separators count), so a
    // test can drive the picker without the pointer. `state` lists labels.
    function menuRun(row: string): string {
      if (!root.menuOpen) return "menu closed"
      var i = Math.round(Number(row))
      var rows = (contextMenu.isApps ? [contextMenu.settingsTile] : []).concat(contextMenu.rows, contextMenu.tools)
      if (!(i >= 0 && i < rows.length)) return "no such row"
      if (rows[i].kind === "sep") return "separator"
      contextMenu.run(rows[i])
      return "ok"
    }

    // Inspect the reveal machinery.
    function state(): string {
      return JSON.stringify({
        revealed: root.revealed,
        held: root.held,
        dodgeBlocked: root.dodgeBlocked,
        fullscreen: (function() {
          var m = root.hyprMonitor(root.targetScreen)
          var ws = m ? m.activeWorkspace : null
          if (!ws) return null
          var tops = ws.toplevels ? (ws.toplevels.values || []) : []
          return {
            workspace: ws.id,
            hasFullscreen: ws.hasFullscreen,
            windows: tops.map(function(t) { return t.lastIpcObject ? t.lastIpcObject.fullscreen : null })
          }
        })(),
        intellihide: root.intelliHideOn,
        urgent: root.urgentWindows.map(function(t) { return String(t.appId || "") }),
        launching: Object.keys(root.launching),
        unread: root.notifUnread.length,
        trashFull: root.trashFull,
        slot: root.slot,
        fitted: root.fitted,
        covered: root.intelliHideOn ? root.screenCovered(root.targetScreen) : null,
        cardRect: root.intelliHideOn ? root.cardScreenRect(root.targetScreen) : null,
        targetScreen: root.targetScreen,
        activeScreen: root.activeScreen,
        hovering: root.hotspotHovers > 0 || root.dockHovers > 0,
        pointerInside: root.pointerInside,
        items: root.displayItems.length,
        profile: root.activeProfile,
        keyIndex: root.keyIndex,
        launcher: root.launcherState,
        live: root.live,
        motion: root.motion,
        undo: root.undoState ? root.undoState.label : "",
        label: root.hoveredLabel,
        shortcut: { keys: dockShortcut.wanted, active: dockShortcut.active, problem: dockShortcut.problem, own: dockShortcut.handKeys,
          recording: settingsWindow.recording, note: settingsWindow.recordNote }
      })
    }

    // Lay out the numbers so a length mismatch is visible at a glance: what
    // the card claims to wrap vs what the cells actually fill, and where
    // each edge of the card lands on the output.
    function geometry(): string {
      var winLen = root.vertical ? root.windowHeight : root.windowWidth
      var cardLen = root.vertical ? root.cardH : root.cardW
      var shown = []
      for (var i = 0; i < root.displayItems.length; i++) {
        var cell = root.cellAt(i)
        shown.push(cell ? {
          i: i,
          index: cell.index,
          x: Math.round(cell.x),
          w: Math.round(cell.width)
        } : null)
      }
      return JSON.stringify({
        items: root.displayItems.length,
        contentLength: root.contentLength,
        baseContentLength: root.baseContentLength,
        cardMain: root.cardMain,
        cardLen: cardLen,
        winLen: winLen,
        winMain: root.windowMain,
        cardOffset: root.align === "center" && !root.fullWidth
          ? Math.round((winLen - cardLen) / 2) : Math.max(0, winLen - cardLen),
        pad: root.pad,
        gap: root.gap,
        cells: shown
      })
    }
  }

  Component.onCompleted: {
    syncExtras()
    evaluateConditions()
    if (!root.autohide) {
      held = true
      revealed = true
    }
  }
}
