.pragma library
.import "runs.js" as Runs
.import "compat.js" as Compat

// What Run detail says about one normalized run: how far it is, what happens
// now and what needs the user. Every number comes from `unlit status` (the
// run's tree) except the run's end, which only the events name and the owner
// passes in. Pure and never throwing; the clock is a parameter, and 0 means
// "no clock": nothing that is still going is counted.

// The four parts of a card's bar, in order, and the word the "Now" box says.
var PARTS = ["plan", "build", "review", "test"]
var _DOING = { plan: "planning", build: "building", review: "reviewing", test: "testing" }

// unlit's phase names by part. A phase named here by nobody is shown under its
// own name and counts as building.
var _PART_OF = { explore: "plan", spec: "plan", validate_spec: "plan", plan: "plan", validate_plan: "plan",
                 implement: "build", resolve: "build", review: "review", verify: "test" }
var _STEP_WORDS = { implement: "build", verify: "test", validate_spec: "check the spec",
                    validate_plan: "check the plan", resolve: "join the branches" }

// Steps that only keep the books: shown when they fail, never otherwise.
var _BOOKKEEPING = ["worktree", "mark_in_progress", "docs_commit", "mark_done"]

var _TRY_WORDS = { ok: "done", done: "done", started: "running", running: "running",
                   gate_failed: "did not pass its check", schema_invalid: "gave an answer unlit could not read",
                   harness_error: "stopped without a result", failed: "failed", escalated: "needs you",
                   stopped: "stopped", cancelled: "cancelled", canceled: "cancelled" }

var INTEGRATE = "integrate"
var INTEGRATE_TITLE = "Join all cards into one branch"

function _isObject(v) { return v !== null && typeof v === "object" && !Compat.isArray(v) }
function _list(v) { return Compat.isArray(v) ? v : [] }
function _text(v) { return typeof v === "string" ? v : "" }
function _own(map, key) { return Object.prototype.hasOwnProperty.call(map, key) ? map[key] : "" }
function _isNumber(v) { return typeof v === "number" && isFinite(v) }
function _ms(iso) { return typeof iso === "string" && iso !== "" ? Date.parse(iso) : NaN }

function partOf(phase) { return _own(_PART_OF, phase) || "build" }
function stepWord(phase) { return _own(_STEP_WORDS, phase) || _text(phase).replace(/_/g, " ") }
function tryWord(status) { return _own(_TRY_WORDS, status) || _text(status) }
function isBookkeeping(phase) { return _BOOKKEEPING.indexOf(phase) >= 0 }
function _isFailure(status) { return status === "escalated" || Runs.glyphStateOf(status) === "dead" }

// "WAW-C-2b lines are seen" -> "lines are seen": a leading card code goes, a
// word that only looks a little like one stays. A title that is only a code
// keeps it.
var _CODE_RE = /^(?:[A-Z][A-Z0-9]*(?:[-.](?:[A-Z]|[A-Z]?\d+[a-z]?))+|[A-Z]?\d+(?:\.\d+)+[a-z]?)\s*[:·–—-]?\s+(?=\S)/
function plainTitle(title) { return _text(title).replace(_CODE_RE, "") }

// "under 1 min", "47 min", "5 h 06 min"; "" for no time at all.
function timeText(ms) {
  if (!_isNumber(ms) || ms < 0) return ""
  var minutes = Math.round(ms / 60000)
  if (minutes < 1) return "under 1 min"
  if (minutes < 60) return minutes + " min"
  var rest = minutes % 60
  return Math.floor(minutes / 60) + " h " + (rest < 10 ? "0" : "") + rest + " min"
}

// How long a phase worked. unlit overwrites a phase's start when a run is
// resumed but keeps each attempt's own duration, so the attempts are added up
// and a pause is not counted; a phase without attempts is its start to its
// end. While it is going, the time since its start is added, unless the
// finished attempts already lie inside it.
function phaseMs(phase, nowMs) {
  if (!_isObject(phase)) return 0
  var tries = _list(phase.attempts), spent = 0, known = false
  for (var i = 0; i < tries.length; i++) {
    if (_isObject(tries[i]) && _isNumber(tries[i].duration) && tries[i].duration >= 0) {
      spent += tries[i].duration * 1000
      known = true
    }
  }
  var from = _ms(phase.started_at)
  if (phase.status === "started") {
    if (!(nowMs > 0) || isNaN(from)) return spent
    var since = Math.max(0, nowMs - from)
    return since >= spent ? since : since + spent
  }
  if (known) return spent
  var to = _ms(phase.ended_at)
  return isNaN(from) || isNaN(to) ? 0 : Math.max(0, to - from)
}

