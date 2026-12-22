import QtQuick
import Quickshell
import Quickshell.Wayland

// Asks the compositor to blur what is behind the dock card, through the
// ext-background-effect protocol: no Hyprland rule to install, and only the
// card's own rounded shape is blurred. How strong the blur is stays the
// compositor's setting (decoration:blur), shared by the whole desktop.
//
// In a file of its own because the dock loads it through a Loader: on a
// Quickshell without BackgroundEffect this fails to load and the glass simply
// has no blur, instead of taking the whole dock down.
QtObject {
  id: blur

  property var window: null
  property Item card: null
  property int radius: 0
  property bool active: false

  readonly property Region region: Region {
    item: blur.card
    radius: blur.radius
  }

  // A Region follows its item's own geometry only. When the dock window grows,
  // the card moves with its parents and the blur would stay behind as a ghost
  // of the dock, so follow the card's place in the window too.
  readonly property point origin: {
    var x = 0, y = 0
    for (var i = card; i; i = i.parent) { x += i.x; y += i.y }
    return Qt.point(x, y)
  }
  onOriginChanged: region.changed()

  function sync() {
    if (window) window.BackgroundEffect.blurRegion = active ? region : null
  }

  onWindowChanged: sync()
  onActiveChanged: sync()
  Component.onCompleted: sync()
  Component.onDestruction: if (window) window.BackgroundEffect.blurRegion = null
}
