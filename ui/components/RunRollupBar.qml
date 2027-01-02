import QtQuick
import qs.Commons
import "runGlyphs.js" as RunGlyphs
import "../../core/domain/states.js" as States
import "../theme" as T

// What a run does with a milestone or a story, in words under its title: its
// `state` (Runs.nodeRunState) first, in that state's colour, then how many cards
// need the user, are done and are still pending. Presentation only: `rollup` is
// {running, parked, escalated, done, pending, total} or null, computed elsewhere
// (runs.js `rollup`); a missing field is 0. With neither a state nor a rollup the
// bar is hidden. The words and colours are states.js's.
Row {
  id: bar
  objectName: "runRollupBar"

  // The owner's Theme, or none: `palette` then falls back to the bar's own.
  property var theme: null
  property var rollup: null
  property string state: ""

  readonly property var palette: bar.theme || barTheme
  // The state stands for the cards it counts: "2 running", "needs you".
  readonly property string stateText: {
    var text = States.word(bar.state)
    var many = bar.state === "running" || bar.state === "escalated" ? RunGlyphs.countOf(bar.rollup, bar.state) : 0
    return many < 2 ? text : many + " " + (bar.state === "escalated" ? "need you" : text)
  }

  spacing: Style.space(8)
  visible: RunGlyphs.countOf(bar.rollup, "total") > 0 || bar.stateText !== ""

  ThemedText {
    objectName: "runRollupState"
    variant: "caption"
    theme: bar.palette
    visible: text !== ""
    text: bar.stateText
    color: States.color(bar.state, bar.palette)
  }

  Repeater {
    model: [
      { key: "escalated", name: "runRollupEscalated" },
      { key: "done", name: "runRollupDone" },
      { key: "pending", name: "runRollupPending" }
    ]

    delegate: ThemedText {
      id: segment
      required property var modelData

      readonly property int amount: RunGlyphs.countOf(bar.rollup, segment.modelData.key)

      objectName: segment.modelData.name
      variant: "caption"
      theme: bar.palette
      visible: segment.amount > 0 && segment.modelData.key !== bar.state
      text: segment.amount + " " + (segment.modelData.key === "escalated"
        ? (segment.amount > 1 ? "need you" : States.word("escalated")) : segment.modelData.key)
      color: States.color(segment.modelData.key === "escalated" ? "escalated" : "", bar.palette)
    }
  }

  T.Theme { id: barTheme }
}
