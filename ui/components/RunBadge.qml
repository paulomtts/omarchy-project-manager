import QtQuick
import qs.Commons
import "runGlyphs.js" as RunGlyphs
import "../../core/domain/states.js" as States

// An unlit run's state as its sign inside a ring: the Badge pill, so the ring,
// the caption text, `theme`/`palette` and the fallback Theme are Badge's own.
// Presentation only: `state` (Item's own string property, used as plain text)
// is running | parked | escalated | dead | cancelled | done, and anything else
// shows nothing. A card unlit runs by itself passes its `phase`. The sign and the
// colour are states.js's. A running badge fades with the shared Pulse, and only
// while it is visible and `active`.
Badge {
  id: runBadge
  objectName: "runBadge"
  textObjectName: "runBadgeText"

  property string phase: ""
  // The owner's own "this is on screen" verdict, ANDed into the pulse.
  property bool active: true

  readonly property string glyph: RunGlyphs.glyphOf(runBadge.state)
  readonly property bool pulsing: pulse.running

  text: runBadge.glyph !== "" && runBadge.phase !== "" ? runBadge.glyph + " " + runBadge.phase : runBadge.glyph
  tint: States.color(runBadge.state, runBadge.palette)
  visible: runBadge.text !== ""
  opacity: pulse.level

  Pulse {
    id: pulse
    running: runBadge.active && runBadge.visible && runBadge.state === "running"
  }
}
