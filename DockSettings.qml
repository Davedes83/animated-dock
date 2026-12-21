import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Settings popup for the dock, opened from the Omarchy Menu icon's
// right-click "Settings" row. Anchored exactly like the context menu and
// held open the same way: a HyprlandFocusGrab routes input to the window
// and the dock, so clicking anywhere else clears the grab and the popup
// closes. Controls are grouped under five uppercase section headers —
// Appearance, Glow, Behaviour, Taskbar sync, Support — each toggle sitting
// with its dependent control. The appearance section pairs the icon-size and
// magnification sliders, whose maxima are what the dock reserves window room
// for while this popup is open, with the Gaussian-zoom curve toggle. Every
// control writes through the bundled
// configurator (the `set` subcommand or the atomic `opacity` /
// `corner-shape` / `glow`-family pushes that mirror the taskbar in the same
// write), and the shell hot-reloads shell.json on save, so changes land live.
PopupWindow {
  id: settings

  required property var dock

  property var anchorCell: null
  property bool open: false
  // Screen position captured on open, so edits that resize the dock card
  // (icon size, shape) can't re-anchor the popup and make it jump under the
  // mouse. The dock window has no QML x/y, so its on-screen origin is derived
  // from edge/align/fullWidth and monitor geometry (windowScreenRect), and
  // the open-time anchor rect is stored in local terms too. onAnchoring
  // re-derives the local rect from the current window origin so the popup
  // stays glued to the screen point it opened on. Stale writes are skipped —
  // re-committing a popup position every animation frame is what flickers its
  // border.
  property bool locked: false
  property real lockRX: 0
  property real lockRY: 0
  property real lockScreenX: 0
  property real lockScreenY: 0
  // Border radius captured on open: matching the dock's current shape without
  // chasing cardRadius live (which changes with icon size in pill mode).
  property int lockRadius: Style.cornerRadius

  function openFor(cell) {
    settings.anchorCell = cell
    settings.lockAtAnchor()
    if (settings.open) {
      settings.anchor.updateAnchor()
      return
    }
    // Every open starts at the top, not wherever the last one was left.
    scroll.contentItem.contentY = 0
    settings.open = true
    settings.dock.holdForPopup()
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
    Util.execDetached(settings.dock.configCmd + " " + cmd + " " + value)
  }

  function confirmBarSync() {
    var p = settings.barSyncPending
    settings.barSyncPrompt = false
    settings.barSyncPending = null
    if (!p) return
    Util.execDetached(settings.dock.configCmd + " " + p.cmd + " " + p.value)
  }

  function cancelBarSync() {
    var p = settings.barSyncPending
    settings.barSyncPrompt = false
    settings.barSyncPending = null
    if (p && p.toggle) p.toggle.reset()
  }

  function anchorWindowScreenName() {
    var target = settings.anchorCell
    var window = target ? target.QsWindow.window : null
    if (window && window.screen) return String(window.screen.name || "")
    return ""
  }

  function lockAtAnchor() {
    var target = settings.anchorCell
    var window = target ? target.QsWindow.window : null
    if (!window) return
    var p = settings.dock.popupAnchorPoint(target, window, settings.implicitWidth, settings.implicitHeight, true)
    settings.lockRX = p.x
    settings.lockRY = p.y
    var wsr = settings.dock.windowScreenRect(settings.anchorWindowScreenName())
    if (wsr) {
      settings.lockScreenX = wsr.x + p.x
      settings.lockScreenY = wsr.y + p.y
    } else {
      settings.lockScreenX = p.x
      settings.lockScreenY = p.y
    }
    settings.lockRadius = Math.min(settings.dock.cardRadius, Style.cornerRadius)
    settings.locked = true
  }

  function close() {
    if (!settings.open) return
    settings.open = false
    settings.dock.popupReleased()
  }

  visible: open
  color: "transparent"

  readonly property int pad: Style.spacing.md
  readonly property int contentWidth: Style.space(340)
  // Width of a row inside a section card (SettingsSection's inset each side).
  readonly property int rowWidth: contentWidth - Style.spacing.md * 2
  // The pinned title bar: title, subtitle and close, then a hairline.
  readonly property int headerHeight: Math.round(Math.max(Style.font.body * 1.4 + Style.font.caption * 1.4, Style.spacing.controlHeight)) + Style.spacing.md
  readonly property var settingsBorder: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))

  // The body scrolls inside a fixed cap, so adding rows later never makes
  // the popup walk up off the screen. When the column fits the cap the box
  // hugs it (no scrollbar); above it, the box stays put and the column
  // scrolls. The cap tracks the monitor so a small screen still fits.
  readonly property int bodyHeight: Math.min(column.implicitHeight, maxBodyHeight - headerHeight)
  readonly property int maxBodyHeight: {
    var m = settings.dock.monitorRect(settings.anchorWindowScreenName())
    if (m) return Math.max(Style.space(280), Math.min(Style.space(620), Math.round(m.height) - Style.space(80)))
    return Style.space(620)
  }

  // A fixed figure (no content-measured term), so a live value label
  // ("42 px") can never reflow the box. Implicit only: setting a window's
  // width directly is deprecated in Quickshell 0.3.
  implicitWidth: contentWidth + pad * 2 + Border.left(settingsBorder) + Border.right(settingsBorder)
  implicitHeight: Math.round(settings.bodyHeight + settings.headerHeight + pad * 2 + Border.top(settingsBorder) + Border.bottom(settingsBorder))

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

  anchor {
    adjustment: PopupAdjustment.Slide
    edges: Edges.Top | Edges.Left
    gravity: settings.dock.popupGravity
    window: settings.anchorCell ? settings.anchorCell.QsWindow.window : null

    onAnchoring: {
      if (!settings.locked) return
      var wsr = settings.dock.windowScreenRect(settings.anchorWindowScreenName())
      if (!wsr) return
      var nx = settings.lockScreenX - wsr.x
      var ny = settings.lockScreenY - wsr.y
      if (nx === anchor.rect.x && ny === anchor.rect.y) return
      anchor.rect.x = nx
      anchor.rect.y = ny
      anchor.rect.width = 1
      anchor.rect.height = 1
    }
  }

  BorderSurface {
    id: card
    anchors.fill: parent
    radius: settings.lockRadius
    color: Util.alpha(Commons.Color.popups.background, 1.0)
    borderSpec: settings.settingsBorder

    // Pinned title bar: stays put while the body scrolls under it.
    Item {
      id: header
      x: Border.left(settings.settingsBorder) + settings.pad
      y: Border.top(settings.settingsBorder) + settings.pad
      width: settings.contentWidth
      height: settings.headerHeight - Style.spacing.md

      Column {
        anchors.left: parent.left
        anchors.right: closeButton.left
        anchors.rightMargin: Style.spacing.md
        anchors.verticalCenter: parent.verticalCenter
        spacing: 0

        Text {
          width: parent.width
          text: "Dock Settings"
          color: Commons.Color.popups.text
          font.family: Style.font.resolvedFamily
          font.pixelSize: Style.font.body
          font.bold: true
          elide: Text.ElideRight
        }

        Text {
          width: parent.width
          text: "Animated Dock " + settings.dock.version
          color: Util.alpha(Commons.Color.popups.text, 0.5)
          font.family: Style.font.resolvedFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }

      Button {
        id: closeButton
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        iconText: "✕"
        fontSize: Style.font.body
        horizontalPadding: Style.spacing.controlPaddingX
        verticalPadding: Style.spacing.controlPaddingY
        foreground: Commons.Color.popups.text
        accent: Commons.Color.accent
        onClicked: settings.close()
      }
    }

    Rectangle {
      x: Border.left(settings.settingsBorder)
      y: header.y + header.height + Math.round(Style.spacing.md / 2)
      width: card.width - Border.left(settings.settingsBorder) - Border.right(settings.settingsBorder)
      height: 1
      color: Util.alpha(Commons.Color.popups.text, 0.1)
    }

    ScrollView {
      id: scroll
      x: Border.left(settings.settingsBorder) + settings.pad
      y: Border.top(settings.settingsBorder) + settings.pad + settings.headerHeight
      width: settings.contentWidth
      height: settings.bodyHeight
      clip: true
      contentWidth: availableWidth
      ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
      ScrollBar.vertical.policy: column.implicitHeight > scroll.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff

      Column {
        id: column
        width: scroll.availableWidth
        spacing: Style.spacing.xl

      SettingsSection {
        width: settings.contentWidth
        title: "Appearance"

          Column {
            width: settings.rowWidth
            spacing: Style.spacing.sm

            Text {
              width: settings.rowWidth
              text: "Presets"
              color: Commons.Color.popups.text
              font.family: Style.font.resolvedFamily
              font.pixelSize: Style.font.bodySmall
            }

            ButtonGroup {
              options: [{ value: "minimal", label: "Minimal" }, { value: "glass", label: "Glass" }, { value: "classic", label: "Classic" }, { value: "floating", label: "Float" }]
              value: ""
              foreground: Commons.Color.popups.text
              background: Commons.Color.popups.background
              accent: Commons.Color.accent
              onChanged: function(v) {
                Util.execDetached(settings.dock.configCmd + " preset " + Util.shellQuote(String(v)))
              }
            }
          }

          // The user's own looks: one button each (the one the dock matches now

          // is highlighted), then Save current… and Delete….

          Column {
            width: settings.rowWidth
            spacing: Style.spacing.sm

            Text {
              width: settings.rowWidth
              text: "Your styles"
              color: Commons.Color.popups.text
              font.family: Style.font.resolvedFamily
              font.pixelSize: Style.font.bodySmall
            }

            Text {
              width: settings.rowWidth
              visible: settings.dock.savedStyleNames.length === 0
              text: "Save the current look to switch back to it any time."
              wrapMode: Text.WordWrap
              color: Util.alpha(Commons.Color.popups.text, 0.6)
              font.family: Style.font.resolvedFamily
              font.pixelSize: Style.font.caption
            }

            Flow {
              width: settings.rowWidth
              spacing: Style.spacing.xs
              visible: settings.dock.savedStyleNames.length > 0

              Repeater {
                model: settings.dock.savedStyleNames

                Button {
                  required property string modelData
                  text: modelData
                  bordered: true
                  selected: settings.dock.activeStyle === modelData
                  fontFamily: Style.font.resolvedFamily
                  fontSize: Style.font.bodySmall
                  foreground: Commons.Color.popups.text
                  accent: Commons.Color.accent
                  onClicked: settings.dock.applyStyle(modelData)
                }
              }
            }

            Row {
              spacing: Style.spacing.xs

              Button {
                iconText: "󰆓"
                text: "Save current…"
                bordered: true
                fontFamily: Style.font.resolvedFamily
                fontSize: Style.font.bodySmall
                foreground: Commons.Color.popups.text
                accent: Commons.Color.accent
                // The prompt needs the keyboard, which this popup's focus grab
                // holds, so the popup steps aside first.
                onClicked: { settings.close(); settings.dock.saveStylePrompt() }
              }

              Button {
                visible: settings.dock.savedStyleNames.length > 0
                iconText: "󰆴"
                text: "Delete…"
                bordered: true
                fontFamily: Style.font.resolvedFamily
                fontSize: Style.font.bodySmall
                foreground: Commons.Color.popups.text
                accent: Commons.Color.accent
                // The prompt needs the keyboard, which this popup's focus grab
                // holds, so the popup steps aside first.
                onClicked: { settings.close(); settings.dock.deleteStylePrompt() }
              }
            }
          }

          Column {
            width: settings.rowWidth
            spacing: Style.spacing.xs

            Item {
              width: settings.rowWidth
              height: Math.round(Style.font.bodySmall * 1.6)

              Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "Icon Size"
                color: Commons.Color.popups.text
                font.family: Style.font.resolvedFamily
                font.pixelSize: Style.font.bodySmall
              }

              Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: String(Math.round(sizeSlider.liveValue)) + " px"
                  + (settings.dock.fitted ? "  · shrunk to fit" : "")
                color: Util.alpha(Commons.Color.popups.text, 0.6)
                font.family: Style.font.resolvedFamily
                font.pixelSize: Style.font.caption
              }
            }

            DragSlider {
              id: sizeSlider
              width: settings.rowWidth
              minimum: 24
              maximum: 96
              step: 2
              integer: true
              value: settings.dock.num("iconSize", 44)
              fillColor: Commons.Color.accent
              knobColor: Commons.Color.accent
              onReleased: function(v) {
                settings.dock.applySetting("iconSize", String(Math.round(v)))
              }
            }
          }

          Column {
            width: settings.rowWidth
            spacing: Style.spacing.xs

            Item {
              width: settings.rowWidth
              height: Math.round(Style.font.bodySmall * 1.6)

              Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "Icon magnification"
                color: Commons.Color.popups.text
                font.family: Style.font.resolvedFamily
                font.pixelSize: Style.font.bodySmall
              }

              Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: String(Math.round(zoomSlider.liveValue)) + "%"
                color: Util.alpha(Commons.Color.popups.text, 0.6)
                font.family: Style.font.resolvedFamily
                font.pixelSize: Style.font.caption
              }
            }

            DragSlider {
              id: zoomSlider
              width: settings.rowWidth
              minimum: 0
              maximum: 100
              step: 5
              integer: true
              value: Math.round(settings.dock.fraction("zoom", 0.48) * 100)
              fillColor: Commons.Color.accent
              knobColor: Commons.Color.accent
              onReleased: function(v) {
                settings.dock.applySetting("zoom", String(v / 100))
              }
            }
          }

          Column {
            width: settings.rowWidth
            spacing: Style.spacing.xs
            visible: settings.dock.flag("magnify", true)

            Item {
              width: settings.rowWidth
              height: Math.round(Style.font.bodySmall * 1.6)

              Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "Magnification reach"
                color: Commons.Color.popups.text
                font.family: Style.font.resolvedFamily
                font.pixelSize: Style.font.bodySmall
              }

              Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: "×" + (spreadSlider.liveValue / 100).toFixed(2)
                color: Util.alpha(Commons.Color.popups.text, 0.6)
                font.family: Style.font.resolvedFamily
                font.pixelSize: Style.font.caption
              }
            }

            DragSlider {
              id: spreadSlider
              width: settings.rowWidth
              minimum: 50
              maximum: 200
              step: 10
              integer: true
              value: Math.round(settings.dock.zoomSpread * 100)
              fillColor: Commons.Color.accent
              knobColor: Commons.Color.accent
              onReleased: function(v) {
                settings.dock.applySetting("zoomSpread", String(Math.round(v) / 100))
              }
            }
          }

          DockToggle {
            width: settings.rowWidth
            label: "Gaussian zoom"
            description: "Bell-curve falloff instead of the quadratic fishbowl."
            stored: settings.dock.flag("gaussianZoom", true)
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onRequestWrite: function(v) { settings.dock.applySetting("gaussianZoom", String(v)) }
          }

          Column {
            width: settings.rowWidth
            spacing: Style.spacing.xs

            Item {
              width: settings.rowWidth
              height: Math.round(Style.font.bodySmall * 1.6)

              Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "Background opacity"
                color: Commons.Color.popups.text
                font.family: Style.font.resolvedFamily
                font.pixelSize: Style.font.bodySmall
              }

              Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: Math.round(bgOpacitySlider.liveValue) + "%"
                color: Util.alpha(Commons.Color.popups.text, 0.6)
                font.family: Style.font.resolvedFamily
                font.pixelSize: Style.font.caption
              }
            }

            DragSlider {
              id: bgOpacitySlider
              width: settings.rowWidth
              minimum: 0
              maximum: 100
              step: 5
              integer: true
              value: Math.round(settings.dock.fraction("backgroundOpacity", 1.0) * 100)
              fillColor: Commons.Color.accent
              knobColor: Commons.Color.accent
              onReleased: function(v) {
                Util.execDetached(settings.dock.configCmd + " opacity " + Util.shellQuote(String(v / 100)))
              }
            }
          }

          Column {
            width: settings.rowWidth
            spacing: Style.spacing.sm

            Text {
              width: settings.rowWidth
              text: "Corner Shape"
              color: Commons.Color.popups.text
              font.family: Style.font.resolvedFamily
              font.pixelSize: Style.font.bodySmall
            }

            ButtonGroup {
              options: [
                { value: "rounded", label: "Rounded" },
                { value: "square", label: "Square" },
                { value: "pill", label: "Pill" }
              ]
              value: settings.dock.cornerShape
              foreground: Commons.Color.popups.text
              background: Commons.Color.popups.background
              accent: Commons.Color.accent
              onChanged: function(v) {
                Util.execDetached(settings.dock.configCmd + " corner-shape " + Util.shellQuote(String(v)))
              }
            }
          }

          Column {
            width: settings.rowWidth
            spacing: Style.spacing.sm

            Text {
              width: settings.rowWidth
              text: "Position"
              color: Commons.Color.popups.text
              font.family: Style.font.resolvedFamily
              font.pixelSize: Style.font.bodySmall
            }

            ButtonGroup {
              options: [
                { value: "bottom", label: "Bottom" },
                { value: "top", label: "Top" },
                { value: "left", label: "Left" },
                { value: "right", label: "Right" }
              ]
              value: settings.dock.edge
              foreground: Commons.Color.popups.text
              background: Commons.Color.popups.background
              accent: Commons.Color.accent
              onChanged: function(v) {
                settings.dock.applySetting("edge", JSON.stringify(String(v)))
              }
            }
          }

          Column {
            width: settings.rowWidth
            spacing: Style.spacing.sm
            visible: !settings.dock.flag("fullWidth", false)

            Text {
              width: settings.rowWidth
              text: "Alignment"
              color: Commons.Color.popups.text
              font.family: Style.font.resolvedFamily
              font.pixelSize: Style.font.bodySmall
            }

            ButtonGroup {
              options: settings.dock.vertical
                ? [{ value: "start", label: "Top" }, { value: "center", label: "Middle" }, { value: "end", label: "Bottom" }]
                : [{ value: "start", label: "Left" }, { value: "center", label: "Center" }, { value: "end", label: "Right" }]
              value: settings.dock.align
              foreground: Commons.Color.popups.text
              background: Commons.Color.popups.background
              accent: Commons.Color.accent
              onChanged: function(v) {
                settings.dock.applySetting("align", JSON.stringify(String(v)))
              }
            }
          }

          Column {
            width: settings.rowWidth
            spacing: Style.spacing.sm
            visible: (Quickshell.screens || []).length > 1 || settings.dock.monitorsSetting !== undefined

            Text {
              width: settings.rowWidth
              text: "Show on"
              color: Commons.Color.popups.text
              font.family: Style.font.resolvedFamily
              font.pixelSize: Style.font.bodySmall
            }

            ButtonGroup {
              options: {
                var opts = [{ value: "all", label: "All" }, { value: "focused", label: "Focused" }]
                var sc = Quickshell.screens || []
                for (var i = 0; i < sc.length && opts.length < 5; i++)
                  opts.push({ value: "=" + String(sc[i].name || ""), label: String(sc[i].name || "") })
                return opts
              }
              value: {
                var m = settings.dock.monitorsSetting
                if (Array.isArray(m)) return m.length === 1 ? "=" + String(m[0]) : ""
                return String(m || "") === "focused" ? "focused" : "all"
              }
              foreground: Commons.Color.popups.text
              background: Commons.Color.popups.background
              accent: Commons.Color.accent
              onChanged: function(v) {
                var s = String(v)
                if (s === "all") settings.dock.applySetting("monitors", "null")
                else if (s === "focused") settings.dock.applySetting("monitors", JSON.stringify("focused"))
                else settings.dock.applySetting("monitors", JSON.stringify([s.slice(1)]))
              }
            }
          }

          DockToggle {
            width: settings.rowWidth
            label: "Full length"
            description: "Span the whole edge of the screen."
            stored: settings.dock.flag("fullWidth", false)
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onRequestWrite: function(v) { settings.dock.applySetting("fullWidth", String(v)) }
          }

          DockToggle {
            width: settings.rowWidth
            label: "Border"
            description: "Outline around the dock card."
            stored: settings.dock.flag("border", true)
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onRequestWrite: function(v) { settings.dock.applySetting("border", String(v)) }
          }

          Column {
            width: settings.rowWidth
            spacing: Style.spacing.xs
            // Only meaningful with the border on, like the glow controls below.
            visible: settings.dock.flag("border", true)

            Item {
              width: settings.rowWidth
              height: Math.round(Style.font.bodySmall * 1.6)

              Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "Border opacity"
                color: Commons.Color.popups.text
                font.family: Style.font.resolvedFamily
                font.pixelSize: Style.font.bodySmall
              }

              Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: Math.round(borderOpacitySlider.liveValue) + "%"
                color: Util.alpha(Commons.Color.popups.text, 0.6)
                font.family: Style.font.resolvedFamily
                font.pixelSize: Style.font.caption
              }
            }

            DragSlider {
              id: borderOpacitySlider
              width: settings.rowWidth
              minimum: 0
              maximum: 100
              step: 5
              integer: true
              value: Math.round(settings.dock.fraction("borderOpacity", 1.0) * 100)
              fillColor: Commons.Color.accent
              knobColor: Commons.Color.accent
              onReleased: function(v) {
                settings.dock.applySetting("borderOpacity", String(v / 100))
              }
            }
          }
      }

      SettingsSection {
        width: settings.contentWidth
        title: "Glow & shadow"

          DockToggle {
            width: settings.rowWidth
            label: "Border glow"
            description: "Soft halo blooming out from the dock's border."
            stored: settings.dock.flag("glow", false)
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onRequestWrite: function(v) {
              Util.execDetached(settings.dock.configCmd + " glow " + (v ? "true" : "false"))
            }
          }

          Column {
            width: settings.rowWidth
            spacing: Style.spacing.lg
            visible: settings.dock.flag("glow", false)

            Column {
              width: settings.rowWidth
              spacing: Style.spacing.xs

              Item {
                width: settings.rowWidth
                height: Math.round(Style.font.bodySmall * 1.6)

                Text {
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                  text: "Glow strength"
                  color: Commons.Color.popups.text
                  font.family: Style.font.resolvedFamily
                  font.pixelSize: Style.font.bodySmall
                }

                Text {
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  text: Math.round(glowStrengthSlider.liveValue) + "%"
                  color: Util.alpha(Commons.Color.popups.text, 0.6)
                  font.family: Style.font.resolvedFamily
                  font.pixelSize: Style.font.caption
                }
              }

              DragSlider {
                id: glowStrengthSlider
                width: settings.rowWidth
                minimum: 0
                maximum: 100
                step: 5
                integer: true
                value: Math.round(settings.dock.fraction("glowAmount", 0.5) * 100)
                fillColor: Commons.Color.accent
                knobColor: Commons.Color.accent
                onReleased: function(v) {
                Util.execDetached(settings.dock.configCmd + " glow-amount " + Util.shellQuote(String(v / 100)))
              }
              }
            }

            Column {
              width: settings.rowWidth
              spacing: Style.spacing.sm

              Text {
                width: settings.rowWidth
                text: "Glow focus"
                color: Commons.Color.popups.text
                font.family: Style.font.resolvedFamily
                font.pixelSize: Style.font.bodySmall
              }

              ButtonGroup {
                options: [
                  { value: "full", label: "Full" },
                  { value: "top", label: "Top" },
                  { value: "bottom", label: "Bottom" }
                ]
                value: {
                  var focus = String(settings.dock.config.glowFocus || "")
                  return (focus === "bottom" || focus === "top") ? focus : "full"
                }
                foreground: Commons.Color.popups.text
                background: Commons.Color.popups.background
                accent: Commons.Color.accent
                onChanged: function(v) {
                  Util.execDetached(settings.dock.configCmd + " glow-focus " + Util.shellQuote(String(v)))
                }
              }
            }
          }

          DockToggle {
            width: settings.rowWidth
            label: "Drop shadow"
            description: "Soft shadow round the dock; stands out on light themes and busy wallpapers."
            stored: settings.dock.flag("shadow", false)
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onRequestWrite: function(v) { settings.dock.applySetting("shadow", String(v)) }
          }

          Column {
            width: settings.rowWidth
            spacing: Style.spacing.xs
            visible: settings.dock.flag("shadow", false)

            Item {
              width: settings.rowWidth
              height: Math.round(Style.font.bodySmall * 1.6)

              Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "Shadow strength"
                color: Commons.Color.popups.text
                font.family: Style.font.resolvedFamily
                font.pixelSize: Style.font.bodySmall
              }

              Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: Math.round(shadowSlider.liveValue) + "%"
                color: Util.alpha(Commons.Color.popups.text, 0.6)
                font.family: Style.font.resolvedFamily
                font.pixelSize: Style.font.caption
              }
            }

            DragSlider {
              id: shadowSlider
              width: settings.rowWidth
              minimum: 0
              maximum: 100
              step: 5
              integer: true
              value: Math.round(settings.dock.shadowStrength * 100)
              fillColor: Commons.Color.accent
              knobColor: Commons.Color.accent
              onReleased: function(v) {
                settings.dock.applySetting("shadowStrength", String(Math.round(v) / 100))
              }
            }
          }
      }

      SettingsSection {
        width: settings.contentWidth
        title: "Behaviour"

          DockToggle {
            width: settings.rowWidth
            label: "Auto-hide"
            description: "Slide the dock off-screen until the edge is brushed."
            stored: settings.dock.flag("autohide", true)
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onRequestWrite: function(v) { settings.dock.applySetting("autohide", String(v)) }
          }

          DockToggle {
            width: settings.rowWidth
            label: "Show icon name on hover"
            description: "Show the icon's name when hovering over it."
            stored: settings.dock.flag("tooltips", true)
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onRequestWrite: function(v) { settings.dock.applySetting("tooltips", String(v)) }
          }

          DockToggle {
            width: settings.rowWidth
            label: "Show running apps"
            description: "List open apps that aren't pinned after a divider."
            stored: settings.dock.flag("showRunning", true)
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onRequestWrite: function(v) { settings.dock.applySetting("showRunning", String(v)) }
          }

          DockToggle {
            width: settings.rowWidth
            visible: settings.dock.flag("autohide", true)
            label: "Hide over fullscreen apps"
            description: "Brushing the edge won't reveal the dock over a fullscreen game or video."
            stored: settings.dock.flag("dodge", true)
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onRequestWrite: function(v) { settings.dock.applySetting("dodge", String(v)) }
          }

          DockToggle {
            width: settings.rowWidth
            visible: settings.dock.flag("autohide", true)
            label: "Intelli-hide"
            description: "Keep the dock up until a window covers it, then slide it away."
            stored: settings.dock.flag("intellihide", false)
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onRequestWrite: function(v) { settings.dock.applySetting("intellihide", String(v)) }
          }

          Column {
            width: settings.rowWidth
            spacing: Style.spacing.xs
            visible: settings.dock.flag("autohide", true)

            Item {
              width: settings.rowWidth
              height: Math.round(Style.font.bodySmall * 1.6)

              Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "Hide delay"
                color: Commons.Color.popups.text
                font.family: Style.font.resolvedFamily
                font.pixelSize: Style.font.bodySmall
              }

              Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: String(Math.round(hideDelaySlider.liveValue)) + " ms"
                color: Util.alpha(Commons.Color.popups.text, 0.6)
                font.family: Style.font.resolvedFamily
                font.pixelSize: Style.font.caption
              }
            }

            DragSlider {
              id: hideDelaySlider
              width: settings.rowWidth
              minimum: 0
              maximum: 2000
              step: 50
              integer: true
              value: settings.dock.hideDelay
              fillColor: Commons.Color.accent
              knobColor: Commons.Color.accent
              onReleased: function(v) {
                settings.dock.applySetting("hideDelay", String(Math.round(v)))
              }
            }
          }

          Column {
            width: settings.rowWidth
            spacing: Style.spacing.sm
            visible: settings.dock.flag("autohide", true)

            Text {
              width: settings.rowWidth
              text: "How it appears"
              color: Commons.Color.popups.text
              font.family: Style.font.resolvedFamily
              font.pixelSize: Style.font.bodySmall
            }

            ButtonGroup {
              options: [{ value: "slide", label: "Slide" }, { value: "fade", label: "Fade" }, { value: "slideFade", label: "Slide + fade" }]
              value: settings.dock.revealStyle
              foreground: Commons.Color.popups.text
              background: Commons.Color.popups.background
              accent: Commons.Color.accent
              onChanged: function(v) {
                settings.dock.applySetting("revealStyle", v === "slide" ? "null" : JSON.stringify(String(v)))
              }
            }
          }

          Column {
            width: settings.rowWidth
            spacing: Style.spacing.sm

            Text {
              width: settings.rowWidth
              text: "Menu icon opens"
              color: Commons.Color.popups.text
              font.family: Style.font.resolvedFamily
              font.pixelSize: Style.font.bodySmall
            }

            ButtonGroup {
              options: [{ value: "dock", label: "App grid" }, { value: "omarchy", label: "Omarchy menu" }]
              value: settings.dock.appsMenu
              foreground: Commons.Color.popups.text
              background: Commons.Color.popups.background
              accent: Commons.Color.accent
              onChanged: function(v) {
                settings.dock.applySetting("appsMenu", v === "dock" ? "null" : JSON.stringify(String(v)))
              }
            }

            Text {
              width: settings.rowWidth
              text: "Drag an app from the grid onto the dock to pin it there."
              wrapMode: Text.Wrap
              color: Util.alpha(Commons.Color.popups.text, 0.6)
              font.family: Style.font.resolvedFamily
              font.pixelSize: Style.font.caption
            }
          }

          Column {
            width: settings.rowWidth
            spacing: Style.spacing.sm

            Text {
              width: settings.rowWidth
              text: "Running apps from"
              color: Commons.Color.popups.text
              font.family: Style.font.resolvedFamily
              font.pixelSize: Style.font.bodySmall
            }

            ButtonGroup {
              options: [{ value: "none", label: "Everywhere" }, { value: "workspace", label: "Workspace" }, { value: "monitor", label: "Monitor" }]
              value: settings.dock.isolate
              foreground: Commons.Color.popups.text
              background: Commons.Color.popups.background
              accent: Commons.Color.accent
              onChanged: function(v) {
                settings.dock.applySetting("isolate", v === "none" ? "null" : JSON.stringify(String(v)))
              }
            }
          }

          DockToggle {
            width: settings.rowWidth
            label: "Fit to screen"
            description: "Shrink the icons when the dock is longer than the screen."
            stored: settings.dock.flag("fitToScreen", true)
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onRequestWrite: function(v) { settings.dock.applySetting("fitToScreen", String(v)) }
          }

          DockToggle {
            width: settings.rowWidth
            label: "Notification badges"
            description: "Count unread notifications on each app's icon."
            stored: settings.dock.flag("notificationBadges", true)
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onRequestWrite: function(v) { settings.dock.applySetting("notificationBadges", String(v)) }
          }

          DockToggle {
            width: settings.rowWidth
            label: "Window previews"
            description: "Show live thumbnails of an app's windows in its right-click menu."
            stored: settings.dock.flag("previews", true)
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onRequestWrite: function(v) { settings.dock.applySetting("previews", String(v)) }
          }

          DockToggle {
            width: settings.rowWidth
            label: "Bounce for attention"
            description: "Bounce an app's icon when one of its windows needs you."
            stored: settings.dock.flag("attention", true)
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onRequestWrite: function(v) { settings.dock.applySetting("attention", String(v)) }
          }

          DockToggle {
            width: settings.rowWidth
            label: "Launch feedback"
            description: "Pulse an app's icon until its window opens."
            stored: settings.dock.flag("launchFeedback", true)
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onRequestWrite: function(v) { settings.dock.applySetting("launchFeedback", String(v)) }
          }

          DockToggle {
            width: settings.rowWidth
            label: "Animate icons"
            description: "Grow an app's icon in when it opens and shrink it away when it closes."
            stored: settings.dock.flag("animateIcons", true)
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onRequestWrite: function(v) { settings.dock.applySetting("animateIcons", String(v)) }
          }
      }

      SettingsSection {
        width: settings.contentWidth
        title: "Indicators & labels"

          Column {
            width: settings.rowWidth
            spacing: Style.spacing.sm

            Text {
              width: settings.rowWidth
              text: "Running indicator"
              color: Commons.Color.popups.text
              font.family: Style.font.resolvedFamily
              font.pixelSize: Style.font.bodySmall
            }

            ButtonGroup {
              options: [{ value: "dot", label: "Dot" }, { value: "dots", label: "Dots" }, { value: "line", label: "Line" }, { value: "none", label: "None" }]
              value: settings.dock.runningIndicator
              foreground: Commons.Color.popups.text
              background: Commons.Color.popups.background
              accent: Commons.Color.accent
              onChanged: function(v) {
                settings.dock.applySetting("runningIndicator", v === "dot" ? "null" : JSON.stringify(String(v)))
              }
            }
          }

          Column {
            width: settings.rowWidth
            spacing: Style.spacing.sm
            visible: settings.dock.runningIndicator !== "none"

            Text {
              width: settings.rowWidth
              text: "Indicator colour and side"
              color: Commons.Color.popups.text
              font.family: Style.font.resolvedFamily
              font.pixelSize: Style.font.bodySmall
            }

            ButtonGroup {
              options: [{ value: "accent", label: "Accent" }, { value: "text", label: "Text" }]
              value: (String(settings.dock.config.indicatorColor || "") || "accent")
              foreground: Commons.Color.popups.text
              background: Commons.Color.popups.background
              accent: Commons.Color.accent
              onChanged: function(v) {
                settings.dock.applySetting("indicatorColor", v === "accent" ? "null" : JSON.stringify(String(v)))
              }
            }

            ButtonGroup {
              options: [{ value: "edge", label: "Edge side" }, { value: "inner", label: "Inner side" }]
              value: settings.dock.indicatorInner ? "inner" : "edge"
              foreground: Commons.Color.popups.text
              background: Commons.Color.popups.background
              accent: Commons.Color.accent
              onChanged: function(v) {
                settings.dock.applySetting("indicatorPosition", v === "edge" ? "null" : JSON.stringify(String(v)))
              }
            }
          }

          Column {
            width: settings.rowWidth
            spacing: Style.spacing.sm

            Text {
              width: settings.rowWidth
              text: "Focused app"
              color: Commons.Color.popups.text
              font.family: Style.font.resolvedFamily
              font.pixelSize: Style.font.bodySmall
            }

            ButtonGroup {
              options: [{ value: "subtle", label: "Subtle" }, { value: "indicator", label: "Mark" }, { value: "tile", label: "Tile" }, { value: "both", label: "Both" }]
              value: settings.dock.focusHighlight
              foreground: Commons.Color.popups.text
              background: Commons.Color.popups.background
              accent: Commons.Color.accent
              onChanged: function(v) {
                settings.dock.applySetting("focusHighlight", v === "subtle" ? "null" : JSON.stringify(String(v)))
              }
            }
          }

          Column {
            width: settings.rowWidth
            spacing: Style.spacing.sm
            visible: settings.dock.notificationBadges

            Text {
              width: settings.rowWidth
              text: "Notification badges"
              color: Commons.Color.popups.text
              font.family: Style.font.resolvedFamily
              font.pixelSize: Style.font.bodySmall
            }

            ButtonGroup {
              options: [{ value: "count", label: "Count" }, { value: "dot", label: "Dot" }]
              value: settings.dock.badgeDot ? "dot" : "count"
              foreground: Commons.Color.popups.text
              background: Commons.Color.popups.background
              accent: Commons.Color.accent
              onChanged: function(v) {
                settings.dock.applySetting("badgeStyle", v === "count" ? "null" : JSON.stringify(String(v)))
              }
            }

            ButtonGroup {
              options: [{ value: "urgent", label: "Urgent colour" }, { value: "accent", label: "Accent" }]
              value: (String(settings.dock.config.badgeColor || "") || "urgent")
              foreground: Commons.Color.popups.text
              background: Commons.Color.popups.background
              accent: Commons.Color.accent
              onChanged: function(v) {
                settings.dock.applySetting("badgeColor", v === "urgent" ? "null" : JSON.stringify(String(v)))
              }
            }
          }

          Column {
            width: settings.rowWidth
            spacing: Style.spacing.sm
            visible: settings.dock.flag("tooltips", true)

            Text {
              width: settings.rowWidth
              text: "Hover label"
              color: Commons.Color.popups.text
              font.family: Style.font.resolvedFamily
              font.pixelSize: Style.font.bodySmall
            }

            ButtonGroup {
              options: [{ value: "small", label: "Small" }, { value: "normal", label: "Normal" }, { value: "large", label: "Large" }]
              value: (String(settings.dock.config.labelSize || "") || "normal")
              foreground: Commons.Color.popups.text
              background: Commons.Color.popups.background
              accent: Commons.Color.accent
              onChanged: function(v) {
                settings.dock.applySetting("labelSize", v === "normal" ? "null" : JSON.stringify(String(v)))
              }
            }

            ButtonGroup {
              options: [{ value: "pill", label: "Pill" }, { value: "plain", label: "Plain text" }]
              value: settings.dock.labelPlain ? "plain" : "pill"
              foreground: Commons.Color.popups.text
              background: Commons.Color.popups.background
              accent: Commons.Color.accent
              onChanged: function(v) {
                settings.dock.applySetting("labelStyle", v === "pill" ? "null" : JSON.stringify(String(v)))
              }
            }
          }
      }

      SettingsSection {
        width: settings.contentWidth
        title: "Taskbar sync"

          DockToggle {
            id: opacitySyncToggle
            width: settings.rowWidth
            label: "Sync taskbar opacity"
            description: "Make the taskbar's background as opaque as the dock's."
            stored: settings.dock.flag("matchBarOpacity", false)
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onRequestWrite: function(v) {
              settings.requestBarSync("matchbar-opacity", v ? "true" : "false", opacitySyncToggle)
            }
          }

          DockToggle {
            id: cornersSyncToggle
            width: settings.rowWidth
            label: "Sync taskbar corners"
            description: "Give the taskbar the dock's corner shape (rounded, square or pill)."
            stored: settings.dock.flag("matchBarCorners", false)
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onRequestWrite: function(v) {
              settings.requestBarSync("matchbar-corners", v ? "true" : "false", cornersSyncToggle)
            }
          }

          DockToggle {
            id: glowSyncToggle
            width: settings.rowWidth
            label: "Sync taskbar glow"
            description: "Give the taskbar the dock's border glow."
            stored: settings.dock.flag("matchBarGlow", false)
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onRequestWrite: function(v) {
              settings.requestBarSync("matchbar-glow", v ? "true" : "false", glowSyncToggle)
            }
          }
      }

      SettingsSection {
        width: settings.contentWidth
        title: "Defaults"

          // Two clicks, so one stray click can't wipe a tuned dock. Pinned items

          // and the taskbar-sync choices are kept (see the configurator's reset).

          Button {
            id: resetButton
            property bool armed: false
            width: settings.rowWidth
            iconText: "󰑓"
            text: armed ? "Click again to reset every setting" : "Reset to defaults"
            foreground: armed ? Commons.Color.urgent : Commons.Color.popups.text
            accent: Commons.Color.accent
            onClicked: {
              if (!armed) { armed = true; disarm.restart(); return }
              armed = false
              Util.execDetached(settings.dock.configCmd + " reset")
            }
            Timer { id: disarm; interval: 4000; onTriggered: resetButton.armed = false }
          }
      }

      SettingsSection {
        width: settings.contentWidth
        title: "Support"

          Button {
            width: settings.rowWidth
            iconText: "☕"
            text: "Support me on Ko-fi"
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onClicked: {
              settings.close()
              Util.execDetached("xdg-open https://ko-fi.com/davedes")
            }
          }
      }

    }
  }

    // Confirmation overlay for the one-time taskbar-sync install. Shown above
    // the scrolling body when the user first turns on a "Sync taskbar ..."
    // toggle; Yes runs the pending command (which records consent), No snaps
    // the toggle back. `visible: false` when closed, so it never blocks wheel
    // events on the ScrollView underneath.
    Rectangle {
      id: barSyncOverlay
      anchors.fill: parent
      visible: settings.barSyncPrompt
      enabled: settings.barSyncPrompt
      color: Util.alpha(Commons.Color.popups.background, 1.0)
      radius: settings.lockRadius

      Column {
        anchors.centerIn: parent
        width: settings.contentWidth - Style.space(40)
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

          Button {
            width: (parent.width - Style.spacing.md) / 2
            text: "Cancel"
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onClicked: settings.cancelBarSync()
          }

          Button {
            width: (parent.width - Style.spacing.md) / 2
            text: "Enable"
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onClicked: settings.confirmBarSync()
          }
        }
      }
    }

}
}