// running | escalated | parked | cancelled | done | waiting. A card that was
// at work in a run that no longer runs is parked.
function _stateOf(status, runState) {
  var s = Runs.glyphStateOf(status)
  if (s === "dead") return "escalated"
  if (s === "running") return runState === "running" ? "running" : "parked"
  return s === "" ? "waiting" : s
}

// One card (or the integrate step) as its row shows it.
function _card(id, subtasks, status, runState, nowMs) {
  var clock = runState === "running" ? nowMs : 0
  var card = { id: id, state: _stateOf(status, runState), parts: { plan: 0, build: 0, review: 0, test: 0 },
               ms: 0, tries: 1, triesAt: "", steps: [], current: null }
  var last = null, lastTry = null
  for (var s = 0; s < subtasks.length; s++) {
    var phases = _list(subtasks[s].phases)
    for (var i = 0; i < phases.length; i++) {
      var p = phases[i]
      if (!_isObject(p) || _text(p.name) === "") continue
      // unlit can name a step at work, or a failed one, before the card says so.
      if (p.status === "started" && card.state === "waiting") card.state = runState === "running" ? "running" : "parked"
      if (p.status === "failed" && (card.state === "waiting" || card.state === "parked") && runState === "escalated")
        card.state = "escalated"
      var book = isBookkeeping(p.name)
      var spent = phaseMs(p, clock)
      var tries = _list(p.attempts)
      if (!book) { card.parts[partOf(p.name)] += spent; card.ms += spent }
      if (tries.length > card.tries) { card.tries = tries.length; card.triesAt = p.name }
      var at = { card_id: subtasks[s].card_id, phase: p.name }
      var newest = null
      if (p.kind === "deterministic") {
        if (_text(p.status) !== "" && p.status !== "pending") {
          newest = { card_id: at.card_id, phase: at.phase, attempt: 0, step: true, status: p.status, ms: spent, of: 1 }
          if (!book || _isFailure(p.status)) card.steps.push(newest)
        }
      }
      for (var k = 0; k < tries.length; k++) {
        if (!_isObject(tries[k])) continue
        var n = _isNumber(tries[k].attempt) ? tries[k].attempt : _isNumber(tries[k].n) ? tries[k].n : 0
        newest = { card_id: at.card_id, phase: at.phase, attempt: n, step: false, status: _text(tries[k].status),
                   ms: _isNumber(tries[k].duration) ? tries[k].duration * 1000
                     : tries[k].status === "started" && clock > 0 ? Math.max(0, clock - _ms(p.started_at)) : 0,
                   of: tries.length }
        card.steps.push(newest)
      }
      if (newest !== null && !book && (newest.step || newest.attempt > 0)) last = newest
      if (newest !== null && newest.attempt > 0) lastTry = newest
      if (p.status === "started" && card.current === null)
        card.current = { card_id: at.card_id, phase: p.name, attempt: newest !== null ? newest.attempt : 0,
                         step: p.kind === "deterministic", follow: newest !== null && (newest.step || newest.attempt > 0),
                         ms: isNaN(_ms(p.started_at)) || !(clock > 0) ? -1 : Math.max(0, clock - _ms(p.started_at)),
                         waits: _text(p.detail).indexOf("waiting for a") === 0 }
    }
  }
  // The step the row opens on: a failed one, else the one at work, else the
  // newest attempt, else the last step.
  card.opens = lastTry !== null ? lastTry : last
  for (var q = 0; q < card.steps.length; q++) {
    var step = card.steps[q]
    if (card.state === "running" && step.status === "started") card.opens = step
    if (card.state === "escalated" && _isFailure(step.status) && (step.step || step.attempt > 0)) card.opens = step
  }
  return card
}

function _storyOf(run, id) {
  var stories = _isObject(run) && _isObject(run.tree) ? _list(run.tree.stories) : []
  for (var i = 0; i < stories.length; i++) if (_isObject(stories[i]) && stories[i].card_id === id) return stories[i]
  return null
}

