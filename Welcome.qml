import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

// The first-run welcome: where the dock sits, how it looks, which apps are on
// it. Every choice takes effect on the real dock at once, so there is nothing
// to confirm at the end; closing it at any point keeps what was picked.
PanelWindow {
  id: welcome

  required property var dock
  property bool open: false
  property int step: 0
  property string screenName: ""

  readonly property var steps: [
    { title: "Welcome to your dock", hint: "Three quick choices. First, where should it live?" },
    { title: "Pick a look", hint: "You can fine-tune every detail later." },
    { title: "Choose your apps", hint: "Click to add or remove. Drag icons on the dock to arrange them." }
  ]

  function start(screen) {
    welcome.screenName = screen
    welcome.step = 0
    welcome.suggested = welcome.suggest()
    welcome.open = true
    welcome.dock.holdForPopup()
    welcome.dock.open()
    Qt.callLater(function() { panel.forceActiveFocus() })
  }
  function finish() {
    if (!welcome.open) return
    welcome.open = false
    welcome.dock.applySetting("welcomed", "true")
    welcome.dock.popupReleased()
  }
  function next() {
    if (welcome.step < steps.length - 1) welcome.step++
    else welcome.finish()
  }

  // ---- Apps worth offering: what is on the dock already, then well-known ones
  // that are installed, then the rest by name.
  property var suggested: []
  readonly property int maxApps: 18
  function suggest() {
    var known = ["firefox", "chromium", "google-chrome", "brave", "zen", "vivaldi", "nautilus", "dolphin", "thunar",
      "ghostty", "kitty", "alacritty", "foot", "code", "cursor", "zed", "nvim", "obsidian", "typora", "libreoffice-writer",
      "spotify", "vlc", "mpv", "steam", "discord", "slack", "signal", "telegram", "whatsapp", "thunderbird",
      "1password", "bitwarden", "obs", "gimp", "kdenlive", "blender", "calculator"]
    var all = (DesktopEntries.applications && DesktopEntries.applications.values) || []
    var ranked = []
    var seen = {}
    for (var i = 0; i < all.length; i++) {
      var e = all[i]
      if (!e || e.noDisplay || !e.name) continue
      var id = String(e.id || "").replace(/\.desktop$/, "")
      if (!id || seen[id]) continue
      seen[id] = true
      var low = id.toLowerCase()
      var at = known.findIndex(function(k) { return low === k || low.split(/[.\-_]/).indexOf(k) >= 0 })
      ranked.push({ id: id, entry: e, name: String(e.name),
        rank: welcome.dock.isPinnedDesktop(id) ? -1 : at >= 0 ? at : 1000 })
    }
    ranked.sort(function(a, b) { return a.rank - b.rank || (a.name.toLowerCase() < b.name.toLowerCase() ? -1 : 1) })
    return ranked.slice(0, welcome.maxApps)
  }
  function toggleApp(app) {
    var at = welcome.dock.pinnedIndexOfDesktop(app.id)
    Util.execDetached(welcome.dock.configCmd + (at >= 0 ? " unpin " + at : " pin " + Util.shellQuote(app.id)))
  }

  screen: {
    var list = Quickshell.screens || []
    for (var i = 0; i < list.length; i++) if (String(list[i].name || "") === welcome.screenName) return list[i]
    return list.length > 0 ? list[0] : null
  }
  visible: open
  color: "transparent"
  implicitWidth: Style.space(660) + panel.room * 2
  implicitHeight: Style.space(500) + panel.room * 2
  mask: Region { item: panel.card }
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.namespace: "omarchy-animated-dock-welcome"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

  readonly property int pad: Style.space(28)

  PopupPanel {
    id: panel
    shown: welcome.open
    focus: true
    bounce: welcome.dock.motionBounce
    pace: welcome.dock.motionPace
    Keys.onEscapePressed: welcome.finish()
    Keys.onReturnPressed: welcome.next()

    Column {
      id: heading
      x: welcome.pad
      y: welcome.pad
      width: panel.card.width - welcome.pad * 2
      spacing: Style.space(6)
      Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        text: welcome.steps[welcome.step].title
        color: Commons.Color.popups.text
        font.family: Style.font.resolvedFamily
        font.pixelSize: Math.round(Style.font.heading * 1.25)
        font.bold: true
      }
      Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        text: welcome.steps[welcome.step].hint
        color: Util.alpha(Commons.Color.popups.text, 0.65)
        font.family: Style.font.resolvedFamily
        font.pixelSize: Style.font.bodySmall
        wrapMode: Text.WordWrap
      }
    }

    Item {
      id: stage
      x: welcome.pad
      y: heading.y + heading.height + Style.space(22)
      width: heading.width
      height: footer.y - y - Style.space(18)

      // ---- 1: position
      Grid {
        visible: welcome.step === 0
        anchors.centerIn: parent
        columns: 2
        spacing: Style.space(16)
        Repeater {
          model: [{ value: "bottom", label: "Bottom" }, { value: "left", label: "Left" },
                  { value: "right", label: "Right" }, { value: "top", label: "Top" }]
          delegate: Item {
            id: place
            required property var modelData
            readonly property bool selected: welcome.dock.edge === modelData.value
            readonly property bool side: modelData.value === "left" || modelData.value === "right"
            width: Style.space(190)
            height: monitor.height + Style.space(24)
            Rectangle {
              id: monitor
              width: parent.width
              height: Style.space(104)
              radius: Style.cornerRadius > 0 ? Style.space(9) : 0
              color: Util.alpha(Commons.Color.popups.text, placeHover.hovered ? 0.09 : 0.05)
              border.width: place.selected || placeHover.hovered ? 2 : 1
              border.color: place.selected ? Commons.Color.accent : Util.alpha(Commons.Color.popups.text, placeHover.hovered ? 0.45 : 0.16)
              Rectangle {
                width: place.side ? Style.space(14) : Style.space(84)
                height: place.side ? Style.space(62) : Style.space(14)
                radius: Style.space(5)
                color: place.selected ? Commons.Color.accent : Util.alpha(Commons.Color.popups.text, 0.45)
                x: place.modelData.value === "left" ? Style.space(8)
                  : place.modelData.value === "right" ? parent.width - width - Style.space(8) : Math.round((parent.width - width) / 2)
                y: place.modelData.value === "top" ? Style.space(8)
                  : place.modelData.value === "bottom" ? parent.height - height - Style.space(8) : Math.round((parent.height - height) / 2)
              }
            }
            Text {
              anchors.bottom: parent.bottom
              width: parent.width
              horizontalAlignment: Text.AlignHCenter
              text: place.modelData.label
              color: place.selected ? Commons.Color.accent : Util.alpha(Commons.Color.popups.text, 0.8)
              font.family: Style.font.resolvedFamily
              font.pixelSize: Style.font.bodySmall
              font.weight: place.selected ? Font.DemiBold : Font.Normal
            }
            HoverHandler { id: placeHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: welcome.dock.applySetting("edge", JSON.stringify(place.modelData.value)) }
          }
        }
      }

      // ---- 2: look
      Grid {
        visible: welcome.step === 1
        anchors.centerIn: parent
        columns: 3
        spacing: Style.space(14)
        Repeater {
          model: welcome.dock.presetLooks
          StyleCard {
            required property var modelData
            width: Math.floor((stage.width - Style.space(28)) / 3)
            name: modelData.label
            look: modelData.look
            selected: welcome.dock.activePreset === modelData.key
            onClicked: welcome.dock.applyPreset(modelData.key)
          }
        }
      }

      // ---- 3: apps
      Grid {
        id: apps
        visible: welcome.step === 2
        anchors.horizontalCenter: parent.horizontalCenter
        columns: 6
        readonly property int cellW: Math.floor(stage.width / 6)
        readonly property int cellH: Math.floor(stage.height / 3)
        Repeater {
          model: welcome.step === 2 ? welcome.suggested : []
          delegate: Item {
            id: app
            required property var modelData
            readonly property bool pinned: welcome.dock.isPinnedDesktop(modelData.id)
            width: apps.cellW
            height: apps.cellH
            Rectangle {
              anchors.fill: parent
              anchors.margins: Style.space(3)
              radius: Style.cornerRadius > 0 ? Style.space(9) : 0
              color: app.pinned ? Util.alpha(Commons.Color.accent, appHover.hovered ? 0.24 : 0.16)
                : Util.alpha(Commons.Color.popups.text, appHover.hovered ? 0.08 : 0)
            }
            TintedIcon {
              id: icon
              anchors.horizontalCenter: parent.horizontalCenter
              y: Math.round((parent.height - height - appName.height - Style.space(6)) / 2)
              width: Style.space(40)
              height: width
              sourceOversample: width * 2
              source: welcome.dock.itemIcon({ desktop: app.modelData.id }, app.modelData.entry)
            }
            Text {
              id: appName
              anchors.top: icon.bottom
              anchors.topMargin: Style.space(6)
              x: Style.space(6)
              width: parent.width - Style.space(12)
              horizontalAlignment: Text.AlignHCenter
              text: app.modelData.name
              textFormat: Text.PlainText
              elide: Text.ElideRight
              color: Util.alpha(Commons.Color.popups.text, app.pinned ? 1 : 0.75)
              font.family: Style.font.resolvedFamily
              font.pixelSize: Style.font.caption
            }
            Text {
              visible: app.pinned
              anchors.top: parent.top
              anchors.right: parent.right
              anchors.margins: Style.space(8)
              text: "󰄬"
              color: Commons.Color.accent
              font.family: Style.font.resolvedFamily
              font.pixelSize: Style.font.bodySmall
            }
            HoverHandler { id: appHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: welcome.toggleApp(app.modelData) }
          }
        }
      }
    }

    Item {
      id: footer
      x: welcome.pad
      y: panel.card.height - height - Style.space(20)
      width: heading.width
      height: nextButton.implicitHeight
      DockButton {
        text: welcome.step === 0 ? "Skip" : "Back"
        onClicked: { if (welcome.step === 0) welcome.finish(); else welcome.step-- }
      }
      Row {
        anchors.centerIn: parent
        spacing: Style.space(7)
        Repeater {
          model: welcome.steps.length
          Rectangle {
            required property int index
            width: index === welcome.step ? Style.space(18) : Style.space(7)
            height: Style.space(7)
            radius: height / 2
            color: index === welcome.step ? Commons.Color.accent : Util.alpha(Commons.Color.popups.text, 0.25)
            Behavior on width { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
          }
        }
      }
      DockButton {
        id: nextButton
        anchors.right: parent.right
        selected: true
        text: welcome.step === welcome.steps.length - 1 ? "Done" : "Next"
        onClicked: welcome.next()
      }
    }
  }
}
