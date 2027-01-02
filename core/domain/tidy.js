.pragma library
.import "compat.js" as Compat
.import "results.js" as Results
.import "taxonomy.js" as Taxonomy

// ---- Tidy up: an AI's proposals for a project's memory notes (tidy-run.py, tidy-op.py)

var KINDS = Taxonomy.makeTaxonomy([
  { id: "merge", label: "Merge", color: "#8196ee" },
  { id: "correct", label: "Correct", color: "#6fb7c9" },
  { id: "remove", label: "Remove", color: "#d98cb3" },
  { id: "shorten", label: "Shorten", color: "#b39ddb" },
  // The theme's warn: what waits for the owner.
  { id: "ask", label: "Your answer" }
])
var kindLabel = KINDS.label
var kindColor = KINDS.color

// One line of tidy-run.py: { tokens } while it reads, else the last word
// { ended: true, ok, proposals, error }. null for a line that is neither.
function parseRunLine(line) {
  var d = Results.parseEnvelope(line)
  if (d === null) return null
  if (typeof d.tokens === "number") return { ended: false, tokens: d.tokens }
  if (typeof d.ok !== "boolean") return null
  return { ended: true, ok: d.ok, proposals: d.ok ? Number(d.proposals) || 0 : 0,
           error: d.ok ? "" : String(d.error || "The reading failed.") }
}

// tidy-run.py --describe; `last` is the last run's numbers, or null before the first.
function parseDescribe(stdout, exitCode) {
  var result = Results.parseJsonLine(stdout, exitCode, "Could not look at the notes.")
  var d = result.data || {}
  var last = d.last
  var real = last !== null && typeof last === "object" && last.seconds > 0 && last.tokens > 0
  return { label: String(d.label || ""), available: result.ok && d.available === true,
           notes: Number(d.notes) || 0, bytes: Number(d.bytes) || 0, last: real ? last : null,
           error: result.error }
}

// Why it cannot start; "" when it can.
function startRefusal(info) {
  if (!info) return ""
  if (info.error !== "") return info.error
  if (info.label === "") return "No AI that can only read is set up."
  if (!info.available) return info.label + " is not installed."
  if (info.notes === 0) return "There are no notes to tidy."
  return ""
}

// Any tidy-op.py answer: { ok, list, error }. The questions come first: they wait
// for the owner, and no "accept all" ever takes them.
function parseList(stdout, exitCode) {
  var result = Results.parseJsonLine(stdout, exitCode, "The list could not be read.")
  var list = result.ok && result.data.list !== null && typeof result.data.list === "object" ? result.data.list : null
  if (list !== null) {
    var all = Compat.isArray(list.proposals) ? list.proposals : []
    list.proposals = all.filter(function(p) { return p.kind === "ask" })
      .concat(all.filter(function(p) { return p.kind !== "ask" }))
  }
  return { ok: result.ok, list: list, error: result.error }
}

// ---- numbers as words

function grouped(n) {
  return String(Math.round(Number(n) || 0)).replace(/\B(?=(\d{3})+$)/g, ",")
}
function sizeText(bytes) {
  var kb = (Number(bytes) || 0) / 1024
  return (kb >= 10 ? Math.round(kb) : Math.round(kb * 10) / 10) + " KB"
}
function plural(n, one) { return n + " " + one + (n === 1 ? "" : "s") }
function timeText(seconds) {
  var s = Math.round(Number(seconds) || 0)
  return s < 90 ? s + " s" : Math.round(s / 60) + " min"
}

// What a run costs: the last one's own numbers, never a guess.
function costText(last, field) {
  if (!last) return "not measured yet"
  return field === "time" ? timeText(last.seconds) + " the last time" : grouped(last.tokens) + " the last time"
}
function costNote(info) {
  var size = plural(info.notes, "note") + ", " + sizeText(info.bytes)
  if (!info.last) return "It reads " + size + ". What that costs is known after the first time. You can stop it at any moment."
  return "It reads " + size + ". The last time it was " + plural(info.last.notes, "note") + ", "
    + sizeText(info.last.bytes) + ". You can stop it at any moment."
}

// ---- the list

function kindCounts(proposals) { return KINDS.counts(proposals, "kind") }
function ofKind(proposals, kind) { return KINDS.filter(proposals, "kind", kind) }

// open | accept | answer | skip | outOfDate. Out of date wins: it cannot be written.
function stateOf(proposal, decisions) {
  if (proposal.outOfDate) return "outOfDate"
  var d = (decisions || {})[proposal.id]
  return d ? d["do"] : "open"
}
function tally(proposals, decisions) {
  var t = { yes: 0, open: 0, ask: 0, skip: 0, outOfDate: 0 }
  ;(proposals || []).forEach(function(p) {
    var s = stateOf(p, decisions)
    if (s === "accept" || s === "answer") t.yes++
    else if (s === "open") t[p.kind === "ask" ? "ask" : "open"]++
    else t[s]++
  })
  return t
}
function tallyText(t) {
  var parts = []
  if (t.open > 0) parts.push(t.open + " to look at")
  if (t.ask > 0) parts.push(t.ask + (t.ask === 1 ? " waits" : " wait") + " for your answer")
  if (t.skip > 0) parts.push(t.skip + " skipped")
  if (t.outOfDate > 0) parts.push(t.outOfDate + " out of date")
  return parts.join(" · ")
}

