import QtQuick
import qs.Commons
import qs.Commons as Commons

// One group of the settings window: a small muted heading above a quiet
// rounded card that holds the group's rows. The card is a faint wash of the
// text colour with a hairline border, so it reads on any theme, light or
// dark, without a colour of its own.
Column {
  id: section

  property string title: ""
  // The settings page it belongs to, and its rows, for the search.
  property string page: ""
  readonly property alias rowItems: rows.children
  // Light up for a moment: a search result was just opened here.
  function flash() { flashAnim.restart() }
  // Room inside the card on each side; rows lay out in `rowWidth`.
  readonly property int inset: Style.space(16)
  readonly property int rowWidth: width - inset * 2
  default property alias content: rows.data

  spacing: Style.spacing.sm

  Text {
    visible: section.title !== ""
    leftPadding: Style.spacing.xs
    text: section.title
    color: Util.alpha(Commons.Color.popups.text, 0.55)
    font.family: Style.font.resolvedFamily
    font.pixelSize: Style.font.caption
    font.bold: true
    font.letterSpacing: 1.2
    font.capitalization: Font.AllUppercase
  }

  Rectangle {
    width: section.width
    height: rows.implicitHeight + section.inset * 2
    radius: Style.cornerRadius > 0 ? Style.space(10) : 0
    color: Util.alpha(Commons.Color.popups.text, 0.035)
    border.width: 1
    border.color: Util.alpha(Commons.Color.popups.text, 0.09)
    Rectangle {
      id: glow
      anchors.fill: parent
      radius: parent.radius
      color: Util.alpha(Commons.Color.accent, 0.16)
      border.width: 1
      border.color: Commons.Color.accent
      opacity: 0
      SequentialAnimation {
        id: flashAnim
        NumberAnimation { target: glow; property: "opacity"; to: 1; duration: 140 }
        PauseAnimation { duration: 500 }
        NumberAnimation { target: glow; property: "opacity"; to: 0; duration: 600 }
      }
    }

    Column {
      id: rows
      x: section.inset
      y: section.inset
      width: section.rowWidth
      spacing: Style.space(20)
    }
  }
}
