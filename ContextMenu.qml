import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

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
  readonly property bool isFolder: dock.isFolder(item)
  readonly property bool isPinned: Util.isPlainObject(item) && dock.items.indexOf(item) >= 0

  // Live thumbnails of the item's windows, up to six, three to a
  // row. With them on, the plain window-title rows are left out (each
  // thumbnail carries its title and is clickable itself).
  readonly property bool showPreviews: dock.previews && wins.length > 0
  readonly property bool isRunningItem: Util.isPlainObject(item) && item.__running === true

  // Title block: the app's icon, its name and a one-line status.
  readonly property string title: open ? dock.itemLabel(item, entry) : ""
  readonly property string status: {
    if (!open || !Util.isPlainObject(item)) return ""
    if (isApps) return "App launcher"
    if (isFolder) return (item.items || []).length + " apps"
    if (item.trash === true) return dock.trashFull ? "Has items" : "Empty"
    if (wins.length > 1) return wins.length + " windows"
    if (wins.length === 1) return "Running"
    return "Not running"
  }
  readonly property string headerGlyph: anchorCell && anchorCell.glyph ? String(anchorCell.glyph) : isFolder ? "󰉋" : ""
  readonly property int headerIcon: Style.space(40)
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
  // moves under an open menu. Groups are parted by hairlines: the app's own
  // Desktop Actions first — its jump list (a browser's private window, an RDP
  // manager's saved hosts…) is the reason to right-click an icon — then the
  // dock's launch and pin rows, its windows, and closing them.
  readonly property var rows: {
    if (!open) return []
    var groups = [[], [], [], []]
    var acts = dock.menuActions(entry)
    for (var a = 0; a < acts.length; a++)
      groups[0].push({ kind: "action", label: String(acts[a].name || acts[a].id || "Action"),
                       act: "desktop-action", actionIndex: a })
    if (canLaunch) groups[1].push({ kind: "action", label: "New window", act: "launch" })
    if (isRunningItem) groups[1].push({ kind: "action", label: "Keep in dock", act: "pin" })
    else if (isFolder) groups[1].push({ kind: "action", label: "Ungroup", act: "ungroup" })
    else if (isStatic && !isApps) groups[1].push({ kind: "action", label: "Keep in dock", act: "unpin", checked: true })
    if (wins.length > 1 && !showPreviews)
      for (var i = 0; i < wins.length; i++)
        groups[2].push({ kind: "window", label: String(wins[i].title || wins[i].appId || "window"), winIndex: i })
    if (wins.length > 0)
      groups[3].push({ kind: "action", danger: true, act: "close-wins",
                       label: wins.length > 1 ? "Close all windows" : "Close window" })
    var out = []
    for (var g = 0; g < groups.length; g++) {
      if (groups[g].length === 0) continue
      if (out.length > 0) out.push({ kind: "sep" })
      out = out.concat(groups[g])
    }
    return out
  }

  // The Menu icon's way into the settings: a tile across the whole menu.
  readonly property var settingsTile: ({ kind: "tool", glyph: "󰒓", label: "Dock settings", act: "settings" })

  // Editing a pinned item: a strip of small tiles along the bottom.
  readonly property var tools: {
    if (!open || !isPinned) return []
    var divided = dock.nextIsSpacer(item)
    return [
      { kind: "tool", glyph: "󰏫", label: "Rename", act: "rename" },
      { kind: "tool", glyph: "󰋩", label: "Icon", act: "icon" },
      { kind: "tool", glyph: "󰯌", label: "Divider", act: divided ? "undivide" : "divide", on: divided }
    ]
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
    else if (row.act === "ungroup") menu.dock.ungroup(theItem)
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

  readonly property int pad: Style.space(6)
  // Text inset inside a row, shared by the header and the hairlines.
  readonly property int inset: Style.space(10)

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
  readonly property int textWidth: {
    var w = headerIcon + Style.spacing.lg + Math.max(fm.advanceWidth(title) * 1.2, fm.advanceWidth(status))
    for (var i = 0; i < rows.length; i++)
      if (rows[i].kind === "action")
        w = Math.max(w, fm.advanceWidth(String(rows[i].label)) + (rows[i].checked ? Style.space(30) : 0))
    return Math.max(Style.space(230), Math.min(Math.ceil(w) + Style.space(4), Style.space(340)) + inset * 2)
  }
  readonly property int rowWidth: Math.max(textWidth, showPreviews ? thumbs.width + inset * 2 : 0)

  implicitWidth: Math.round(rowWidth + pad * 2 + panel.room * 2)
  implicitHeight: Math.round(column.implicitHeight + pad * 2 + panel.room * 2)
  mask: Region { item: panel.card }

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
      var p = menu.dock.popupAnchorPoint(target, window, menu.implicitWidth, menu.implicitHeight, panel.room)
      anchor.rect.x = p.x
      anchor.rect.y = p.y
      anchor.rect.width = 1
      anchor.rect.height = 1
    }
  }

  component Hairline: Item {
    width: menu.rowWidth
    height: Style.space(11)
    Rectangle {
      x: menu.inset
      anchors.verticalCenter: parent.verticalCenter
      width: parent.width - menu.inset * 2
      height: 1
      color: Util.alpha(Commons.Color.popups.text, 0.09)
    }
  }

  // A card with an icon over its label.
  component Tile: Rectangle {
    id: tile
    property var entry: ({})
    height: tileBody.implicitHeight + Style.space(14)
    radius: panel.innerRadius(menu.pad)
    color: entry.on === true ? Util.alpha(Commons.Color.accent, tileHover.hovered ? 0.3 : 0.2)
      : Util.alpha(Commons.Color.popups.text, tileTap.pressed ? 0.18 : tileHover.hovered ? 0.12 : 0.05)
    Behavior on color { ColorAnimation { duration: Style.duration(90) } }

    Column {
      id: tileBody
      anchors.centerIn: parent
      spacing: Style.space(3)

      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        text: tile.entry.glyph || ""
        color: Util.alpha(Commons.Color.popups.text, tileHover.hovered ? 1 : 0.8)
        font.family: Style.font.resolvedFamily
        font.pixelSize: Style.font.body
      }

      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        text: tile.entry.label || ""
        color: Util.alpha(Commons.Color.popups.text, tileHover.hovered ? 0.9 : 0.6)
        font.family: Style.font.resolvedFamily
        font.pixelSize: Style.font.caption
      }
    }

    HoverHandler { id: tileHover; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tileTap; onTapped: menu.run(tile.entry) }
  }

  PopupPanel {
    id: panel
    shown: menu.open
    bounce: menu.dock.motionBounce
    pace: menu.dock.motionPace
    origin: menu.dock.popupOrigin

    Column {
      id: column
      x: menu.pad
      y: menu.pad

      // The app: icon, name, and what it is doing.
      Item {
        width: menu.rowWidth
        height: menu.headerIcon + menu.inset * 2

        Item {
          id: headerArt
          x: menu.inset
          anchors.verticalCenter: parent.verticalCenter
          width: menu.headerIcon
          height: menu.headerIcon

          Text {
            visible: menu.headerGlyph !== ""
            anchors.centerIn: parent
            text: menu.headerGlyph
            color: Commons.Color.popups.text
            font.family: Style.font.resolvedFamily
            font.pixelSize: Math.round(menu.headerIcon * 0.65)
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
          anchors.leftMargin: Style.spacing.lg
          anchors.right: parent.right
          anchors.rightMargin: menu.inset
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(3)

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

          Row {
            visible: menu.status !== ""
            spacing: Style.space(6)

            Rectangle {
              visible: menu.wins.length > 0
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(6)
              height: width
              radius: width / 2
              color: Commons.Color.accent
            }

            Text {
              text: menu.status
              color: Util.alpha(Commons.Color.popups.text, 0.55)
              font.family: Style.font.resolvedFamily
              font.pixelSize: Style.font.caption
            }
          }
        }
      }

      // Window previews, live only while the menu is open. A single window
      // gets the full width.
      WindowThumbs {
        id: thumbs
        visible: menu.showPreviews
        x: Math.max(menu.inset, Math.round((menu.rowWidth - width) / 2))
        thumbW: count === 1 ? menu.textWidth - menu.inset * 2 : Style.space(170)
        bottomPadding: Style.space(2)
        wins: menu.wins
        live: menu.open && menu.showPreviews
        onPicked: function(t) { menu.close(); if (t) t.activate() }
        onCloseRequested: function(t) { menu.close(); if (t) t.close() }
      }

      Hairline { visible: menu.rows.length > 0 }

      Repeater {
        model: menu.rows

        delegate: Item {
          id: row
          required property var modelData
          readonly property bool isSep: modelData.kind === "sep"
          readonly property bool danger: modelData.danger === true

          width: menu.rowWidth
          implicitHeight: isSep ? line.height : Math.round(Style.font.bodySmall * 1.35 + Style.space(13))

          Hairline { id: line; visible: row.isSep }

          Rectangle {
            visible: !row.isSep
            anchors.fill: parent
            radius: panel.innerRadius(menu.pad)
            color: row.danger ? Commons.Color.urgent : Commons.Color.popups.text
            opacity: !rowHover.hovered ? 0 : rowTap.pressed ? 0.18 : row.danger ? 0.15 : 0.1
            Behavior on opacity { NumberAnimation { duration: Style.duration(90) } }
          }

          Text {
            visible: !row.isSep
            x: menu.inset
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - menu.inset * 2 - (check.visible ? check.width + Style.spacing.md : 0)
            text: row.modelData.label || ""
            color: row.danger && rowHover.hovered ? Commons.Color.urgent
              : Util.alpha(Commons.Color.popups.text, rowHover.hovered ? 1 : 0.88)
            font.family: Style.font.resolvedFamily
            font.pixelSize: Style.font.bodySmall
            elide: Text.ElideRight

            // Window rows carry the compositor title (`wins[i].title`), which
            // is remote/untrusted content — e.g. a browser tab name. Force
            // plain text (mirroring the hover tooltip) so title markup can
            // never reach the rich-text/resource-loading boundary via an
            // injected <img src=…>; desktop-action names render the same way.
            textFormat: Text.PlainText
          }

          Text {
            id: check
            visible: row.modelData.checked === true
            anchors.right: parent.right
            anchors.rightMargin: menu.inset
            anchors.verticalCenter: parent.verticalCenter
            text: "󰄬"
            color: Commons.Color.accent
            font.family: Style.font.resolvedFamily
            font.pixelSize: Style.font.body
          }

          HoverHandler { id: rowHover; enabled: !row.isSep; cursorShape: Qt.PointingHandCursor }
          TapHandler { id: rowTap; enabled: !row.isSep; onTapped: menu.run(row.modelData) }
        }
      }

      Hairline { visible: menu.tools.length > 0 || menu.isApps }

      Tile {
        visible: menu.isApps
        width: menu.rowWidth
        entry: menu.settingsTile
      }

      Item { visible: menu.isApps; width: 1; height: strip.spacing }

      Row {
        id: strip
        visible: menu.tools.length > 0
        spacing: Style.space(4)

        Repeater {
          model: menu.tools

          delegate: Tile {
            required property var modelData
            entry: modelData
            width: Math.floor((menu.rowWidth - strip.spacing * 2) / 3)
          }
        }
      }
    }
  }
}
