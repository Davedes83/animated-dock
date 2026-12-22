import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.Commons

// Who is running, and which dock item owns them.
//
// Everything live-window behaviour does — the running dot, click-to-focus,
// the unpinned section, pinning, grouping — reduces to one question: which
// toplevels does a dock item match? The answer is keyed on the Wayland
// appId (Hyprland "class"), resolved per item as:
//
//   1. item.appId          explicit override, string or array; wins outright
//   2. entry.startupClass  the desktop entry's StartupWMClass, when set
//   3. the desktop id      the well-behaved case (org.gnome.Nautilus)
//
// Comparison is case-insensitive. Exact strings always match; a tail match
// ("nautilus" vs "org.gnome.Nautilus") is only tried when exactly one side is
// unqualified, i.e. the window only reports a bare class, because apps are
// sloppy here. Two fully-qualified ids never collide by last segment.
//
// The running section is *derived* state: grouped toplevels whose appId no
// pinned item claims. It is never written to shell.json.
Item {
  id: model
  visible: false

  // The plugin root, for desktopEntry() lookups on pinned items.
  required property var dock
  // items[] from shell.json — the pinned half of the dock.
  required property var pinnedItems

  // Apps set their appId a beat after the window maps, and Quickshell's
  // values list doesn't re-notify for it. Bumped by the toplevel manager
  // watcher below so the group binding re-evaluates.
  property int rev: 0

  // Cache for extras to avoid a full rebuild (and a Repeater rebuild of every
  // dock cell) on each rev bump when nothing the section depends on moved.
  // Keyed on both the running app ids *and* the ids the pinned items claim:
  // pinning or unpinning changes the section without opening or closing a
  // window, and a cache keyed on groups alone kept serving the old section
  // (a just-pinned app shown twice, a just-unpinned one missing).
  property var extrasCache: ({ key: "", extras: [] })

  // Most-recently-used order, newest first, as toplevel references. Pruned
  // against the live toplevel set so closed windows' references don't
  // accumulate through a long session; only live windows ever contribute to
  // grouping/sorting order anyway.
  property var mru: []

  // Drop entries for toplevels no longer mapped. Bounded by the live window
  // count, so a long session can't accumulate stale references.
  function pruneMru() {
    var vals = ToplevelManager.toplevels.values || []
    model.mru = model.mru.filter(function(t) { return vals.indexOf(t) >= 0 })
  }

  Connections {
    target: ToplevelManager
    function onActiveToplevelChanged() {
      var t = ToplevelManager.activeToplevel
      if (!t) return
      var next = [t]
      for (var i = 0; i < model.mru.length; i++)
        if (model.mru[i] !== t) next.push(model.mru[i])
      model.mru = next
      model.pruneMru()
    }
  }

  // When the toplevel set changes (new window maps, window closes), bump
  // rev to refresh groups. ToplevelManager itself has no such signal — its
  // constant `toplevels` ObjectModel emits valuesChanged. Use Qt.callLater so
  // the Instantiator below has time to create Connections for new toplevels
  // before we read appIds.
  Connections {
    target: ToplevelManager.toplevels
    function onValuesChanged() {
      Qt.callLater(function() { model.rev++ })
    }
  }

  // Windows can close without ever being active again, so also prune on a
  // low-frequency timer rather than only when focus moves.
  Timer {
    interval: 30000
    repeat: true
    triggeredOnStart: true
    onTriggered: model.pruneMru()
  }

  // Per-toplevel watcher for appId changes (e.g., app sets WM_CLASS after map).
  // This runs after valuesChanged has already bumped rev, so it's a no-op if
  // the appId was already set, but catches late appId assignments.
  Instantiator {
    model: ToplevelManager.toplevels.values || []
    delegate: Connections {
      required property var modelData
      target: modelData
      function onAppIdChanged() { model.rev++ }
    }
  }

  // ---------------------------------------------------------------- scope
  //
  // dock.isolate ("none" / "workspace" / "monitor") narrows every window
  // query to the monitor the dock is on. Hyprland knows which workspace a
  // window is on; its HyprlandToplevel.wayland is the same Toplevel object
  // ToplevelManager hands out, so the scope is a list of those.
  // Moving a window between workspaces fires no ToplevelManager signal, so
  // the workspace events bump rev too.
  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (model.dock.isolate === "none" || !event) return
      var n = event.name
      if (n === "movewindow" || n === "movewindowv2" || n === "workspace" || n === "workspacev2"
          || n === "focusedmon" || n === "focusedmonv2" || n === "openwindow" || n === "closewindow"
          || n === "moveworkspace" || n === "moveworkspacev2")
        Qt.callLater(function() { model.rev++ })
    }
  }

  // null = no narrowing; otherwise the Wayland toplevels in scope.
  readonly property var scope: {
    void model.rev
    var mode = model.dock.isolate
    if (mode !== "workspace" && mode !== "monitor") return null
    var mon = model.dock.hyprMonitor(model.dock.targetScreen) || Hyprland.focusedMonitor
    if (!mon) return null
    var ws = mon.activeWorkspace
    var out = []
    var hts = Hyprland.toplevels.values || []
    for (var i = 0; i < hts.length; i++) {
      var ht = hts[i]
      if (!ht.wayland || !ht.workspace) continue
      var inScope = mode === "workspace"
        ? (ws && ht.workspace.id === ws.id)
        : (ht.workspace.monitor && String(ht.workspace.monitor.name || "") === String(mon.name || ""))
      if (inScope) out.push(ht.wayland)
    }
    return out
  }

  // ------------------------------------------------------------- matching

  function canon(s) { return String(s || "").toLowerCase() }

  // "org.gnome.Nautilus" vs "nautilus": exact always wins, and a tail match
  // is only acceptable when exactly one side is bare — the window reported
  // nothing but a class, so its full id is unavailable. Two qualified ids
  // never match by last segment, so "foo.bar" cannot be grouped with an
  // unrelated "bar" that happens to share a tail.
  function idMatch(a, b) {
    a = canon(a); b = canon(b)
    if (!a || !b) return false
    if (a === b) return true
    var aDot = a.indexOf(".") >= 0
    var bDot = b.indexOf(".") >= 0
    if (aDot === bDot) return false
    var long = aDot ? a : b
    var short = aDot ? b : a
    return long.slice(long.lastIndexOf(".") + 1) === short
  }

  function matchKeys(item) {
    if (!Util.isPlainObject(item) || item.spacer === true || item.__divider === true) return []
    if (item.folder === true) {
      var inside = []
      for (var f = 0; f < (item.items || []).length; f++) inside = inside.concat(matchKeys(item.items[f]))
      return inside
    }
    if (item.appId !== undefined) {
      var raw = Array.isArray(item.appId) ? item.appId : [item.appId]
      var keys = []
      for (var i = 0; i < raw.length; i++) if (raw[i]) keys.push(String(raw[i]))
      return keys
    }
    var out = []
    var entry = dock.desktopEntry(item)
    if (entry && entry.startupClass) out.push(String(entry.startupClass))
    if (item.desktop) out.push(String(item.desktop).replace(/\.desktop$/, ""))
    return out
  }

  // --------------------------------------------------------------- groups

  // appId (canonical) -> [toplevels], in list order. Windows that never
  // report an appId are unidentifiable and skipped.
  readonly property var groups: {
    void model.rev
    var vals = ToplevelManager.toplevels.values || []
    var sc = model.scope
    var out = {}
    for (var i = 0; i < vals.length; i++) {
      if (sc && sc.indexOf(vals[i]) < 0) continue
      var id = canon(vals[i].appId)
      if (!id) continue
      if (!out[id]) out[id] = []
      out[id].push(vals[i])
    }
    return out
  }

  // The item's live windows, most-recently-used first.
  function windowsFor(item) {
    var keys = matchKeys(item)
    if (keys.length === 0) return []
    var wins = []
    for (var gid in groups) {
      for (var k = 0; k < keys.length; k++) {
        if (idMatch(keys[k], gid)) { wins = wins.concat(groups[gid]); break }
      }
    }
    if (wins.length < 2) return wins
    var order = model.mru
    wins.sort(function(a, b) {
      var ia = order.indexOf(a), ib = order.indexOf(b)
      return (ia === -1 ? 1e9 : ia) - (ib === -1 ? 1e9 : ib)
    })
    return wins
  }

  // Desktop entry for a bare appId, for the running section's icon and
  // label. heuristicLookup handles the messy real-world cases; the manual
  // scan backstops it with the same canonical compare used everywhere else.
  function entryFor(appId) {
    var e = null
    try { e = DesktopEntries.heuristicLookup(appId) } catch (err) { e = null }
    if (e) return e
    var values = (DesktopEntries.applications && DesktopEntries.applications.values) || []
    for (var i = 0; i < values.length; i++) {
      var id = String(values[i].id || "").replace(/\.desktop$/, "")
      if (idMatch(id, appId)) return values[i]
    }
    return null
  }

  // Running-but-not-pinned, as synthesized dock items. An app with no
  // desktop entry still shows — generic glyph, appId for a label — since
  // "it is running" is the whole point of the section.
  //
  // Order is the toplevel list's own — window-creation order, which is what
  // every dock worth copying does (dash2dock, the Ubuntu dash, macOS): an
  // existing icon keeps its slot as windows come and go. Sorting this by
  // focus instead would be MRU, but focus changes constantly, so the section
  // would reshuffle under the pointer every time the user alt-tabbed. MRU
  // still decides the order *within* an app, in windowsFor() below.
  //
  // Cached to avoid full rebuild on every rev bump. Only rebuilds when
  // groups keys actually change (new appId appears/disappears).
  readonly property var extras: {
    var claimedKeys = []
    var list = Array.isArray(pinnedItems) ? pinnedItems : []
    for (var i = 0; i < list.length; i++)
      claimedKeys = claimedKeys.concat(matchKeys(list[i]))

    var currentGroupsKeys = []
    for (var gid in groups) currentGroupsKeys.push(gid)
    currentGroupsKeys.sort()
    var claimedCanon = claimedKeys.map(canon)
    claimedCanon.sort()
    var cacheKey = JSON.stringify([currentGroupsKeys, claimedCanon])

    var cache = model.extrasCache
    if (cache && cache.key === cacheKey) return cache.extras

    // Rebuild extras
    var out = []
    for (var gid in groups) {
      var claimed = false
      for (var k = 0; k < claimedKeys.length; k++)
        if (idMatch(claimedKeys[k], gid)) { claimed = true; break }
      if (claimed) continue

      var entry = entryFor(gid)
      var item = { __running: true, appId: gid }
      if (entry) {
        item.label = String(entry.name || gid)
        item.__entry = entry
      } else {
        item.label = gid
        item.glyph = "󰣆"
      }
      out.push(item)
    }

    // Update the cache after this binding finishes: writing it inline would
    // re-enter the binding that reads it and trip a binding-loop warning.
    Qt.callLater(function() {
      model.extrasCache = { key: cacheKey, extras: out }
    })
    return out
  }
}
