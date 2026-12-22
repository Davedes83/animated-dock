import QtQuick
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

// Pick the dock's shortcut by pressing it.
SettingRow {
  id: row

  required property var service
  required property var window
  property bool recording: false
  property var held: []
  property string note: ""

  signal picked(var shortcut)
  signal finished()

  readonly property bool hasKeys: service.wanted !== ""

  label: "Dock shortcut"
  description: recording ? (note !== "" ? note : "Press the keys you want together, such as Super + Alt + D. Esc cancels.")
    : service.problem !== "" ? service.problem
    : hasKeys ? "Press it anywhere to use the dock from the keyboard."
    : service.handKeys !== "" ? "Set in your own bindings.lua. You can add another one here."
    : "Choose the keys that hand the keyboard to the dock."

  function start() {
    row.note = ""
    row.held = []
    row.recording = true
    service.read()
    catcher.forceActiveFocus()
    giveUp.restart()
  }
  function stop() {
    if (!row.recording) return
    row.recording = false
    row.held = []
    giveUp.stop()
    row.finished()
  }
  function press(event) {
    event.accepted = true
    if (event.isAutoRepeat) return
    giveUp.restart()
    row.held = service.heldMods(event).map(function(m) { return m.charAt(0) + m.slice(1).toLowerCase() })
    if (service.isModifier(event.key)) return
    if (event.key === Qt.Key_Escape) { row.stop(); return }
    var s = service.fromEvent(event)
    if (!s || !service.valid(s)) { row.note = "That key can't be used. Try another."; return }
    var name = service.caps(s).join(" + ")
    if (!/SUPER|CTRL|ALT/.test(s.keys) && !/^(SHIFT \+ )?F[0-9]+$/.test(s.keys)) {
      row.note = "Hold Super, Ctrl or Alt as well, so “" + name + "” still types normally."
      return
    }
    if (!service.loaded) { row.note = "Hyprland isn't answering, so the keys can't be checked. Try again."; service.read(); return }
    var other = service.takenBy(s)
    if (other !== "" && service.handKeys !== "" && service.handKeys.toUpperCase().replace(/\s+/g, "") === s.keys.replace(/\s+/g, "")) {
      row.note = name + " already opens the dock, from your own bindings.lua."
      return
    }
    if (other !== "") { row.note = name + " is already used for “" + other + "”. Try different keys."; return }
    row.picked(s)
    row.stop()
  }

  // Lets keys Hyprland already uses reach this window, so they can be named
  // instead of going off.
  ShortcutInhibitor { window: row.window; enabled: row.recording }
  Timer { id: giveUp; interval: 15000; onTriggered: row.stop() }

  Row {
    spacing: Style.space(10)

    Item {
      id: catcher
      width: 0
      height: 1
      Keys.onPressed: function(event) { if (row.recording) row.press(event) }
      Keys.onReleased: function(event) { if (row.recording) { event.accepted = true; row.held = [] } }
      onActiveFocusChanged: if (!activeFocus) row.stop()
    }
    KeyCaps {
      anchors.verticalCenter: parent.verticalCenter
      visible: keys.length > 0
      lit: row.recording
      keys: row.recording ? (row.held.length > 0 ? row.held.concat(["…"]) : ["…"])
        : row.hasKeys ? row.service.caps(row.service.saved)
        : row.service.handKeys !== "" ? row.service.handKeys.split(/\s*\+\s*/).map(function(k) { return k.length > 1 ? k.charAt(0) + k.slice(1).toLowerCase() : k })
        : []
    }
    DockButton {
      iconText: row.recording ? "󰅖" : "󰌌"
      text: row.recording ? "Cancel" : row.hasKeys ? "Change" : "Choose keys"
      selected: row.recording
      onClicked: if (row.recording) row.stop(); else row.start()
    }
    DockButton {
      visible: row.hasKeys && !row.recording
      text: "Remove"
      onClicked: row.picked(null)
    }
  }
}
