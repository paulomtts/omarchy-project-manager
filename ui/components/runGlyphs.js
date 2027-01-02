.pragma library
.import "../../core/domain/states.js" as States

// The sign of a run state (states.js holds them), and the reading of a rollup's
// counts. State is never shown by colour alone: every state has its sign or its
// word.

// "" for anything that is no run state ("", "none", "bogus", and inherited names
// such as "constructor").
function glyphOf(state) { return States.sign(state) }

// One count of a rollup-shaped object. A missing field, a non-object, a
// negative or anything but a finite number (a numeric string, a boolean,
// Infinity) is 0.
function countOf(counts, key) {
  if (counts === null || typeof counts !== "object") return 0
  var n = counts[key]
  return typeof n === "number" && isFinite(n) && n > 0 ? n : 0
}