function _integrateOf(run, state, nowMs) {
  var story = _storyOf(run, INTEGRATE)
  if (story === null) return null
  var steps = _list(story.steps).filter(_isObject)
  return _card(INTEGRATE, steps, _text(story.status), state, nowMs)
}

// { state, stories: [{ id, other, state, done, cards }], cards, integrate,
//   done, total, scaleMs }: every card of the run in its story's order, all
// bars on one scale (the longest row's time).
function model(run, nowMs) {
  var state = Runs.runState(run)
  var tree = Runs.runTree(run)
  var raw = _isObject(run) && _isObject(run.tree) ? _list(run.tree.subtasks) : []
  var out = { state: state, stories: [], cards: [], integrate: _integrateOf(run, state, nowMs),
              done: 0, total: 0, scaleMs: 0 }
  tree.stories.forEach(function(story) {
    var group = { id: story.card_id, other: story.other, state: _stateOf(story.status, state), done: 0, cards: [] }
    story.subtasks.forEach(function(node) {
      var own = raw.filter(function(t) { return _isObject(t) && t.card_id === node.card_id }).slice(0, 1)
      var card = _card(node.card_id, own, node.status, state, nowMs)
      group.cards.push(card)
      out.cards.push(card)
      if (card.state === "done") { group.done += 1; out.done += 1 }
      out.scaleMs = Math.max(out.scaleMs, card.ms)
    })
    out.stories.push(group)
  })
  if (out.integrate !== null) out.scaleMs = Math.max(out.scaleMs, out.integrate.ms)
  out.total = out.cards.length
  return out
}

// The average time of the done cards times the cards that are not done; -1
// before two cards are done, with none left, or when the run is not running.
function leftMs(m) {
  if (m.state !== "running" || m.done < 2 || m.done >= m.total) return -1
  var spent = 0
  m.cards.forEach(function(c) { if (c.state === "done") spent += c.ms })
  return spent / m.done * (m.total - m.done)
}

// Start to now for a running run; start to `endedAt` (the events' word) or
// the last step's end for any other. -1 when it cannot be said.
function elapsedMs(run, nowMs, endedAt) {
  var from = _isObject(run) ? _ms(run.started_at) : NaN
  if (isNaN(from)) return -1
  var to = NaN
  if (Runs.runState(run) === "running") to = nowMs > 0 ? nowMs : NaN
  else {
    to = _ms(endedAt)
    if (isNaN(to)) {
      var groups = _isObject(run.tree) ? _list(run.tree.subtasks) : []
      var integrate = _storyOf(run, INTEGRATE)
      if (integrate !== null) groups = groups.concat(_list(integrate.steps))
      groups.forEach(function(t) {
        _list(_isObject(t) ? t.phases : null).forEach(function(p) {
          var end = _isObject(p) ? _ms(p.ended_at) : NaN
          if (!isNaN(end) && (isNaN(to) || end > to)) to = end
        })
      })
    }
  }
  return isNaN(to) ? -1 : Math.max(0, to - from)
}

function doneText(m) { return m.done + " of " + m.total + (m.total === 1 ? " card done" : " cards done") }

function clockText(run, m, nowMs, endedAt) {
  var spent = timeText(elapsedMs(run, nowMs, endedAt))
  if (spent === "") return ""
  if (m.state === "done") return spent + " in all"
  if (m.state !== "running") return "stopped after " + spent
  var left = timeText(leftMs(m))
  return spent + " so far" + (left !== "" ? ", about " + left + " left" : "")
}

var _STATE_WORDS = { running: "running", parked: "paused", escalated: "needs you", dead: "stopped",
                     cancelled: "cancelled", done: "finished" }
function stateWord(state) { return _own(_STATE_WORDS, state) || "state unknown" }

