import QtQuick
import qs.Commons
import qs.Commons as Cm
import "runGlyphs.js" as RunGlyphs
import "themeToken.js" as Tokens
import "../theme" as T

// A milestone's or story's unlit run rollup, under its title: one caption
// segment per non-zero count, in the RunBadge glyphs (running, parked,
// escalated, done) and then "N pending". Presentation only: `rollup` is
// {running, parked, escalated, done, pending, total} or null, computed
// elsewhere (runs.js `rollup`); a missing field is 0, and a null or empty
// rollup hides the whole bar. Escalated reads in `urgent`.
//
// With `words` the bar says what the run does in words instead of glyphs, for a
// Graph node, whose colour says it already: `state` (Runs.nodeRunState) first,
// then the cards that need the user, the done and the pending ones.
Row {
  id: bar
  objectName: "runRollupBar"

  // The owner's Theme, or none: `palette` then falls back to the bar's own.
  // Tearing a view down nulls it while the bindings still run once, so every
  // read of `palette` is guarded.
  property var theme: null
  property var rollup: null
  property bool words: false
  property string state: ""

  readonly property var palette: bar.theme || barTheme

  spacing: Style.space(8)
  visible: RunGlyphs.countOf(bar.rollup, "total") > 0 || (bar.words && bar.stateText !== "")

  readonly property string stateText: {
    var running = RunGlyphs.countOf(bar.rollup, "running"), needs = RunGlyphs.countOf(bar.rollup, "escalated")
    return bar.state === "running" ? (running > 1 ? running + " running" : "running")
      : bar.state === "paused" ? "paused"
      : bar.state === "dead" ? "stopped"
      : bar.state === "escalated" ? (needs > 1 ? needs + " need you" : "needs you") : ""
  }

  ThemedText {
    objectName: "runRollupState"
    variant: "caption"
    theme: bar.palette
    visible: bar.words && text !== ""
    text: bar.stateText
    color: !bar.palette ? Cm.Color.foreground
      : bar.state === "running" ? Tokens.token(bar.palette, "running", bar.palette.foreground)
      : bar.state === "paused" ? Tokens.token(bar.palette, "paused", bar.palette.foreground)
      : bar.palette.urgent
  }

  Repeater {
    model: [
      { key: "running", name: "runRollupRunning" },
      { key: "parked", name: "runRollupParked" },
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
      // In words the state stands for the cards at work, held or in trouble.
      visible: segment.amount > 0 && !(bar.words && (segment.modelData.key === "running" || segment.modelData.key === "parked"
        || (segment.modelData.key === "escalated" && bar.state === "escalated")))
      text: segment.modelData.key === "pending"
        ? segment.amount + " pending"
        : bar.words ? segment.amount + (segment.modelData.key === "done" ? " done" : segment.amount > 1 ? " need you" : " needs you")
        : RunGlyphs.glyphOf(segment.modelData.key) + " " + segment.amount
      color: !bar.palette ? Cm.Color.foreground
        : segment.modelData.key === "escalated" ? bar.palette.urgent
        : (segment.modelData.key === "running" || segment.modelData.key === "parked") ? bar.palette.foreground
        : bar.palette.dim
    }
  }

  T.Theme { id: barTheme }
}
