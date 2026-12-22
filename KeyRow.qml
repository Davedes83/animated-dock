import QtQuick

// One line of keyboard help: what it does, and the keys drawn as keycaps.
SettingRow {
  id: row
  property var keys: []
  KeyCaps { keys: row.keys }
}
