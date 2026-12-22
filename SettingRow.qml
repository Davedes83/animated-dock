import QtQuick
import qs.Commons
import qs.Commons as Commons

// A settings row: label and explanation on the left, the control on the
// right. A control too wide to sit beside its label drops underneath. Every
// row but the first in its card draws a hairline above itself.
Item {
  id: row

  property string label: ""
  property string description: ""
  default property alias control: holder.data

  readonly property bool stacked: holder.childrenRect.width > width * 0.62
  readonly property int gap: Style.spacing.lg

  width: parent ? parent.width : 0
  implicitHeight: stacked
    ? texts.implicitHeight + Style.spacing.md + holder.childrenRect.height
    : Math.max(texts.implicitHeight, holder.childrenRect.height)

  SettingRule { row: row }

  Column {
    id: texts
    width: row.stacked ? row.width : row.width - holder.childrenRect.width - row.gap
    y: row.stacked ? 0 : Math.round((row.height - height) / 2)
    spacing: Math.max(1, Style.space(2))

    Text {
      width: parent.width
      text: row.label
      color: Commons.Color.popups.text
      font.family: Style.font.resolvedFamily
      font.pixelSize: Style.font.bodySmall
      font.weight: Font.DemiBold
      wrapMode: Text.WordWrap
    }

    Text {
      width: parent.width
      visible: row.description !== ""
      text: row.description
      color: Util.alpha(Commons.Color.popups.text, 0.6)
      font.family: Style.font.resolvedFamily
      font.pixelSize: Style.font.caption
      wrapMode: Text.WordWrap
    }
  }

  Item {
    id: holder
    x: row.stacked ? 0 : row.width - childrenRect.width
    y: row.stacked ? row.height - childrenRect.height : Math.round((row.height - childrenRect.height) / 2)
    width: childrenRect.width
    height: childrenRect.height
  }
}