// A yes for everything nobody decided; a question and an out-of-date proposal never.
function acceptAll(proposals, decisions) {
  var out = {}
  ;(proposals || []).forEach(function(p) {
    if (p.kind !== "ask" && stateOf(p, decisions) === "open") out[p.id] = { "do": "accept" }
  })
  return out
}

function ifAllText(all) {
  if (!all) return ""
  return "If you accept everything but the questions: " + plural(all.notes, "note") + " become " + all.notesAfter
    + ", and " + sizeText(all.bytes) + " become " + sizeText(all.bytesAfter) + ". Nothing is written yet."
}

// "3 notes → 1 · 5.2 KB → 1.1 KB", for a proposal that changes a whole note.
function factsText(p) {
  var parts = []
  if (p.kind === "merge") parts.push(plural(p.files.length, "note") + " → 1")
  else if (p.files.length === 1) parts.push(p.files[0])
  if (p.bytes && p.kind !== "remove") parts.push(sizeText(p.bytes[0]) + " → " + sizeText(p.bytes[1]))
  return parts.join(" · ")
}
function linksText(p) {
  if (!p.links) return ""
  var target = p.after && p.after.length > 0 ? p.after[0].file : ""
  return plural(p.links, "note") + (p.links === 1 ? " points" : " point") + " to what goes. "
    + (target !== "" ? "The link will lead to " + target + "." : "The link becomes plain words.")
}

// ---- a question

var MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September",
              "October", "November", "December"]
// The sentence that goes into the note, so a later tidy-up neither asks again nor drops it.
function decisionLine(question, answer, date) {
  var end = /[.?!]$/.test(question) ? " " : ": "
  return "Decided by the owner on " + date.getDate() + " " + MONTHS[date.getMonth()] + " " + date.getFullYear()
    + ": " + question + end + answer + (/[.?!]$/.test(answer) ? "" : ".")
}
// The notes after option `at` (-1: the owner's own words), with that sentence.
function answerPreview(p, at, line) {
  var after = at >= 0 && p.options[at] ? p.options[at].after : []
  if (line === "") return after
  var last = after.length > 0 ? after[after.length - 1] : null
  if (last === null || last.file !== p.files[0]) return after.concat([{ file: p.files[0], text: line, marks: [] }])
  return after.slice(0, -1).concat([{ file: last.file, text: last.text + "\n\n" + line, marks: last.marks }])
}

// ---- text

// `text` as Text.StyledText, with each of `marks` in `color`. Everything in a note
// is escaped: it is a note's words, never markup.
function marked(text, marks, color) {
  var spans = [], at
  ;(marks || []).forEach(function(m) {
    at = m === "" ? -1 : text.indexOf(m)
    if (at >= 0) spans.push([at, at + m.length])
  })
  spans.sort(function(a, b) { return a[0] - b[0] })
  var out = "", pos = 0
  spans.forEach(function(s) {
    if (s[0] < pos) return
    out += escaped(text.slice(pos, s[0])) + "<font color=\"" + color + "\">" + escaped(text.slice(s[0], s[1])) + "</font>"
    pos = s[1]
  })
  return out + escaped(text.slice(pos))
}
function escaped(s) {
  return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
    .replace(/\n( +)/g, function(_, spaces) { return "\n" + spaces.replace(/ /g, "&nbsp;") })
    .replace(/\n/g, "<br>")
}

// ---- the end

function endTitle(report) {
  var c = report.check || {}
  var bad = ["missing", "stray", "different"].some(function(k) { return (c[k] || []).length > 0 })
  return bad ? "Written, but look at the checks" : "Your notes are tidy"
}
// [{ ok, text }] of what was looked at after the writing.
function checks(report) {
  var c = report.check || {}
  function row(bad, good, wrong) {
    return bad && bad.length > 0 ? { ok: false, text: wrong + bad.join(", ") } : { ok: true, text: good }
  }
  return [
    row((c.missing || []).concat(c.stray || []), "Every note is in the index, and every line of the index has its note",
        "The index and the notes do not agree: "),
    row(c.dead, "No link points to a note that is not there", "These links lead to no note. They were like that before: "),
    row(c.different, "Each note was read back and holds the text you accepted", "These notes are not as you accepted them: ")
  ]
}
function whyText(left) {
  return left.why === "skip" ? "You skipped it."
    : left.why !== "outOfDate" ? "You have not decided yet. The note is as it was."
    : "Out of date: the note changed after the AI read it. It is as you left it."
      + (left.line ? " What you answered: " + left.line : "")
}
