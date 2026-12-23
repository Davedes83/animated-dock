import QtQuick
import Quickshell.Io
import Quickshell.Widgets
import qs.Commons
import qs.Commons as Commons

// What an app is playing, with previous / play / next. `player` is an MPRIS
// player.
Item {
  id: bar

  property var player: null
  readonly property bool playing: player !== null && player.isPlaying === true

  // The player's artwork address is never given to an Image: that would
  // download and decode it, at whatever size it is, inside the shell.
  // bin/omarchy-dock-art does it in a process of its own, within limits, and
  // hands back a small PNG.
  readonly property string artUrl: player ? String(player.trackArtUrl || "") : ""
  property string artData: ""
  // What artData was made from. Kept while the preview is closed, so opening
  // it again on the same track downloads nothing.
  property string artFrom: ""

  onArtUrlChanged: loadArt()
  Component.onCompleted: loadArt()

  function loadArt() {
    var wanted = /^(file|https):\/\//.test(artUrl)
    // A player may write each track's cover to the same file, so only a web
    // address is taken to mean the same picture.
    if (wanted && artUrl === artFrom && /^https:/.test(artUrl)) return
    if (artProc.running) {
      // Stopped for the new address; onExited comes back here for it.
      artProc.again = true
      artProc.running = false
      return
    }
    if (!wanted) return
    artData = ""
    artFrom = ""
    artProc.url = artUrl
    artProc.command = [String(Qt.resolvedUrl("bin/omarchy-dock-art")).replace(/^file:\/\//, ""), artUrl]
    artProc.running = true
  }

  Process {
    id: artProc
    property string url: ""
    property bool again: false
    stdout: StdioCollector { id: artOut }
    onExited: function(code) {
      if (again) {
        again = false
        Qt.callLater(bar.loadArt)
      } else if (code === 0 && artOut.text !== "") {
        bar.artData = "data:image/png;base64," + artOut.text
        bar.artFrom = url
      }
    }
  }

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
      source: bar.artUrl !== "" && bar.artUrl === bar.artFrom ? bar.artData : ""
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
