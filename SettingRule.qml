import QtQuick
import qs.Commons
import qs.Commons as Commons

// The hairline between two rows of a settings card: drawn halfway into the
// spacing above `row`, unless the row is the first one showing.
Rectangle {
  required property Item row

  visible: row.y > 0
  y: -Math.round(Style.space(20) / 2)
  width: row.width
  height: 1
  color: Util.alpha(Commons.Color.popups.text, 0.08)
}
