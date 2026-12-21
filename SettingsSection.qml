import QtQuick
import qs.Commons
import qs.Commons as Commons

// One group of the settings popup: a small muted heading above a quiet
// rounded card that holds the group's rows. The card is a faint wash of the
// text colour with a hairline border, so it reads on any theme, light or
// dark, without a colour of its own.
Column {
  id: section

  property string title: ""
  // Room inside the card on each side; rows lay out in `rowWidth`.
  readonly property int inset: Style.spacing.md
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
    radius: Math.max(4, Style.cornerRadius)
    color: Util.alpha(Commons.Color.popups.text, 0.035)
    border.width: 1
    border.color: Util.alpha(Commons.Color.popups.text, 0.09)

    Column {
      id: rows
      x: section.inset
      y: section.inset
      width: section.rowWidth
      spacing: Style.spacing.lg
    }
  }
}
