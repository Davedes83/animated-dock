import QtQuick
import QtQuick.Shapes

// The card's glass material, drawn over the compositor's blur (GlassBlur).
//
//   clear    a thin, see-through pane: no blur, light sheen, fine bright rim
//   frosted  the classic macOS dock: blurred backdrop under an even tint
//   liquid   blurred and nearly untinted, with a thick lens-like edge that
//            catches light along the top and bottom
//
// Wayland gives a client no access to the pixels behind it, so the liquid
// edge is shaded to look like a lens; it does not bend the backdrop.
Item {
  id: glass

  property string material: "clear"
  property bool light: false
  property real tint: 0.3
  property real radius: 0

  readonly property bool liquid: material === "liquid"
  readonly property color base: light ? "#fafafc" : "#1c1c1e"
  // Light glass keeps a little white however low the slider goes, or its dark
  // ink would vanish over a dark wallpaper.
  readonly property real fill: light ? 0.22 + tint * 0.78 : tint
  readonly property real sheen: (material === "frosted" ? 0.05 : liquid ? 0.10 : 0.08) * (light ? 1.8 : 1)
  readonly property real rim: (material === "frosted" ? 0.30 : liquid ? 0.75 : 0.50) * (light ? 1.2 : 1)

  function white(a) { return Qt.rgba(1, 1, 1, Math.max(0, Math.min(1, a))) }

  Rectangle {
    anchors.fill: parent
    radius: glass.radius
    color: Qt.rgba(glass.base.r, glass.base.g, glass.base.b, glass.fill)
  }

  // Light falling from above.
  Rectangle {
    anchors.fill: parent
    radius: glass.radius
    gradient: Gradient {
      GradientStop { position: 0.0; color: glass.white(glass.sheen * 1.6) }
      GradientStop { position: 0.45; color: glass.white(glass.sheen * 0.3) }
      GradientStop { position: 1.0; color: glass.white(glass.sheen * 0.7) }
    }
  }

  // A one-pixel ring `depth` px in from the edge, lit from top to bottom.
  component Ring: Shape {
    id: ring
    property int depth: 0
    property color litTop: "transparent"
    property color litMiddle: "transparent"
    property color litBottom: "transparent"
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
      strokeWidth: -1
      fillRule: ShapePath.OddEvenFill
      fillGradient: LinearGradient {
        x1: 0; y1: 0
        x2: 0; y2: ring.height
        GradientStop { position: 0.0; color: ring.litTop }
        GradientStop { position: 0.5; color: ring.litMiddle }
        GradientStop { position: 1.0; color: ring.litBottom }
      }
      PathRectangle {
        x: ring.depth; y: ring.depth
        width: Math.max(0, ring.width - ring.depth * 2)
        height: Math.max(0, ring.height - ring.depth * 2)
        radius: Math.max(0, glass.radius - ring.depth)
      }
      PathRectangle {
        x: ring.depth + 1; y: ring.depth + 1
        width: Math.max(0, ring.width - ring.depth * 2 - 2)
        height: Math.max(0, ring.height - ring.depth * 2 - 2)
        radius: Math.max(0, glass.radius - ring.depth - 1)
      }
    }
  }

  // The lens edge: brightness falling away over a few pixels.
  Repeater {
    model: glass.liquid ? 9 : 0
    Ring {
      required property int index
      readonly property real fall: Math.pow(1 - index / 9, 2)
      depth: index + 2
      litTop: glass.white(0.30 * fall)
      litMiddle: glass.white(0.12 * fall)
      litBottom: glass.white(0.24 * fall)
    }
  }

  // Dark hairline outside, bright rim inside: the pair keeps the edge
  // readable on both light and dark backdrops.
  Ring {
    readonly property color ink: Qt.rgba(0, 0, 0, glass.light ? 0.16 : 0.38)
    litTop: ink
    litMiddle: ink
    litBottom: ink
  }
  Ring {
    depth: 1
    litTop: glass.white(glass.rim)
    litMiddle: glass.white(glass.rim * 0.35)
    litBottom: glass.white(glass.rim * (glass.liquid ? 0.75 : 0.45))
  }
}
