import QtQuick
import qs.Commons
import qs.Commons as Commons

// One of a few options, as segments of a single track with a thumb that
// slides to the chosen one. Tab reaches it; Left and Right move the choice.
Rectangle {
  id: control

  property var options: []       // [{ value, label }]
  property string value: ""
  signal changed(string value)

  readonly property int edge: Style.space(3)
  readonly property int currentIndex: {
    for (var i = 0; i < options.length; i++) if (String(options[i].value) === value) return i
    return -1
  }
  // itemAt() is not reactive, so each segment that arrives bumps `built`.
  property int built: 0
  readonly property Item current: built >= 0 && currentIndex >= 0 ? segments.itemAt(currentIndex) : null

  implicitWidth: row.implicitWidth + edge * 2
  implicitHeight: row.implicitHeight + edge * 2
  radius: Style.cornerRadius > 0 ? Style.space(9) : 0
  color: Util.alpha(Commons.Color.popups.text, 0.07)
  border.width: activeFocus ? 1 : 0
  border.color: Commons.Color.accent
  activeFocusOnTab: true

  function step(by) {
    var next = Math.max(0, Math.min(options.length - 1, currentIndex + by))
    if (next !== currentIndex) control.changed(String(options[next].value))
  }
  Keys.onLeftPressed: step(-1)
  Keys.onRightPressed: step(1)

  Rectangle {
    visible: control.current !== null
    x: control.edge + (control.current ? control.current.x : 0)
    y: control.edge
    width: control.current ? control.current.width : 0
    height: row.height
    radius: Math.max(0, control.radius - control.edge)
    color: Util.alpha(Commons.Color.accent, 0.34)
    Behavior on x { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
    Behavior on width { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
  }

  Row {
    id: row
    x: control.edge
    y: control.edge

    Repeater {
      id: segments
      model: control.options
      onItemAdded: control.built++
      onItemRemoved: control.built++

      delegate: Item {
        id: segment
        required property var modelData
        required property int index
        width: label.implicitWidth + Style.space(24)
        height: Math.round(Style.font.bodySmall * 1.35 + Style.space(9))

        Text {
          id: label
          anchors.centerIn: parent
          text: String(segment.modelData.label)
          color: Util.alpha(Commons.Color.popups.text,
            segment.index === control.currentIndex ? 1 : hover.hovered ? 0.95 : 0.65)
          font.family: Style.font.resolvedFamily
          font.pixelSize: Style.font.bodySmall
          Behavior on color { ColorAnimation { duration: Style.duration(100) } }
        }

        HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: control.changed(String(segment.modelData.value)) }
      }
    }
  }
}
