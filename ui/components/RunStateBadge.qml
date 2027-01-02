import QtQuick
import "../../core/domain/states.js" as States

// The run states the Runs row names, in the word and the colour every screen
// gives them (states.js): running, paused and needs you, on the Badge pill. Every
// other state (dead, done, cancelled, anything unknown) shows no badge: the row
// says it in its meta. No sign and no pulse. Presentation only: `state` (Item's
// own string property, used as plain text) is a Runs.runState name, matched
// exactly.
Badge {
  id: stateBadge
  objectName: "runStateBadge"
  textObjectName: "runStateBadgeText"

  text: ["running", "parked", "escalated"].indexOf(stateBadge.state) >= 0 ? States.word(stateBadge.state).toUpperCase() : ""
  tint: States.color(stateBadge.state, stateBadge.palette)
  visible: stateBadge.text !== ""
}
