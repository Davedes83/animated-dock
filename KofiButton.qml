import QtQuick
import qs.Commons

// Ko-fi's own button, in its own colours rather than the theme's.
Rectangle {
  id: button

  signal clicked()

  implicitWidth: row.implicitWidth + Style.space(24)
  implicitHeight: Style.space(36)
  radius: Style.space(10)
  color: tap.pressed ? "#5f8acf" : hover.hovered ? "#80a8e8" : "#719bde"
  scale: tap.pressed ? 0.98 : 1
  Behavior on color { ColorAnimation { duration: Style.duration(100) } }

  Row {
    id: row
    anchors.centerIn: parent
    spacing: Style.space(7)
    Image {
      anchors.verticalCenter: parent.verticalCenter
      height: Style.space(18)
      width: Math.round(height * 84 / 68)
      source: Qt.resolvedUrl("assets/kofi.svg")
      sourceSize.width: 168
      sourceSize.height: 136
      mipmap: true
    }
    Text {
      anchors.verticalCenter: parent.verticalCenter
      text: "Support me on Ko-fi"
      color: "#ffffff"
      font.family: "sans-serif"
      font.pixelSize: Style.space(13)
      font.weight: Font.DemiBold
    }
  }
  HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
  TapHandler { id: tap; onTapped: button.clicked() }
}
