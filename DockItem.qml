import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// One dock slot: a spacer rule, or a tile carrying a glyph or an icon.
//
// Everything stylistic comes off the plugin root (`dock`) so the item stays
// a pure view: measure, paint, report hover, forward taps. The two big
// differences from a plain dock slot are the fisheye and the interaction
// model:
//
//  • The cell's position and artwork scale are driven by the root's
//    continuous magnification (`dock.smoothScale` / `dock.smoothPos`),
//    which eases each cell toward the lens targets on a 16 ms loop while
//    the pointer is inside the dock. Positions never change during the
//    lens — the fishbowl zooms every icon in place over its base centre —
//    so the row, the card and its border hold perfectly still.
//    While nothing is magnified the cell follows the same base flow layout
//    (`dock.cellPos`) a static dock would use.
//
//  • A click on a running icon toggles minimize the dash2dock way: focus
//    the most-recently-used window, or minimize the whole app when it is
//    already focused. Scrolling the wheel over an icon cycles its windows.
//    Middle-click (or Ctrl+click on a trackpad) opens a new window.
Item {
  id: cell

  // The plugin root. Repeater fills modelData/index.
  required property var dock
  required property var modelData
  required property int index

  readonly property bool isSpacer: Util.isPlainObject(modelData) && modelData.spacer === true
  // The derived rule between the pinned and running sections. Drawn like a
  // spacer, slightly stronger, and just as inert.
  readonly property bool isDivider: Util.isPlainObject(modelData) && modelData.__divider === true
  readonly property bool isRule: isSpacer || isDivider
  // A synthesized running-section item (see RunningModel.extras).
  readonly property bool isRunning: Util.isPlainObject(modelData) && modelData.__running === true
  readonly property var entry: isRunning ? (modelData.__entry || null) : dock.desktopEntry(modelData)
  readonly property string label: dock.itemLabel(modelData, entry)
  // This item's live windows, MRU-first. Empty for launch-only items.
  readonly property var wins: isRule ? [] : dock.windowsFor(modelData)

  // Attention and launch state (see Dock.qml). A window of a launched item
  // appearing ends its "starting…" pulse.
  readonly property bool urgent: !isRule && dock.anyUrgent(wins)
  readonly property bool launching: !isRule && wins.length === 0 && dock.isLaunching(modelData)
  onWinsChanged: if (wins.length > 0) dock.clearLaunching(modelData)
  // Unread notifications for this app.
  readonly property int badge: isRule ? 0 : dock.badgeCount(modelData, entry)

  // The focused app (one of its windows has keyboard focus).
  readonly property real progress: isRule ? -1 : dock.progressOf(modelData, entry)
  readonly property bool keyed: dock.keyNav && dock.keyIndex === index
  readonly property int keyNumber: dock.keyNav && !isRule ? dock.keyStops.indexOf(index) + 1 : 0
  readonly property bool focusedApp: !isRule && wins.length > 0 && dock.hasActiveWindow(modelData)

  // Grow-in / shrink-away (Dock.animateIcons): a running-section icon whose
  // app just opened starts at nothing and grows to full size; a ghost of
  // one that just closed (__leaving) shrinks to nothing before the row
  // closes up. Everything else sits at 1.
  readonly property bool leaving: Util.isPlainObject(modelData) && modelData.__leaving === true
  property real presence: 1
  enabled: !leaving
  NumberAnimation {
    id: presenceAnim
    target: cell
    property: "presence"
    duration: Math.max(1, cell.dock.animMs + 80)
    easing.type: Easing.OutBack
    easing.overshoot: cell.dock.motionBounce
  }
  Component.onCompleted: {
    dock.registerCell(cell)
    if (leaving) {
      presenceAnim.easing.type = Easing.InCubic
      presenceAnim.from = 1
      presenceAnim.to = 0
      presenceAnim.start()
    } else if (isRunning && dock.claimArrival(modelData)) {
      presence = 0
      presenceAnim.from = 0
      presenceAnim.to = 1
      presenceAnim.start()
    }
  }

  readonly property bool isApps: Util.isPlainObject(modelData) && modelData.showApps === true
  readonly property bool isTrash: Util.isPlainObject(modelData) && modelData.trash === true
  readonly property bool isStatic: isApps || isTrash
  readonly property bool isFolder: dock.isFolder(modelData)
  // A dragged app is resting here, about to share a folder.
  readonly property bool merging: dock.folderTarget === index

  // Whether this item's icon is colorized to the theme. Per-item `tint`
  // wins; monochrome forces tinting on, running-section items follow
  // tintRunning and pinned ones tintIcons. Glyphs are already ink-coloured
  // and ignore all of it. Trash fills/drains by its own palette.
  readonly property bool tinted: dock.itemTinted(modelData)

  readonly property string glyph: {
    if (cell.isApps) return "󰀻"
    // Full or empty, watched live (Dock.trashFull).
    if (cell.isTrash) return dock.trashFull ? "󰩹" : "󰩺"
    return Util.isPlainObject(modelData) && modelData.glyph ? String(modelData.glyph) : ""
  }

  // Optical size correction for this item, clamped so a bad value can't
  // blow an icon out of the dock.
  readonly property real iconScale: {
    var n = Util.isPlainObject(modelData) ? Number(modelData.iconScale) : NaN
    return isFinite(n) && n > 0 ? Math.max(0.5, Math.min(1.6, n)) : 1.0
  }

  // Glyph ink is measurable, unlike an icon's alpha, so glyphs normalise
  // themselves: measure the tight bounding box at a reference size, then
  // pick the size that lands the ink at the target fraction of the slot.
  // (TextMetrics is a QObject, not an Item, so it cannot be switched off per
  // cell — but an icon cell's text binding never changes, so its measurement
  // runs once and then never again.)
  TextMetrics {
    id: glyphMetrics
    font.family: Style.font.resolvedFamily
    font.pixelSize: cell.dock.slot
    text: cell.glyph
  }

  readonly property int glyphSize: {
    var ink = glyphMetrics.tightBoundingRect.height
    if (!(ink > 0)) return Math.round(dock.slot * 0.66)
    var target = dock.slot * dock.glyphInkTarget * cell.iconScale
    return Math.max(1, Math.round(dock.slot * target / ink))
  }

  // The slot is `slot` across the dock and cellSize() along it.
  width:  dock.vertical ? dock.slot : dock.cellSize(modelData)
  height: dock.vertical ? dock.cellSize(modelData) : dock.slot

  // Placed by the dock's flow layout along the main axis. While dragged,
  // glued to the pointer instead, riding above the others. Under the
  // fisheye it settles on its magnified position; the Behaviour lets the
  // reflow glide instead of stepping.
  readonly property bool dragged: dock.dragging && dock.dragIndex === cell.index
  readonly property real pos: dragged
    ? dock.dragPointer - dock.dragGrabD
    : dock.smoothPos(cell.index)
  x: dock.vertical ? 0 : pos
  y: dock.vertical ? pos : 0
  z: dragged ? 10 : 0

  // Both the lens (root's easing loop) and the drag (dragPointer) already
  // smooth the cell's motion, so the Behaviour only needs to serve the idle
  // states: mounting, config reloads and the plain 1.12 hover magnify.
  Behavior on x {
    enabled: !cell.dragged && !cell.dock.fishSmoothing && !cell.dock.fisheyeActive
    NumberAnimation { duration: cell.dock.fadeMs; easing.type: Easing.OutCubic }
  }
  Behavior on y {
    enabled: !cell.dragged && !cell.dock.fishSmoothing && !cell.dock.fisheyeActive
    NumberAnimation { duration: cell.dock.fadeMs; easing.type: Easing.OutCubic }
  }

  Component.onDestruction: {
    dock.unregisterCell(cell)
    // A config reload can rebuild cells mid-drag; drop the drag rather
    // than act on a stale index.
    if (cell.dragged) dock.cancelDrag()
  }

  Rectangle {
    visible: cell.isRule
    anchors.centerIn: parent
    width:  cell.dock.vertical ? Math.round(cell.dock.slot * 0.6) : cell.dock.ruleWidth
    height: cell.dock.vertical ? cell.dock.ruleWidth : Math.round(cell.dock.slot * 0.6)
    color: Util.alpha(cell.dock.cardInk, cell.isDivider ? 0.4 : 0.25)
  }

  // Tile and artwork share one parent so the fisheye scale moves them
  // together instead of the icon sliding around inside a stationary tile.
  // `x`/`y` replace anchors.centerIn so the lift can add its rise to the
  // centering: scaled icons translated out from the dock edge by a fraction
  // of their growth (Item has no `translate` facade — this is the QML way).
  Item {
    id: art
    visible: !cell.isRule
    width: cell.dock.slot
    height: cell.dock.slot

    // Notation: the artwork scale when the fisheye drives it, else falls
    // back to the plain hover magnify so a dock with magnify off never
    // pulses. The rise is the dash2dock "lift": scaled icons translate out
    // from the dock edge by a fraction of their growth.
    readonly property real hoverScale: (cell.dock.magnify && iconHover.hovered && !cell.dock.dragging && !cell.dock.fisheyeActive) ? 1.12 : 1.0
    readonly property real fishScale: cell.dock.fisheyeActive || cell.dock.fishSmoothing
      ? (cell.dock.smoothScale(cell.index) || 1.0) : 1.0
    scale: Math.max(cell.dock.fisheyeActive || cell.dock.fishSmoothing
      ? fishScale : hoverScale, 1.0) * cell.presence
    readonly property real growth: Math.max(0, scale - 1.0)

    // Cross-axis lift toward the screen edge, proportional to growth, plus
    // the attention bounce while a window of this app is urgent.
    property real bounce: 0
    readonly property real rise: growth * cell.dock.slot * cell.dock.zoomRaise + bounce

    // macOS-style attention bounce: hop out of the dock and drop back, with
    // a rest between hops, for as long as the app wants attention. With
    // reduced motion there is no hop; the accent ring below says it instead.
    SequentialAnimation {
      running: cell.urgent && !Style.reduceMotion && cell.dock.attention
      loops: Animation.Infinite
      onRunningChanged: if (!running) art.bounce = 0
      NumberAnimation { target: art; property: "bounce"; to: cell.dock.slot * 0.4; duration: 230; easing.type: Easing.OutQuad }
      NumberAnimation { target: art; property: "bounce"; to: 0; duration: 230; easing.type: Easing.InQuad }
      NumberAnimation { target: art; property: "bounce"; to: cell.dock.slot * 0.15; duration: 130; easing.type: Easing.OutQuad }
      NumberAnimation { target: art; property: "bounce"; to: 0; duration: 130; easing.type: Easing.InQuad }
      PauseAnimation { duration: 700 }
    }

    // "Starting…": the artwork breathes until the app's first window maps.
    // Reduced motion holds it dimmed instead.
    property real pulse: 1
    opacity: (cell.launching && Style.reduceMotion ? 0.55 : pulse) * Math.min(1, cell.presence * 1.5)
    SequentialAnimation {
      running: cell.launching && !Style.reduceMotion
      loops: Animation.Infinite
      onRunningChanged: if (!running) art.pulse = 1
      NumberAnimation { target: art; property: "pulse"; to: 0.4; duration: 520; easing.type: Easing.InOutSine }
      NumberAnimation { target: art; property: "pulse"; to: 1; duration: 520; easing.type: Easing.InOutSine }
    }
    transformOrigin: Item.Center
    x: (cell.width - width) / 2 + (cell.dock.vertical ? (cell.dock.edge === "left" ? rise : -rise) : 0)
    y: (cell.height - height) / 2 + (!cell.dock.vertical ? (cell.dock.edge === "top" ? rise : -rise) : 0)

    // During the lens, scale (and therefore the rise) comes from the dock's
    // per-frame loop, so the Behaviour steps aside rather than double easing
    // every target change with a fresh OutCubic restart. Idle, the plain
    // hover magnify stays a single 140 ms glide.
    Behavior on scale {
      enabled: !cell.dock.fisheyeActive && !cell.dock.fishSmoothing
      NumberAnimation { duration: dock.animMs; easing.type: Easing.OutBack; easing.overshoot: dock.motionBounce }
    }
    Behavior on x {
      enabled: !cell.dock.fisheyeActive && !cell.dock.fishSmoothing && !cell.urgent
      NumberAnimation { duration: dock.animMs; easing.type: Easing.OutBack; easing.overshoot: dock.motionBounce }
    }
    Behavior on y {
      enabled: !cell.dock.fisheyeActive && !cell.dock.fishSmoothing && !cell.urgent
      NumberAnimation { duration: dock.animMs; easing.type: Easing.OutBack; easing.overshoot: dock.motionBounce }
    }

    // The uniform container. Icons come in circles, squares and bare
    // glyphs; a tile behind every one of them is what makes a row of
    // mismatched artwork read as a single set.
    BorderSurface {
      id: tile
      visible: cell.dock.tiles
      anchors.fill: parent
      radius: cell.dock.tileRadiusPx
      color: Util.alpha(cell.dock.cardInk, cell.dock.tileOpacity)
      borderSpec: Border.none()
    }

    // Focus tile (focusHighlight "tile" / "both"): a faint accent tile behind
    // the focused app's icon, over any ordinary tile.
    Rectangle {
      anchors.fill: parent
      visible: cell.focusedApp
        && (cell.dock.focusHighlight === "tile" || cell.dock.focusHighlight === "both")
      radius: cell.dock.tiles ? cell.dock.tileRadiusPx : Math.round(width * 0.22)
      color: Util.alpha(Commons.Color.accent, 0.18)
      border.width: 1
      border.color: Util.alpha(Commons.Color.accent, 0.35)
    }

    // Reduced-motion stand-in for the bounce: an accent ring round the slot.
    Rectangle {
      anchors.fill: parent
      visible: cell.urgent && Style.reduceMotion && cell.dock.attention
      radius: Math.max(cell.dock.tileRadiusPx, Math.round(width * 0.22))
      color: "transparent"
      border.width: Math.max(2, Style.space(2))
      border.color: Commons.Color.urgent
    }

    // Inside a tile the artwork sits inset; without one it uses the whole
    // slot as before.
    readonly property int box: Math.round(
      cell.dock.slot * (cell.dock.tiles ? cell.dock.tileInset : 1.0) * cell.iconScale)

    Text {
      visible: cell.glyph !== ""
      anchors.centerIn: parent
      text: cell.glyph
      color: iconHover.hovered ? Commons.Color.accent : cell.dock.glyphColor
      Behavior on color { ColorAnimation { duration: cell.dock.fadeMs } }
      opacity: cell.dock.iconOpacity
      font.family: Style.font.resolvedFamily
      font.pixelSize: cell.dock.tiles
        ? Math.round(cell.glyphSize * cell.dock.tileInset)
        : cell.glyphSize
    }

    Rectangle {
      visible: cell.keyed
      anchors.fill: parent
      anchors.margins: -Style.space(3)
      radius: Math.round(width * 0.26)
      color: Util.alpha(Commons.Color.accent, 0.2)
      border.width: 2
      border.color: Commons.Color.accent
    }

    // A folder (or a folder in the making): a tile, with the apps in small.
    Rectangle {
      anchors.centerIn: parent
      width: Math.round(parent.width * (cell.merging ? 1.14 : 0.96))
      height: width
      visible: cell.merging || (cell.isFolder && cell.glyph === "")
      radius: Math.round(width * 0.24)
      color: Util.alpha(cell.merging ? Commons.Color.accent : cell.dock.cardInk, cell.merging ? 0.28 : 0.13)
      border.width: 1
      border.color: Util.alpha(cell.merging ? Commons.Color.accent : cell.dock.cardInk, cell.merging ? 0.8 : 0.16)
      Behavior on width { NumberAnimation { duration: cell.dock.animMs; easing.type: Easing.OutBack; easing.overshoot: cell.dock.motionBounce } }
    }
    Grid {
      id: minis
      visible: cell.isFolder && cell.glyph === ""
      anchors.centerIn: parent
      columns: 2
      spacing: Math.max(2, Math.round(art.width * 0.07))
      Repeater {
        model: minis.visible ? (cell.modelData.items || []).slice(0, 4) : []
        delegate: Item {
          id: mini
          required property var modelData
          readonly property string glyph: modelData.glyph ? String(modelData.glyph) : ""
          width: Math.round(art.width * 0.34)
          height: width
          TintedIcon {
            visible: mini.glyph === ""
            anchors.fill: parent
            opacity: cell.dock.iconOpacity
            source: mini.glyph === "" ? cell.dock.itemIcon(mini.modelData, cell.dock.desktopEntry(mini.modelData)) : ""
            sourceOversample: cell.dock.slot
            tinted: cell.dock.itemTinted(mini.modelData)
            ink: cell.dock.glyphColor
          }
          Text {
            visible: mini.glyph !== ""
            anchors.centerIn: parent
            text: mini.glyph
            color: cell.dock.glyphColor
            font.family: Style.font.resolvedFamily
            font.pixelSize: Math.round(parent.width * 0.8)
          }
        }
      }
    }

    TintedIcon {
      visible: cell.glyph === "" && !cell.isFolder
      anchors.centerIn: parent
      width: art.box
      height: art.box
      opacity: cell.dock.iconOpacity
      source: (cell.isRule || cell.isFolder || cell.glyph !== "") ? "" : cell.dock.itemIcon(cell.modelData, cell.entry)
      // Oversampled so the fisheye scale stays crisp on raster icons.
      sourceOversample: cell.dock.slot * 2
      tinted: cell.tinted
      ink: iconHover.hovered ? Commons.Color.accent : cell.dock.glyphColor
    }
  }

  // Progress an app reports: a bar across the foot of its icon.
  Rectangle {
    visible: opacity > 0
    opacity: cell.progress >= 0 ? cell.presence : 0
    Behavior on opacity { NumberAnimation { duration: cell.dock.fadeMs } }
    x: art.x + Math.round((art.width - width) / 2)
    y: art.y + art.height - height - Math.round(art.height * 0.06)
    width: Math.round(art.width * 0.8)
    height: Math.max(5, Math.round(art.height * 0.13))
    radius: height / 2
    color: Util.alpha(Commons.Color.popups.background, 0.9)
    border.width: 1
    border.color: Util.alpha(Commons.Color.popups.text, 0.3)
    Rectangle {
      x: 1
      y: 1
      height: parent.height - 2
      width: Math.max(height, Math.round((parent.width - 2) * Math.max(0, cell.progress)))
      radius: height / 2
      color: Commons.Color.accent
      Behavior on width { NumberAnimation { duration: cell.dock.fadeMs } }
    }
  }
  // The number that opens it, while the keyboard has the dock.
  Rectangle {
    visible: cell.keyNumber > 0 && cell.keyNumber <= 9
    x: art.x - Math.round(width * 0.15)
    y: art.y - Math.round(height * 0.15)
    width: Math.max(14, Math.round(cell.dock.slot * 0.32))
    height: width
    radius: Math.round(width * 0.3)
    color: Commons.Color.popups.background
    border.width: 1
    border.color: Util.alpha(Commons.Color.popups.text, 0.35)
    Text {
      anchors.centerIn: parent
      text: cell.keyNumber
      color: Commons.Color.popups.text
      font.family: Style.font.resolvedFamily
      font.pixelSize: Math.round(parent.height * 0.66)
      font.bold: true
    }
  }

  // Drag-to-reorder (and, across the divider, drag-to-pin/unpin). The
  // handler's default activation threshold is what keeps a sloppy click a
  // click. target: null — the dock's flow layout owns all positioning.
  //
  // The fisheye is suppressed while dragging (dock.fisheyeActive turns off,
  // cells use the base flow layout in Dock.qml's cellPos), which is both
  // what lets a cell slide under the pointer and dash2dock's own _dragging
  // noAnimation mode.
  DragHandler {
    id: dragHandler
    enabled: !cell.isDivider && !cell.sweeping
    target: null
    xAxis.enabled: !(cell.holdMenu && cell.dock.vertical)
    yAxis.enabled: !(cell.holdMenu && !cell.dock.vertical)

    // `active` going false is not always "the user let go": this press can be
    // taken over by the menu (holdMenu flips the axes, sweeping disables the
    // handler outright), which ends the gesture mid-press. Committing on those
    // would write a reorder nobody asked for, so a press that became a menu
    // gesture is dropped and only a plain release commits.
    onActiveChanged: {
      if (active) {
        cell.dock.beginDrag(cell, centroid.scenePressPosition.x, centroid.scenePressPosition.y)
      } else if (cell.holdMenu || cell.sweeping) {
        cell.dock.cancelDrag()
      } else {
        cell.dock.endDrag()
      }
    }

    onCentroidChanged: if (active) cell.dock.updateDrag(cell, centroid.scenePosition.x, centroid.scenePosition.y)
  }

  property bool holdMenu: false   // this press opened the menu
  property bool sweeping: false   // and the pointer has crossed into menu territory

  HoverHandler {
    id: iconHover
    enabled: !cell.isRule
    cursorShape: Qt.PointingHandCursor

    onHoveredChanged: {
      if (hovered) cell.dock.onIconHovered(cell)
      else cell.dock.onIconLeft(cell)
      if (cell.dock.dragging || cell.dock.keyNav) return
      if (hovered) {
        cell.dock.hoveredLabel = cell.label
        var c = cell.mapToItem(null, cell.width / 2, cell.height / 2)
        cell.dock.hoveredCenter = cell.dock.vertical ? c.y : c.x
      } else {
        if (cell.dock.hoveredLabel === cell.label) cell.dock.hoveredLabel = ""
      }
    }

    Component.onDestruction: if (hovered && cell.dock.hoveredLabel === cell.label) cell.dock.hoveredLabel = ""
  }

  // Click: toggle-minimize. A running and focused app minimizes; a running
  // but unfocused one focuses its most-recently-used window; not running
  // launches. This is the dash2dock activate() model.
  TapHandler {
    enabled: !cell.isRule
    onTapped: if (!pinHover.hovered) cell.dock.activate(cell.modelData, cell.entry)

    // Click-and-hold is the trackpad-friendly route to the context menu
    // (macOS dock behaviour). Qt suppresses `tapped` on the release that
    // follows a long press, so holding never also launches.
    longPressThreshold: 0.5
    onLongPressed: {
      if (pinHover.hovered || cell.dock.dragging) return
      cell.dock.openMenu(cell)
      cell.holdMenu = cell.dock.menuOpen && cell.dock.menuIndex === cell.index
    }
  }

  // Middle-click, and Ctrl+click for the trackpad crowd (the dock layer
  // surface takes no keyboard focus, so Ctrl arrives unpressed; both are
  // here for whichever input lands). Both open a new window of the app.
  // Exception: middle-click on the Apps icon opens the Omarchy menu.
  // A file dragged in from a file manager or browser.
  DropArea {
    id: fileDrop
    anchors.fill: parent
    enabled: !cell.isRule
    readonly property bool ready: containsDrag && cell.dock.acceptsFiles(cell.modelData, cell.entry)
    property bool counted: false
    onContainsDragChanged: {
      if (containsDrag === counted) return
      counted = containsDrag
      cell.dock.fileHovers += containsDrag ? 1 : -1
      if (containsDrag) cell.dock.hoveredLabel = ready
        ? (cell.isTrash ? "Move to trash" : "Open with " + cell.label) : cell.label
      else cell.dock.hoveredLabel = ""
      var c = cell.mapToItem(null, cell.width / 2, cell.height / 2)
      cell.dock.hoveredCenter = cell.dock.vertical ? c.y : c.x
    }
    Component.onDestruction: if (counted) cell.dock.fileHovers -= 1
    onEntered: function(drag) { drag.accepted = drag.hasUrls && cell.dock.acceptsFiles(cell.modelData, cell.entry) }
    onDropped: function(drop) {
      if (cell.dock.dropFiles(cell.modelData, cell.entry, drop.urls)) drop.accept(Qt.CopyAction)
      else drop.accepted = false
    }
    Rectangle {
      visible: fileDrop.ready
      anchors.fill: parent
      anchors.margins: -Style.space(3)
      radius: Math.round(width * 0.24)
      color: Util.alpha(Commons.Color.accent, 0.22)
      border.width: 2
      border.color: Commons.Color.accent
    }
  }

  TapHandler {
    enabled: !cell.isRule
    acceptedButtons: Qt.MiddleButton
    onTapped: {
      if (cell.isApps) {
        Util.execDetached("omarchy-menu")
      } else {
        cell.dock.launchNewWindow(cell.modelData, cell.entry)
      }
    }
  }

  // Scroll over an icon cycles its windows (dash2dock's scroll-ccycle).
  // Steps accumulate across quiet deltas; each full step activates the next
  // window, and a transient label names it. With one window or a launch-only
  // icon, scrolling still pulses the label.
  WheelHandler {
    id: wheel
    enabled: !cell.isRule
    property real accum: 0

    onWheel: function(event) {
      var d = event.angleDelta.y || event.angleDelta.x
      if (d === 0) return
      wheel.accum += d / 120
      var steps = Math.trunc(wheel.accum)
      if (steps === 0) return
      wheel.accum -= steps
      cell.dock.cycleWindows(cell, steps)
    }
  }

  // Cross-axis sweep into the menu: with the menu up and the button still
  // down, motion past the card's inward face folds the menu off so the
  // pointer can run into it. (The PopupCard-style click-and-hold sweep
  // across the menu rows is dropped — a plain click moves the pointer and
  // this keeps the menu from swallowing the hold's release.) Simplified
  // from the parent dock: no row-wise sweep, just disable the drag past
  // the card face.
  PointHandler {
    id: holdPoint
    enabled: !cell.isRule
    acceptedButtons: Qt.LeftButton

    onPointChanged: {
      if (!active || !cell.holdMenu || cell.dock.dragging) return
      var win = cell.QsWindow.window
      if (!win) return
      var p = win.contentItem.mapFromItem(null, point.scenePosition.x, point.scenePosition.y)
      if (cell.dock.menuSweep(cell, win, p.x, p.y)) cell.sweeping = true
    }

    onActiveChanged: {
      if (active) return
      cell.holdMenu = false
      cell.sweeping = false
    }
  }

  // Pin badge: running-section items only, revealed by hover. One click
  // writes the item into items[] through the configurator CLI, and the
  // config reload moves the icon left of the divider — where it now stays.
  Rectangle {
    id: pinBadge
    readonly property bool shown: cell.isRunning && iconHover.hovered && !cell.dock.dragging
    visible: opacity > 0
    opacity: shown ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: cell.dock.fadeMs } }

    width: Math.max(15, Math.round(cell.dock.slot * 0.4))
    height: width
    radius: width / 2
    anchors.right: art.right
    anchors.top: art.top
    anchors.rightMargin: Math.round(-width * 0.2)
    anchors.topMargin: Math.round(-height * 0.2)
    color: pinHover.hovered ? Commons.Color.accent : Util.alpha(Commons.Color.accent, 0.9)
    border.width: 1
    border.color: Commons.Color.popups.background

    Text {
      anchors.centerIn: parent
      text: "󰐃"
      color: Commons.Color.popups.background
      font.family: Style.font.resolvedFamily
      font.pixelSize: Math.round(parent.width * 0.62)
    }

    HoverHandler { id: pinHover; enabled: pinBadge.shown }
    TapHandler {
      enabled: pinBadge.shown
      onTapped: cell.dock.requestPin(cell.modelData)
    }
  }

  // Separate handler, left at the default (passive) gesture policy — the
  // old right-click menu died because ReleaseWithinBounds takes an
  // exclusive grab and starved the per-icon tap handlers.
  TapHandler {
    enabled: !cell.isRule
    acceptedButtons: Qt.RightButton
    onTapped: {
      cell.dock.openMenu(cell)
    }
  }

  // The running indicator: lit for any item with a live window — pinned or
  // not. "dot", "line" and "dots" (one per window, up to three) are the
  // shapes; "none" turns it off. Ink is the accent or the text colour
  // (indicatorColor); it sits on the side facing the screen edge, or with
  // indicatorPosition "inner" the side facing the desktop. The focused app
  // lights brighter, and with focusHighlight "indicator"/"both" its mark
  // stretches too. It lives inside the slot, so lighting up never reflows
  // the dock.
  Item {
    id: indicator
    readonly property string style: cell.dock.runningIndicator
    readonly property bool line: style === "line"
    readonly property bool stretch: cell.focusedApp
      && (cell.dock.focusHighlight === "indicator" || cell.dock.focusHighlight === "both")
    readonly property int marks: style === "dots" ? Math.min(3, cell.wins.length) : 1
    readonly property int markAlong: line
      ? Math.round(cell.dock.slot * (stretch ? 0.6 : 0.38))
      : (style === "dots" ? 5 : (stretch ? 14 : 6))
    readonly property int across: line ? 2 : 3
    readonly property int spacing: 3
    readonly property int along: marks * markAlong + (marks - 1) * spacing
    // Edge-facing side unless "inner".
    readonly property bool farSide: cell.dock.indicatorInner
      ? (cell.dock.edge === "bottom" || cell.dock.edge === "right")
      : (cell.dock.edge === "top" || cell.dock.edge === "left")

    visible: !cell.isRule && style !== "none" && cell.wins.length > 0
    opacity: cell.presence
    width:  cell.dock.vertical ? across : along
    height: cell.dock.vertical ? along : across
    x: cell.dock.vertical
      ? (farSide ? 2 : parent.width - width - 2)
      : Math.round((parent.width - width) / 2)
    y: cell.dock.vertical
      ? Math.round((parent.height - height) / 2)
      : (farSide ? 2 : parent.height - height - 2)
    Behavior on width { NumberAnimation { duration: cell.dock.fadeMs; easing.type: Easing.OutCubic } }
    Behavior on height { NumberAnimation { duration: cell.dock.fadeMs; easing.type: Easing.OutCubic } }

    Repeater {
      model: indicator.marks
      Rectangle {
        required property int index
        readonly property int offset: index * (indicator.markAlong + indicator.spacing)
        x: cell.dock.vertical ? 0 : offset
        y: cell.dock.vertical ? offset : 0
        width:  cell.dock.vertical ? indicator.across : indicator.markAlong
        height: cell.dock.vertical ? indicator.markAlong : indicator.across
        radius: indicator.line ? 1 : Math.min(width, height) / 2
        color: cell.focusedApp ? cell.dock.indicatorColor : Util.alpha(cell.dock.indicatorColor, 0.45)
        Behavior on color { ColorAnimation { duration: cell.dock.fadeMs } }
      }
    }
  }

  // Unread-notification badge, top-right in the theme's urgent colour (the
  // macOS place for it). Like the window count it yields to the pin badge.
  Rectangle {
    id: notifBadge
    readonly property bool shown: !cell.isRule && cell.badge > 0 && !pinBadge.shown
    visible: opacity > 0
    opacity: shown ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: cell.dock.fadeMs } }

    // badgeStyle "dot": a small plain dot, no number.
    height: cell.dock.badgeDot ? Math.max(8, Math.round(cell.dock.slot * 0.22))
                               : Math.max(14, Math.round(cell.dock.slot * 0.32))
    width: cell.dock.badgeDot ? height
      : Math.max(height, Math.round(notifText.implicitWidth + height * 0.45))
    radius: height / 2
    anchors.right: art.right
    anchors.top: art.top
    anchors.rightMargin: Math.round(-height * (cell.dock.badgeDot ? 0.05 : 0.2))
    anchors.topMargin: Math.round(-height * (cell.dock.badgeDot ? 0.05 : 0.2))
    color: cell.dock.badgeColor
    border.width: 1
    border.color: Commons.Color.popups.background

    Text {
      id: notifText
      visible: !cell.dock.badgeDot
      anchors.centerIn: parent
      text: cell.badge > 99 ? "99+" : String(cell.badge)
      color: Commons.Color.popups.background
      font.family: Style.font.resolvedFamily
      font.pixelSize: Math.round(parent.height * 0.68)
      font.bold: true
    }
  }

  // Count badge on grouped icons. It shares the top-right corner with the
  // pin badge, which only exists on hover — so the count yields to it then —
  // and moves to the top-left while a notification badge holds the corner.
  Rectangle {
    readonly property bool shown: !cell.isRule && cell.wins.length > 1 && !pinBadge.shown
    visible: opacity > 0
    opacity: shown ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: cell.dock.fadeMs } }

    height: Math.max(14, Math.round(cell.dock.slot * 0.32))
    width: Math.max(height, Math.round(countText.implicitWidth + height * 0.45))
    radius: height / 2
    x: notifBadge.shown
      ? art.x - Math.round(height * 0.2)
      : art.x + art.width - width + Math.round(height * 0.2)
    anchors.top: art.top
    anchors.topMargin: Math.round(-height * 0.2)
    color: Commons.Color.accent
    border.width: 1
    border.color: Commons.Color.popups.background

    Text {
      id: countText
      anchors.centerIn: parent
      text: cell.wins.length
      color: Commons.Color.popups.background
      font.family: Style.font.resolvedFamily
      font.pixelSize: Math.round(parent.height * 0.68)
      font.bold: true
    }
  }
}
