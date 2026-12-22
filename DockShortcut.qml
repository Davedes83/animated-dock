import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

// The dock's keyboard shortcut. It is registered with Hyprland while the dock
// runs, so nobody has to edit a config file, and again after every Hyprland
// reload, which drops anything registered this way. A combination something
// else uses is never taken.
Item {
  id: service

  // { keys: "SUPER + ALT + D", code: 40, label: "D" } or null
  property var saved: null
  readonly property string bindName: "Animated Dock"
  readonly property string bindCommand: "omarchy-shell animated.dock focus"

  // What Hyprland last told us.
  property var binds: []
  property bool loaded: false
  property string problem: ""
  // A shortcut for the dock written by hand in bindings.lua.
  property string handKeys: ""

  // The value ends up in a line of Lua, so nothing but these shapes passes.
  readonly property var shape: /^((SUPER|CTRL|ALT|SHIFT) \+ ){0,4}([A-Z0-9]|F[0-9]{1,2}|code:[0-9]{1,3}|SPACE|TAB|RETURN|BACKSPACE|DELETE|INSERT|HOME|END|PRIOR|NEXT|LEFT|RIGHT|UP|DOWN|PRINT|PAUSE)$/
  function valid(s) { return !!s && typeof s.keys === "string" && service.shape.test(s.keys) }

  readonly property string wanted: service.valid(service.saved) ? service.ordered(service.saved.keys) : ""
  readonly property bool active: service.wanted !== "" && service.binds.some(function(b) {
    return b.description === service.bindName && service.same(b, service.saved)
  })

  readonly property var modBits: ({ SHIFT: 1, CTRL: 4, ALT: 8, SUPER: 64 })
  // The other names a key goes by, by its place on the keyboard.
  readonly property var codeNames: ({
    10: ["1"], 11: ["2"], 12: ["3"], 13: ["4"], 14: ["5"], 15: ["6"], 16: ["7"], 17: ["8"], 18: ["9"], 19: ["0"],
    20: ["MINUS", "-"], 21: ["EQUAL", "="], 34: ["BRACKETLEFT", "["], 35: ["BRACKETRIGHT", "]"],
    47: ["SEMICOLON", ";"], 48: ["APOSTROPHE", "'"], 49: ["GRAVE", "`"], 51: ["BACKSLASH", "\\"],
    59: ["COMMA", ","], 60: ["PERIOD", "."], 61: ["SLASH", "/"]
  })
  readonly property var sameKeys: ({ ENTER: "RETURN", PAGE_UP: "PRIOR", PAGE_DOWN: "NEXT", PAGEUP: "PRIOR", PAGEDOWN: "NEXT" })

  // Hyprland only unbinds keys written exactly as they were bound, so the
  // modifiers always go in one order.
  readonly property var modOrder: ["SUPER", "CTRL", "ALT", "SHIFT"]
  function ordered(keys) {
    var parts = keys.split(" + ")
    var key = parts.pop()
    return service.modOrder.filter(function(m) { return parts.indexOf(m) >= 0 }).concat([key]).join(" + ")
  }
  function modsOf(keys) {
    var parts = keys.split(" + ")
    var mask = 0
    for (var i = 0; i < parts.length - 1; i++) mask |= service.modBits[parts[i]] || 0
    return mask
  }
  function same(bind, shortcut) {
    if (!bind || bind.mouse || (bind.modmask & 77) !== service.modsOf(shortcut.keys)) return false
    if (String(bind.submap || "") !== "") return false
    var key = shortcut.keys.split(" + ").pop()
    var code = Number(shortcut.code) || 0
    if (key.indexOf("code:") === 0) code = Number(key.slice(5))
    if (bind.keycode > 0) return bind.keycode === code
    var name = String(bind.key || "").toUpperCase()
    name = service.sameKeys[name] || name
    if (name === "") return false
    return name === key || (service.codeNames[code] || []).indexOf(name) >= 0
  }
  // Whatever else already answers to these keys, by name; "" when free.
  function takenBy(shortcut) {
    for (var i = 0; i < service.binds.length; i++) {
      var b = service.binds[i]
      if (b.description === service.bindName || !service.same(b, shortcut)) continue
      return String(b.description || "") || "another shortcut"
    }
    return ""
  }

  // "SUPER + ALT + code:61" -> ["Super", "Alt", "/"]
  function caps(shortcut) {
    if (!service.valid(shortcut)) return []
    var parts = shortcut.keys.split(" + ")
    var key = parts.pop()
    var names = { PRIOR: "Page Up", NEXT: "Page Down", RETURN: "Enter", LEFT: "←", RIGHT: "→", UP: "↑", DOWN: "↓" }
    var out = parts.map(function(p) { return p.charAt(0) + p.slice(1).toLowerCase() })
    if (key.indexOf("code:") === 0) out.push(String(shortcut.label || "").slice(0, 3) || "Key " + key.slice(5))
    else out.push(names[key] || (key.length > 3 ? key.charAt(0) + key.slice(1).toLowerCase() : key))
    return out
  }

  // ---- Reading a key press -----------------------------------------------
  function heldMods(event) {
    // The press of a modifier itself is not in `modifiers` yet.
    var m = event.modifiers, k = event.key
    var out = []
    if ((m & Qt.MetaModifier) || k === Qt.Key_Super_L || k === Qt.Key_Super_R || k === Qt.Key_Meta) out.push("SUPER")
    if ((m & Qt.ControlModifier) || k === Qt.Key_Control) out.push("CTRL")
    if ((m & Qt.AltModifier) || k === Qt.Key_Alt) out.push("ALT")
    if ((m & Qt.ShiftModifier) || k === Qt.Key_Shift || k === Qt.Key_Backtab) out.push("SHIFT")
    return out
  }
  function isModifier(k) {
    return [Qt.Key_Super_L, Qt.Key_Super_R, Qt.Key_Meta, Qt.Key_Control, Qt.Key_Alt, Qt.Key_AltGr, Qt.Key_Shift,
      Qt.Key_CapsLock, Qt.Key_NumLock, Qt.Key_Hyper_L, Qt.Key_Hyper_R].indexOf(k) >= 0
  }
  function fromEvent(event) {
    var k = event.key
    var code = Number(event.nativeScanCode) || 0
    var named = {}
    named[Qt.Key_Space] = "SPACE"; named[Qt.Key_Tab] = "TAB"; named[Qt.Key_Backtab] = "TAB"
    named[Qt.Key_Return] = "RETURN"; named[Qt.Key_Backspace] = "BACKSPACE"; named[Qt.Key_Delete] = "DELETE"
    named[Qt.Key_Insert] = "INSERT"; named[Qt.Key_Home] = "HOME"; named[Qt.Key_End] = "END"
    named[Qt.Key_PageUp] = "PRIOR"; named[Qt.Key_PageDown] = "NEXT"; named[Qt.Key_Left] = "LEFT"
    named[Qt.Key_Right] = "RIGHT"; named[Qt.Key_Up] = "UP"; named[Qt.Key_Down] = "DOWN"
    named[Qt.Key_Print] = "PRINT"; named[Qt.Key_Pause] = "PAUSE"
    var key = "", label = ""
    if (k >= Qt.Key_A && k <= Qt.Key_Z) key = String.fromCharCode(k)
    else if (k >= Qt.Key_F1 && k <= Qt.Key_F24) key = "F" + (k - Qt.Key_F1 + 1)
    else if (named[k]) key = named[k]
    else if (code > 8 && code < 256) {
      // Numbers, punctuation and other alphabets: by place on the keyboard, so
      // Shift and the layout can't change what it answers to.
      key = "code:" + code
      var names = code >= 10 && code <= 19 ? service.codeNames[code] : null
      label = names ? names[0]
        : k > 32 && k < 0x10000 ? String.fromCharCode(k).toUpperCase() : ""
      // With Shift held the key reports its upper character; show the key.
      var upper = { "?": "/", ":": ";", "\"": "'", "<": ",", ">": ".", "{": "[", "}": "]", "|": "\\", "_": "-", "+": "=", "~": "`" }
      if (upper[label] && (service.codeNames[code] || [])[1] === upper[label]) label = upper[label]
    } else return null
    return { keys: service.heldMods(event).concat([key]).join(" + "), code: code, label: label }
  }

  // ---- Registering -------------------------------------------------------
  // Look at what Hyprland has, then `then()`.
  property var afterRead: []
  function read(then) {
    if (then) service.afterRead = service.afterRead.concat([then])
    if (!reader.running) reader.running = true
  }
  Process {
    id: reader
    command: ["sh", "-c", "hyprctl binds -j; printf '\\036'; sed -n 's/^[[:space:]]*o\\.\\(re\\)\\{0,1\\}bind(\"\\([^\"]*\\)\".*animated\\.dock focus.*/\\2/p' \"$HOME/.config/hypr/bindings.lua\" 2>/dev/null | head -n 1"]
    stdout: StdioCollector {
      onStreamFinished: {
        var parts = String(text).split("\x1e")
        try { service.binds = JSON.parse(parts[0]); service.loaded = true }
        catch (e) { service.binds = []; service.loaded = false }
        service.handKeys = String(parts[1] || "").trim()
        var run = service.afterRead
        service.afterRead = []
        for (var i = 0; i < run.length; i++) run[i]()
      }
    }
  }

  function lua(code) { return ["hyprctl", "eval", code] }
  // Make Hyprland match `saved`: drop an old one of ours, add the new one.
  function sync() {
    service.read(function() {
      if (!service.loaded) return
      var code = ""
      service.binds.forEach(function(b) {
        if (b.description !== service.bindName) return
        if (service.wanted !== "" && service.same(b, service.saved)) return
        var mods = service.modOrder.filter(function(m) { return b.modmask & service.modBits[m] })
        var keys = mods.concat([b.keycode > 0 ? "code:" + b.keycode : String(b.key).toUpperCase()]).join(" + ")
        // Unbinding clears everything on those keys, so leave them be if
        // something else has moved in since.
        if (service.shape.test(keys) && service.takenBy({ keys: keys, code: b.keycode }) === "") code += "hl.unbind(\"" + keys + "\") "
      })
      service.problem = ""
      if (service.wanted !== "" && !service.active) {
        var other = service.takenBy(service.saved)
        if (other !== "") service.problem = "Not working right now: “" + other + "” uses these keys too."
        else code += "hl.bind(\"" + service.wanted + "\", hl.dsp.exec_cmd(\"" + service.bindCommand + "\"), { description = \"" + service.bindName + "\" })"
      }
      if (code === "") return
      writer.command = service.lua(code)
      writer.running = true
    })
  }
  Process {
    id: writer
    onExited: service.read(function() {
      if (service.wanted !== "" && !service.active && service.problem === "")
        service.problem = "Hyprland did not accept this shortcut. Try different keys."
    })
  }

  // Bindings are gone after a reload; give it a moment to finish.
  Timer { id: settle; interval: 250; onTriggered: service.sync() }
  onWantedChanged: settle.restart()
  Component.onCompleted: settle.restart()
  Connections {
    target: Hyprland
    function onRawEvent(event) { if (event && event.name === "configreloaded") settle.restart() }
  }
}
