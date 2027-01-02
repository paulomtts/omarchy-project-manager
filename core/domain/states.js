.pragma library

// The one place that holds the colour, the word and the sign of every state.
// The Board, the Graph, the Runs list, the run page, the counters, the toasts
// and the notifications all read them here, so a state is never called or
// coloured two ways. Pure and never throwing.

// A card's own status, as its board has it. Anything else is still to come and
// takes the reader's dim colour.
var _CARD = { done: "#7fb069", blocked: "#e8954a", in_progress: "#5fa8d3", merged: "#9b72cf",
              canceled: "#d9534f", archived: "#3fb59a" }

// What a run does. Measured apart from every card status and from `urgent`:
// running and paused are `[on a dark background, on a light one]`. A run that
// needs the user, or whose process is gone, is the theme's own `urgent`.
var _RUN = { running: ["#00e5ff", "#007f99"], paused: ["#ffe14d", "#927c00"] }

var _WORDS = { running: "running", paused: "paused", escalated: "needs you", dead: "stopped",
               done: "done", cancelled: "cancelled" }

// One character of the panel's own font each: a sign from a colour font would
// not take the state's colour.
var _SIGNS = { running: "\u25cf", paused: "\uf04c", escalated: "\u203c", dead: "\u2715",
               done: "\u2713", cancelled: "\u2298" }

// Other names of the same states: unlit's and the run model's.
var _SAME = { parked: "paused", stopped: "paused", started: "running", canceled: "cancelled" }

function _own(map, key) { return typeof key === "string" && Object.prototype.hasOwnProperty.call(map, key) ? map[key] : "" }
function _named(state) { return _own(_SAME, state) || (typeof state === "string" ? state : "") }

function word(state) { return _own(_WORDS, _named(state)) }
function sign(state) { return _own(_SIGNS, _named(state)) }

function cardColor(status, fallback) { return _own(_CARD, status) || fallback }
function runColor(state, dark) { return _own(_RUN, state) === "" ? "" : _RUN[state][dark === false ? 1 : 0] }

// The colour of a run's state in `theme` (ui/theme/Theme.qml, whose `running`
// and `paused` come from here): what runs, is held or needs the user; done as a
// done card; the dim colour for anything else. A theme that lacks a colour, or
// is being torn down, gets the one for a dark background.
function color(state, theme) {
  var s = _named(state)
  var t = theme !== null && typeof theme === "object" ? theme : {}
  if (s === "running" || s === "paused") return t[s] !== undefined ? t[s] : runColor(s, true)
  if (s === "escalated" || s === "dead") return t.urgent !== undefined ? t.urgent : "#ff6b6b"
  if (s === "done") return cardColor("done")
  return t.dim !== undefined ? t.dim : "#999999"
}
