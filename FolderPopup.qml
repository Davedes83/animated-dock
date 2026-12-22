import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons

// A folder, fanned out: its apps in a small grid beside the dock. Click one to
// open it; right-click takes it out of the folder.
PopupWindow {
  id: folder

  required property var dock

  property var item: null
  property var anchorCell: null
  property bool open: false
  readonly property var apps: item && Array.isArray(item.items) ? item.items : []

  // Keyboard, handed on by the dock while it has it.
  property int keyIndex: -1
  function keyPressed(event) {
    var k = event.key
    var n = folder.apps.length
    if (k === Qt.Key_Escape) folder.close()
    else if (k === Qt.Key_Right || k === Qt.Key_Tab) folder.keyIndex = (folder.keyIndex + 1) % n
    else if (k === Qt.Key_Left || k === Qt.Key_Backtab) folder.keyIndex = (Math.max(0, folder.keyIndex) + n - 1) % n
    else if (k === Qt.Key_Down) folder.keyIndex = Math.min(n - 1, folder.keyIndex + folder.columns)
    else if (k === Qt.Key_Up) folder.keyIndex = Math.max(0, folder.keyIndex - folder.columns)
    else if ((k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) && folder.keyIndex >= 0) folder.run(folder.keyIndex)
    else if (k >= Qt.Key_1 && k <= Qt.Key_9 && k - Qt.Key_1 < n) folder.run(k - Qt.Key_1)
  }

  function toggleFor(cell) {
    if (folder.open && folder.anchorCell === cell) { folder.close(); return }
    folder.anchorCell = cell
    folder.item = dock.displayItems[cell.index]   // the item itself, not Qt's copy of it
    folder.keyIndex = dock.keyNav ? 0 : -1
    if (folder.open) { folder.anchor.updateAnchor(); return }
    folder.open = true
    folder.dock.holdForPopup()
  }
  function close() {
    if (!folder.open) return
    folder.open = false
    folder.dock.popupReleased()
  }
  function forget(cell) {
    if (folder.anchorCell !== cell) return
    folder.close()
    folder.anchorCell = null
  }
  function run(index) {
    var app = folder.apps[index]
    folder.close()
    folder.dock.endKeys()
    if (app) folder.dock.activate(app, folder.dock.desktopEntry(app))
  }

  visible: open
  color: "transparent"

  readonly property int pad: Style.space(12)
  readonly property int iconSize: Math.max(Style.space(36), Math.min(dock.slot, Style.space(56)))
  readonly property int cellW: iconSize + Style.space(32)
  readonly property int cellH: iconSize + Style.font.caption + Style.space(26)
  readonly property int columns: Math.max(1, Math.min(4, apps.length <= 4 ? apps.length : Math.ceil(Math.sqrt(apps.length))))
  readonly property int gridW: Math.max(columns * cellW, Style.space(150))
  implicitWidth: Math.round(gridW + (pad + panel.room) * 2)
  implicitHeight: Math.round(body.implicitHeight + (pad + panel.room) * 2)
  mask: Region { item: panel.card }

  HyprlandFocusGrab {
    active: folder.open
    windows: {
      var out = [folder]
      var w = folder.anchorCell ? folder.anchorCell.QsWindow.window : null
      if (w) out.push(w)
      return out
    }
    onCleared: folder.close()
  }

  anchor {
    adjustment: PopupAdjustment.Slide
    edges: Edges.Top | Edges.Left
    gravity: folder.dock.popupGravity
    window: folder.anchorCell ? folder.anchorCell.QsWindow.window : null
    onAnchoring: {
      var target = folder.anchorCell
      var window = target ? target.QsWindow.window : null
      if (!window) return
      var p = folder.dock.popupAnchorPoint(target, window, folder.implicitWidth, folder.implicitHeight, panel.room)
      anchor.rect.x = p.x
      anchor.rect.y = p.y
      anchor.rect.width = 1
      anchor.rect.height = 1
    }
  }

  PopupPanel {
    id: panel
    shown: folder.open
    origin: folder.dock.popupOrigin
    bounce: folder.dock.motionBounce
    pace: folder.dock.motionPace

    Column {
      id: body
      x: folder.pad
      y: folder.pad
      width: folder.gridW
      spacing: Style.spacing.sm

      Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        text: folder.item ? folder.dock.itemLabel(folder.item, null) : ""
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: Commons.Color.popups.text
        font.family: Style.font.resolvedFamily
        font.pixelSize: Style.font.bodySmall
        font.weight: Font.DemiBold
      }

      Grid {
        anchors.horizontalCenter: parent.horizontalCenter
        columns: folder.columns

        Repeater {
          model: folder.apps
          delegate: Item {
            id: app
            required property var modelData
            required property int index
            readonly property var entry: folder.dock.desktopEntry(modelData)
            readonly property bool running: folder.dock.windowsFor(modelData).length > 0
            readonly property string glyph: modelData.glyph ? String(modelData.glyph) : ""
            width: folder.cellW
            height: folder.cellH

            // Fan out from the dock, one after another.
            property real arrive: 0
            scale: 0.6 + 0.4 * arrive
            opacity: Math.min(1, arrive * 1.4)
            SequentialAnimation {
              running: folder.open
              onRunningChanged: if (!folder.open) app.arrive = 0
              PropertyAction { target: app; property: "arrive"; value: 0 }
              PauseAnimation { duration: Style.duration(Math.min(app.index, 8) * 28) }
              NumberAnimation {
                target: app; property: "arrive"; to: 1
                duration: Style.duration(Math.round(200 * folder.dock.motionPace))
                easing.type: Easing.OutBack
                easing.overshoot: folder.dock.motionBounce
              }
            }

            Rectangle {
              anchors.fill: parent
              anchors.margins: Style.space(2)
              radius: panel.innerRadius(folder.pad)
              color: Commons.Color.popups.text
              opacity: appTap.pressed || folder.keyIndex === app.index ? 0.16 : appHover.hovered ? 0.09 : 0
              Behavior on opacity { NumberAnimation { duration: Style.duration(90) } }
            }
            Item {
              id: art
              anchors.horizontalCenter: parent.horizontalCenter
              y: Style.space(8)
              width: folder.iconSize
              height: folder.iconSize
              TintedIcon {
                visible: app.glyph === ""
                anchors.fill: parent
                source: app.glyph === "" ? folder.dock.itemIcon(app.modelData, app.entry) : ""
                sourceOversample: folder.iconSize * 2
                tinted: folder.dock.itemTinted(app.modelData)
                ink: Commons.Color.popups.text
              }
              Text {
                visible: app.glyph !== ""
                anchors.centerIn: parent
                text: app.glyph
                color: Commons.Color.popups.text
                font.family: Style.font.resolvedFamily
                font.pixelSize: Math.round(folder.iconSize * 0.62)
              }
            }
            Text {
              anchors.top: art.bottom
              anchors.topMargin: Style.space(6)
              x: Style.space(4)
              width: parent.width - Style.space(8)
              horizontalAlignment: Text.AlignHCenter
              text: folder.dock.itemLabel(app.modelData, app.entry)
              textFormat: Text.PlainText
              elide: Text.ElideRight
              color: Util.alpha(Commons.Color.popups.text, 0.85)
              font.family: Style.font.resolvedFamily
              font.pixelSize: Style.font.caption
            }
            Rectangle {
              visible: app.running
              anchors.horizontalCenter: parent.horizontalCenter
              y: parent.height - Style.space(6)
              width: Style.space(5)
              height: Style.space(3)
              radius: height / 2
              color: Commons.Color.accent
            }
            HoverHandler { id: appHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { id: appTap; onTapped: folder.run(app.index) }
            TapHandler {
              acceptedButtons: Qt.RightButton
              onTapped: {
                var from = folder.item
                folder.close()
                folder.dock.takeFromFolder(from, app.index)
              }
            }
          }
        }
      }

      Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        text: "Right-click to take out"
        wrapMode: Text.WordWrap
        color: Util.alpha(Commons.Color.popups.text, 0.45)
        font.family: Style.font.resolvedFamily
        font.pixelSize: Style.font.caption
      }
    }
  }
}
