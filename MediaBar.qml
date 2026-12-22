import QtQuick
import Quickshell.Widgets
import qs.Commons
import qs.Commons as Commons

// What an app is playing, with previous / play / next. `player` is an MPRIS
// player.
Item {
  id: bar

  property var player: null
  readonly property bool playing: player !== null && player.isPlaying === true

  implicitHeight: Style.space(44)

  Rectangle {
    anchors.fill: parent
    radius: Style.cornerRadius > 0 ? Style.space(8) : 0
    color: Util.alpha(Commons.Color.popups.text, 0.06)
  }

  ClippingRectangle {
    id: cover
    x: Style.space(6)
    anchors.verticalCenter: parent.verticalCenter
    width: Style.space(32)
    height: width
    radius: Style.cornerRadius > 0 ? Style.space(5) : 0
    color: Util.alpha(Commons.Color.popups.text, 0.1)
    Text {
      anchors.centerIn: parent
      visible: art.status !== Image.Ready
      text: "󰝚"
      color: Util.alpha(Commons.Color.popups.text, 0.6)
      font.family: Style.font.resolvedFamily
      font.pixelSize: Style.font.body
    }
    Image {
      id: art
      anchors.fill: parent
      readonly property string url: bar.player ? String(bar.player.trackArtUrl || "") : ""
      source: /^(file|https):\/\//.test(url) ? url : ""
      sourceSize.width: 96
      fillMode: Image.PreserveAspectCrop
      asynchronous: true
    }
  }

  Column {
    anchors.left: cover.right
    anchors.leftMargin: Style.space(8)
    anchors.right: buttons.left
    anchors.rightMargin: Style.space(4)
    anchors.verticalCenter: parent.verticalCenter
    Text {
      width: parent.width
      text: bar.player ? String(bar.player.trackTitle || "") : ""
      textFormat: Text.PlainText
      elide: Text.ElideRight
      color: Commons.Color.popups.text
      font.family: Style.font.resolvedFamily
      font.pixelSize: Style.font.caption
      font.weight: Font.DemiBold
    }
    Text {
      width: parent.width
      visible: text !== ""
      text: bar.player ? String(bar.player.trackArtist || "") : ""
      textFormat: Text.PlainText
      elide: Text.ElideRight
      color: Util.alpha(Commons.Color.popups.text, 0.6)
      font.family: Style.font.resolvedFamily
      font.pixelSize: Style.font.caption
    }
  }

  component Control: Item {
    id: control
    property string glyph: ""
    signal used()
    width: Style.space(24)
    height: Style.space(28)
    opacity: enabled ? 1 : 0.3
    Text {
      anchors.centerIn: parent
      text: control.glyph
      color: hover.hovered && control.enabled ? Commons.Color.accent : Commons.Color.popups.text
      font.family: Style.font.resolvedFamily
      font.pixelSize: Style.font.heading
    }
    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: control.used() }
  }

  Row {
    id: buttons
    anchors.right: parent.right
    anchors.rightMargin: Style.space(6)
    anchors.verticalCenter: parent.verticalCenter
    Control {
      glyph: "󰒮"
      enabled: bar.player !== null && bar.player.canGoPrevious === true
      onUsed: bar.player.previous()
    }
    Control {
      glyph: bar.playing ? "󰏤" : "󰐊"
      enabled: bar.player !== null && bar.player.canTogglePlaying === true
      onUsed: bar.player.togglePlaying()
    }
    Control {
      glyph: "󰒭"
      enabled: bar.player !== null && bar.player.canGoNext === true
      onUsed: bar.player.next()
    }
  }
}
