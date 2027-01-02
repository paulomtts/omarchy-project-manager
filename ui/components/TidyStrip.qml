import QtQuick
import QtQuick.Layouts
import qs.Commons
import "../../core/domain/tidy.js" as Tidy
import "../components" as UI
import "../theme" as T

// What goes on with a tidy-up, over the list of notes: the AI is reading, its
// list waits, or the reading failed. Presentation only: `state` (Item's own
// string, used as plain text) is "" | "running" | "waiting" | "failed", and every
// button reports upwards.
UI.SoftBox {
  id: strip
  objectName: "tidyStrip"

  property string label: ""      // the AI's name
  property real seconds: 0
  property int tokens: 0
  property var last: null        // the reading before this one, or null: then no end is foretold
  property int proposals: 0
  property bool ended: false     // the notes were written; the end page waits
  property string error: ""

  signal stopRequested()
  signal openRequested()
  signal dismissRequested()

  readonly property bool running: strip.state === "running"
  theme: T.Theme {}
  tint: Qt.alpha(!strip.palette ? strip.ink : strip.running ? strip.palette.running
    : strip.state === "failed" ? strip.palette.urgent : strip.palette.accent, 0.6)

  RowLayout {
    width: parent.width
    spacing: Style.space(12)

    UI.ActionButton {
      visible: strip.running
      theme: strip.theme
      text: ""
      iconText: "\uf021"
      iconSpinning: true
      enabled: false
      opacity: 1
    }

    UI.ThemedText {
      objectName: "tidyStripTitle"
      theme: strip.theme
      font.bold: true
      color: strip.running ? strip.theme.running : strip.state === "failed" ? strip.theme.urgent : strip.theme.foreground
      text: strip.running ? strip.label + " is reading the notes"
        : strip.state === "failed" ? "The notes were not read to the end"
        : strip.ended ? "The notes are written"
        : Tidy.plural(strip.proposals, "proposal") + (strip.proposals === 1 ? " waits" : " wait") + " for you"
    }

    UI.ThemedText {
      objectName: "tidyStripDetail"
      theme: strip.theme
      variant: "caption"
      Layout.fillWidth: true
      textFormat: Text.PlainText
      wrapMode: Text.WordWrap
      text: strip.running
        ? [Tidy.timeText(strip.seconds) + " so far" + (strip.last ? ", " + Tidy.costText(strip.last, "time") : ""),
           strip.tokens > 0 ? Tidy.grouped(strip.tokens) + " tokens so far" : "", "nothing is changed"]
          .filter(function(part) { return part !== "" }).join(" · ")
        : strip.state === "failed" ? strip.error
        : strip.ended ? "See what was written, or put the old notes back." : "Nothing is written yet."
    }

    UI.ActionButton {
      objectName: "tidyStop"
      visible: strip.running
      theme: strip.theme
      text: "Stop"
      tone: "danger"
      onClicked: strip.stopRequested()
    }
    UI.ActionButton {
      objectName: "tidyOpen"
      visible: strip.state === "waiting"
      theme: strip.theme
      text: "Look at it"
      tone: "accent"
      onClicked: strip.openRequested()
    }
    UI.ActionButton {
      objectName: "tidyDismiss"
      visible: strip.state === "failed"
      theme: strip.theme
      text: "Dismiss"
      onClicked: strip.dismissRequested()
    }
  }

  UI.ThemedText {
    visible: strip.running
    theme: strip.theme
    variant: "caption"
    width: parent.width
    wrapMode: Text.WordWrap
    text: "You can close the panel or keep working in your notes. The proposals wait for you here."
  }
}
