import QtQuick
import Quickshell.Wayland
import Quickshell.Widgets
import qs.Commons
import qs.Commons as Commons

// Live thumbnails of an app's windows, up to three to a row. Shared by the
// right-click menu and the hover preview. Click picks a window; the corner
// button or a middle-click asks to close it.
Flow {
  id: thumbs

  property var wins: []
  // Captures run only while this is true; the model empties otherwise.
  property bool live: false
  property int maxCount: 6
  property int thumbW: Style.space(170)
  property int thumbH: Math.round(thumbW * 0.6)

  signal picked(var toplevel)
  signal closeRequested(var toplevel)

  readonly property int count: Math.min(wins.length, maxCount)
  readonly property int cols: Math.min(3, count)

  width: Math.max(0, cols * thumbW + (cols - 1) * spacing)
  spacing: Style.space(10)

  Repeater {
    model: thumbs.live ? thumbs.wins.slice(0, thumbs.maxCount) : []

    delegate: Item {
      id: thumb
      required property var modelData
      readonly property bool current: modelData === ToplevelManager.activeToplevel
      width: thumbs.thumbW
      height: thumbs.thumbH + titleText.height + Style.space(6)

      ClippingRectangle {
        id: frame
        width: thumbs.thumbW
        height: thumbs.thumbH
        radius: Style.cornerRadius > 0 ? Style.space(7) : 0
        color: Util.alpha(Commons.Color.popups.text, 0.06)

        ScreencopyView {
          id: shot
          anchors.centerIn: parent
          captureSource: thumb.modelData
          live: true
          readonly property real aspect: hasContent && sourceSize.height > 0
            ? sourceSize.width / sourceSize.height : 16 / 10
          readonly property real frameAspect: parent.width / parent.height
          // A window about the frame's shape fills it edge to edge; a much
          // taller or wider one is shown whole.
          readonly property bool fill: aspect > frameAspect * 0.8 && aspect < frameAspect * 1.35
          width: (aspect > frameAspect) === fill ? parent.height * aspect : parent.width
          height: width / aspect
          constraintSize: Qt.size(width, height)
        }

        Text {
          anchors.centerIn: parent
          visible: !shot.hasContent
          text: "󱂬"
          color: Util.alpha(Commons.Color.popups.text, 0.4)
          font.family: Style.font.resolvedFamily
          font.pixelSize: Math.round(thumbs.thumbH * 0.3)
        }

        Rectangle {
          anchors.fill: parent
          radius: frame.radius
          color: "transparent"
          border.width: thumbHover.hovered ? 2 : 1
          border.color: thumbHover.hovered ? Commons.Color.accent : Util.alpha(Commons.Color.popups.text, 0.14)
        }

        Rectangle {
          visible: thumbHover.hovered
          anchors.top: parent.top
          anchors.right: parent.right
          anchors.margins: Style.space(6)
          width: Style.space(20)
          height: width
          radius: width / 2
          color: closeArea.containsMouse ? Commons.Color.urgent : Commons.Color.popups.background
          border.width: 1
          border.color: Util.alpha(Commons.Color.popups.text, 0.25)

          Text {
            anchors.centerIn: parent
            text: "✕"
            color: closeArea.containsMouse ? Commons.Color.popups.background : Commons.Color.popups.text
            font.family: Style.font.resolvedFamily
            font.pixelSize: Style.font.caption
          }

          MouseArea {
            id: closeArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: thumbs.closeRequested(thumb.modelData)
          }
        }
      }

      Text {
        id: titleText
        anchors.top: frame.bottom
        anchors.topMargin: Style.space(6)
        width: thumbs.thumbW
        horizontalAlignment: Text.AlignHCenter
        text: String(thumb.modelData.title || thumb.modelData.appId || "window")
        textFormat: Text.PlainText   // remote content (a tab title)
        elide: Text.ElideRight
        color: Util.alpha(Commons.Color.popups.text, thumbHover.hovered || thumb.current ? 0.95 : 0.65)
        font.family: Style.font.resolvedFamily
        font.pixelSize: Style.font.caption
      }

      HoverHandler { id: thumbHover; cursorShape: Qt.PointingHandCursor }
      TapHandler { onTapped: if (!closeArea.containsMouse) thumbs.picked(thumb.modelData) }
      TapHandler {
        acceptedButtons: Qt.MiddleButton
        onTapped: thumbs.closeRequested(thumb.modelData)
      }
    }
  }
}
