import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

// The dock's settings window, opened from the Menu icon's right-click
// "Settings" row: a sidebar of categories, and one page of grouped rows for
// the category picked.
//
// It is a surface of its own in the middle of the monitor, not a popup of the
// dock, so a setting that resizes or moves the dock can't disturb it and the
// dock stays in view while it changes. A HyprlandFocusGrab routes input to
// this window and the dock; a click anywhere else, or Escape, closes it.
// Every control writes through the bundled configurator, and the shell
// hot-reloads shell.json on save, so changes land live.
PanelWindow {
  id: settings

  required property var dock

  property var anchorCell: null
  property bool open: false
  property string screenName: ""

  readonly property var pages: [
    { key: "style", label: "Style", hint: "Presets, glass and your own looks", glyph: "󰏘" },
    { key: "background", label: "Background", hint: "Opacity, corners, border, glow and shadow", glyph: "󱓼" },
    { key: "icons", label: "Icons", hint: "Size, colour, magnification and animation", glyph: "󰀻" },
    { key: "position", label: "Position", hint: "Where the dock sits and how far it floats", glyph: "󱂩" },
    { key: "hiding", label: "Hiding", hint: "When the dock slides away and comes back", glyph: "󰛑" },
    { key: "apps", label: "Apps & windows", hint: "Previews, running apps and the menu icon", glyph: "󰖲" },
    { key: "indicators", label: "Indicators", hint: "Running marks, badges and name labels", glyph: "󰂚" },
    { key: "keyboard", label: "Keyboard", hint: "Use the dock without the mouse", glyph: "󰌌" },
    { key: "profiles", label: "Profiles", hint: "Different apps and looks by monitor or workspace", glyph: "󰍹" },
    { key: "taskbar", label: "Taskbar", hint: "Keep the Omarchy bar in step with the dock", glyph: "󰌹" },
    { key: "about", label: "About", hint: "Version, support and reset", glyph: "󰋽" }
  ]
  // Kept between opens, so coming back to tune one thing lands on its page.
  property string page: "style"
  readonly property int pageIndex: {
    for (var i = 0; i < pages.length; i++) if (pages[i].key === page) return i
    return 0
  }
  onPageChanged: scroll.contentItem.contentY = 0

  // ---- Advanced: off, each page keeps to what most people change. The choice
  // is remembered.
  property var advancedChoice: null
  readonly property bool advanced: advancedChoice !== null ? advancedChoice : settings.dock.flag("settingsAdvanced", false)
  function setAdvanced(on) {
    settings.advancedChoice = on
    settings.dock.applySetting("settingsAdvanced", String(on))
  }

  // ---- Search: every section and row on every page, by name and description.
  property string query: ""
  readonly property var results: {
    var words = settings.query.trim().toLowerCase().split(/\s+/).filter(function(w) { return w !== "" })
    if (words.length === 0) return []
    var out = []
    function rank(label, text) {
      var hay = (label + " " + text).toLowerCase()
      if (!words.every(function(w) { return hay.indexOf(w) >= 0 })) return -1
      return label.toLowerCase().indexOf(words[0]) === 0 ? 0 : label.toLowerCase().indexOf(words[0]) > 0 ? 1 : 2
    }
    for (var i = 0; i < body.children.length; i++) {
      var section = body.children[i]
      if (!section.rowItems || !section.page) continue
      var place = settings.pages.filter(function(p) { return p.key === section.page })[0].label
      var r = rank(section.title, "")
      if (r >= 0) out.push({ rank: r, label: section.title, description: "", place: place, section: section })
      for (var j = 0; j < section.rowItems.length; j++) {
        var row = section.rowItems[j]
        if (!row || !row.label || row.label === section.title) continue
        r = rank(row.label, String(row.description || "") + " " + section.title)
        if (r >= 0) out.push({ rank: r, label: row.label, description: String(row.description || ""), place: place, section: section })
      }
    }
    out.sort(function(a, b) { return a.rank - b.rank })
    return out.slice(0, 12)
  }
  function openResult(result) {
    settings.query = ""
    panel.forceActiveFocus()
    // It may be one of the advanced ones; show them for this visit.
    settings.advancedChoice = true
    settings.page = result.section.page
    Qt.callLater(function() {
      scroll.contentItem.contentY = Math.max(0, Math.min(result.section.y - settings.pad, scroll.contentHeight - scroll.height))
      result.section.flash()
    })
  }

  function showPage(key) {
    for (var i = 0; i < pages.length; i++)
      if (pages[i].key === key) { settings.page = key; return true }
    return false
  }

  readonly property bool recording: shortcutRow.recording
  readonly property string recordNote: shortcutRow.note
  function recordShortcut() { shortcutRow.start() }

  function openFor(cell) {
    settings.anchorCell = cell
    if (settings.open) return
    var window = cell ? cell.QsWindow.window : null
    settings.screenName = window && window.screen ? String(window.screen.name || "") : ""
    settings.fitToMonitor()
    scroll.contentItem.contentY = 0
    settings.open = true
    settings.dock.holdForPopup()
    Qt.callLater(function() { panel.forceActiveFocus() })
  }

  function close() {
    if (!settings.open) return
    settings.open = false
    settings.query = ""
    settings.advancedChoice = null
    settings.barSyncPrompt = false
    settings.barSyncPending = null
    settings.dock.popupReleased()
  }

  // ---- Writing settings --------------------------------------------------

  // A configurator subcommand taking one value.
  function run(cmd, value) {
    Util.execDetached(settings.dock.configCmd + " " + cmd + " " + Util.shellQuote(String(value)))
  }

  // A named option; picking the default removes the key from the config.
  function setChoice(key, value, fallback) {
    settings.dock.applySetting(key, value === fallback ? "null" : JSON.stringify(value))
  }

  function oneOf(value, allowed, fallback) {
    var v = String(value || "")
    return allowed.indexOf(v) >= 0 ? v : fallback
  }

  readonly property var monitorOptions: {
    var opts = [{ value: "all", label: "All" }, { value: "focused", label: "Focused" }]
    var sc = Quickshell.screens || []
    for (var i = 0; i < sc.length && opts.length < 5; i++)
      opts.push({ value: "=" + String(sc[i].name || ""), label: String(sc[i].name || "") })
    return opts
  }
  // The dock's gap in unscaled px: what is set, or what the theme gives it.
  readonly property int floatGap: settings.dock.config.edgeGap !== undefined
    ? settings.dock.num0("edgeGap", 0)
    : Math.round(settings.dock.edgeGap / Math.max(0.1, Style.space(100) / 100))
  readonly property string monitorValue: {
    var m = settings.dock.monitorsSetting
    if (Array.isArray(m)) return m.length === 1 ? "=" + String(m[0]) : ""
    return String(m || "") === "focused" ? "focused" : "all"
  }
  function setMonitor(v) {
    if (v === "all") settings.dock.applySetting("monitors", "null")
    else if (v === "focused") settings.dock.applySetting("monitors", JSON.stringify("focused"))
    else settings.dock.applySetting("monitors", JSON.stringify([v.slice(1)]))
  }

  // ---- Taskbar-sync consent prompt --------------------------------------
  // The first time a "Sync taskbar ..." toggle is turned on, the dock must not
  // touch the taskbar until the user explicitly agrees: taskbar sync installs
  // (or refreshes) a clone of the stock bar and restarts the shell. We hold the
  // request here and show a confirmation; only Yes runs it. The configurator
  // records barSyncConsent itself as part of that first write, so declining
  // leaves everything untouched.
  property bool barSyncPrompt: false
  property var barSyncPending: null   // { cmd: string, value: string, toggle: DockToggle }

  function requestBarSync(cmd, value, toggle) {
    if (value === "true" && !settings.dock.barSyncConsent) {
      settings.barSyncPending = { cmd: cmd, value: value, toggle: toggle }
      settings.barSyncPrompt = true
      return
    }
    settings.runBarSync(cmd, value)
  }

  // The configurator refuses a taskbar it can't safely patch (the user's own
  // custom bar, an unsupported version). Say why, rather than nothing.
  function runBarSync(cmd, value) {
    Util.execDetached('out=$(' + settings.dock.configCmd + " " + cmd + " " + value + ' 2>&1 >/dev/null)'
      + ' || omarchy-notification-send "Taskbar sync is not available" "${out#error: }"')
  }

  function confirmBarSync() {
    var p = settings.barSyncPending
    settings.barSyncPrompt = false
    settings.barSyncPending = null
    if (!p) return
    settings.runBarSync(p.cmd, p.value)
  }

  function cancelBarSync() {
    var p = settings.barSyncPending
    settings.barSyncPrompt = false
    settings.barSyncPending = null
    if (p && p.toggle) p.toggle.reset()
  }

  // ---- Window -----------------------------------------------------------

  readonly property var targetScreen: {
    var screens = Quickshell.screens || []
    for (var i = 0; i < screens.length; i++)
      if (String(screens[i].name || "") === settings.screenName) return screens[i]
    return screens.length > 0 ? screens[0] : null
  }

  // Sized once per open, clear of the dock at its largest icon size on either
  // side, so nothing dragged in here ever resizes the window.
  property int fitWidth: Style.space(780)
  property int fitHeight: Style.space(640)
  function fitToMonitor() {
    var m = settings.targetScreen
    if (!m) return
    var room = (settings.dock.maxCardThickness() + settings.dock.edgeGap + Style.spacing.lg) * 2
    var w = m.width - (settings.dock.vertical ? room : Style.space(40))
    var h = m.height - (settings.dock.vertical ? Style.space(80) : room)
    settings.fitWidth = Math.min(Style.space(780), Math.max(w, Math.min(Style.space(560), m.width)))
    settings.fitHeight = Math.min(Style.space(640), Math.max(h, Math.min(Style.space(400), m.height)))
  }

  screen: targetScreen
  visible: open
  color: "transparent"
  implicitWidth: fitWidth + panel.room * 2
  implicitHeight: fitHeight + panel.room * 2
  mask: Region { item: panel.card }
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.namespace: "omarchy-animated-dock-settings"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

  HyprlandFocusGrab {
    active: settings.open
    windows: {
      var out = [settings]
      var w = settings.anchorCell ? settings.anchorCell.QsWindow.window : null
      if (w) out.push(w)
      return out
    }
    onCleared: settings.close()
  }

  readonly property int pad: Style.space(20)
  readonly property int sidebarWidth: Style.space(190)
  readonly property int rowWidth: body.width - Style.space(16) * 2
  readonly property color hairline: Util.alpha(Commons.Color.popups.text, 0.1)

  PopupPanel {
    id: panel
    shown: settings.open
    bounce: settings.dock.motionBounce
    pace: settings.dock.motionPace
    focus: true

    // Handled here, above every control, so they work wherever Tab has gone.
    // Start typing anywhere to search.
    Keys.onPressed: function(event) {
      if (event.text.length !== 1 || !/[a-z0-9]/i.test(event.text) || (event.modifiers & ~Qt.ShiftModifier)) return
      settings.query += event.text
      search.forceActiveFocus()
      event.accepted = true
    }
    Keys.onEscapePressed: {
      if (settings.query !== "") settings.query = ""
      else if (settings.barSyncPrompt) settings.cancelBarSync()
      else settings.close()
    }
    Keys.onUpPressed: if (settings.pageIndex > 0) settings.page = settings.pages[settings.pageIndex - 1].key
    Keys.onDownPressed: if (settings.pageIndex < settings.pages.length - 1) settings.page = settings.pages[settings.pageIndex + 1].key

    // Sidebar
    Item {
      id: sidebar
      x: 0
      y: 0
      width: settings.sidebarWidth
      height: panel.card.height

      Text {
        id: heading
        x: settings.pad
        y: settings.pad
        width: parent.width - settings.pad * 2
        text: "Dock Settings"
        color: Commons.Color.popups.text
        font.family: Style.font.resolvedFamily
        font.pixelSize: Style.font.body
        font.bold: true
        elide: Text.ElideRight
      }

      Rectangle {
        id: searchBox
        x: Style.spacing.md
        y: heading.y + heading.height + Style.spacing.lg
        width: parent.width - Style.spacing.md * 2
        height: Math.round(Style.font.bodySmall * 1.35 + Style.space(14))
        radius: panel.innerRadius(Style.space(6))
        color: Util.alpha(Commons.Color.popups.text, 0.06)
        border.width: 1
        border.color: search.activeFocus ? Commons.Color.accent : Util.alpha(Commons.Color.popups.text, 0.1)
        Text {
          id: searchGlyph
          x: Style.spacing.md
          width: Style.space(22)
          anchors.verticalCenter: parent.verticalCenter
          text: "󰍉"
          color: Util.alpha(Commons.Color.popups.text, 0.55)
          font.family: Style.font.resolvedFamily
          font.pixelSize: Style.font.bodySmall
        }
        TextInput {
          id: search
          anchors.left: searchGlyph.right
          anchors.leftMargin: Style.spacing.sm
          anchors.right: parent.right
          anchors.rightMargin: Style.spacing.sm
          anchors.verticalCenter: parent.verticalCenter
          clip: true
          color: Commons.Color.popups.text
          selectionColor: Util.alpha(Commons.Color.accent, 0.4)
          font.family: Style.font.resolvedFamily
          font.pixelSize: Style.font.bodySmall
          maximumLength: 40
          text: settings.query
          onTextEdited: settings.query = text
          Connections {
            target: settings
            function onQueryChanged() { if (search.text !== settings.query) search.text = settings.query }
          }
          Keys.onReturnPressed: if (settings.results.length > 0) settings.openResult(settings.results[0])
          Keys.onEscapePressed: { settings.query = ""; panel.forceActiveFocus() }
          Text {
            visible: search.text === ""
            text: "Search"
            color: Util.alpha(Commons.Color.popups.text, 0.45)
            font: search.font
          }
        }
        TapHandler { onTapped: search.forceActiveFocus() }
      }

      Flickable {
        x: Style.spacing.md
        y: searchBox.y + searchBox.height + Style.spacing.lg
        width: parent.width - Style.spacing.md * 2
        height: parent.height - y - Style.spacing.md
        contentHeight: nav.implicitHeight
        clip: true
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds

        Column {
          id: nav
          width: parent.width
          spacing: Style.spacing.xs

          Repeater {
            model: settings.pages

            delegate: Rectangle {
              id: tab
              required property var modelData
              readonly property bool current: settings.page === modelData.key && settings.query === ""
              width: nav.width
              height: Math.round(Style.font.bodySmall + Style.spacing.md * 2 + Style.spacing.xs)
              radius: panel.innerRadius(Style.space(6))
              color: current ? Util.alpha(Commons.Color.accent, 0.18)
                : tabHover.hovered ? Util.alpha(Commons.Color.popups.text, 0.07) : "transparent"

              Text {
                id: tabGlyph
                x: Style.spacing.md
                width: Style.space(22)
                anchors.verticalCenter: parent.verticalCenter
                text: tab.modelData.glyph
                color: tab.current ? Commons.Color.accent : Util.alpha(Commons.Color.popups.text, 0.65)
                font.family: Style.font.resolvedFamily
                font.pixelSize: Style.font.body
              }

              Text {
                anchors.left: tabGlyph.right
                anchors.leftMargin: Style.spacing.sm
                anchors.right: parent.right
                anchors.rightMargin: Style.spacing.sm
                anchors.verticalCenter: parent.verticalCenter
                text: tab.modelData.label
                color: Util.alpha(Commons.Color.popups.text, tab.current ? 1 : 0.8)
                font.family: Style.font.resolvedFamily
                font.pixelSize: Style.font.bodySmall
                font.weight: tab.current ? Font.DemiBold : Font.Normal
                elide: Text.ElideRight
              }

              HoverHandler { id: tabHover; cursorShape: Qt.PointingHandCursor }
              TapHandler { onTapped: { settings.query = ""; settings.page = tab.modelData.key; panel.forceActiveFocus() } }
            }
          }
        }
      }

      Rectangle {
        anchors.right: parent.right
        width: 1
        height: parent.height
        color: settings.hairline
      }
    }

    // Page title
    Item {
      id: header
      x: sidebar.x + sidebar.width + settings.pad
      y: settings.pad
      width: panel.card.width - x - settings.pad
      height: Math.max(titles.implicitHeight, closeButton.height)

      Column {
        id: titles
        anchors.left: parent.left
        anchors.right: closeButton.left
        anchors.rightMargin: Style.spacing.md
        anchors.verticalCenter: parent.verticalCenter
        spacing: Math.max(1, Style.space(2))

        Text {
          width: parent.width
          text: settings.query !== "" ? "Search" : settings.pages[settings.pageIndex].label
          color: Commons.Color.popups.text
          font.family: Style.font.resolvedFamily
          font.pixelSize: Style.font.heading
          font.bold: true
          elide: Text.ElideRight
        }

        Text {
          width: parent.width
          text: settings.query === "" ? settings.pages[settings.pageIndex].hint
            : settings.results.length === 0 ? "Nothing matches “" + settings.query + "”" : "Results for “" + settings.query + "”"
          color: Util.alpha(Commons.Color.popups.text, 0.6)
          font.family: Style.font.resolvedFamily
          font.pixelSize: Style.font.bodySmall
          elide: Text.ElideRight
        }
      }

      DockButton {
        id: closeButton
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        iconText: "✕"
        onClicked: settings.close()
      }
    }

    Rectangle {
      x: sidebar.x + sidebar.width
      y: header.y + header.height + settings.pad - 1
      width: panel.card.width - x
      height: 1
      color: settings.hairline
    }

    ListView {
      id: resultList
      visible: settings.query !== ""
      x: header.x
      y: header.y + header.height + settings.pad * 2
      width: header.width
      height: panel.card.height - y - settings.pad
      clip: true
      spacing: Style.spacing.xs
      model: visible ? settings.results : []
      delegate: Rectangle {
        id: result
        required property var modelData
        width: resultList.width
        height: resultText.implicitHeight + Style.space(18)
        radius: Style.cornerRadius > 0 ? Style.space(8) : 0
        color: Util.alpha(Commons.Color.popups.text, resultHover.hovered ? 0.09 : 0.035)
        Column {
          id: resultText
          x: Style.space(14)
          anchors.verticalCenter: parent.verticalCenter
          width: parent.width - x * 2 - place.width - Style.spacing.lg
          spacing: Math.max(1, Style.space(2))
          Text {
            width: parent.width
            text: result.modelData.label
            elide: Text.ElideRight
            color: Commons.Color.popups.text
            font.family: Style.font.resolvedFamily
            font.pixelSize: Style.font.bodySmall
            font.weight: Font.DemiBold
          }
          Text {
            visible: text !== ""
            width: parent.width
            text: result.modelData.description
            elide: Text.ElideRight
            color: Util.alpha(Commons.Color.popups.text, 0.6)
            font.family: Style.font.resolvedFamily
            font.pixelSize: Style.font.caption
          }
        }
        Text {
          id: place
          anchors.right: parent.right
          anchors.rightMargin: Style.space(14)
          anchors.verticalCenter: parent.verticalCenter
          text: result.modelData.place
          color: Commons.Color.accent
          font.family: Style.font.resolvedFamily
          font.pixelSize: Style.font.caption
        }
        HoverHandler { id: resultHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: settings.openResult(result.modelData) }
      }
    }

    ScrollView {
      id: scroll
      visible: settings.query === ""
      x: header.x
      y: header.y + header.height + settings.pad
      width: header.width + settings.pad
      height: panel.card.height - y
      clip: true
      contentWidth: availableWidth
      contentHeight: body.implicitHeight
      ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
      ScrollBar.vertical.policy: contentHeight > height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff

      Column {
        id: body
        // The right margin is the scroll bar's room.
        width: header.width
        topPadding: settings.pad
        bottomPadding: settings.pad
        spacing: Style.space(22)

        SettingsSection {
          width: parent.width
          page: "style"
          visible: settings.page === "style"
          title: "Presets"

          Grid {
            columns: 3
            columnSpacing: Style.spacing.lg
            rowSpacing: Style.spacing.lg
            Repeater {
              model: settings.dock.presetLooks
              StyleCard {
                required property var modelData
                width: Math.floor((settings.rowWidth - Style.spacing.lg * 2) / 3)
                name: modelData.label
                look: modelData.look
                selected: settings.dock.activePreset === modelData.key
                onClicked: settings.dock.applyPreset(modelData.key)
              }
            }
          }
          SettingChoice {
            visible: settings.dock.glass !== ""
            label: "Glass tone"
            options: [{ value: "light", label: "Light" }, { value: "dark", label: "Dark" }]
            value: settings.dock.glassLight ? "light" : "dark"
            onChanged: function(v) { settings.dock.applySetting("glassTone", JSON.stringify(v)) }
          }

          SettingSlider {
            visible: settings.dock.glass !== ""
            label: "Glass opacity"
            dock: settings.dock
            liveKey: "backgroundOpacity"
            liveScale: 0.01
            description: "How strongly the glass is tinted."
            value: Math.round(settings.dock.fraction("backgroundOpacity", 1.0) * 100)
            onReleased: function(v) { settings.run("opacity", v / 100) }
          }
        }

        SettingsSection {
          width: parent.width
          page: "style"
          visible: settings.page === "style"
          title: "Your styles"

          Text {
            visible: settings.dock.savedStyleNames.length === 0
            width: parent.width
            text: "Save the current look to switch back to it any time, or paste a code from someone else."
            color: Util.alpha(Commons.Color.popups.text, 0.6)
            font.family: Style.font.resolvedFamily
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.WordWrap
          }
          Grid {
            visible: settings.dock.savedStyleNames.length > 0
            columns: 3
            columnSpacing: Style.spacing.lg
            rowSpacing: Style.spacing.lg
            Repeater {
              model: settings.dock.savedStyleNames
              StyleCard {
                required property string modelData
                width: Math.floor((settings.rowWidth - Style.spacing.lg * 2) / 3)
                name: modelData
                look: settings.dock.savedStyles[modelData] || ({})
                selected: settings.dock.activeStyle === modelData
                removable: true
                onClicked: settings.dock.applyStyle(modelData)
                onRemoveRequested: settings.dock.deleteStyle(modelData)
              }
            }
          }
          SettingRow {
            label: "Keep this look"
            description: "Save the dock as it is now under a name."
            DockButton {
              iconText: "󰆓"
              text: "Save current…"
              onClicked: { settings.close(); settings.dock.saveStylePrompt() }
            }
          }
          SettingRow {
            label: "Share"
            description: "Copy this look as a short code, or use one you copied from someone else."
            Row {
              spacing: Style.spacing.xs
              DockButton {
                id: copyCode
                property bool done: false
                iconText: done ? "󰄬" : "󰆏"
                text: done ? "Copied" : "Copy code"
                onClicked: { settings.dock.copyStyleCode(); done = true; copied.restart() }
                Timer { id: copied; interval: 1800; onTriggered: copyCode.done = false }
              }
              DockButton {
                iconText: "󰆒"
                text: "Paste code"
                onClicked: settings.dock.pasteStyleCode()
              }
            }
          }
        }
        SettingsSection {
          width: parent.width
          page: "background"
          visible: settings.page === "background"
          title: "Background"

          SettingSlider {
            visible: settings.dock.glass === ""
            label: "Background opacity"
            dock: settings.dock
            liveKey: "backgroundOpacity"
            liveScale: 0.01
            value: Math.round(settings.dock.fraction("backgroundOpacity", 1.0) * 100)
            onReleased: function(v) { settings.run("opacity", v / 100) }
          }

          SettingChoice {
            label: "Corner shape"
            options: [{ value: "rounded", label: "Rounded" }, { value: "square", label: "Square" }, { value: "pill", label: "Pill" }]
            value: settings.dock.cornerShape
            onChanged: function(v) { settings.run("corner-shape", v) }
          }
        }

        SettingsSection {
          width: parent.width
          page: "background"
          visible: settings.page === "background"
          title: "Border"

          DockToggle {
            label: "Border"
            description: "Outline around the dock."
            width: parent.width
            stored: settings.dock.flag("border", true)
            onRequestWrite: function(v) { settings.dock.applySetting("border", String(v)) }
          }

          SettingSlider {
            visible: settings.advanced && settings.dock.flag("border", true)
            label: "Border opacity"
            dock: settings.dock
            liveKey: "borderOpacity"
            liveScale: 0.01
            value: Math.round(settings.dock.fraction("borderOpacity", 1.0) * 100)
            onReleased: function(v) { settings.dock.applySetting("borderOpacity", String(v / 100)) }
          }
        }

        SettingsSection {
          width: parent.width
          page: "background"
          visible: settings.page === "background"
          title: "Glow"

          DockToggle {
            label: "Border glow"
            description: "Soft halo blooming out from the dock's border."
            width: parent.width
            stored: settings.dock.flag("glow", false)
            onRequestWrite: function(v) { settings.run("glow", v) }
          }

          SettingSlider {
            visible: settings.dock.flag("glow", false)
            label: "Glow strength"
            dock: settings.dock
            liveKey: "glowAmount"
            liveScale: 0.01
            value: Math.round(settings.dock.fraction("glowAmount", 0.5) * 100)
            onReleased: function(v) { settings.run("glow-amount", v / 100) }
          }

          SettingChoice {
            visible: settings.advanced && settings.dock.flag("glow", false)
            label: "Glow focus"
            description: "Which side the glow comes from."
            options: [{ value: "full", label: "Full" }, { value: "top", label: "Top" }, { value: "bottom", label: "Bottom" }]
            value: settings.oneOf(settings.dock.config.glowFocus, ["top", "bottom"], "full")
            onChanged: function(v) { settings.run("glow-focus", v) }
          }
        }

        SettingsSection {
          width: parent.width
          page: "background"
          visible: settings.page === "background"
          title: "Shadow"

          DockToggle {
            label: "Drop shadow"
            description: "Lifts the dock off light themes and busy wallpapers."
            width: parent.width
            stored: settings.dock.flag("shadow", false)
            onRequestWrite: function(v) { settings.dock.applySetting("shadow", String(v)) }
          }

          SettingSlider {
            visible: settings.advanced && settings.dock.flag("shadow", false)
            label: "Shadow strength"
            dock: settings.dock
            liveKey: "shadowStrength"
            liveScale: 0.01
            value: Math.round(settings.dock.shadowStrength * 100)
            onReleased: function(v) { settings.dock.applySetting("shadowStrength", String(Math.round(v) / 100)) }
          }
        }

        SettingsSection {
          width: parent.width
          page: "icons"
          visible: settings.page === "icons"
          title: "Size"

          SettingSlider {
            label: "Icon size"
            dock: settings.dock
            liveKey: "iconSize"
            liveScale: 1
            description: settings.dock.fitted ? "Shrunk for now so the dock fits the screen." : ""
            value: settings.dock.num("iconSize", 44)
            minimum: 24
            maximum: 96
            step: 2
            format: function(v) { return Math.round(v) + " px" }
            onReleased: function(v) { settings.dock.applySetting("iconSize", String(Math.round(v))) }
          }

          DockToggle {
            visible: settings.advanced
            label: "Fit to screen"
            description: "Shrink the icons when the dock is longer than the screen."
            width: parent.width
            stored: settings.dock.flag("fitToScreen", true)
            onRequestWrite: function(v) { settings.dock.applySetting("fitToScreen", String(v)) }
          }
          SettingSlider {
            visible: settings.advanced
            label: "Spacing"
            description: "Room between the icons."
            dock: settings.dock
            liveKey: "spacing"
            liveScale: 1
            value: settings.dock.num0("spacing", 6)
            minimum: 0
            maximum: 30
            step: 1
            format: function(v) { return Math.round(v) + " px" }
            onReleased: function(v) { settings.dock.applySetting("spacing", String(Math.round(v))) }
          }
          SettingSlider {
            visible: settings.advanced
            label: "Icon opacity"
            description: ""
            dock: settings.dock
            liveKey: "iconOpacity"
            liveScale: 0.01
            value: Math.round(settings.dock.iconOpacity * 100)
            minimum: 10
            maximum: 100
            step: 5
            format: function(v) { return Math.round(v) + "%" }
            onReleased: function(v) { settings.dock.applySetting("iconOpacity", String(Math.round(v) / 100)) }
          }
        }

        SettingsSection {
          width: parent.width
          page: "icons"
          visible: settings.page === "icons"
          title: "Colour"

          DockToggle {
            label: "Omarchy theme icons"
            description: "Use the theme-coloured icons from the app menu. Apps without one keep their own."
            width: parent.width
            stored: settings.dock.themedIcons
            onRequestWrite: function(v) { settings.dock.applySetting("themedIcons", String(v)) }
          }
          DockToggle {
            visible: settings.advanced
            label: "One-colour icons"
            description: "Draw every icon in the text colour."
            width: parent.width
            stored: settings.dock.flag("monochrome", false)
            onRequestWrite: function(v) { settings.dock.applySetting("monochrome", String(v)) }
          }
          DockToggle {
            visible: settings.advanced
            label: "Icon tiles"
            description: "Put each icon on a rounded tile."
            width: parent.width
            stored: settings.dock.flag("tiles", false)
            onRequestWrite: function(v) { settings.dock.applySetting("tiles", String(v)) }
          }
        }

        SettingsSection {
          width: parent.width
          page: "icons"
          visible: settings.page === "icons"
          title: "Magnification"

          SettingSlider {
            label: "Magnification"
            dock: settings.dock
            liveKey: "zoom"
            liveScale: 0.01
            description: "How much icons grow under the pointer."
            value: Math.round(settings.dock.fraction("zoom", 0.48) * 100)
            onReleased: function(v) { settings.dock.applySetting("zoom", String(v / 100)) }
          }

          SettingSlider {
            visible: settings.advanced && settings.dock.flag("magnify", true)
            label: "Reach"
            dock: settings.dock
            liveKey: "zoomSpread"
            liveScale: 0.01
            description: "How far the effect spreads to nearby icons."
            value: Math.round(settings.dock.zoomSpread * 100)
            minimum: 50
            maximum: 200
            step: 10
            format: function(v) { return "×" + (v / 100).toFixed(1) }
            onReleased: function(v) { settings.dock.applySetting("zoomSpread", String(Math.round(v) / 100)) }
          }
          SettingSlider {
            visible: settings.advanced && settings.dock.flag("magnify", true)
            label: "Lift"
            description: "How far a magnified icon rises out of the dock."
            dock: settings.dock
            liveKey: "zoomRaise"
            liveScale: 0.01
            value: Math.round(settings.dock.zoomRaise * 100)
            minimum: 0
            maximum: 100
            step: 5
            format: function(v) { return Math.round(v) + "%" }
            onReleased: function(v) { settings.dock.applySetting("zoomRaise", String(Math.round(v) / 100)) }
          }

          DockToggle {
            visible: settings.advanced
            label: "Smooth curve"
            description: "Gaussian zoom: a gentle bell curve instead of the fishbowl shape."
            width: parent.width
            stored: settings.dock.flag("gaussianZoom", true)
            onRequestWrite: function(v) { settings.dock.applySetting("gaussianZoom", String(v)) }
          }
        }

        SettingsSection {
          width: parent.width
          page: "icons"
          visible: settings.page === "icons"
          title: "Animation"
          SettingChoice {
            label: "Motion"
            description: "How the whole dock moves: magnifying, opening, dragging and hiding."
            options: [{ value: "calm", label: "Calm" }, { value: "normal", label: "Normal" }, { value: "lively", label: "Lively" }]
            value: settings.dock.motion
            onChanged: function(v) { settings.setChoice("motion", v, "normal") }
          }

          DockToggle {
            visible: settings.advanced
            label: "Animate icons"
            description: "Grow an icon in when its app opens and shrink it away when it closes."
            width: parent.width
            stored: settings.dock.flag("animateIcons", true)
            onRequestWrite: function(v) { settings.dock.applySetting("animateIcons", String(v)) }
          }

          DockToggle {
            visible: settings.advanced
            label: "Launch feedback"
            description: "Pulse an app's icon until its window opens."
            width: parent.width
            stored: settings.dock.flag("launchFeedback", true)
            onRequestWrite: function(v) { settings.dock.applySetting("launchFeedback", String(v)) }
          }

          DockToggle {
            visible: settings.advanced
            label: "Bounce for attention"
            description: "Bounce an app's icon when one of its windows needs you."
            width: parent.width
            stored: settings.dock.flag("attention", true)
            onRequestWrite: function(v) { settings.dock.applySetting("attention", String(v)) }
          }
        }

        SettingsSection {
          width: parent.width
          page: "position"
          visible: settings.page === "position"
          title: "Placement"

          SettingChoice {
            label: "Screen edge"
            options: [{ value: "bottom", label: "Bottom" }, { value: "top", label: "Top" }, { value: "left", label: "Left" }, { value: "right", label: "Right" }]
            value: settings.dock.edge
            onChanged: function(v) { settings.dock.applySetting("edge", JSON.stringify(v)) }
          }

          DockToggle {
            label: "Full length"
            description: "Span the whole edge of the screen."
            width: parent.width
            stored: settings.dock.flag("fullWidth", false)
            onRequestWrite: function(v) { settings.dock.applySetting("fullWidth", String(v)) }
          }

          SettingChoice {
            visible: !settings.dock.flag("fullWidth", false)
            label: "Alignment"
            options: settings.dock.vertical
              ? [{ value: "start", label: "Top" }, { value: "center", label: "Middle" }, { value: "end", label: "Bottom" }]
              : [{ value: "start", label: "Left" }, { value: "center", label: "Center" }, { value: "end", label: "Right" }]
            value: settings.dock.align
            onChanged: function(v) { settings.dock.applySetting("align", JSON.stringify(v)) }
          }
        }

        SettingsSection {
          width: parent.width
          page: "position"
          visible: settings.page === "position"
          title: "Height"

          SettingSlider {
            label: "Float"
            dock: settings.dock
            liveKey: "edgeGap"
            liveScale: 1
            description: "How far the dock sits off the screen edge."
            value: settings.floatGap
            minimum: 0
            maximum: 80
            step: 2
            format: function(v) { return v < 1 ? "Flush" : Math.round(v) + " px" }
            onReleased: function(v) { settings.dock.applySetting("edgeGap", String(Math.round(v))) }
          }

          SettingSlider {
            label: "Thickness"
            dock: settings.dock
            liveKey: "padding"
            liveScale: 1
            description: "Space between the icons and the dock's edges."
            value: settings.dock.num0("padding", 8)
            minimum: 0
            maximum: 30
            step: 1
            format: function(v) { return Math.round(v) + " px" }
            onReleased: function(v) { settings.dock.applySetting("padding", String(Math.round(v))) }
          }
        }

        SettingsSection {
          width: parent.width
          page: "position"
          visible: settings.page === "position" && !settings.dock.flag("autohide", true)
          title: "Windows"

          DockToggle {
            label: "Reserve screen space"
            description: "Keep tiled and maximized windows clear of the dock."
            width: parent.width
            stored: settings.dock.flag("reserveSpace", true)
            onRequestWrite: function(v) { settings.dock.applySetting("reserveSpace", String(v)) }
          }
        }

        SettingsSection {
          width: parent.width
          page: "position"
          visible: settings.page === "position" && ((Quickshell.screens || []).length > 1 || settings.dock.monitorsSetting !== undefined)
          title: "Monitors"

          SettingChoice {
            label: "Show on"
            options: settings.monitorOptions
            value: settings.monitorValue
            onChanged: function(v) { settings.setMonitor(v) }
          }
        }

        SettingsSection {
          width: parent.width
          page: "hiding"
          visible: settings.page === "hiding"
          title: "Auto-hide"

          DockToggle {
            label: "Auto-hide"
            description: "Slide the dock off-screen until the pointer reaches the edge."
            width: parent.width
            stored: settings.dock.flag("autohide", true)
            onRequestWrite: function(v) { settings.dock.applySetting("autohide", String(v)) }
          }

          DockToggle {
            visible: settings.dock.flag("autohide", true)
            label: "Only hide behind windows"
            description: "Intelli-hide: the dock stays up until a window covers it."
            width: parent.width
            stored: settings.dock.flag("intellihide", false)
            onRequestWrite: function(v) { settings.dock.applySetting("intellihide", String(v)) }
          }

          DockToggle {
            visible: settings.dock.flag("autohide", true)
            label: "Stay hidden over fullscreen apps"
            description: "Reaching the edge won't bring the dock up over a game or video."
            width: parent.width
            stored: settings.dock.flag("dodge", true)
            onRequestWrite: function(v) { settings.dock.applySetting("dodge", String(v)) }
          }
          DockToggle {
            visible: settings.advanced && settings.dock.flag("autohide", true)
            label: "Reveal along the whole edge"
            description: "Not only where the dock sits."
            width: parent.width
            stored: settings.dock.flag("hotspotFullWidth", false)
            onRequestWrite: function(v) { settings.dock.applySetting("hotspotFullWidth", String(v)) }
          }
          DockToggle {
            visible: settings.advanced && settings.dock.flag("autohide", true)
            label: "Show on empty workspaces"
            description: "Keep the dock up while a workspace has no windows."
            width: parent.width
            stored: settings.dock.flag("showWhenEmpty", false)
            onRequestWrite: function(v) { settings.dock.applySetting("showWhenEmpty", String(v)) }
          }
        }

        SettingsSection {
          width: parent.width
          page: "hiding"
          visible: settings.advanced && settings.page === "hiding" && settings.dock.flag("autohide", true)
          title: "Motion"

          SettingSlider {
            label: "Hide delay"
            description: "How long the dock waits after the pointer leaves."
            value: settings.dock.hideDelay
            maximum: 2000
            step: 50
            format: function(v) { return Math.round(v) + " ms" }
            onReleased: function(v) { settings.dock.applySetting("hideDelay", String(Math.round(v))) }
          }

          SettingChoice {
            label: "How it appears"
            options: [{ value: "slide", label: "Slide" }, { value: "fade", label: "Fade" }, { value: "slideFade", label: "Slide + fade" }]
            value: settings.dock.revealStyle
            onChanged: function(v) { settings.setChoice("revealStyle", v, "slide") }
          }
        }

        SettingsSection {
          width: parent.width
          page: "apps"
          visible: settings.page === "apps"
          title: "Window previews"

          DockToggle {
            label: "Preview on hover"
            description: "Rest the pointer on an open app to see its windows."
            width: parent.width
            stored: settings.dock.flag("hoverPreviews", true)
            onRequestWrite: function(v) { settings.dock.applySetting("hoverPreviews", String(v)) }
          }
          DockToggle {
            visible: settings.dock.flag("hoverPreviews", true)
            label: "Media controls"
            description: "Play, pause and skip in the preview of a playing app."
            width: parent.width
            stored: settings.dock.flag("mediaControls", true)
            onRequestWrite: function(v) { settings.dock.applySetting("mediaControls", String(v)) }
          }

          DockToggle {
            visible: settings.advanced
            label: "Preview in the right-click menu"
            description: "Show the same live thumbnails above the menu."
            width: parent.width
            stored: settings.dock.flag("previews", true)
            onRequestWrite: function(v) { settings.dock.applySetting("previews", String(v)) }
          }
        }

        SettingsSection {
          width: parent.width
          page: "apps"
          visible: settings.page === "apps"
          title: "Running apps"

          DockToggle {
            label: "Show running apps"
            description: "List open apps that aren't pinned after a divider."
            width: parent.width
            stored: settings.dock.flag("showRunning", true)
            onRequestWrite: function(v) { settings.dock.applySetting("showRunning", String(v)) }
          }

          SettingChoice {
            visible: settings.advanced
            label: "Show apps from"
            options: [{ value: "none", label: "Everywhere" }, { value: "workspace", label: "Workspace" }, { value: "monitor", label: "Monitor" }]
            value: settings.dock.isolate
            onChanged: function(v) { settings.setChoice("isolate", v, "none") }
          }
        }

        SettingsSection {
          width: parent.width
          page: "apps"
          visible: settings.page === "apps"
          title: "Menu icon"

          SettingChoice {
            label: "Menu icon opens"
            description: "Drag an app from the grid onto the dock to pin it."
            options: [{ value: "dock", label: "App grid" }, { value: "omarchy", label: "Omarchy menu" }]
            value: settings.dock.appsMenu
            onChanged: function(v) { settings.setChoice("appsMenu", v, "dock") }
          }
        }

        SettingsSection {
          width: parent.width
          page: "keyboard"
          visible: settings.page === "keyboard"
          title: "Shortcut"
          ShortcutRow {
            id: shortcutRow
            service: settings.dock.shortcut
            window: settings
            onPicked: function(shortcut) { settings.dock.applySetting("shortcut", JSON.stringify(shortcut)) }
            onFinished: panel.forceActiveFocus()
          }
          SettingRow {
            label: "Try it now"
            description: "Closes this window and hands the keyboard to the dock."
            DockButton {
              iconText: "󰌌"
              text: "Start"
              onClicked: { settings.close(); settings.dock.beginKeys() }
            }
          }
        }

        SettingsSection {
          width: parent.width
          page: "keyboard"
          visible: settings.page === "keyboard"
          title: "On the dock"
          KeyRow {
            label: "Move along the dock"
            description: "H J K L and Tab work too."
            keys: ["←", "→", "↑", "↓"]
          }
          KeyRow {
            label: "First or last icon"
            description: ""
            keys: ["Home", "End"]
          }
          KeyRow {
            label: "Open"
            description: "Opens the app, or a folder."
            keys: ["Enter", "Space"]
          }
          KeyRow {
            label: "Go straight to an icon"
            description: "The numbers show on the icons."
            keys: ["1 – 9"]
          }
          KeyRow {
            label: "Right-click menu"
            description: ""
            keys: ["M"]
          }
          KeyRow {
            label: "Leave"
            description: "Pressing your shortcut again works too."
            keys: ["Esc"]
          }
        }

        SettingsSection {
          width: parent.width
          page: "keyboard"
          visible: settings.page === "keyboard"
          title: "In this window"
          KeyRow {
            label: "Change page"
            description: ""
            keys: ["↑", "↓"]
          }
          KeyRow {
            label: "Search every setting"
            description: "Just start typing."
            keys: ["A – Z"]
          }
          KeyRow {
            label: "Close"
            description: ""
            keys: ["Esc"]
          }
        }

        SettingsSection {
          width: parent.width
          page: "indicators"
          visible: settings.page === "indicators"
          title: "Open apps"

          SettingChoice {
            label: "Running indicator"
            description: "The mark beside an app that is open."
            options: [{ value: "dot", label: "Dot" }, { value: "dots", label: "Dots" }, { value: "line", label: "Line" }, { value: "none", label: "None" }]
            value: settings.dock.runningIndicator
            onChanged: function(v) { settings.setChoice("runningIndicator", v, "dot") }
          }

          SettingChoice {
            visible: settings.advanced && settings.dock.runningIndicator !== "none"
            label: "Indicator colour"
            options: [{ value: "accent", label: "Accent" }, { value: "text", label: "Text" }]
            value: settings.oneOf(settings.dock.config.indicatorColor, ["text"], "accent")
            onChanged: function(v) { settings.setChoice("indicatorColor", v, "accent") }
          }

          SettingChoice {
            visible: settings.advanced && settings.dock.runningIndicator !== "none"
            label: "Indicator side"
            options: [{ value: "edge", label: "Screen edge" }, { value: "inner", label: "Inner side" }]
            value: settings.dock.indicatorInner ? "inner" : "edge"
            onChanged: function(v) { settings.setChoice("indicatorPosition", v, "edge") }
          }

          SettingChoice {
            label: "Focused app"
            description: "How the app you are using stands out."
            options: [{ value: "subtle", label: "Subtle" }, { value: "indicator", label: "Mark" }, { value: "tile", label: "Tile" }, { value: "both", label: "Both" }]
            value: settings.dock.focusHighlight
            onChanged: function(v) { settings.setChoice("focusHighlight", v, "subtle") }
          }
        }

        SettingsSection {
          width: parent.width
          page: "indicators"
          visible: settings.page === "indicators"
          title: "Notification badges"

          DockToggle {
            label: "Notification badges"
            description: "Show unread notifications on each app's icon."
            width: parent.width
            stored: settings.dock.flag("notificationBadges", true)
            onRequestWrite: function(v) { settings.dock.applySetting("notificationBadges", String(v)) }
          }
          DockToggle {
            label: "Progress and app counts"
            description: "Downloads and unread counts, for apps that report them."
            width: parent.width
            stored: settings.dock.flag("appProgress", true)
            onRequestWrite: function(v) { settings.dock.applySetting("appProgress", String(v)) }
          }

          SettingChoice {
            visible: settings.advanced && settings.dock.notificationBadges
            label: "Badge style"
            options: [{ value: "count", label: "Count" }, { value: "dot", label: "Dot" }]
            value: settings.dock.badgeDot ? "dot" : "count"
            onChanged: function(v) { settings.setChoice("badgeStyle", v, "count") }
          }

          SettingChoice {
            visible: settings.advanced && settings.dock.notificationBadges
            label: "Badge colour"
            options: [{ value: "urgent", label: "Urgent" }, { value: "accent", label: "Accent" }]
            value: settings.oneOf(settings.dock.config.badgeColor, ["accent"], "urgent")
            onChanged: function(v) { settings.setChoice("badgeColor", v, "urgent") }
          }
        }

        SettingsSection {
          width: parent.width
          page: "indicators"
          visible: settings.page === "indicators"
          title: "Name labels"

          DockToggle {
            label: "Show names on hover"
            description: "Show an icon's name when the pointer is over it."
            width: parent.width
            stored: settings.dock.flag("tooltips", true)
            onRequestWrite: function(v) { settings.dock.applySetting("tooltips", String(v)) }
          }

          SettingChoice {
            visible: settings.advanced && settings.dock.flag("tooltips", true)
            label: "Label size"
            options: [{ value: "small", label: "Small" }, { value: "normal", label: "Normal" }, { value: "large", label: "Large" }]
            value: settings.oneOf(settings.dock.config.labelSize, ["small", "large"], "normal")
            onChanged: function(v) { settings.setChoice("labelSize", v, "normal") }
          }

          SettingChoice {
            visible: settings.advanced && settings.dock.flag("tooltips", true)
            label: "Label style"
            options: [{ value: "pill", label: "Pill" }, { value: "plain", label: "Plain text" }]
            value: settings.dock.labelPlain ? "plain" : "pill"
            onChanged: function(v) { settings.setChoice("labelStyle", v, "pill") }
          }
        }

        SettingsSection {
          width: parent.width
          page: "profiles"
          visible: settings.page === "profiles"
          title: "Profiles"
          SettingChoice {
            visible: settings.dock.profileNames.length > 0
            label: "Use"
            description: settings.dock.activeProfile === "" ? "The main dock is showing."
              : "Showing " + settings.dock.activeProfile + ". Changes to apps and looks go to it."
            options: [{ value: "", label: "Automatic" }].concat(settings.dock.profileNames.map(function(n) { return { value: n, label: n } }))
            value: String(settings.dock.storedConfig.profile || "")
            onChanged: function(v) { settings.dock.applySetting("profile", v === "" ? "null" : JSON.stringify(v)) }
          }
          SettingRow {
            label: "New profile"
            description: "Starts as a copy of this dock. A profile has its own apps and look; the other settings are shared."
            DockButton {
              iconText: "󰐕"
              text: "Add…"
              onClicked: { settings.close(); settings.dock.newProfilePrompt() }
            }
          }
        }

        Repeater {
          model: settings.page === "profiles" ? settings.dock.profileNames : []
          delegate: SettingsSection {
            id: profile
            required property string modelData
            readonly property var info: settings.dock.profiles[modelData] || ({})
            width: body.width
            title: modelData
            SettingRow {
              label: "On monitors"
              description: "Take over on these screens."
              Row {
                spacing: Style.spacing.xs
                Repeater {
                  model: (Quickshell.screens || []).map(function(sc) { return String(sc.name || "") })
                  DockButton {
                    required property string modelData
                    text: modelData
                    selected: settings.dock.ruleHas(profile.info.monitors, modelData)
                    onClicked: settings.dock.toggleRule(profile.modelData, "monitors", profile.info.monitors, modelData)
                  }
                }
              }
            }
            SettingRow {
              label: "On workspaces"
              description: "A workspace wins over a monitor."
              Row {
                spacing: Style.space(3)
                Repeater {
                  model: ["1", "2", "3", "4", "5", "6", "7", "8", "9", "10"]
                  DockButton {
                    required property string modelData
                    text: modelData
                    selected: settings.dock.ruleHas(profile.info.workspaces, modelData)
                    onClicked: settings.dock.toggleRule(profile.modelData, "workspaces", profile.info.workspaces, modelData)
                  }
                }
              }
            }
            SettingRow {
              label: "Delete profile"
              description: "The main dock is not touched."
              DockButton {
                id: deleteProfile
                property bool armed: false
                iconText: "󰆴"
                text: armed ? "Click again to delete" : "Delete"
                onClicked: {
                  if (!armed) { armed = true; disarmProfile.restart(); return }
                  settings.dock.deleteProfile(profile.modelData)
                }
                Timer { id: disarmProfile; interval: 4000; onTriggered: deleteProfile.armed = false }
              }
            }
          }
        }

        SettingsSection {
          width: parent.width
          page: "taskbar"
          visible: settings.page === "taskbar"
          title: "Match the taskbar to the dock"

          DockToggle {
            id: opacitySyncToggle
            label: "Sync look"
            description: "Give the taskbar the dock's glass, colours and opacity."
            width: parent.width
            stored: settings.dock.flag("matchBarOpacity", false)
            onRequestWrite: function(v) { settings.requestBarSync("matchbar-opacity", v ? "true" : "false", opacitySyncToggle) }
          }

          DockToggle {
            id: cornersSyncToggle
            label: "Sync corners"
            description: "Give the taskbar the dock's corner shape."
            width: parent.width
            stored: settings.dock.flag("matchBarCorners", false)
            onRequestWrite: function(v) { settings.requestBarSync("matchbar-corners", v ? "true" : "false", cornersSyncToggle) }
          }

          DockToggle {
            id: glowSyncToggle
            label: "Sync glow"
            description: "Give the taskbar the dock's border glow."
            width: parent.width
            stored: settings.dock.flag("matchBarGlow", false)
            onRequestWrite: function(v) { settings.requestBarSync("matchbar-glow", v ? "true" : "false", glowSyncToggle) }
          }
        }

        SettingsSection {
          width: parent.width
          page: "about"
          visible: settings.page === "about"
          title: "Animated Dock"

          SettingRow {
            label: "Version"
            Text {
              text: settings.dock.version
              color: Util.alpha(Commons.Color.popups.text, 0.75)
              font.family: Style.font.resolvedFamily
              font.pixelSize: Style.font.bodySmall
            }
          }

          SettingRow {
            label: "Support the project"
            description: "Buy the developer a coffee on Ko-fi."
            KofiButton {
              onClicked: {
                settings.close()
                Util.execDetached("xdg-open https://ko-fi.com/davedes")
              }
            }
          }
        }

        SettingsSection {
          width: parent.width
          page: "about"
          visible: settings.page === "about"
          title: "Defaults"

          SettingRow {
            label: "Welcome tour"
            description: "Pick a position, a look and your apps again."
            DockButton {
              iconText: "󰋼"
              text: "Open"
              onClicked: { settings.close(); settings.dock.openWelcome() }
            }
          }
          SettingRow {
            label: "Reset to defaults"
            description: "Your pinned items and taskbar sync choices are kept."
            // Two clicks, so one stray click can't wipe a tuned dock.
            DockButton {
              id: resetButton
              property bool armed: false
              iconText: "󰑓"
              text: armed ? "Click again to reset" : "Reset"
              onClicked: {
                if (!armed) { armed = true; disarm.restart(); return }
                armed = false
                settings.dock.resetSettings()
              }
              Timer { id: disarm; interval: 4000; onTriggered: resetButton.armed = false }
            }
          }
        }

        DockButton {
          visible: ["background", "icons", "hiding", "apps", "indicators"].indexOf(settings.page) >= 0
          anchors.horizontalCenter: parent.horizontalCenter
          iconText: settings.advanced ? "󰅃" : "󰅀"
          text: settings.advanced ? "Show fewer options" : "Show advanced options"
          onClicked: settings.setAdvanced(!settings.advanced)
        }
      }
    }

    // "Style changed · Undo", for a few seconds after a sweeping change.
    Rectangle {
      id: toast
      readonly property bool shown: settings.dock.undoState !== null
      property string label: ""
      onShownChanged: if (shown) label = settings.dock.undoState.label
      x: scroll.x + Math.round((header.width - width) / 2)
      y: panel.card.height - (shown ? height + Style.space(18) : 0)
      width: toastRow.implicitWidth + Style.space(16)
      height: toastRow.implicitHeight + Style.space(12)
      radius: Style.cornerRadius > 0 ? Style.space(10) : 0
      color: Qt.tint(Commons.Color.popups.background, Util.alpha(Commons.Color.popups.text, 0.14))
      border.width: 1
      border.color: Util.alpha(Commons.Color.popups.text, 0.2)
      visible: opacity > 0
      opacity: shown ? 1 : 0
      Behavior on opacity { NumberAnimation { duration: Style.duration(160) } }
      Behavior on y { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutBack; easing.overshoot: settings.dock.motionBounce } }
      Row {
        id: toastRow
        anchors.centerIn: parent
        leftPadding: Style.space(8)
        spacing: Style.spacing.lg
        Text {
          anchors.verticalCenter: parent.verticalCenter
          text: toast.label
          color: Commons.Color.popups.text
          font.family: Style.font.resolvedFamily
          font.pixelSize: Style.font.bodySmall
        }
        DockButton { iconText: "󰕌"; text: "Undo"; onClicked: settings.dock.undo() }
      }
    }

    // Confirmation overlay for the one-time taskbar-sync install. Shown above
    // everything else when the user first turns on a "Sync taskbar ..."
    // toggle; Yes runs the pending command (which records consent), No snaps
    // the toggle back. `visible: false` when closed, so it never blocks wheel
    // events on the ScrollView underneath.
    Rectangle {
      id: barSyncOverlay
      anchors.fill: parent
      visible: settings.barSyncPrompt
      enabled: settings.barSyncPrompt
      color: Util.alpha(Commons.Color.popups.background, 1.0)
      radius: panel.radius

      Column {
        anchors.centerIn: parent
        width: Math.min(parent.width - Style.space(80), Style.space(420))
        spacing: Style.spacing.md

        Text {
          width: parent.width
          text: "Enable taskbar sync?"
          color: Commons.Color.popups.text
          font.family: Style.font.resolvedFamily
          font.pixelSize: Style.font.body
          font.bold: true
          wrapMode: Text.WordWrap
        }

        Text {
          width: parent.width
          text: "This installs (or refreshes) a copy of the Omarchy bar in your plugins and restarts the shell once so the taskbar can follow the dock. Your own bars are never touched."
          color: Commons.Color.popups.text
          font.family: Style.font.resolvedFamily
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.WordWrap
        }

        Row {
          width: parent.width
          spacing: Style.spacing.md

          DockButton {
            width: (parent.width - Style.spacing.md) / 2
            text: "Cancel"
            onClicked: settings.cancelBarSync()
          }

          DockButton {
            width: (parent.width - Style.spacing.md) / 2
            text: "Enable"
            onClicked: settings.confirmBarSync()
          }
        }
      }
    }

}
}
