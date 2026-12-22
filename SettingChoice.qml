import QtQuick

// A settings row that picks one of a few named options.
SettingRow {
  id: choice

  property var options: []
  property string value: ""
  signal changed(string value)

  SegmentedControl {
    options: choice.options
    value: choice.value
    onChanged: function(v) { choice.changed(v) }
  }
}
