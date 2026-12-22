import QtQuick
import qs.Commons
import qs.Commons as Commons

// A settings row with a slider and its live value. `format` turns the number
// into the text shown beside it.
SettingRow {
  id: slider

  property real value: 0
  property real minimum: 0
  property real maximum: 100
  property real step: 5
  property var format: function(v) { return Math.round(v) + "%" }
  signal released(real value)
  // With these set the dock follows the slider while it is dragged: the
  // setting it feeds, and what one slider unit is worth there.
  property var dock: null
  property string liveKey: ""
  property real liveScale: 1

  Row {
    spacing: Style.spacing.md

    DragSlider {
      id: track
      width: Style.space(190)
      anchors.verticalCenter: parent.verticalCenter
      minimum: slider.minimum
      maximum: slider.maximum
      step: slider.step
      integer: true
      value: slider.value
      trackColor: Util.alpha(Commons.Color.popups.text, 0.15)
      fillColor: Commons.Color.accent
      knobColor: Commons.Color.accent
      onMoved: function(v) { if (slider.dock) slider.dock.setLive(slider.liveKey, v * slider.liveScale) }
      onReleased: function(v) {
        slider.released(v)
        if (slider.dock) slider.dock.commitLive()
      }
    }

    // Fixed width, so a changing number never moves the slider.
    Text {
      width: Style.space(58)
      anchors.verticalCenter: parent.verticalCenter
      horizontalAlignment: Text.AlignRight
      text: slider.format(track.liveValue)
      color: Util.alpha(Commons.Color.popups.text, 0.75)
      font.family: Style.font.resolvedFamily
      font.pixelSize: Style.font.bodySmall
    }
  }
}
