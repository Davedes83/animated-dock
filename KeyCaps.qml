import QtQuick
import qs.Commons
import qs.Commons as Commons

// A run of keys drawn as keycaps.
Row {
  id: caps

  property var keys: []
  property bool lit: false

  spacing: Style.space(5)

  Repeater {
    model: caps.keys
    delegate: Rectangle {
      id: cap
      required property string modelData
      width: Math.max(height, keyText.implicitWidth + Style.space(14))
      height: Math.round(Style.font.caption * 1.35 + Style.space(9))
      radius: Style.cornerRadius > 0 ? Style.space(6) : 0
      color: caps.lit ? Util.alpha(Commons.Color.accent, 0.22) : Util.alpha(Commons.Color.popups.text, 0.08)
      border.width: 1
      border.color: caps.lit ? Commons.Color.accent : Util.alpha(Commons.Color.popups.text, 0.2)
      Text {
        id: keyText
        anchors.centerIn: parent
        text: cap.modelData
        textFormat: Text.PlainText
        color: Commons.Color.popups.text
        font.family: Style.font.resolvedFamily
        font.pixelSize: Style.font.caption
      }
    }
  }
}
