import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons

// Thumbnails of an open app's windows, shown above its icon after the pointer
// rests there. Moving to another open app switches it; the pointer can travel
// into the preview to pick or close a window. It takes no input grab, so the
// rest of the desktop stays clickable, and it holds the dock up while open.
PopupWindow {
  id: preview

  required property var dock

  property var item: null
  property var anchorCell: null
  property var pending: null
  property bool open: false

  // Snapshotted by reference, as in ContextMenu: windowsFor() allocates a
  // fresh array each time, which would restart every capture.
  property var wins: []
  readonly property var player: open && anchorCell ? dock.playerFor(item, anchorCell.entry) : null
  readonly property var liveWins: open && item ? dock.windowsFor(item) : []
  onLiveWinsChanged: {
    if (!open || dock.sameWindows(wins, liveWins)) return
    if (liveWins.length === 0) preview.close()
    else wins = liveWins.slice()
  }

  function enter(cell) {
    leaveTimer.stop()
    if (dock.windowsFor(cell.modelData).length === 0) {
      preview.pending = null
      openTimer.stop()
      if (preview.open) leaveTimer.restart()
      return
    }
    if (preview.open && preview.anchorCell === cell) {
      preview.pending = null
      openTimer.stop()
      return
    }
    preview.pending = cell
    openTimer.interval = preview.open ? 120 : 450
    openTimer.restart()
  }

  function leave(cell) {
    if (preview.pending === cell) {
      preview.pending = null
      openTimer.stop()
    }
    if (preview.open && !popupHover.hovered) leaveTimer.restart()
  }

  function openFor(cell) {
    var next = dock.windowsFor(cell.modelData)
    if (next.length === 0) return
    preview.pending = null
    preview.anchorCell = cell
    preview.item = cell.modelData
    preview.wins = next.slice()
    if (preview.open) {
      preview.anchor.updateAnchor()
      return
    }
    preview.open = true
    preview.dock.holdForPopup()
  }

  function close() {
    openTimer.stop()
    leaveTimer.stop()
    preview.pending = null
    if (!preview.open) return
    preview.open = false
    preview.wins = []
    preview.dock.popupReleased()
  }

  // The dock is dropping a cell (its app closed, or the row was rebuilt).
  function forget(cell) {
    if (preview.pending === cell || preview.anchorCell === cell) preview.close()
    if (preview.anchorCell === cell) preview.anchorCell = null
  }

  Timer {
    id: openTimer
    onTriggered: if (preview.pending && !preview.dock.dragging) preview.openFor(preview.pending)
  }

  // Long enough to cross the gap between the icon and the preview.
  Timer {
    id: leaveTimer
    interval: 350
    onTriggered: if (!popupHover.hovered) preview.close()
  }

  visible: open
  color: "transparent"

  readonly property int pad: Style.space(10)

  implicitWidth: Math.max(1, Math.round(column.width + (pad + panel.room) * 2))
  implicitHeight: Math.max(1, Math.round(column.implicitHeight + (pad + panel.room) * 2))
  mask: Region { item: panel.card }
  onImplicitWidthChanged: if (open) anchor.updateAnchor()
  onImplicitHeightChanged: if (open) anchor.updateAnchor()

  anchor {
    adjustment: PopupAdjustment.Slide
    edges: Edges.Top | Edges.Left
    gravity: preview.dock.popupGravity
    window: preview.anchorCell ? preview.anchorCell.QsWindow.window : null

    onAnchoring: {
      var target = preview.anchorCell
      var window = target ? target.QsWindow.window : null
      if (!window) return
      var p = preview.dock.popupAnchorPoint(target, window, preview.implicitWidth, preview.implicitHeight, panel.room)
      anchor.rect.x = p.x
      anchor.rect.y = p.y
      anchor.rect.width = 1
      anchor.rect.height = 1
    }
  }

  PopupPanel {
    id: panel
    shown: preview.open
    bounce: preview.dock.motionBounce
    pace: preview.dock.motionPace
    origin: preview.dock.popupOrigin

    HoverHandler {
      id: popupHover
      onHoveredChanged: {
        if (hovered) leaveTimer.stop()
        else if (preview.open) leaveTimer.restart()
      }
    }

    Column {
      id: column
      x: preview.pad
      y: preview.pad
      width: Math.max(thumbs.width, preview.player ? Style.space(240) : 0)
      spacing: Style.spacing.sm

      WindowThumbs {
        id: thumbs
        anchors.horizontalCenter: parent.horizontalCenter
        wins: preview.wins
        // Filled before the popup maps, so it is placed at its real size: one
        // that grows after mapping is left floating away from the dock.
        live: preview.wins.length > 0
        thumbW: Style.space(210)
        thumbH: Style.space(132)
        onPicked: function(t) {
          preview.close()
          if (t) t.activate()
        }
        // The preview stays for the app's other windows; losing the last
        // one closes it (onLiveWinsChanged).
        onCloseRequested: function(t) { if (t) t.close() }
      }

      MediaBar {
        visible: preview.player !== null
        width: parent.width
        player: preview.player
      }
      Text {
        visible: preview.wins.length > thumbs.maxCount
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        text: "+" + (preview.wins.length - thumbs.maxCount) + " more"
        color: Util.alpha(Commons.Color.popups.text, 0.6)
        font.family: Style.font.resolvedFamily
        font.pixelSize: Style.font.caption
      }
    }
  }
}
