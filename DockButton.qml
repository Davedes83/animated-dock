import QtQuick
import qs.Commons
import qs.Commons as Commons

// A quiet filled button for the dock's own windows.
Rectangle {
  id: button

  property string text: ""
  property string iconText: ""
  property bool selected: false
  signal clicked()

  implicitWidth: Math.max(implicitHeight, row.implicitWidth + Style.space(24))
  implicitHeight: Math.round(Style.font.bodySmall * 1.35 + Style.space(14))
  radius: Style.cornerRadius > 0 ? Style.space(8) : 0
  color: selected ? Util.alpha(Commons.Color.accent, 0.26)
    : Util.alpha(Commons.Color.popups.text, tap.pressed ? 0.2 : hover.hovered ? 0.14 : 0.08)
  Behavior on color { ColorAnimation { duration: Style.duration(100) } }

  Row {
    id: row
    anchors.centerIn: parent
    spacing: Style.spacing.md

    Text {
      visible: button.iconText !== ""
      anchors.verticalCenter: parent.verticalCenter
      text: button.iconText
      color: Util.alpha(Commons.Color.popups.text, 0.8)
      font.family: Style.font.resolvedFamily
      font.pixelSize: Style.font.bodySmall
    }

    Text {
      visible: button.text !== ""
      anchors.verticalCenter: parent.verticalCenter
      text: button.text
      textFormat: Text.PlainText
      color: Commons.Color.popups.text
      font.family: Style.font.resolvedFamily
      font.pixelSize: Style.font.bodySmall
    }
  }

  HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
  TapHandler { id: tap; onTapped: button.clicked() }
}
