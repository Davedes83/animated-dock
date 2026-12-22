import QtQuick
import qs.Commons
import qs.Commons as Commons

// The surface every dock popup is drawn on: an opaque card in the theme's
// popup colour with a hairline edge and a soft shadow, easing in when shown.
// It fills its window; `room` is the transparent margin the shadow falls in,
// which the window adds to its size and masks out of its input region.
Item {
  id: panel

  property bool shown: false
  // The side it grows from as it eases in.
  property int origin: Item.Center
  // The dock's motion setting, handed down by each popup.
  property real bounce: 0
  property real pace: 1
  default property alias content: inner.data
  readonly property alias card: card

  readonly property int room: Style.space(18)
  readonly property int drop: Style.space(4)
  // Square themes stay square; rounded ones get a slightly fuller corner.
  readonly property int radius: Style.cornerRadius > 0 ? Math.max(Style.space(12), Style.cornerRadius) : 0
  // For rows and tiles that sit `inset` inside the card, so corners nest.
  function innerRadius(inset) { return radius > 0 ? Math.max(4, radius - inset) : 0 }

  anchors.fill: parent
  opacity: shown ? 1 : 0
  scale: shown ? 1 : 0.97
  transformOrigin: origin
  Behavior on opacity { NumberAnimation { duration: Style.duration(130); easing.type: Easing.OutCubic } }
  Behavior on scale { NumberAnimation { duration: Style.duration(Math.round(170 * panel.pace)); easing.type: Easing.OutBack; easing.overshoot: panel.bounce * 1.6 } }

  // The shadow: one-pixel rings, each fainter than the last. (An effect pass
  // doesn't render on these surfaces.) The first few start under the card, to
  // cover the strip the downward drop would leave bare.
  Repeater {
    model: panel.room
    Rectangle {
      required property int index
      readonly property int out: index - panel.drop + 1
      x: card.x - out
      y: card.y - out + panel.drop
      width: card.width + out * 2
      height: card.height + out * 2
      radius: panel.radius + Math.max(0, out) + (panel.radius > 0 ? 0 : 2)
      color: "transparent"
      border.width: 1
      border.color: Qt.rgba(0, 0, 0, 0.3 * Math.pow(1 - index / panel.room, 2))
    }
  }

  Rectangle {
    id: card
    x: panel.room
    y: panel.room
    width: panel.width - panel.room * 2
    height: panel.height - panel.room * 2
    radius: panel.radius
    color: Util.alpha(Commons.Color.popups.background, 1.0)

    Item { id: inner; anchors.fill: parent }

    // Over the content, so nothing inside paints across the edge.
    Rectangle {
      anchors.fill: parent
      radius: parent.radius
      color: "transparent"
      border.width: 1
      border.color: Util.alpha(Commons.Color.popups.text, 0.16)
    }
  }
}