// The reason a step failed, as one short sentence. unlit wraps it in the
// phase's and the check's names and, for the tests, in the whole command; the
// full text stays under Details.
function reasonText(detail, status) {
  var text = _text(detail).replace(/\s+/g, " ").trim()
  var at = text.indexOf("detail=")
  if (at >= 0) text = text.slice(at + 7).trim()
  var tests = /^verification failed: .* — exit -?\d+(?: — (.*))?$/.exec(text)
  if (tests) {
    var tail = _text(tests[1]).replace(/ in [\d.]+s.*$/, "").trim()
    return tail !== "" ? "The tests failed: " + tail + "." : "The tests failed."
  }
  if (text === "") {
    if (status === "harness_error") return "The step stopped without a result."
    if (status === "schema_invalid") return "The step gave an answer unlit could not read."
    if (status === "gate_failed") return "The step did not pass its check."
    return "unlit recorded no reason."
  }
  var end = text.search(/[.!?](?= [A-Z]|$)/)
  var first = end >= 0 ? text.slice(0, end + 1) : text
  if (first.length > 220) first = first.slice(0, 219).replace(/\s+\S*$/, "") + "…"
  return first
}

function _failureOf(run, card) {
  var subtasks = card.id === INTEGRATE ? _list((_storyOf(run, INTEGRATE) || {}).steps)
    : _list(run.tree.subtasks).filter(function(t) { return _isObject(t) && t.card_id === card.id })
  var found = { phase: "", reason: "" }
  subtasks.forEach(function(t) {
    _list(_isObject(t) ? t.phases : null).forEach(function(p) {
      if (found.phase !== "" || !_isObject(p) || !_isFailure(p.status)) return
      var tries = _list(p.attempts), last = tries.length > 0 ? tries[tries.length - 1] : null
      var detail = _text(p.detail) || (_isObject(last) ? _text(last.detail) : "")
      found = { phase: _text(p.name), reason: reasonText(detail, _isObject(last) ? _text(last.status) : "") }
    })
  })
  if (found.reason === "") found.reason = reasonText("", "")
  return found
}

// What the "Now" box says, one entry per thing: { cardId, title, right,
// sentence, urgent, step }. `titleOf(id)` gives a card's title. `step` is the
// step whose output belongs under it, or null. Cards that need the user come
// first, then the ones at work.
function now(run, m, titleOf) {
  var out = []
  function add(cardId, title, right, sentence, urgent, step) {
    out.push({ cardId: cardId, title: title, right: right, sentence: sentence, urgent: urgent === true, step: step || null })
  }
  var rows = m.cards.concat(m.integrate !== null ? [m.integrate] : [])
  if (m.state === "running" || m.state === "escalated") {
    rows.forEach(function(c) {
      if (c.state !== "escalated") return
      var f = _failureOf(run, c)
      add(c.id, titleOf(c.id), f.phase !== "" ? "stopped while " + _DOING[partOf(f.phase)] : "needs you", f.reason, true)
    })
  }
  if (m.state === "running") {
    rows.forEach(function(c) {
      if (c.state !== "running") return
      var at = c.current
      if (at === null) { add(c.id, titleOf(c.id), "between two steps", ""); return }
      var time = timeText(at.ms)
      add(c.id, titleOf(c.id),
          (at.waits ? "waiting for its turn to " + stepWord(at.phase)
                    : _DOING[partOf(at.phase)] + (at.attempt > 1 ? ", try " + at.attempt : ""))
            + (time !== "" ? ", " + time : ""), "", false, at.follow && !at.waits ? at : null)
    })
    if (out.length === 0) add("", "Between two cards", "", "No card is being worked on. The next one starts when there is room for it.")
  } else if (m.state === "escalated") {
    if (out.length === 0) add("", "The run stopped and needs you", "", m.total > 0 && m.done === m.total
      ? "Every card is done. It stopped after them, and unlit names no step for it."
      : "unlit names no card for it.", true)
  } else if (m.state === "dead") {
    var at = null
    m.cards.forEach(function(c) { if (at === null && c.current !== null) at = c })
    add(at !== null ? at.id : "", at !== null ? titleOf(at.id) : "The run stopped",
        at !== null ? "stopped while " + _DOING[partOf(at.current.phase)] : "", "The program that drove this run ended without finishing it.", true)
  } else if (m.state === "parked") {
    add("", "Paused", "", "It stopped between two steps. Resume it to go on where it was.")
  } else if (m.state === "cancelled") {
    add("", "Cancelled", "", "It cannot be resumed, only started again. The cards keep their status.")
  } else if (m.state === "done") {
    add("", "Finished", "", "")
  } else add("", "The run's state is unknown", "", "")
  return out
}

