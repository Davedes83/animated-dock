import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Right-click menu for a dock item, anchored above its tile.
//
// Dismissal is the shell's own PopupCard scheme: a HyprlandFocusGrab routes
// input to the menu and the dock while open, so a click anywhere else
// clears the grab and the menu closes. Because the dock stays inside the
// grab it keeps its own hover and taps: right-clicking another icon moves
// the menu there, right-clicking the same icon toggles it, a left click on
// any icon dismisses it and activates as usual, and hovering another icon
// dismisses it (Dock.onIconHovered). Every action closes it too — the menu
// never persists. The dock is held open for as long as the menu is up and
// released on close so auto-hide resumes.
PopupWindow {
  id: menu

  required property var dock

  // Set by openFor(): the item under the pointer and its cell.
  property var item: null
  property var entry: null
  property var anchorCell: null
  property bool open: false

  // Live windows for the item, snapshotted by reference. windowsFor()
  // allocates a fresh array on every evaluation, and binding rows straight
  // to it rebuilt the Repeater — and dropped the hovered row's highlight —
  // on every unrelated model tick.
  property var wins: []
  readonly property var liveWins: open && item ? dock.windowsFor(item) : []
  onLiveWinsChanged: adoptWins(liveWins)

  function adoptWins(next) {
    next = next || []
    if (dock.sameWindows(wins, next)) return
    wins = next.slice()
  }

  // Launchable = the click-when-not-running path exists, i.e. there is
  // something for "New Window" to open. A synthesized running item without a
  // desktop entry has windows but no way to open another; it gets no
  // New Window row.
  readonly property bool canLaunch: Util.isPlainObject(item)
    && (item.exec !== undefined || item.desktop !== undefined || entry !== null)
  // Static slots are pinned items with no launch command; they can be
  // unpinned but can't open "New Window". Any config item counts — an
  // appId-only item still resolves no desktop entry, so without listing
  // config membership it would look locked in with no way out.
  readonly property bool isStatic: Util.isPlainObject(item)
    && (item.showApps === true || item.trash === true || dock.items.indexOf(item) >= 0)

  readonly property bool isApps: Util.isPlainObject(item) && item.showApps === true
  // A pinned (config) item, which can be renamed, re-iconed and divided.
  readonly property bool isPinned: Util.isPlainObject(item) && dock.items.indexOf(item) >= 0

  // Live thumbnails of the item's windows, at most maxPreviews, three to a
  // row. With them on, the plain window-title rows are left out (each
  // thumbnail carries its title and is clickable itself).
  readonly property bool showPreviews: dock.previews && wins.length > 0
  readonly property int maxPreviews: 6
  readonly property int thumbW: Style.space(170)
  readonly property int thumbH: Style.space(110)
  readonly property int previewCols: Math.min(3, Math.min(wins.length, maxPreviews))
  readonly property int previewsWidth: showPreviews
    ? previewCols * thumbW + (previewCols - 1) * Style.spacing.sm : 0
  readonly property bool isRunningItem: Util.isPlainObject(item) && item.__running === true

  // Title block: the app's icon, its name and a one-line status.
  readonly property string title: open ? dock.itemLabel(item, entry) : ""
  readonly property string status: {
    if (!open || !Util.isPlainObject(item)) return ""
    if (isApps) return "App launcher"
    if (item.trash === true) return dock.trashFull ? "Trash · has items" : "Trash · empty"
    if (wins.length > 1) return wins.length + " windows open"
    if (wins.length === 1) return "Running"
    return isPinned ? "Pinned · not running" : "Not running"
  }
  readonly property string headerGlyph: anchorCell && anchorCell.glyph ? String(anchorCell.glyph) : ""
  readonly property int headerIcon: Style.space(32)
  readonly property int headerWidth: Math.min(Style.space(320),
    headerIcon + Style.spacing.md + Style.spacing.lg * 2
      + Math.max(fm.advanceWidth(title) * 1.1, fm.advanceWidth(status)))

  function openFor(cell) {
    // The Repeater hands each cell a *converted copy* of its item, so
    // cell.modelData never satisfies dock.items.indexOf(). Anything that
    // writes back by slot (Unpin…) needs the canonical object, which is
    // what dock.displayItems holds at the cell's index.
    var canonical = dock.displayItems[cell.index]
    menu.item = canonical !== undefined ? canonical : cell.modelData
    menu.entry = cell.entry
    menu.anchorCell = cell
    menu.adoptWins(dock.windowsFor(cell.modelData))
    if (menu.open) {
      // Switching icons under an open menu: same surface, new anchor.
      menu.anchor.updateAnchor()
      return
    }
    menu.open = true
    menu.dock.holdForPopup()
  }

  function close() {
    if (!menu.open) return
    menu.open = false
    menu.dock.menuReleased()
  }

  // The row model. Rebuilt on every open and whenever the window list
  // moves under an open menu.
  readonly property var rows: {
    if (!open) return []
    var out = []
    var acts = dock.menuActions(entry)

    // The app's own Desktop Actions first — its jump list (a browser's
    // private window, an RDP manager's saved hosts…) is the reason to
    // right-click an icon; the dock's own rows follow.
    if (acts.length > 0) {
      for (var a = 0; a < acts.length; a++)
        out.push({ kind: "action", glyph: "󰅂",
                   label: String(acts[a].name || acts[a].id || "Action"),
                   act: "desktop-action", actionIndex: a })
      out.push({ kind: "sep" })
    }
    // Groups, each closed off by a rule: launch and pin, then editing the
    // pinned item, then its windows, then closing them (in the warning
    // colour, as a destructive action).
    if (canLaunch)
      out.push({ kind: "action", glyph: "󰐕", label: "New Window", act: "launch" })
    if (isRunningItem)
      out.push({ kind: "action", glyph: "󰐃", label: "Pin to Dock", act: "pin" })
    else if (isApps)
      out.push({ kind: "action", glyph: "󰒓", label: "Settings", act: "settings" })
    else if (isStatic)
      out.push({ kind: "action", glyph: "󰐃", label: "Unpin", act: "unpin" })
    if (isPinned) {
      if (out.length > 0 && out[out.length - 1].kind !== "sep") out.push({ kind: "sep" })
      out.push({ kind: "action", glyph: "󰏫", label: "Rename…", act: "rename" })
      out.push({ kind: "action", glyph: "󰋩", label: "Change Icon…", act: "icon" })
      if (dock.nextIsSpacer(item))
        out.push({ kind: "action", glyph: "󰛃", label: "Remove Divider After", act: "undivide" })
      else
        out.push({ kind: "action", glyph: "󰇘", label: "Add Divider After", act: "divide" })
    }
    if (wins.length > 1 && !showPreviews) {
      out.push({ kind: "sep" })
      for (var i = 0; i < wins.length; i++)
        out.push({ kind: "window", glyph: "󱂬", label: String(wins[i].title || wins[i].appId || "window"), winIndex: i })
    }
    if (wins.length > 0) {
      out.push({ kind: "sep" })
      out.push({ kind: "action", glyph: "󰅖", danger: true,
                 label: wins.length > 1 ? "Close All Windows" : "Close Window", act: "close-wins" })
    }
    return out
  }

  function run(row) {
    // Snapshot before close() clears the context.
    var theItem = menu.item
    var theEntry = menu.entry
    var theWins = menu.wins.slice()
    menu.close()

    if (row.act === "desktop-action") {
      var acts = menu.dock.menuActions(theEntry)
      if (acts[row.actionIndex]) menu.dock.runDesktopAction(theEntry, acts[row.actionIndex])
    }
    else if (row.act === "launch") menu.dock.launchNewWindow(theItem, theEntry)
    else if (row.act === "pin") menu.dock.requestPin(theItem)
    else if (row.act === "settings") menu.dock.openSettings(menu.anchorCell)
    else if (row.act === "unpin") menu.dock.requestUnpin(theItem)
    else if (row.act === "rename") menu.dock.renameItem(theItem)
    else if (row.act === "icon") menu.dock.changeIcon(theItem)
    else if (row.act === "divide") menu.dock.addDividerAfter(theItem)
    else if (row.act === "undivide") menu.dock.removeDividerAfter(theItem)
    else if (row.act === "close-wins") { for (var i = 0; i < theWins.length; i++) theWins[i].close() }
    else if (row.kind === "window" && theWins[row.winIndex]) theWins[row.winIndex].activate()
  }

  visible: open
  color: "transparent"

  readonly property int pad: Style.spacing.sm
  readonly property var menuBorder: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))

  FontMetrics {
    id: fm
    font.family: Style.font.resolvedFamily
    font.pixelSize: Style.font.bodySmall
  }

  // Row width, measured from the model rather than the delegates. Sizing a
  // row off the Column (or the Column off row widths it set itself) is a
  // layout cycle that quietly resolves at zero — positioners take implicit
  // size from children's actual geometry. Window titles are elided rather
  // than measured, so a long title widens the menu to the cap, not beyond.
  readonly property int glyphColumn: Style.space(22)
  readonly property int rowWidth: {
    var w = Style.space(200)
    for (var i = 0; i < rows.length; i++) {
      if (rows[i].kind !== "action") continue
      w = Math.max(w, fm.advanceWidth(String(rows[i].label || "")))
    }
    return Math.max(previewsWidth, headerWidth,
      Math.min(Math.round(w), Style.space(300)) + glyphColumn + Style.spacing.lg * 2)
  }

  implicitWidth: Math.round(column.implicitWidth + pad * 2 + Border.left(menuBorder) + Border.right(menuBorder))
  implicitHeight: Math.round(column.implicitHeight + pad * 2 + Border.top(menuBorder) + Border.bottom(menuBorder))

  // Outside-click dismissal, exactly as PopupCard does it: while active,
  // input is routed only to the menu and the dock; a click anywhere else
  // clears the grab and we close.
  HyprlandFocusGrab {
    active: menu.open
    windows: {
      var out = [menu]
      var w = menu.anchorCell ? menu.anchorCell.QsWindow.window : null
      if (w) out.push(w)
      return out
    }
    onCleared: menu.close()
  }

  // The popup grows inward from a 1×1 anchor point just off the dock card,
  // centred on the icon — see Dock.popupAnchorPoint.
  anchor {
    adjustment: PopupAdjustment.Slide
    edges: Edges.Top | Edges.Left
    gravity: menu.dock.popupGravity
    window: menu.anchorCell ? menu.anchorCell.QsWindow.window : null

    onAnchoring: {
      var target = menu.anchorCell
      var window = target ? target.QsWindow.window : null
      if (!window) return
      var p = menu.dock.popupAnchorPoint(target, window, menu.implicitWidth, menu.implicitHeight)
      anchor.rect.x = p.x
      anchor.rect.y = p.y
      anchor.rect.width = 1
      anchor.rect.height = 1
    }
  }

  BorderSurface {
    id: card
    anchors.fill: parent
    radius: Math.min(menu.dock.cardRadius, Style.cornerRadius)
    color: Util.alpha(Commons.Color.popups.background, 1.0)
    borderSpec: menu.menuBorder

    Column {
      id: column
      x: Border.left(menu.menuBorder) + menu.pad
      y: Border.top(menu.menuBorder) + menu.pad

      // Title block, above everything else.
      Item {
        width: menu.rowWidth
        height: menu.headerIcon + Style.spacing.md * 2

        Item {
          id: headerArt
          x: Style.spacing.md
          anchors.verticalCenter: parent.verticalCenter
          width: menu.headerIcon
          height: menu.headerIcon

          Text {
            visible: menu.headerGlyph !== ""
            anchors.centerIn: parent
            text: menu.headerGlyph
            color: menu.dock.glyphColor
            font.family: Style.font.resolvedFamily
            font.pixelSize: Math.round(menu.headerIcon * 0.7)
          }

          TintedIcon {
            visible: menu.headerGlyph === ""
            anchors.fill: parent
            source: menu.open && menu.headerGlyph === "" ? menu.dock.itemIcon(menu.item, menu.entry) : ""
            sourceOversample: menu.headerIcon * 2
            tinted: false
          }
        }

        Column {
          anchors.left: headerArt.right
          anchors.leftMargin: Style.spacing.md
          anchors.right: parent.right
          anchors.rightMargin: Style.spacing.md
          anchors.verticalCenter: parent.verticalCenter
          spacing: Math.max(1, Style.space(2))

          Text {
            width: parent.width
            text: menu.title
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: Commons.Color.popups.text
            font.family: Style.font.resolvedFamily
            font.pixelSize: Style.font.body
            font.weight: Font.DemiBold
          }

          Text {
            width: parent.width
            visible: menu.status !== ""
            text: menu.status
            elide: Text.ElideRight
            color: Util.alpha(Commons.Color.popups.text, 0.55)
            font.family: Style.font.resolvedFamily
            font.pixelSize: Style.font.caption
          }
        }
      }

      Item {
        width: menu.rowWidth
        height: Style.spacing.sm * 2 + 1
        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          width: parent.width
          height: 1
          color: Util.alpha(Commons.Color.popups.text, 0.1)
        }
      }

      // Window previews. ScreencopyView captures each toplevel live while the
      // menu is open; the model empties on close, which tears the captures
      // down.
      Flow {
        visible: menu.showPreviews
        x: Math.max(0, Math.round((menu.rowWidth - width) / 2))
        width: menu.previewsWidth
        spacing: Style.spacing.sm
        bottomPadding: Style.spacing.sm

        Repeater {
          model: menu.open && menu.showPreviews ? menu.wins.slice(0, menu.maxPreviews) : []

          delegate: Item {
            id: thumb
            required property var modelData
            width: menu.thumbW
            height: menu.thumbH + titleText.height + Style.spacing.xs

            Rectangle {
              id: frame
              width: menu.thumbW
              height: menu.thumbH
              radius: Math.max(2, Math.round(Style.cornerRadius / 2))
              color: Util.alpha(Commons.Color.popups.text, 0.06)
              border.width: thumbHover.hovered || thumb.modelData === ToplevelManager.activeToplevel ? 2 : 1
              border.color: thumbHover.hovered ? Commons.Color.accent
                : Util.alpha(Commons.Color.popups.text, thumb.modelData === ToplevelManager.activeToplevel ? 0.5 : 0.15)

              ScreencopyView {
                id: shot
                anchors.centerIn: parent
                captureSource: thumb.modelData
                live: true
                // Fit the window's aspect inside the frame.
                readonly property real aspect: hasContent && sourceSize.height > 0
                  ? sourceSize.width / sourceSize.height : 16 / 10
                width: Math.min(parent.width - 6, (parent.height - 6) * aspect)
                height: width / aspect
                constraintSize: Qt.size(width, height)
              }

              Text {
                anchors.centerIn: parent
                visible: !shot.hasContent
                text: "󱂬"
                color: Util.alpha(Commons.Color.popups.text, 0.4)
                font.family: Style.font.resolvedFamily
                font.pixelSize: Math.round(menu.thumbH * 0.3)
              }
            }

            Text {
              id: titleText
              anchors.top: frame.bottom
              anchors.topMargin: Style.spacing.xs
              width: menu.thumbW
              horizontalAlignment: Text.AlignHCenter
              text: String(thumb.modelData.title || thumb.modelData.appId || "window")
              textFormat: Text.PlainText   // remote content (a tab title)
              elide: Text.ElideRight
              color: thumbHover.hovered ? Commons.Color.accent : Commons.Color.popups.text
              font.family: Style.font.resolvedFamily
              font.pixelSize: Style.font.caption
            }

            HoverHandler { id: thumbHover; cursorShape: Qt.PointingHandCursor }
            TapHandler {
              onTapped: {
                var t = thumb.modelData
                menu.close()
                if (t) t.activate()
              }
            }
            TapHandler {
              acceptedButtons: Qt.MiddleButton
              onTapped: { var t = thumb.modelData; menu.close(); if (t) t.close() }
            }
          }
        }
      }

      Repeater {
        model: menu.rows

        delegate: Item {
          id: row
          required property var modelData
          required property int index

          readonly property int rowIndex: index
          readonly property bool isSep: modelData.kind === "sep"

          implicitHeight: isSep ? Style.spacing.sm * 2 + 1
                                : Math.round(Style.font.bodySmall + Style.spacing.md * 2 + Style.spacing.xs * 2)
          width: menu.rowWidth

          readonly property bool danger: row.modelData.danger === true
          readonly property color ink: danger ? Commons.Color.urgent : Commons.Color.accent

          Rectangle {
            visible: row.isSep
            anchors.verticalCenter: parent.verticalCenter
            x: Style.spacing.md
            width: parent.width - Style.spacing.md * 2
            height: 1
            color: Util.alpha(Commons.Color.popups.text, 0.1)
          }

          Rectangle {
            visible: rowHover.hovered && !row.isSep
            anchors.fill: parent
            anchors.leftMargin: Style.spacing.xs
            anchors.rightMargin: Style.spacing.xs
            radius: Math.max(3, Math.round(Style.cornerRadius / 2))
            color: Util.alpha(row.ink, 0.14)
          }

          Text {
            visible: !row.isSep
            x: Style.spacing.lg
            anchors.verticalCenter: parent.verticalCenter
            text: row.modelData.glyph || ""
            // Icons sit back in a muted ink so the labels lead.
            color: rowHover.hovered ? row.ink
              : row.danger ? Util.alpha(Commons.Color.urgent, 0.8)
              : Util.alpha(Commons.Color.popups.text, 0.5)
            font.family: Style.font.resolvedFamily
            font.pixelSize: Style.font.bodySmall
            // Rows share the same label plumbing as the rich-text sink below,
            // so keep glyphs plain too.
            textFormat: Text.PlainText
          }

          Text {
            visible: !row.isSep
            x: Style.spacing.lg + menu.glyphColumn
            anchors.verticalCenter: parent.verticalCenter
            text: row.modelData.label || ""
            color: rowHover.hovered ? row.ink
              : row.danger ? Commons.Color.urgent
              : Util.alpha(Commons.Color.popups.text, row.modelData.dim ? 0.6 : 1)
            font.family: Style.font.resolvedFamily
            font.pixelSize: Style.font.bodySmall
            elide: Text.ElideRight
            width: menu.rowWidth - x - Style.spacing.lg

            // Window rows carry the compositor title (`wins[i].title`), which
            // is remote/untrusted content — e.g. a browser tab name. Force
            // plain text (mirroring the hover tooltip) so title markup can
            // never reach the rich-text/resource-loading boundary via an
            // injected <img src=…>; desktop-action names render the same way.
            textFormat: Text.PlainText
          }

          HoverHandler { id: rowHover; enabled: !row.isSep; cursorShape: Qt.PointingHandCursor }
          TapHandler { enabled: !row.isSep; onTapped: menu.run(row.modelData) }
        }
      }
    }
  }
}

