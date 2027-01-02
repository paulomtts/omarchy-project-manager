import QtQuick
import qs.Commons
import qs.Commons as Cm
import "../theme" as T

// A quiet rounded box around a column of things that belong together: the
// foreground at a whisper behind it and a thin edge in `tint`. It is as tall as
// its content.
Rectangle {
  id: box

  // The owner's Theme, or none: `palette` then falls back to the box's own.
  // Both are objects, and tearing a view down nulls them while the bindings
  // below still run once, so every read of `palette` is guarded.
  property var theme: null
  property color tint: Qt.alpha(box.ink, 0.14)
  property color fill: Qt.alpha(box.ink, 0.035)
  property real padding: Style.space(12)
  property alias spacing: column.spacing
  default property alias content: column.data

  readonly property var palette: box.theme || boxTheme
  readonly property color ink: box.palette ? box.palette.foreground : Cm.Color.foreground

  implicitHeight: column.implicitHeight + box.padding * 2
  radius: Style.space(8)
  color: box.fill
  border.width: 1
  border.color: box.tint

  Column {
    id: column
    x: box.padding
    y: box.padding
    width: box.width - box.padding * 2
    spacing: Style.space(6)
  }

  T.Theme { id: boxTheme }
}
