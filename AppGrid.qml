import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The dock's own app grid, opened from the Menu icon: every installed app,
// narrowed as you type, laid out, coloured and iconed like Omarchy's own app
// grid. Click (or Enter) launches an app; drag one out of the grid onto the
// dock to pin it at that spot.
//
// Omarchy's grid can only drop into Omarchy's built-in dock, so the animated
// dock carries this one. It is a full-screen overlay on one output: the card
// sits in the middle over a scrim, and while an app is dragged both fade away
// so the dock (held open meanwhile) shows a gap where it lands.
PanelWindow {
  id: grid

  property var dock: null
  property bool open: false
  property string screenName: ""
  property string query: ""
  property int selectedIndex: 0
  property var apps: []

  // An app being dragged toward the dock, and where the pointer is (window
  // coordinates, which on this full-screen surface are the output's own).
  property bool dragging: false
  property var dragApp: null
  property point dragPoint: Qt.point(0, 0)

  // The "drag to pin" hint shows for a moment each time the grid opens.
  property bool hintShown: false

  readonly property var targetScreen: {
    var screens = Quickshell.screens || []
    for (var i = 0; i < screens.length; i++)
      if (String(screens[i].name || "") === grid.screenName) return screens[i]
    return screens.length > 0 ? screens[0] : null
  }

  // Omarchy's app grid measurements, so the two are the same size.
  readonly property int iconSize: Math.round(56 * Style.fontScale)
  readonly property int labelHeight: Math.ceil(labelMetrics.height) * 2
  readonly property int versionHeight: Math.ceil(captionMetrics.height)
  readonly property int cellGutter: Style.spacing.sm
  readonly property int cellPadding: Style.spacing.lg
  readonly property int cellWidth: Math.round(iconSize * 2.2)
  readonly property int cellHeight: cellPadding * 2 + iconSize + Style.spacing.md + labelHeight + Style.spacing.xs + versionHeight
  readonly property int maxColumns: 7
  readonly property int visibleRows: 4
  readonly property int borderWidth: Math.max(1, Style.space(2))
  readonly property int contentMargin: Style.spacing.panelPadding
  readonly property int inset: contentMargin + borderWidth
  readonly property int headerHeight: Math.max(Style.space(36), Style.font.heading + Style.spacing.controlPaddingY * 2)
  readonly property int headerSpacing: Style.spacing.xl
  readonly property int screenMargin: Style.space(40)
  readonly property int cardWidth: Math.min(width - screenMargin * 2, maxColumns * cellWidth + inset * 2)
  readonly property int columns: Math.max(1, Math.floor((cardWidth - inset * 2) / cellWidth))
  readonly property int gridWidth: columns * cellWidth
  readonly property int cardHeight: Math.min(height - screenMargin * 2, inset * 2 + headerHeight + headerSpacing + visibleRows * cellHeight)

  screen: targetScreen
  visible: open
  color: "transparent"
  exclusionMode: ExclusionMode.Ignore
  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }
  WlrLayershell.namespace: "omarchy-animated-dock-apps"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

  FontMetrics {
    id: labelMetrics
    font.family: Style.font.menuFamily
    font.pixelSize: Style.font.body
  }

  FontMetrics {
    id: captionMetrics
    font.family: Style.font.menuFamily
    font.pixelSize: Style.font.caption
  }

  // ------------------------------------------------------------- open/close

  function toggleOn(name) {
    if (grid.open) { grid.close(); return }
    grid.openOn(name)
  }

  function openOn(name) {
    grid.screenName = String(name || "")
    grid.query = ""
    search.text = ""
    grid.rebuild()
    if (grid.omarchyPath && !hideScan.running) hideScan.running = true
    if (!iconScan.running) iconScan.running = true
    grid.open = true
    grid.hintShown = true
    hintTimer.restart()
    if (grid.dock) grid.dock.appGridOpened()
    Qt.callLater(function() {
      search.forceActiveFocus()
      list.positionViewAtBeginning()
    })
  }

  function close() {
    if (!grid.open) return
    if (grid.dragging) grid.cancelDrag()
    grid.open = false
    hintTimer.stop()
    grid.hintShown = false
    if (grid.dock) grid.dock.appGridClosed()
  }

  Timer {
    id: hintTimer
    interval: 3000
    onTriggered: grid.hintShown = false
  }

  // ------------------------------------------------------------------ apps

  // Every visible desktop entry once, by name; a search keeps the entries
  // whose name, generic name, keywords or id contain it, the ones whose
  // name starts with it first.
  function rebuild() {
    var values = (DesktopEntries.applications && DesktopEntries.applications.values) || []
    var q = String(grid.query || "").trim().toLowerCase()
    var seen = ({})
    var out = []
    for (var i = 0; i < values.length; i++) {
      var e = values[i]
      if (!e || e.noDisplay) continue
      var id = String(e.id || "").replace(/\.desktop$/, "")
      if (!id || seen[id] || grid.hiddenIds[id] === true) continue
      seen[id] = true
      var name = String(e.name || id)
      var lower = name.toLowerCase()
      if (q !== "") {
        var keywords = e.keywords ? Array.prototype.slice.call(e.keywords).join(" ") : ""
        var hay = (lower + " " + String(e.genericName || "") + " " + keywords + " " + id).toLowerCase()
        if (hay.indexOf(q) < 0) continue
      }
      out.push({ id: id, name: name, icon: String(e.icon || ""), entry: e, lead: q !== "" && lower.indexOf(q) === 0 })
    }
    out.sort(function(a, b) {
      if (a.lead !== b.lead) return a.lead ? -1 : 1
      var x = a.name.toLowerCase(), y = b.name.toLowerCase()
      return x < y ? -1 : x > y ? 1 : 0
    })
    grid.apps = out
    grid.selectedIndex = 0
  }

  Connections {
    target: DesktopEntries
    function onApplicationsChanged() {
      if (grid.open) grid.rebuild()
      grid.rescanIcons()
    }
  }

  // The entries Omarchy's own launcher leaves out: its launcher.hides list
  // (helpers such as Foot Server) and whatever its desktop-entry scan marks
  // hidden (Hidden=, OnlyShowIn/NotShowIn). Both live in the Omarchy install;
  // without them (another distro, a moved file) only NoDisplay entries hide.
  readonly property string omarchyPath: Quickshell.env("OMARCHY_PATH") || ""
  property var configuredHides: ({})
  property var scannedHides: ({})
  readonly property var hiddenIds: {
    var out = ({})
    for (var a in configuredHides) out[a] = true
    for (var b in scannedHides) out[b] = true
    return out
  }

  function idList(text, field) {
    var out = ({})
    var lines = String(text || "").split(/\n/)
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i]
      if (field) {
        var parts = line.split("\t")
        if (parts[0] !== "hidden") continue
        line = parts[parts.length - 1]
      }
      var id = line.trim().replace(/\.desktop$/, "")
      if (id) out[id] = true
    }
    return out
  }

  FileView {
    path: grid.omarchyPath ? grid.omarchyPath + "/default/omarchy/launcher.hides" : ""
    printErrors: false
    onLoaded: { grid.configuredHides = grid.idList(text(), false); if (grid.open) grid.rebuild() }
  }

  Process {
    id: hideScan
    command: ["bash", "-c", 'f="$1/shell/services/desktop-entries.sh"; [ -f "$f" ] || exit 0; exec bash "$f" "$2"', "bash",
      grid.omarchyPath, [Quickshell.env("XDG_CURRENT_DESKTOP"), Quickshell.env("XDG_SESSION_DESKTOP"), Quickshell.env("DESKTOP_SESSION")]
        .filter(function(v) { return String(v || "") !== "" }).join(":")]
    stdout: StdioCollector {
      onStreamFinished: { grid.scannedHides = grid.idList(text, true); if (grid.open) grid.rebuild() }
    }
  }

  // ----------------------------------------------------------------- icons
  //
  // The same icons as Omarchy's grid: an index of app/device icon files
  // (the configurator's `icon-index`, which mirrors the shell's own scan), so
  // Omarchy's theme-tinted icons in ~/.local/share/icons win over the GTK
  // icon theme. Theme switches redraw those files in place, so their URLs
  // carry the icons revision to get past Qt's image cache.
  readonly property string home: Quickshell.env("HOME") || ""
  readonly property string userIconsPath: (Quickshell.env("XDG_DATA_HOME") || home + "/.local/share") + "/icons/"
  property var iconIndex: ({})
  property var pendingIndex: ({})
  property string iconsRevision: ""

  function indexIconLine(path) {
    var line = String(path || "").trim()
    if (!line) return
    var name = line.replace(/^.*\//, "").replace(/\.[^.]+$/, "")
    if (name && !Object.prototype.hasOwnProperty.call(grid.pendingIndex, name)) grid.pendingIndex[name] = line
  }

  Process {
    id: iconScan
    command: grid.dock ? ["bash", "-c", grid.dock.configCmd + " icon-index"] : ["true"]
    stdout: SplitParser { onRead: function(line) { grid.indexIconLine(line) } }
    onStarted: grid.pendingIndex = ({})
    onExited: grid.iconIndex = grid.pendingIndex
  }

  FileView {
    path: grid.home + "/.local/state/omarchy/current/icons.revision"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: grid.iconsRevision = String(text() || "").trim().split(/\s+/)[0] || ""
  }

  Component.onCompleted: iconScan.running = true

  // With `themedIcons` the dock shows these icons all the time, so the index
  // has to keep up between openings of the grid: a new app, a theme switch.
  function rescanIcons() {
    if (grid.dock && grid.dock.themedIcons && !iconScan.running) iconScan.running = true
  }
  onIconsRevisionChanged: rescanIcons()

  function iconSource(icon) {
    var value = String(icon || "")
    var revision = grid.iconsRevision
    function indexed(name) {
      var path = Object.prototype.hasOwnProperty.call(grid.iconIndex, name) ? grid.iconIndex[name] : ""
      if (!path) return ""
      return Util.fileUrl(path) + (path.indexOf(grid.userIconsPath) === 0 && revision ? "?theme=" + revision : "")
    }
    if (value.indexOf("file://") === 0 || value.indexOf("image://") === 0) return value
    if (value.charAt(0) === "/") return Util.fileUrl(value)
    if (value) {
      var found = indexed(value)
      if (found) return found
      var themed = Quickshell.iconPath(value, true)
      if (themed) return themed
    }
    return indexed("application-x-executable") || Quickshell.iconPath("application-x-executable", true)
  }

  function launch(app) {
    if (!app || !grid.dock) return
    grid.close()
    grid.dock.launchNew({ desktop: app.id }, app.entry)
  }

  function moveSelection(delta) {
    if (grid.apps.length === 0) return
    grid.selectedIndex = Math.max(0, Math.min(grid.apps.length - 1, grid.selectedIndex + delta))
    list.positionViewAtIndex(grid.selectedIndex, GridView.Contain)
  }

  // ------------------------------------------------------------------ drag

  function globalPoint(p) {
    var s = grid.targetScreen
    return Qt.point((s ? s.x : 0) + p.x, (s ? s.y : 0) + p.y)
  }

  function beginDrag(app, p) {
    grid.dragApp = app
    grid.dragPoint = p
    grid.dragging = true
    if (grid.dock) grid.dock.externalDragBegin()
    grid.moveDrag(p)
  }

  function moveDrag(p) {
    grid.dragPoint = p
    var g = grid.globalPoint(p)
    if (grid.dock) grid.dock.externalDragMove(grid.screenName, g.x, g.y)
  }

  // Dropped on the dock: pinned there, and the grid has done its job. Dropped
  // anywhere else: nothing happens and the grid comes back.
  function dropDrag(p) {
    var g = grid.globalPoint(p)
    var pinned = grid.dock && grid.dragApp
      ? grid.dock.externalDragDrop(grid.screenName, g.x, g.y, grid.dragApp.id) : false
    grid.dragging = false
    grid.dragApp = null
    if (pinned) grid.close()
  }

  function cancelDrag() {
    grid.dragging = false
    grid.dragApp = null
    if (grid.dock) grid.dock.externalDragEnd()
  }

  // ----------------------------------------------------------------- scene

  Rectangle {
    anchors.fill: parent
    color: Commons.Color.menu.scrim
    opacity: grid.dragging ? 0 : 1
    Behavior on opacity { NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic } }
  }

  // A click outside the card closes the grid.
  MouseArea {
    anchors.fill: parent
    enabled: grid.open && !grid.dragging
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
    onClicked: grid.close()
  }

  BorderSurface {
    id: card
    width: grid.cardWidth
    height: grid.cardHeight
    anchors.centerIn: parent
    radius: Style.cornerRadius
    color: Commons.Color.menu.background
    borderSpec: Border.surfaceSpec("menu", "border", Commons.Color.menu.border, grid.borderWidth)

    // Steps aside while an app is dragged out, so the dock shows through.
    opacity: grid.dragging ? 0 : 1
    Behavior on opacity { NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic } }

    // Swallows clicks on the card's padding so they don't reach the
    // close-on-outside-click area behind it.
    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
    }

    Column {
      width: grid.gridWidth
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      anchors.topMargin: grid.inset
      anchors.bottomMargin: grid.inset
      spacing: grid.headerSpacing

      Rectangle {
        x: grid.cellGutter
        width: parent.width - grid.cellGutter * 2
        height: grid.headerHeight
        radius: Style.cornerRadius
        color: Util.alpha(Commons.Color.menu.text, 0.06)

        TextInput {
          id: search
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.leftMargin: Style.spacing.controlPaddingX
          anchors.rightMargin: Style.spacing.controlPaddingX
          anchors.verticalCenter: parent.verticalCenter
          color: Commons.Color.menu.text
          selectionColor: Util.alpha(Commons.Color.accent, 0.4)
          font.family: Style.font.menuFamily
          font.pixelSize: Style.font.heading
          clip: true
          onTextChanged: {
            grid.query = text
            grid.rebuild()
          }

          Text {
            visible: search.text === ""
            anchors.verticalCenter: parent.verticalCenter
            text: "Search apps…"
            color: Commons.Color.menu.text
            opacity: 0.58
            font: search.font
          }

          Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Escape) {
              if (search.text !== "") search.text = ""
              else grid.close()
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
              if (grid.apps.length > 0) grid.launch(grid.apps[grid.selectedIndex])
            } else if (event.key === Qt.Key_Down) {
              grid.moveSelection(grid.columns)
            } else if (event.key === Qt.Key_Up) {
              grid.moveSelection(-grid.columns)
            } else if (event.key === Qt.Key_Right || (event.key === Qt.Key_Tab && !(event.modifiers & Qt.ShiftModifier))) {
              grid.moveSelection(1)
            } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Backtab) {
              grid.moveSelection(-1)
            } else if (event.key === Qt.Key_PageDown) {
              grid.moveSelection(grid.columns * grid.visibleRows)
            } else if (event.key === Qt.Key_PageUp) {
              grid.moveSelection(-grid.columns * grid.visibleRows)
            } else {
              return
            }
            event.accepted = true
          }
        }
      }

      Item {
        width: parent.width
        height: parent.height - grid.headerHeight - parent.spacing

        GridView {
          id: list
          anchors.fill: parent
          model: grid.apps
          clip: true
          cellWidth: grid.cellWidth
          cellHeight: grid.cellHeight
          boundsBehavior: Flickable.StopAtBounds

          // Mouse wheels use the grid's own scrolling; touchpads scroll by
          // their pixel deltas, as in Omarchy's grid.
          WheelHandler {
            acceptedDevices: PointerDevice.TouchPad
            target: null
            onWheel: function(event) {
              var bottom = list.originY + Math.max(0, list.contentHeight - list.height)
              list.contentY = Math.max(list.originY, Math.min(bottom, list.contentY - event.pixelDelta.y * Style.touchpadScrollFactor))
            }
          }

          delegate: Item {
            id: cell
            required property var modelData
            required property int index

            width: grid.cellWidth
            height: grid.cellHeight

            readonly property bool selected: cell.index === grid.selectedIndex
            readonly property bool pinned: grid.dock ? grid.dock.isPinnedDesktop(cell.modelData.id) : false
            readonly property bool lifted: grid.dragging && grid.dragApp && grid.dragApp.id === cell.modelData.id
            property point pressPoint
            // A press that wanders is a drag in the making, not a click.
            property bool moved: false

            Image {
              id: icon
              anchors.horizontalCenter: parent.horizontalCenter
              y: grid.cellPadding
              width: grid.iconSize
              height: grid.iconSize
              sourceSize: Qt.size(grid.iconSize * 2, grid.iconSize * 2)
              source: grid.iconSource(cell.modelData.icon)
              fillMode: Image.PreserveAspectFit
              asynchronous: false
              smooth: true
              mipmap: true
              opacity: cell.lifted ? 0.3 : 1
            }

            // Already in the dock.
            Rectangle {
              visible: cell.pinned
              width: Math.max(4, Style.space(6))
              height: width
              radius: width / 2
              anchors.horizontalCenter: icon.horizontalCenter
              anchors.top: icon.bottom
              anchors.topMargin: Math.round((Style.spacing.md - height) / 2)
              color: Commons.Color.accent
            }

            // The selection marks the app's name, not the whole cell.
            Rectangle {
              anchors.centerIn: label
              width: Math.min(cell.width - grid.cellGutter * 2, label.contentWidth + Style.spacing.md * 2)
              height: label.contentHeight + Style.spacing.xs * 2
              radius: Style.cornerRadius
              color: cell.selected ? Commons.Color.menu.selectedBackground : "transparent"
            }

            Text {
              id: label
              anchors.top: icon.bottom
              anchors.topMargin: Style.spacing.md
              anchors.horizontalCenter: parent.horizontalCenter
              width: parent.width - (grid.cellGutter + Style.spacing.md) * 2
              textFormat: Text.PlainText
              text: cell.modelData.name
              color: cell.selected ? Commons.Color.menu.selectedText : Commons.Color.menu.text
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.body
              horizontalAlignment: Text.AlignHCenter
              verticalAlignment: Text.AlignTop
              wrapMode: Text.Wrap
              maximumLineCount: 2
              elide: Text.ElideRight
            }

            MouseArea {
              id: area
              anchors.fill: parent
              hoverEnabled: true
              acceptedButtons: Qt.LeftButton
              // The grid would otherwise take a dragging press for a scroll.
              preventStealing: true
              cursorShape: grid.dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor

              onContainsMouseChanged: if (containsMouse && !grid.dragging) grid.selectedIndex = cell.index
              onPressed: function(mouse) {
                cell.moved = false
                cell.pressPoint = Qt.point(mouse.x, mouse.y)
              }
              onPositionChanged: function(mouse) {
                if (!(area.pressedButtons & Qt.LeftButton)) return
                if (!cell.moved && Math.hypot(mouse.x - cell.pressPoint.x, mouse.y - cell.pressPoint.y) > Style.space(4)) cell.moved = true
                if (!cell.moved) return
                var p = area.mapToItem(null, mouse.x, mouse.y)
                if (!grid.dragging) grid.beginDrag(cell.modelData, p)
                else grid.moveDrag(p)
              }
              onReleased: function(mouse) {
                if (grid.dragging) grid.dropDrag(area.mapToItem(null, mouse.x, mouse.y))
              }
              onCanceled: if (grid.dragging) grid.cancelDrag()
              onClicked: function(mouse) {
                if (cell.moved) return
                grid.selectedIndex = cell.index
                grid.launch(cell.modelData)
              }
            }
          }
        }

        Text {
          anchors.centerIn: parent
          visible: grid.apps.length === 0
          textFormat: Text.PlainText
          text: "No apps match \u201c" + grid.query + "\u201d"
          color: Commons.Color.menu.text
          opacity: 0.7
          font.family: Style.font.menuFamily
          font.pixelSize: Style.font.title
        }
      }
    }

    // Shown for three seconds each time the grid opens, then fades away.
    Rectangle {
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: parent.bottom
      anchors.bottomMargin: grid.inset + Style.spacing.md
      width: hintText.implicitWidth + Style.spacing.xl * 2
      height: hintText.implicitHeight + Style.spacing.sm * 2
      radius: height / 2
      color: Commons.Color.menu.background
      border.width: 1
      border.color: Util.alpha(Commons.Color.menu.text, 0.15)
      opacity: grid.hintShown ? 1 : 0
      visible: opacity > 0
      Behavior on opacity { NumberAnimation { duration: Style.duration(600); easing.type: Easing.InOutQuad } }

      Text {
        id: hintText
        anchors.centerIn: parent
        text: "Drag an app onto the dock to pin it there"
        color: Commons.Color.menu.text
        opacity: 0.8
        font.family: Style.font.menuFamily
        font.pixelSize: Style.font.caption
      }
    }
  }

  // The dragged app's icon follows the pointer.
  Image {
    visible: grid.dragging
    width: grid.dock ? grid.dock.slot : grid.iconSize
    height: width
    x: grid.dragPoint.x - width / 2
    y: grid.dragPoint.y - height / 2
    opacity: 0.9
    sourceSize: Qt.size(width * 2, height * 2)
    source: grid.dragApp ? grid.iconSource(grid.dragApp.icon) : ""
    fillMode: Image.PreserveAspectFit
    smooth: true
    mipmap: true
  }
}
