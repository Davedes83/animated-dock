import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A settings row: title and a muted one-line explanation on the left, the
// shell's own switch on the right. The whole row is the click target.
//
// `stored` is the value in shell.json. A click flips the switch at once
// (`pending`) and asks for the write; when the shell reloads the config,
// `stored` catches up and the local flip count resets. `reset()` snaps a
// flip back when a write is cancelled (the taskbar-sync confirmation).
Item {
  id: root

  required property bool stored

  property int flips: 0
  readonly property bool pending: (flips % 2 === 1) ? !stored : stored

  signal requestWrite(bool value)

  property string label: ""
  property string description: ""
  property color foreground: Commons.Color.popups.text
  property color accent: Commons.Color.accent

  implicitHeight: Math.max(texts.implicitHeight, toggle.implicitHeight)

  onStoredChanged: root.flips = 0

  function reset() { root.flips = 0 }

  // A write that never lands (refused, failed) puts the switch back.
  Timer { id: unanswered; interval: 6000; onTriggered: root.flips = 0 }

  function flip() {
    root.flips++
    unanswered.restart()
    root.requestWrite(root.pending)
  }

  SettingRule { row: root }

  Column {
    id: texts
    anchors.left: parent.left
    anchors.right: toggle.left
    anchors.rightMargin: Style.spacing.md
    anchors.verticalCenter: parent.verticalCenter
    spacing: Math.max(1, Style.space(2))

    Text {
      width: parent.width
      text: root.label
      color: rowHover.hovered ? root.accent : root.foreground
      font.family: Style.font.resolvedFamily
      font.pixelSize: Style.font.bodySmall
      font.weight: Font.DemiBold
      elide: Text.ElideRight
      Behavior on color { ColorAnimation { duration: Style.duration(120) } }
    }

    Text {
      width: parent.width
      visible: root.description !== ""
      text: root.description
      color: Util.alpha(root.foreground, 0.6)
      font.family: Style.font.resolvedFamily
      font.pixelSize: Style.font.caption
      wrapMode: Text.WordWrap
    }
  }

  ToggleSwitch {
    id: toggle
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    checked: root.pending
    foreground: root.foreground
    accent: root.accent
    // Display only: the row's TapHandler takes every click, so a click on
    // the switch itself can't count twice.
    interactive: false
  }

  HoverHandler { id: rowHover; cursorShape: Qt.PointingHandCursor }
  TapHandler { onTapped: root.flip() }
}
