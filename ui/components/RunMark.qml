import QtQuick
import "runGlyphs.js" as RunGlyphs

// One card's run mark, as the Board and the Graph draw it: a RunBadge inside the
// wrapper that dims it. Presentation only: the owner hands in Runs.cardMark --
// what needs the user, or the sign and phase of a card unlit runs by itself --
// or null for no mark. An old run that speaks for the card (`dimmed`) or stale
// run data is drawn at half opacity and never pulses. The dimming is this
// wrapper's: RunBadge's own opacity follows its Pulse.
Item {
  id: mark
  objectName: "runMark"

  property var theme: null
  property var runState: null
  property bool stale: false
  // The owner's own "this is on screen" verdict, ANDed into the pulse.
  property bool active: true

  readonly property bool hasRunState: mark.runState !== null && mark.runState !== undefined
    && typeof mark.runState === "object"
  readonly property string stateName: mark.hasRunState && typeof mark.runState.state === "string" ? mark.runState.state : ""
  readonly property bool dimmed: mark.stale || (mark.hasRunState && mark.runState.dimmed === true)
  readonly property bool shown: RunGlyphs.glyphOf(mark.stateName) !== ""

  visible: mark.shown
  implicitWidth: badge.width
  implicitHeight: badge.height
  width: implicitWidth
  height: implicitHeight
  opacity: mark.dimmed ? 0.5 : 1

  RunBadge {
    id: badge
    theme: mark.theme
    state: mark.stateName
    phase: mark.hasRunState && typeof mark.runState.phase === "string" ? mark.runState.phase : ""
    active: mark.active && !mark.dimmed
  }
}
