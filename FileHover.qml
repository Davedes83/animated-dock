import QtQuick

// Files dragged over the screen edge or the dock count as the pointer being
// there: ordinary hover events stop while something is being dragged.
DropArea {
  required property var dock
  property string screenName: ""
  property bool counted: false

  anchors.fill: parent
  onContainsDragChanged: {
    if (containsDrag === counted) return
    counted = containsDrag
    dock.fileHovers += containsDrag ? 1 : -1
    if (containsDrag) dock.activeScreen = screenName
  }
  Component.onDestruction: if (counted) dock.fileHovers -= 1
}