// The cards and steps that needed more than one try: "title (build, 2 tries)".
function retries(m, titleOf) {
  var out = []
  m.cards.concat(m.integrate !== null ? [m.integrate] : []).forEach(function(c) {
    if (c.tries > 1) out.push(titleOf(c.id) + " (" + stepWord(c.triesAt) + ", " + c.tries + " tries)")
  })
  return out
}

// The branch a finished run leaves to merge: the one all cards were joined
// into, else the last story's, else the last card's; "" when none is named.
function branchToMerge(run) {
  if (!_isObject(run) || !_isObject(run.tree)) return ""
  var joined = _storyOf(run, INTEGRATE)
  if (joined !== null && _text(joined.tip_branch) !== "") return joined.tip_branch
  var found = ""
  _list(run.tree.subtasks).concat(_list(run.tree.stories)).forEach(function(t) {
    if (_isObject(t)) found = _text(t.tip_branch) || _text(t.branch) || found
  })
  return found
}

// The steps at work whose output the "Now" box reads, at most `limit`.
function liveSteps(run, limit) {
  return now(run, model(run, 0), function() { return "" }).filter(function(e) { return e.step !== null })
    .slice(0, limit).map(function(e) {
      return e.step.step ? { card_id: e.step.card_id, phase: e.step.phase, attempt: 0, step: true }
                         : { card_id: e.step.card_id, phase: e.step.phase, attempt: e.step.attempt }
    })
}

// The last `count` lines worth reading, the results of tests before anything
// else: no blank lines, no rule around a
// test summary, no command that went well, and a run of test dots as its
// percentage, kept only while nothing follows it.
var _RESULT_RE = /\b\d+ (?:passed|failed|errors?)\b|^All checks passed/
var _DOTS_RE = /^[.FEsxXR]+\s*\[\s*(\d+)%\]$/
function usefulLines(text, count) {
  var out = [], percent = ""
  _text(text).split("\n").forEach(function(line) {
    var t = line.replace(/^=+ | =+$/g, "").trim()
    var dots = _DOTS_RE.exec(t)
    if (dots) { percent = dots[1]; return }
    if (t === "" || /^[.FEsxXR]{5,}$/.test(t) || /^==> .*\(exit 0\)$/.test(t) || /^-- Docs: /.test(t) || t === "bringing up nodes...") return
    percent = ""
    out.push(t)
  })
  if (percent !== "") out.push(percent + " % of these tests")
  var results = out.filter(function(t) { return _RESULT_RE.test(t) || / % of these tests$/.test(t) })
  return (results.length > 0 ? results : out).slice(-count)
}

// The short name of a run in the trail above the page, which has the whole
// title in its head: a title's code ("WAW: The window" -> "WAW"), else the title.
function crumb(title) {
  var code = /^([A-Z][A-Za-z0-9.-]{0,11}):\s/.exec(_text(title))
  return code ? code[1] : _text(title)
}

// The rows the keyboard walks, in the order they are drawn: every card, the
// steps of the open one under it, and the integrate step last. Same shape as
// every other list of the navigator: `section` and `id` name a row.
function rows(run, openCardId) {
  var m = model(run, 0), out = []
  m.cards.concat(m.integrate !== null ? [m.integrate] : []).forEach(function(c) {
    out.push({ section: "card", id: c.id })
    if (c.id !== openCardId) return
    c.steps.forEach(function(s) {
      out.push({ section: "step", id: stepKey(s), card_id: s.card_id, phase: s.phase, attempt: s.attempt, step: s.step })
    })
  })
  return out
}
function stepKey(s) { return s.card_id + "/" + s.phase + "/" + (s.step ? "step" : s.attempt) }

// The row a selection's card belongs to: itself, or the integrate step for the
// orchestrator's own work, whose card id is a story's.
function rowOf(run, cardId) {
  var joined = _storyOf(run, INTEGRATE)
  var own = _isObject(run) && _isObject(run.tree) ? _list(run.tree.subtasks) : []
  if (own.some(function(t) { return _isObject(t) && t.card_id === cardId })) return cardId
  return joined !== null && _list(joined.steps).some(function(t) { return _isObject(t) && t.card_id === cardId })
    ? INTEGRATE : cardId
}

// The step a card's row opens on, or null when nothing of it has started.
function opensOn(run, cardId) {
  var m = model(run, 0), found = null
  m.cards.concat(m.integrate !== null ? [m.integrate] : []).forEach(function(c) { if (c.id === cardId) found = c.opens })
  return found
}
