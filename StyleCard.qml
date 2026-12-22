import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.Commons
import qs.Commons as Commons

// A look, drawn: a miniature dock over the user's own wallpaper, with its name
// underneath. `look` holds the same keys as the dock's config.
Item {
  id: card

  property var look: ({})
  property string name: ""
  property bool selected: false
  // The menu ✕ for the user's own styles.
  property bool removable: false
  signal clicked()
  signal removeRequested()

  readonly property string material: {
    var g = String(look.glass || "")
    return g === "clear" || g === "frosted" || g === "liquid" ? g : ""
  }
  readonly property bool light: look.glassTone === "light"
  readonly property color ink: material === "" ? Commons.Color.popups.text : light ? "#1d1d1f" : "#f5f5f7"
  function number(key, fallback) {
    var n = Number(look[key])
    return look[key] !== undefined && isFinite(n) ? n : fallback
  }

  height: picture.height + label.height + Style.space(6)

  ClippingRectangle {
    id: picture
    width: parent.width
    height: Math.round(width * 0.52)
    radius: Style.cornerRadius > 0 ? Style.space(9) : 0
    color: Util.alpha(Commons.Color.accent, 0.3)

    Image {
      id: wallpaper
      anchors.fill: parent
      // Where Omarchy links the wallpaper; older releases kept it in ~/.config.
      readonly property string stateHome: Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state"
      source: Util.fileUrl(stateHome + "/omarchy/current/background")
      property bool retried: false
      onStatusChanged: if (status === Image.Error && !retried) {
        retried = true
        source = Util.fileUrl(Quickshell.env("HOME") + "/.config/omarchy/current/background")
      }
      sourceSize.width: 320
      fillMode: Image.PreserveAspectCrop
      asynchronous: true
    }

    // ---- The dock
    Item {
      id: mini
      readonly property real unit: picture.width / 190
      readonly property int icon: Math.round(Math.max(13, Math.min(26, card.number("iconSize", 44) * 0.42)) * unit)
      readonly property int pad: Math.round(Math.max(3, Math.min(10, card.number("padding", 8) * 0.55)) * unit)
      readonly property int gap: Math.round(Math.max(2, Math.min(10, card.number("spacing", 6) * 0.6)) * unit)
      readonly property real corner: card.look.cornerShape === "square" ? 0
        : card.look.cornerShape === "pill" ? height / 2
        : Math.min(height / 2, card.number("cornerRadius", Style.cornerRadius) * 0.5 * unit)
      width: icon * 4 + gap * 3 + pad * 2
      height: icon + pad * 2
      anchors.horizontalCenter: parent.horizontalCenter
      y: picture.height - height - Math.round(Math.max(5, Math.min(26, card.number("edgeGap", 8) * 0.7)) * unit)

      Repeater {
        model: card.look.shadow === true ? 5 : 0
        Rectangle {
          required property int index
          x: -1 - index
          y: -index
          width: mini.width + 2 + index * 2
          height: mini.height + 2 + index * 2
          radius: mini.corner + 1 + index
          color: "transparent"
          border.width: 1
          border.color: Qt.rgba(0, 0, 0, card.number("shadowStrength", 0.5) * 0.6 * Math.pow(1 - index / 5, 2))
        }
      }

      // Frosting: the same wallpaper from a tiny decode, stretched smooth.
      ClippingRectangle {
        visible: card.material === "frosted" || card.material === "liquid"
        anchors.fill: parent
        radius: mini.corner
        color: "transparent"
        Image {
          x: -mini.x
          y: -mini.y
          width: picture.width
          height: picture.height
          source: parent.visible ? wallpaper.source : ""
          sourceSize.width: 20
          fillMode: Image.PreserveAspectCrop
          smooth: true
          asynchronous: true
        }
      }
      Loader {
        anchors.fill: parent
        active: card.material !== ""
        sourceComponent: GlassSurface {
          material: card.material
          light: card.light
          tint: card.number("backgroundOpacity", 1)
          radius: mini.corner
        }
      }
      Rectangle {
        visible: card.material === ""
        anchors.fill: parent
        radius: mini.corner
        color: Util.alpha(Commons.Color.popups.background, card.number("backgroundOpacity", 1))
      }
      Rectangle {
        visible: card.look.border !== false
        anchors.fill: parent
        radius: mini.corner
        color: "transparent"
        border.width: 1
        border.color: Util.alpha(Commons.Color.popups.border, card.number("borderOpacity", 1))
      }

      Row {
        anchors.centerIn: parent
        spacing: mini.gap
        Repeater {
          model: ["#4f9cf9", "#f2a33a", "#58c27d", "#c77dff"]
          Item {
            id: app
            required property string modelData
            required property int index
            width: mini.icon
            height: mini.icon
            Rectangle {
              visible: card.look.tiles === true
              anchors.fill: parent
              radius: width * 0.23
              color: Util.alpha(card.ink, card.number("tileOpacity", 0.16))
            }
            Rectangle {
              anchors.centerIn: parent
              width: Math.round(parent.width * (card.look.tiles === true ? 0.68 : 0.88))
              height: width
              radius: width * 0.28
              color: card.look.monochrome === true || card.look.tintIcons === true ? card.ink : app.modelData
            }
            Rectangle {
              visible: app.index === 1 && card.look.runningIndicator !== "none"
              anchors.horizontalCenter: parent.horizontalCenter
              y: parent.height + 1
              width: card.look.runningIndicator === "line" ? parent.width * 0.5 : 3
              height: 2
              radius: 1
              color: card.look.indicatorColor === "text" ? card.ink : Commons.Color.accent
            }
          }
        }
      }
    }
  }

  // Outside the clip, so the ring is drawn whole.
  Rectangle {
    anchors.fill: picture
    radius: picture.radius
    color: "transparent"
    border.width: card.selected || hover.hovered ? 2 : 1
    border.color: card.selected ? Commons.Color.accent
      : Util.alpha(Commons.Color.popups.text, hover.hovered ? 0.5 : 0.14)
  }

  Text {
    id: label
    anchors.top: picture.bottom
    anchors.topMargin: Style.space(6)
    width: parent.width
    horizontalAlignment: Text.AlignHCenter
    text: card.name
    textFormat: Text.PlainText
    elide: Text.ElideRight
    color: card.selected ? Commons.Color.accent : Util.alpha(Commons.Color.popups.text, hover.hovered ? 1 : 0.75)
    font.family: Style.font.resolvedFamily
    font.pixelSize: Style.font.caption
    font.weight: card.selected ? Font.DemiBold : Font.Normal
  }

  Rectangle {
    visible: card.removable && hover.hovered
    anchors.top: picture.top
    anchors.right: picture.right
    anchors.margins: Style.space(5)
    width: Style.space(18)
    height: width
    radius: width / 2
    color: removeHover.hovered ? Commons.Color.urgent : Commons.Color.popups.background
    Text {
      anchors.centerIn: parent
      text: "✕"
      color: removeHover.hovered ? Commons.Color.popups.background : Commons.Color.popups.text
      font.family: Style.font.resolvedFamily
      font.pixelSize: Style.font.caption
    }
    HoverHandler { id: removeHover }
    TapHandler { onTapped: card.removeRequested() }
  }

  HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
  TapHandler { onTapped: if (!removeHover.hovered) card.clicked() }
}
