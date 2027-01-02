.pragma library
.import "board.js" as Board
.import "compat.js" as Compat
.import "states.js" as States

// Run domain model: one `unlit` orchestrator run, normalised from the CLI's
// output.
//
// Input of normalizeRun:
//   raw = {
//     row:    one `unlit runs` entry without its `status`:
//             { id, workflow, repo_dir, base_branch, branch_prefix, status, started_at,
//               milestone_id, card_id, story_id, lease, progress, project: { id, repo_dir } }
//     status: `unlit status` data, may be absent:
//             { as_of_seq, store_id,
//               run: { id, workflow, repo_dir, base_branch, branch_prefix, status, started_at,
//                      milestone_id, card_id, story_id },
//               stories: [{ card_id, title, level, status, tip_branch,
//                           subtasks: [{ card_id, branch, base_branch, status, worktree_path,
//                                        phases: [{ name, kind, status, started_at, ended_at, detail,
//                                                   attempts: [{ n, status, ... }] }] }] }],
//               rows: [{ story, subtask, phase, attempt, state }],
//               control: { lease: { pid, host, heartbeat_at, accepting, live, ... },
//                          requests: [{ command, requested_at, handled_at }], claims },
//               integrity }
//   }
// Output scalars: id, repo_dir, started_at, base_branch, branch_prefix and
// workflow are the row's, else the unlit status run's; status and milestone_id are
// the unlit status run's, else the row's; card_id and story_id are the row's, else
// the unlit status run's. `lease` keeps pid, host, heartbeat_at,
// accepting and live. `requests` are unlit's control requests in the order made;
// handled_at "" means the run has not acted on it yet.
// `project` is the row's { id, repo_dir }: id a finite number else null,
// repo_dir text. It is null when the row has no project object; unlit status
// never supplies it, and the run's repo_dir is independent of it.
// tree.stories: every object story in unlit's order, the synthetic `integrate` and
// `bases` included; its `subtasks` is the card_id strings of its subtasks.
// The `integrate` story also keeps its subtasks whole, as `steps`: what the
// orchestrator itself ran to join the stories, each under a story's card id.
// tree.subtasks: the subtasks of every other story, flattened in unlit's order,
// each with `story_id`, its story's card_id.
// rows: { story_id, card_id, phase, attempt, status } from unlit's story, subtask,
// phase, attempt and state, in unlit's order. A row under `integrate` or `bases`
// whose subtask is a real card id (an Integrate resolver) is dropped.
//
// as_of_seq and store_id are not kept: the store reads them. Keys not named
// here are ignored. Only `row` and `status` are read; it takes no events.
// The status always comes from `unlit`, never from an unlit card. The output holds
// copies, never unlit's objects. Never throws: anything missing or malformed
// becomes its default, and a missing lease means the run is not live.
function normalizeRun(raw) {
  function isObject(v) { return v !== null && typeof v === "object" && !Compat.isArray(v) }
  function objectOr(v) { return isObject(v) ? v : {} }
  function arrayOr(v) { return Compat.isArray(v) ? v : [] }
  function text(v) { return v === undefined || v === null ? "" : String(v) }
  function firstText(a, b) { var s = text(a); return s !== "" ? s : text(b) }
  function asGiven(v) { return v === undefined || v === null ? "" : v }
  function stringOr(v) { return typeof v === "string" ? v : "" }
  function isSyntheticStory(id) { return id === "integrate" || id === "bases" }

  var r = objectOr(raw)
  var row = objectOr(r.row)
  var st = objectOr(r.status)
  var run = objectOr(st.run)
  var control = objectOr(st.control)

  var lease = null
  if (isObject(control.lease)) {
    var l = control.lease
    lease = {
      pid: asGiven(l.pid),
      host: asGiven(l.host),
      heartbeat_at: asGiven(l.heartbeat_at),
      accepting: l.accepting === true,
      live: l.live === true
    }
  }

  var project = null
  if (isObject(row.project)) {
    var p = row.project
    project = {
      id: typeof p.id === "number" && isFinite(p.id) ? p.id : null,
      repo_dir: text(p.repo_dir)
    }
  }

  var requests = []
  var rawRequests = arrayOr(control.requests)
  for (var i = 0; i < rawRequests.length; i++) {
    var q = rawRequests[i]
    if (!isObject(q)) continue
    requests.push({ command: text(q.command), requested_at: text(q.requested_at), handled_at: text(q.handled_at) })
  }

  var stories = [], subtasks = []
  var amStories = arrayOr(st.stories)
  for (var s = 0; s < amStories.length; s++) {
    var story = amStories[s]
    if (!isObject(story)) continue
    var real = !isSyntheticStory(story.card_id)
    var ids = []
    var amSubtasks = arrayOr(story.subtasks)
    for (var t = 0; t < amSubtasks.length; t++) {
      var subtask = amSubtasks[t]
      if (!isObject(subtask)) continue
      if (typeof subtask.card_id === "string") ids.push(subtask.card_id)
      if (!real) continue
      var copied = _copyOf(subtask)
      copied.story_id = stringOr(story.card_id)
      subtasks.push(copied)
    }
    var storyCopy = _copyOf(story)
    storyCopy.subtasks = ids
    if (story.card_id === "integrate") storyCopy.steps = amSubtasks.filter(isObject).map(_copyOf)
    stories.push(storyCopy)
  }

  var rows = []
  var amRows = arrayOr(st.rows)
  for (var w = 0; w < amRows.length; w++) {
    var amRow = amRows[w]
    if (!isObject(amRow)) continue
    if (isSyntheticStory(amRow.story) && _isCardId(amRow.subtask)) continue
    rows.push({
      story_id: stringOr(amRow.story),
      card_id: stringOr(amRow.subtask),
      phase: stringOr(amRow.phase),
      attempt: typeof amRow.attempt === "number" && isFinite(amRow.attempt) ? amRow.attempt : null,
      status: stringOr(amRow.state)
    })
  }

  return {
    id: firstText(row.id, run.id),
    repo_dir: firstText(row.repo_dir, run.repo_dir),
    milestone_id: firstText(run.milestone_id, row.milestone_id),
    status: firstText(run.status, row.status),
    started_at: firstText(row.started_at, run.started_at),
    base_branch: firstText(row.base_branch, run.base_branch),
    branch_prefix: firstText(row.branch_prefix, run.branch_prefix),
    workflow: firstText(row.workflow, run.workflow),
    card_id: firstText(row.card_id, run.card_id),
    story_id: firstText(row.story_id, run.story_id),
    lease: lease,
    project: project,
    requests: requests,
    rows: rows,
    tree: { stories: stories, subtasks: subtasks }
  }
}

// The one state shown for a normalised run. The lease matters only while the
// run says `started`: a started run whose lease is missing or not live is
// dead. Both `cancelled` and `canceled` are `cancelled`, whatever the lease.
// Anything else -- an unknown or empty status, or no run at all -- is
// `unknown`, which is neither running nor finished. `stale` is a card state,
// never a run state.
function runState(run) {
  if (run === null || typeof run !== "object") return "unknown"
  var status = run.status
  if (status === "started") {
    var lease = run.lease
    return lease !== null && typeof lease === "object" && lease.live === true ? "running" : "dead"
  }
  if (status === "stopped") return "parked"
  if (status === "cancelled" || status === "canceled") return "cancelled"
  if (status === "escalated" || status === "done") return status
  return "unknown"
}

// ---- Card mapping, rollups, attention, error text (1.2) ----------------------------------
//
// Inputs are normalised runs (normalizeRun output), taken newest first. None of
// these functions reads unlit status, and none throws: garbage becomes the
// default. Card ids are compared with === on strings by linear scan, so ids such
// as `__proto__` or `constructor` behave like any other id.

function _isObject(v) { return v !== null && typeof v === "object" && !Compat.isArray(v) }
function _arrayOr(v) { return Compat.isArray(v) ? v : [] }
function _stringOr(v) { return typeof v === "string" ? v : "" }
function _isFiniteNumber(v) { return typeof v === "number" && isFinite(v) }
function _treeOf(run) { return _isObject(run) && _isObject(run.tree) ? run.tree : {} }
function _lastOf(list) { var a = _arrayOr(list); return a.length > 0 ? a[a.length - 1] : null }

// A JSON-like deep copy of arrays and objects. An own `__proto__` key is
// dropped, so every copied object's prototype is Object.prototype.
function _copyOf(v) {
  if (Compat.isArray(v)) {
    var list = []
    for (var a = 0; a < v.length; a++) list.push(_copyOf(v[a]))
    return list
  }
  if (!_isObject(v)) return v
  var out = {}
  var keys = Object.keys(v)
  for (var k = 0; k < keys.length; k++) {
    if (keys[k] !== "__proto__") out[keys[k]] = _copyOf(v[keys[k]])
  }
  return out
}

// `integrate`, `bases` and `base-*` are orchestrator bookkeeping ids, never cards.
function _isSynthetic(id) {
  return id === "integrate" || id === "bases" || (typeof id === "string" && id.indexOf("base-") === 0)
}

function _isCardId(id) { return typeof id === "string" && id !== "" && !_isSynthetic(id) }

function _findByCardId(list, cardId) {
  var items = _arrayOr(list)
  for (var i = 0; i < items.length; i++) {
    if (_isObject(items[i]) && items[i].card_id === cardId) return items[i]
  }
  return null
}

// A run touches a card through its milestone, a story or a subtask -- never through rows alone.
function _touches(run, cardId) {
  if (!_isObject(run)) return false
  if (run.milestone_id === cardId) return true
  var tree = _treeOf(run)
  return _findByCardId(tree.stories, cardId) !== null || _findByCardId(tree.subtasks, cardId) !== null
}

// Non-terminal = status `started` (live or dead). Everything else is finished or unknown.
function _isNonTerminal(run) {
  var s = runState(run)
  return s === "running" || s === "dead"
}

// Is run a (at index ai) newer than run b (at index bi)? A later started_at wins when both
// carry a distinct non-empty string; otherwise the earlier index (input is newest first).
function _isNewer(a, ai, b, bi) {
  var as = _stringOr(a.started_at), bs = _stringOr(b.started_at)
  if (as !== "" && bs !== "" && as !== bs) return as > bs
  return ai < bi
}

// The run that speaks for a card: newest non-terminal run touching it, else the newest run
// touching it (dimmed). null when nothing touches it or the id is not a real card id.
function _winningRun(runs, cardId) {
  if (!_isCardId(cardId)) return null
  var list = _arrayOr(runs)
  var best = null, bestIndex = -1, bestLive = false
  for (var i = 0; i < list.length; i++) {
    var run = list[i]
    if (!_touches(run, cardId)) continue
    var live = _isNonTerminal(run)
    if (best === null || (live && !bestLive) || (live === bestLive && _isNewer(run, i, best, bestIndex))) {
      best = run
      bestIndex = i
      bestLive = live
    }
  }
  return best === null ? null : { run: best, dimmed: !bestLive }
}

// The unlit run state of one card, separate from its unlit status.
// state: running | dead | parked | escalated | none. phase/attempt only for a subtask card.
function cardRunState(runs, cardId) {
  var result = { state: "none", runId: "", dimmed: false, phase: "", attempt: 0 }
  var win = _winningRun(runs, cardId)
  if (win === null) return result
  var s = runState(win.run)
  result.state = s === "running" || s === "dead" || s === "parked" || s === "escalated" ? s : "none"
  result.runId = _stringOr(win.run.id)
  result.dimmed = win.dimmed
  var subtask = _findByCardId(_treeOf(win.run).subtasks, cardId)
  var phase = subtask === null ? null : _lastOf(subtask.phases)
  if (_isObject(phase)) {
    result.phase = _stringOr(phase.name)
    var attempts = _arrayOr(phase.attempts)
    result.attempt = attempts.length
    var last = _lastOf(attempts)
    if (_isObject(last)) {
      if (_isFiniteNumber(last.attempt)) result.attempt = last.attempt
      else if (_isFiniteNumber(last.n)) result.attempt = last.n
    }
  }
  return result
}

// What unlit does with one card now, for a colour: "running" | "paused" |
// "escalated" | "dead", or "" when its board status says it all. The winning
// run decides (_winningRun), and it alone can say "paused": a run is `stopped`
// only after `unlit pause`, while a story or a card also reads `stopped` in a
// cancelled run and in a lane an escalated run held back. A milestone has its
// run's state. A story or card has one only when it is itself at work, held or
// in trouble, so the cards still to come keep their own colour.
function nodeRunState(runs, cardId) {
  var win = _winningRun(runs, cardId)
  if (win === null) return ""
  var s = runState(win.run)
  if (s !== "running" && s !== "parked" && s !== "escalated" && s !== "dead") return ""
  var named = s === "parked" ? "paused" : s
  if (win.run.milestone_id === cardId) return named
  var tree = _treeOf(win.run)
  var own = _findByCardId(tree.subtasks, cardId)
  var story = own === null ? _findByCardId(tree.stories, cardId) : null
  var buckets = [_bucketOf((own !== null ? own : story).status)]
  if (story !== null) {
    _arrayOr(tree.subtasks).forEach(function(t) {
      if (_isObject(t) && _storyHas(story, t, cardId)) buckets.push(_bucketOf(t.status))
    })
  }
  function some(bucket) { return buckets.indexOf(bucket) >= 0 }
  if ((s === "running" || s === "escalated") && some("escalated")) return "escalated"
  if (s === "escalated") return ""
  if (s === "parked") return some("running") || some("parked") ? "paused" : ""
  return some("running") ? named : ""
}

// What a card shows beside its title, given its nodeRunState `state`, its
// cardRunState `mark` and its rollup: a mark {state, phase, dimmed} only for what
// needs the user, also while the rest of its run goes on -- everything else is
// the card's colour and a word. A card unlit runs by itself (`alone`) keeps its
// sign with the phase it is in. null for no mark.
function cardMark(state, mark, rollup, alone) {
  if (alone === true && _isObject(mark)) return { state: mark.state, phase: mark.phase, dimmed: state === "" && mark.dimmed === true }
  if (state === "escalated" || state === "dead") return { state: state, phase: "", dimmed: false }
  return state === "running" && _isObject(rollup) && rollup.escalated > 0 ? { state: "escalated", phase: "", dimmed: false } : null
}

// Every run that touches a card (through its milestone, a story or a subtask --
// never through rows alone), as the same objects in input order: unlit's order,
// newest first. [] for anything that is not a real card id, or for garbage runs.
function runsTouching(runs, cardId) {
  if (!_isCardId(cardId)) return []
  var list = _arrayOr(runs)
  var out = []
  for (var i = 0; i < list.length; i++) {
    if (_touches(list[i], cardId)) out.push(list[i])
  }
  return out
}

// Which subtask status lands in which rollup bucket; anything else is pending.
function _bucketOf(status) {
  if (status === "running" || status === "started") return "running"
  if (status === "parked" || status === "stopped") return "parked"
  if (status === "escalated" || status === "failed") return "escalated"
  if (status === "done") return "done"
  return "pending"
}

// Does the story own this subtask? Via the subtask's story_id, or the story's own list
// (entries are id strings or {card_id}).
function _storyHas(story, subtask, storyId) {
  if (subtask.story_id === storyId) return true
  var entries = _arrayOr(story.subtasks)
  for (var i = 0; i < entries.length; i++) {
    var e = entries[i]
    if (e === subtask.card_id || (_isObject(e) && e.card_id === subtask.card_id)) return true
  }
  return false
}

// Run-progress counts for an unlit card: the winning run's real subtasks, one each, by the
// subtask's own status. Never rows, never unlit status (Board.subtreeCounts is separate).
function rollup(runs, card) {
  var counts = { running: 0, parked: 0, escalated: 0, done: 0, pending: 0, total: 0 }
  if (!_isObject(card)) return counts
  var cardId = card.id
  var win = _winningRun(runs, cardId)
  if (win === null) return counts
  var run = win.run
  var tree = _treeOf(run)
  var isMilestone = run.milestone_id === cardId
  var story = isMilestone ? null : _findByCardId(tree.stories, cardId)
  var subtasks = _arrayOr(tree.subtasks)
  for (var i = 0; i < subtasks.length; i++) {
    var subtask = subtasks[i]
    if (!_isObject(subtask) || !_isCardId(subtask.card_id)) continue
    if (!isMilestone) {
      var belongs = story !== null ? _storyHas(story, subtask, cardId) : subtask.card_id === cardId
      if (!belongs) continue
    }
    counts[_bucketOf(subtask.status)] += 1
    counts.total += 1
  }
  return counts
}

// Runs that need a human: escalated, or started with a dead lease. Same objects, input order.
function attention(runs) {
  var list = _arrayOr(runs)
  var out = []
  for (var i = 0; i < list.length; i++) {
    var s = runState(list[i])
    if (s === "escalated" || s === "dead") out.push(list[i])
  }
  return out
}

// `path` with every trailing "/" removed; a path of only slashes is "/". A
// non-string is "".
function _trimSlashes(path) {
  if (typeof path !== "string") return ""
  var end = path.length
  while (end > 0 && path.charAt(end - 1) === "/") end--
  if (end === 0) return path === "" ? "" : "/"
  return path.substring(0, end)
}

// A project's name: `name` trimmed when that is a non-empty string, else
// root's last "/"-separated segment ("/" for "/", "" for ""). `root` is a
// _trimSlashes result.
function _projectName(root, name) {
  var n = typeof name === "string" ? name.trim() : ""
  if (n !== "") return n
  return root === "/" ? "/" : root.substring(root.lastIndexOf("/") + 1)
}

// A copy of `run` whose `project` is { root, name }, the registered project it
// belongs to; whatever `project` it held before is dropped. root: `root` with
// every trailing "/" removed ("/" for a root of only slashes), else "" when not
// a string; nothing else is normalised. name: `name` trimmed when that is
// non-empty, else root's last "/"-separated segment ("/" for "/", "" for "").
// The copy is deep and JSON-like (an own `__proto__` key is dropped). A `run`
// that is not a plain object is returned as is. Never mutates, never throws.
function withProject(run, root, name) {
  if (!_isObject(run)) return run
  var out = _copyOf(run)
  var r = _trimSlashes(root)
  out.project = { root: r, name: _projectName(r, name) }
  return out
}

// The runs of the project at `root`: the entries whose `project.root` is a
// string equal to `root`, both compared with trailing "/" removed and otherwise
// exactly. A `root` of null, undefined or "" keeps every entry. Any other
// non-string `root`, or a `runs` that is not an array, gives []. Returns a new
// array of the same objects, input order. Never mutates, never throws.
function filterByProject(runs, root) {
  var list = _arrayOr(runs)
  if (root === null || root === undefined || root === "") return list.slice()
  if (typeof root !== "string") return []
  var want = _trimSlashes(root)
  var out = []
  for (var i = 0; i < list.length; i++) {
    var run = list[i]
    if (_isObject(run) && _isObject(run.project) && typeof run.project.root === "string" &&
        _trimSlashes(run.project.root) === want) out.push(run)
  }
  return out
}

// Order of two project groups: a group with attention > 0 first, then one with
// live > 0, then the rest; then project.name lower-cased, then project.root,
// both by plain string comparison. Roots are distinct, so no two groups tie.
function _compareGroups(a, b) {
  function rank(g) { return g.counts.attention > 0 ? 0 : (g.counts.live > 0 ? 1 : 2) }
  var ra = rank(a), rb = rank(b)
  if (ra !== rb) return ra - rb
  var na = a.project.name.toLowerCase(), nb = b.project.name.toLowerCase()
  if (na !== nb) return na < nb ? -1 : 1
  if (a.project.root !== b.project.root) return a.project.root < b.project.root ? -1 : 1
  return 0
}

// The runs grouped by registered project, in display order. Entries that are
// not plain objects are dropped. Each group is
//   { project: { root, name }, runs, counts: { live, parked, attention } }
// root: the entry's `project.root` with every trailing "/" removed ("/" for a
// root of only slashes), else "" when `project` is not a plain object or its
// root is not a string; otherwise compared exactly. name: the `project.name` of
// the group's first entry when a string, else ""; always "" for root "". runs:
// the same objects, input order.
// counts, by runState: live = running; parked = parked; attention = escalated
// or dead (the runs `attention` returns). A group exists only for a root some
// entry has. Order: groups with attention > 0, then live > 0, then the rest;
// ties by name lower-cased, then root, by plain string comparison. The root ""
// group is last, whatever its counts. A `runs` that is not an array gives [].
// Never mutates, never throws.
function groupByProject(runs) {
  var list = _arrayOr(runs)
  var groups = []
  var loose = null
  for (var i = 0; i < list.length; i++) {
    var run = list[i]
    if (!_isObject(run)) continue
    var project = _isObject(run.project) ? run.project : {}
    var root = typeof project.root === "string" ? _trimSlashes(project.root) : ""
    var group = root === "" ? loose : null
    for (var g = 0; root !== "" && group === null && g < groups.length; g++) {
      if (groups[g].project.root === root) group = groups[g]
    }
    if (group === null) {
      group = { project: { root: root, name: root === "" ? "" : _stringOr(project.name) },
                runs: [], counts: { live: 0, parked: 0, attention: 0 } }
      if (root === "") loose = group
      else groups.push(group)
    }
    group.runs.push(run)
    var s = runState(run)
    if (s === "running") group.counts.live += 1
    else if (s === "parked") group.counts.parked += 1
    else if (s === "escalated" || s === "dead") group.counts.attention += 1
  }
  groups.sort(_compareGroups)
  if (loose !== null) groups.push(loose)
  return groups
}

// The runs of `groups` (groupByProject output) as one list: each group's `runs`
// in turn, the same values in order. A group that is not a plain object, or
// whose `runs` is not an array, is skipped; a `groups` that is not an array
// gives []. Returns a new array. Never mutates, never throws.
function displayOrder(groups) {
  var list = _arrayOr(groups)
  var out = []
  for (var i = 0; i < list.length; i++) {
    var group = list[i]
    if (!_isObject(group) || !Compat.isArray(group.runs)) continue
    for (var j = 0; j < group.runs.length; j++) out.push(group.runs[j])
  }
  return out
}

// The entries of a board-tree.py --probe result: `probe` itself when an array,
// else its `projects` when `probe` is a plain object whose `projects` is an
// array, else [].
function _probeEntries(probe) {
  if (Compat.isArray(probe)) return probe
  return _isObject(probe) ? _arrayOr(probe.projects) : []
}

// The first probe entry for `root`: a plain object whose `root` is a string
// equal to `root` with trailing "/" removed. null when there is none.
function _probeEntryFor(entries, root) {
  for (var i = 0; i < entries.length; i++) {
    var e = entries[i]
    if (_isObject(e) && typeof e.root === "string" && _trimSlashes(e.root) === root) return e
  }
  return null
}

// Order of two dispatch rows: the open row first, then name lower-cased, then
// root, both by plain string comparison. Roots are distinct, so no two rows tie.
function _compareDispatchRows(a, b) {
  if (a.open !== b.open) return a.open ? -1 : 1
  var na = a.name.toLowerCase(), nb = b.name.toLowerCase()
  if (na !== nb) return na < nb ? -1 : 1
  if (a.root !== b.root) return a.root < b.root ? -1 : 1
  return 0
}

// The projects step 1 of the dispatch dialog offers, one row per registered
// project: { root, name, open, enabled, reason }.
// projectRoots: [{ root, name }]. An entry that is not a plain object with a
// string root is skipped. root: with every trailing "/" removed ("/" for a root
// of only slashes); an entry whose root is then "" is skipped, and only the
// first entry for a root gives a row. name: `name` trimmed when that is
// non-empty, else root's last "/"-separated segment ("/" for "/").
// open: root equals `openRoot` with trailing "/" removed. A non-string or ""
// openRoot marks no row open.
// probe: board-tree.py --probe output { ok, projects: [{ root, ok, reason }] }
// or its projects array; anything else has no entries. An entry counts when it
// is a plain object with a string root; it matches the row whose root equals
// its root with trailing "/" removed, the first match winning. A row whose
// entry has ok === false is enabled false, reason the entry's reason trimmed
// when that is a non-empty string, else "unreachable". Every other row is
// enabled true, reason "".
// Order: the open row first, then name lower-cased, then root, by plain string
// comparison. Returns new rows in a new array. Never mutates, never throws.
function dispatchProjects(projectRoots, probe, openRoot) {
  var list = _arrayOr(projectRoots)
  var entries = _probeEntries(probe)
  var open = typeof openRoot === "string" && openRoot !== "" ? _trimSlashes(openRoot) : null
  var rows = []
  for (var i = 0; i < list.length; i++) {
    var p = list[i]
    if (!_isObject(p) || typeof p.root !== "string") continue
    var root = _trimSlashes(p.root)
    if (root === "") continue
    var seen = false
    for (var j = 0; j < rows.length && !seen; j++) seen = rows[j].root === root
    if (seen) continue
    var row = { root: root, name: _projectName(root, p.name), open: root === open, enabled: true, reason: "" }
    var entry = _probeEntryFor(entries, root)
    if (entry !== null && entry.ok === false) {
      var reason = typeof entry.reason === "string" ? entry.reason.trim() : ""
      row.enabled = false
      row.reason = reason !== "" ? reason : "unreachable"
    }
    rows.push(row)
  }
  rows.sort(_compareDispatchRows)
  return rows
}

// String(v), trimmed. null/undefined, and values String() cannot convert (e.g. a
// prototype-less object), become "".
function _textOf(v) {
  if (v === undefined || v === null) return ""
  try { return String(v).trim() } catch (e) { return "" }
}

// Row statuses that mean a phase or attempt failed.
var _FAILURE_STATUSES = ["failed", "escalated", "gate_failed", "schema_invalid", "harness_error"]

// Why a run escalated: the first failed phase's detail (or its last attempt's detail),
// else "failed at <that phase>". With no failed phase, "failed at <phase>" of the
// last row whose status is failed, escalated, gate_failed, schema_invalid or
// harness_error and whose phase is not empty; else "needs you".
function escalationReason(run) {
  var subtasks = _arrayOr(_treeOf(run).subtasks)
  for (var i = 0; i < subtasks.length; i++) {
    var phases = _isObject(subtasks[i]) ? _arrayOr(subtasks[i].phases) : []
    for (var j = 0; j < phases.length; j++) {
      var phase = phases[j]
      if (!_isObject(phase) || phase.status !== "failed") continue
      var detail = _textOf(phase.detail)
      var attempts = _arrayOr(phase.attempts)
      for (var k = attempts.length - 1; detail === "" && k >= 0; k--) {
        if (_isObject(attempts[k])) detail = _textOf(attempts[k].detail)
      }
      if (detail !== "") return detail
      var name = _textOf(phase.name)
      return name !== "" ? "failed at " + name : States.word("escalated")
    }
  }
  var rows = _isObject(run) ? _arrayOr(run.rows) : []
  for (var r = rows.length - 1; r >= 0; r--) {
    var row = rows[r]
    if (!_isObject(row) || _FAILURE_STATUSES.indexOf(row.status) < 0) continue
    var at = _textOf(row.phase)
    if (at !== "") return "failed at " + at
  }
  return States.word("escalated")
}

// Display text for an unlit error: the {ok:false, error:{type, message}} envelope or the bare
// {type, message}. "type: message", either alone, or "unknown error". ok:true gives "".
function errorText(error) {
  if (!_isObject(error)) return "unknown error"
  if (error.ok === true) return ""
  var e = _isObject(error.error) ? error.error : error
  var type = _textOf(e.type)
  var message = _textOf(e.message)
  if (type !== "" && message !== "") return type + ": " + message
  if (type !== "") return type
  if (message !== "") return message
  return "unknown error"
}

// ---- Runs screen (5.1) -------------------------------------------------------------------
//
// What one row of the Runs screen shows, and the chip filters and the search
// over the list. Pure and never throwing, like the rest of this file.

function _subtasksOf(run) { return _arrayOr(_treeOf(run).subtasks) }

// v trimmed when it is a string that is not blank, else "".
function _usableTitle(v) { return _trimmedOr(v) }

// A new plain object mapping each own enumerable key of cardMap whose card is
// an object with a usable title to that title, trimmed (a Board.indexTree card
// map gives every card of the forest). Keys such as __proto__ become ordinary
// own keys; the result's prototype is Object.prototype. {} when cardMap is not
// a plain object. Never mutates, never throws.
function titlesFromCards(cardMap) {
  var out = {}
  if (!_isObject(cardMap)) return out
  var keys = Object.keys(cardMap)
  for (var i = 0; i < keys.length; i++) {
    var card = cardMap[keys[i]]
    var title = _isObject(card) ? _usableTitle(card.title) : ""
    if (title !== "") Object.defineProperty(out, keys[i], { value: title, enumerable: true, writable: true, configurable: true })
  }
  return out
}

// "…" and the last 8 characters of the id (all of a shorter one); "…" alone
// when the id is not a string.
function shortId(run) {
  var id = _isObject(run) ? run.id : undefined
  return typeof id === "string" ? "…" + id.slice(-8) : "…"
}

// A milestone, story or card id: a non-empty string.
function _isTitleId(v) { return typeof v === "string" && v !== "" }

// v when it is a plain object (a titles map), else {}.
function _titlesOr(v) { return _isObject(v) ? v : {} }

// The usable title titles holds for id as an own key, else "".
function _mappedTitle(titles, id) {
  var map = _titlesOr(titles)
  return hasKey(map, id) ? _usableTitle(map[id]) : ""
}

// The usable title of the first object in run.tree.stories whose card_id is id, else "".
function _amStoryTitle(run, id) {
  var story = _findByCardId(_treeOf(run).stories, id)
  return story === null ? "" : _usableTitle(story.title)
}

// "<kind> …" and the last 8 characters of id (all of a shorter one).
function _fallbackTitle(kind, id) { return kind + " …" + id.slice(-8) }

// The run's title from titles, its {id: title} map (any non-plain-object is {}):
// a card run (card_id an id) is the card's title, else "card …<8>"; else a
// story run is the story's title, else unlit's own story title, else "story …<8>";
// else a milestone run is the milestone's title, else "milestone …<8>"; else
// shortId(run). No kind falls back to another kind's title.
function runTitle(run, titles) {
  var r = _isObject(run) ? run : {}
  var title
  if (_isTitleId(r.card_id)) {
    title = _mappedTitle(titles, r.card_id)
    return title !== "" ? title : _fallbackTitle("card", r.card_id)
  }
  if (_isTitleId(r.story_id)) {
    title = _mappedTitle(titles, r.story_id)
    if (title === "") title = _amStoryTitle(run, r.story_id)
    return title !== "" ? title : _fallbackTitle("story", r.story_id)
  }
  if (_isTitleId(r.milestone_id)) {
    title = _mappedTitle(titles, r.milestone_id)
    return title !== "" ? title : _fallbackTitle("milestone", r.milestone_id)
  }
  return shortId(run)
}

// The run's secondary text: exactly shortId(run).
function runSubtitle(run) { return shortId(run) }

// The title of card id within run: titles' own usable title for id, else the
// usable title of the first object in run.tree.stories whose card_id is id,
// else "". "" when id is not a non-empty string. unlit has no subtask titles, so
// a subtask's title comes only from titles.
function cardTitle(id, run, titles) {
  if (!_isTitleId(id)) return ""
  var title = _mappedTitle(titles, id)
  return title !== "" ? title : _amStoryTitle(run, id)
}

// Counts of the run's real subtasks (an object with a real card id) and of those whose own
// `status` is `done`.
function runProgress(run) {
  var subtasks = _subtasksOf(run)
  var done = 0, total = 0
  for (var i = 0; i < subtasks.length; i++) {
    var subtask = subtasks[i]
    if (!_isObject(subtask) || !_isCardId(subtask.card_id)) continue
    total += 1
    if (subtask.status === "done") done += 1
  }
  return { done: done, total: total }
}

// The name of the first `started` phase, in subtask order; "" when none is.
function currentPhase(run) {
  var subtasks = _subtasksOf(run)
  for (var i = 0; i < subtasks.length; i++) {
    var phases = _isObject(subtasks[i]) ? _arrayOr(subtasks[i].phases) : []
    for (var j = 0; j < phases.length; j++) {
      if (!_isObject(phases[j]) || phases[j].status !== "started") continue
      var name = _textOf(phases[j].name)
      if (name !== "") return name
    }
  }
  return ""
}

// How long ago an ISO time was, without "ago": "just now" under a minute, then
// "Nm", "Nh" or "Nd". "" for an empty, unparsable or future time, or a clock
// that is not a finite number.
function ageText(iso, nowMs) {
  if (typeof iso !== "string" || iso === "" || !_isFiniteNumber(nowMs)) return ""
  var t = Date.parse(iso)
  if (!isFinite(t)) return ""
  var diff = nowMs - t
  if (diff < 0) return ""
  if (diff < 60000) return "just now"
  if (diff < 3600000) return Math.floor(diff / 60000) + "m"
  if (diff < 86400000) return Math.floor(diff / 3600000) + "h"
  return Math.floor(diff / 86400000) + "d"
}

// A row's age: since the last heartbeat for a dead run ("" with no lease),
// since it started for every other state.
function runAgeText(run, nowMs) {
  if (runState(run) === "dead") return _isObject(run.lease) ? ageText(run.lease.heartbeat_at, nowMs) : ""
  return ageText(_isObject(run) ? run.started_at : "", nowMs)
}

function _withState(list, state) {
  var out = []
  for (var i = 0; i < list.length; i++) if (runState(list[i]) === state) out.push(list[i])
  return out
}

var _FINISHED_STATES = ["done", "escalated", "cancelled"]

// Whether `state`, a runState value, is finished: done, escalated or cancelled.
function _isFinishedState(state) { return _FINISHED_STATES.indexOf(state) >= 0 }

// The finished runs of the array `list`, same objects in input order.
function _finishedOf(list) {
  var out = []
  for (var i = 0; i < list.length; i++) if (_isFinishedState(runState(list[i]))) out.push(list[i])
  return out
}

// The chip counts, over every run (the search never narrows them).
function runFilterCounts(runs) {
  var list = _arrayOr(runs)
  return {
    attention: attention(list).length,
    live: _withState(list, "running").length,
    parked: _withState(list, "parked").length,
    finished: _finishedOf(list).length,
    all: list.length
  }
}

// One chip's runs, same objects in input order. `finished` is every done,
// escalated or cancelled run (either spelling). `all`, "" or any unknown id is
// every run.
function filterRuns(runs, id) {
  var list = _arrayOr(runs)
  if (id === "attention") return attention(list)
  if (id === "live") return _withState(list, "running")
  if (id === "parked") return _withState(list, "parked")
  if (id === "finished") return _finishedOf(list)
  return list
}

var _DAY_MS = 86400000

// Date.parse(run.started_at) when `run` is an object whose `started_at` is a
// non-empty string that parses to a finite number; NaN otherwise.
function _startMs(run) {
  if (!_isObject(run) || typeof run.started_at !== "string" || run.started_at === "") return NaN
  var t = Date.parse(run.started_at)
  return isFinite(t) ? t : NaN
}

// Whether `run` started within `age` of `nowMs`. "today": at or after local
// midnight, for a local offset of `utcOffsetMinutes` east of UTC (0 when not a
// finite number). "week": at or after nowMs - 7 days. No upper bound. Any other
// age, or a `nowMs` that is not a finite number, is true. A run with no start
// instant (see _startMs) is false under "today" and "week". The run's state is
// not consulted. Never mutates, never throws.
function withinAge(run, age, nowMs, utcOffsetMinutes) {
  if (age !== "today" && age !== "week") return true
  if (!_isFiniteNumber(nowMs)) return true
  var start = _startMs(run)
  if (!isFinite(start)) return false
  if (age === "week") return start >= nowMs - 7 * _DAY_MS
  var off = (_isFiniteNumber(utcOffsetMinutes) ? utcOffsetMinutes : 0) * 60000
  return start >= Math.floor((nowMs + off) / _DAY_MS) * _DAY_MS - off
}

// The runs to list under the Finished chip's state and age rows, same objects
// in input order; [] when `runs` is not an array. A run that is not finished
// (running, dead, parked or unknown) is always kept. A finished run is kept
// when its state equals `finishedState` ("done", "escalated" or "cancelled",
// which covers both spellings; any other value matches every finished run) and
// withinAge(run, finishedAge, nowMs, utcOffsetMinutes) is true. Never mutates,
// never throws.
function filterFinished(runs, finishedState, finishedAge, nowMs, utcOffsetMinutes) {
  var list = _arrayOr(runs)
  var anyState = finishedState !== "done" && finishedState !== "escalated" && finishedState !== "cancelled"
  var out = []
  for (var i = 0; i < list.length; i++) {
    var state = runState(list[i])
    if (!_isFinishedState(state)) out.push(list[i])
    else if ((anyState || state === finishedState) && withinAge(list[i], finishedAge, nowMs, utcOffsetMinutes)) out.push(list[i])
  }
  return out
}

// The `--status` list for one history page of a chip, a new array per call.
// "live" is [] (a live run is never terminal); "parked" is ["stopped"];
// "attention" is ["escalated"]; "finished" is the statuses of `finishedState`
// ("done", "escalated", or "cancelled" with both spellings; any other value is
// all four finished statuses). "all" and any other `filter` is all five
// terminal statuses.
function historyStatuses(filter, finishedState) {
  if (filter === "live") return []
  if (filter === "parked") return ["stopped"]
  if (filter === "attention") return ["escalated"]
  if (filter !== "finished") return ["done", "escalated", "stopped", "cancelled", "canceled"]
  if (finishedState === "done") return ["done"]
  if (finishedState === "escalated") return ["escalated"]
  if (finishedState === "cancelled") return ["cancelled", "canceled"]
  return ["done", "escalated", "cancelled", "canceled"]
}

// The `--before` time for the next history page of the project at `root`: the
// `started_at` string, exactly as given, of the run with the smallest start
// instant (see _startMs) among the terminal runs (finished or parked) whose
// runRoot(run) === root; the first in input order on a tie. "" when there is
// no such run, `root` is not a non-empty string or `runs` is not an array.
// Never mutates, never throws.
function historyCursor(runs, root) {
  if (typeof root !== "string" || root === "" || !Compat.isArray(runs)) return ""
  var best = "", bestMs = NaN
  for (var i = 0; i < runs.length; i++) {
    var run = runs[i]
    if (runRoot(run) !== root) continue
    var state = runState(run)
    if (state !== "parked" && !_isFinishedState(state)) continue
    var t = _startMs(run)
    if (isFinite(t) && (isNaN(bestMs) || t < bestMs)) { best = run.started_at; bestMs = t }
  }
  return best
}

// The titles map of run's project: titlesByRoot's own entry for runRoot(run)
// when titlesByRoot is a plain object and that entry a plain object; {} for
// anything else, and always for a run whose root is "". Never throws.
function titlesOfRun(run, titlesByRoot) {
  var root = runRoot(run)
  if (root === "" || !_isObject(titlesByRoot) || !hasKey(titlesByRoot, root)) return {}
  return _titlesOr(titlesByRoot[root])
}

// Case-insensitive substring match on the id, title (runTitle with the run's
// map in titlesByRoot, see titlesOfRun), current phase and state name (unlit's
// own and the word the screens show: "escalated" and "needs you" both match). An empty
// (or all-space) query returns the input itself.
function searchRuns(runs, q, titlesByRoot) {
  var list = _arrayOr(runs)
  if (typeof q !== "string" || q.trim() === "") return list
  var needle = q.trim().toLowerCase()
  var out = []
  for (var i = 0; i < list.length; i++) {
    var run = list[i]
    if (!_isObject(run)) continue
    var hay = [_stringOr(run.id), runTitle(run, titlesOfRun(run, titlesByRoot)), currentPhase(run), runState(run),
               States.word(runState(run))].join("\n").toLowerCase()
    if (hay.indexOf(needle) >= 0) out.push(run)
  }
  return out
}

// ---- Run detail (5.2) --------------------------------------------------------------------
//
// The Run detail screen's tree, the attempt its output pane opens on, one
// attempt's status, the tail of an `unlit logs` snapshot and that snapshot's age.
// Pure and never throwing, like the rest of this file. The tree is read in the
// shape the functions above read: flat tree.stories[] and tree.subtasks[], each
// keyed by card_id; phases are { name, status, detail?, attempts[] } and
// attempts { n | attempt, status }.

// A text's lines without the one trailing newline; [] for "" or a non-string.
function _linesOf(text) {
  if (typeof text !== "string" || text === "") return []
  var t = text.charAt(text.length - 1) === "\n" ? text.slice(0, -1) : text
  return t === "" ? [] : t.split("\n")
}

// The last `maxLines` lines of an `unlit logs` data object's
// artifacts.stdout.text, then the last `maxLines` of its artifacts.stderr.text,
// as one string. A missing artifact or a text that is not a string is no lines.
// `truncated` says lines were cut. A bad maxLines is 200.
function logTail(data, maxLines) {
  var max = _isFiniteNumber(maxLines) && maxLines >= 1 ? Math.floor(maxLines) : 200
  var artifacts = _isObject(data) && _isObject(data.artifacts) ? data.artifacts : {}
  var out = _isObject(artifacts.stdout) ? _linesOf(artifacts.stdout.text) : []
  var err = _isObject(artifacts.stderr) ? _linesOf(artifacts.stderr.text) : []
  var truncated = out.length > max || err.length > max
  if (out.length > max) out = out.slice(out.length - max)
  if (err.length > max) err = err.slice(err.length - max)
  return { text: out.concat(err).join("\n"), truncated: truncated }
}

// How old a logs snapshot is, without "ago": "Ns" under a minute, then "Nm",
// "Nh" or "Nd". "" for a fetch time that is missing (0 or less), not finite or
// in the future, or a clock that is not a finite number.
function snapshotAgeText(fetchedMs, nowMs) {
  if (!_isFiniteNumber(fetchedMs) || fetchedMs <= 0 || !_isFiniteNumber(nowMs)) return ""
  var diff = nowMs - fetchedMs
  if (diff < 0) return ""
  if (diff < 60000) return Math.floor(diff / 1000) + "s"
  if (diff < 3600000) return Math.floor(diff / 60000) + "m"
  if (diff < 86400000) return Math.floor(diff / 3600000) + "h"
  return Math.floor(diff / 86400000) + "d"
}

// The run-state name (a runGlyphs.js key) an unlit story, subtask, phase, attempt
// or row status is drawn with: started is running; failed and the attempt
// failures gate_failed, schema_invalid, harness_error are dead; both cancelled
// and canceled are cancelled; the attempt outcome ok is done. "" for anything
// else, which shows no glyph.
function glyphStateOf(status) {
  if (status === "started" || status === "running") return "running"
  if (status === "stopped" || status === "parked") return "parked"
  if (status === "escalated") return "escalated"
  if (status === "failed" || status === "dead" || status === "gate_failed" ||
      status === "schema_invalid" || status === "harness_error") return "dead"
  if (status === "cancelled" || status === "canceled") return "cancelled"
  if (status === "done" || status === "ok") return "done"
  return ""
}

// An attempt's number: `attempt`, else `n`, when a finite number above 0; else
// 0, an attempt `unlit logs` cannot be asked about.
function _attemptNumber(a) {
  if (!_isObject(a)) return 0
  if (_isFiniteNumber(a.attempt) && a.attempt > 0) return a.attempt
  if (_isFiniteNumber(a.n) && a.n > 0) return a.n
  return 0
}

// The highest attempt number of a phase; 0 when it has no numbered attempt.
function _newestAttempt(phase) {
  var attempts = _isObject(phase) ? _arrayOr(phase.attempts) : []
  var best = 0
  for (var i = 0; i < attempts.length; i++) best = Math.max(best, _attemptNumber(attempts[i]))
  return best
}

// The real subtask with this id, else the integrate step's own work under it
// (a story's id, so the two never meet), else null.
function _findWork(run, cardId) {
  var own = _findByCardId(_subtasksOf(run), cardId)
  if (own !== null) return own
  var joined = _findByCardId(_treeOf(run).stories, "integrate")
  return joined === null ? null : _findByCardId(joined.steps, cardId)
}

// The subtask's first phase with this name, or null.
function _findPhase(subtask, name) {
  if (!_isObject(subtask) || typeof name !== "string" || name === "") return null
  var phases = _arrayOr(subtask.phases)
  for (var i = 0; i < phases.length; i++) {
    if (_isObject(phases[i]) && phases[i].name === name) return phases[i]
  }
  return null
}

// The status of the last unlit row for an id; "" when there is none.
function _lastRowStatus(run, id) {
  var rows = _isObject(run) ? _arrayOr(run.rows) : []
  for (var i = rows.length - 1; i >= 0; i--) {
    if (_isObject(rows[i]) && rows[i].card_id === id) return _stringOr(rows[i].status)
  }
  return ""
}

function _syntheticLabel(id) {
  if (id === "integrate") return "Integrate"
  if (id === "bases") return "Bases"
  return id.length > 5 ? "Base " + id.slice(5) : "Base"
}

// unlit's phase statuses other than pending: the phase has started or finished.
var _STARTED_OR_FINISHED = ["started", "done", "failed", "escalated", "stopped", "cancelled", "canceled"]

// A phase unlit runs itself: kind exactly "deterministic".
function _isStepPhase(p) { return _isObject(p) && p.kind === "deterministic" }

// One subtask as the detail tree shows it. Its own status, else its last unlit
// row's; phases with a name only. Attempts in phase order: for a step phase
// (kind "deterministic") that has started or finished, one step entry
// {phase, attempt: 0, step: true, status}; then every attempt object of the
// phase as {phase, attempt, status} (attempt 0 when it has no number). The
// current phase is the first started one, else the last one with a numbered
// attempt, else the last; the current attempt is that phase's newest number,
// 0 when it has none.
function _subtaskNode(run, subtask) {
  var phases = [], attempts = []
  var started = null, numbered = null, last = null
  var list = _arrayOr(subtask.phases)
  for (var i = 0; i < list.length; i++) {
    var p = list[i]
    if (!_isObject(p) || typeof p.name !== "string" || p.name === "") continue
    phases.push({ name: p.name, status: _stringOr(p.status) })
    if (started === null && p.status === "started") started = p
    if (_newestAttempt(p) > 0) numbered = p
    last = p
    if (_isStepPhase(p) && _STARTED_OR_FINISHED.indexOf(p.status) >= 0)
      attempts.push({ phase: p.name, attempt: 0, step: true, status: p.status })
    var tries = _arrayOr(p.attempts)
    for (var k = 0; k < tries.length; k++) {
      if (_isObject(tries[k])) attempts.push({ phase: p.name, attempt: _attemptNumber(tries[k]), status: _stringOr(tries[k].status) })
    }
  }
  var current = started !== null ? started : numbered !== null ? numbered : last
  var own = _stringOr(subtask.status)
  return {
    card_id: subtask.card_id,
    status: own !== "" ? own : _lastRowStatus(run, subtask.card_id),
    phases: phases,
    attempts: attempts,
    currentPhase: current === null ? "" : current.name,
    currentAttempt: _newestAttempt(current)
  }
}

// The Run detail tree: the run's stories in unlit's order, each with the subtasks
// it owns (a subtask goes to the first story that owns it), then an "Other"
// group for subtasks of no story. Bookkeeping ids (integrate, bases, base-*)
// from the stories, the subtasks or the rows become labelled rows of their own,
// only when present. Never throws.
function runTree(run) {
  var tree = _treeOf(run)
  var stories = _arrayOr(tree.stories), subtasks = _arrayOr(tree.subtasks)
  var synthetic = [], seen = []
  function addSynthetic(id, status) {
    if (seen.indexOf(id) >= 0) return
    seen.push(id)
    var own = _stringOr(status)
    synthetic.push({ id: id, label: _syntheticLabel(id), status: own !== "" ? own : _lastRowStatus(run, id) })
  }
  var realStories = [], realSubtasks = []
  for (var i = 0; i < stories.length; i++) {
    var s = stories[i]
    if (!_isObject(s)) continue
    if (_isSynthetic(s.card_id)) addSynthetic(s.card_id, s.status)
    else if (_isCardId(s.card_id)) realStories.push(s)
  }
  for (var j = 0; j < subtasks.length; j++) {
    var t = subtasks[j]
    if (!_isObject(t)) continue
    if (_isSynthetic(t.card_id)) addSynthetic(t.card_id, t.status)
    else if (_isCardId(t.card_id)) realSubtasks.push(t)
  }
  var rows = _isObject(run) ? _arrayOr(run.rows) : []
  for (var r = 0; r < rows.length; r++) {
    if (_isObject(rows[r]) && _isSynthetic(rows[r].card_id)) addSynthetic(rows[r].card_id, "")
  }
  var claimed = [], out = []
  for (var si = 0; si < realStories.length; si++) {
    var story = realStories[si]
    var mine = []
    for (var ti = 0; ti < realSubtasks.length; ti++) {
      if (claimed.indexOf(ti) >= 0 || !_storyHas(story, realSubtasks[ti], story.card_id)) continue
      claimed.push(ti)
      mine.push(_subtaskNode(run, realSubtasks[ti]))
    }
    var ownStatus = _stringOr(story.status)
    out.push({ card_id: story.card_id, label: story.card_id,
               status: ownStatus !== "" ? ownStatus : _lastRowStatus(run, story.card_id), other: false, subtasks: mine })
  }
  var others = []
  for (var oi = 0; oi < realSubtasks.length; oi++) {
    if (claimed.indexOf(oi) < 0) others.push(_subtaskNode(run, realSubtasks[oi]))
  }
  if (others.length > 0) out.push({ card_id: "", label: "Other", status: "", other: true, subtasks: others })
  return { stories: out, synthetic: synthetic }
}

// The selection the output pane opens on: the first started phase, in subtask
// and phase order, that is a step ({card_id, phase, attempt: 0, step: true})
// or an agent phase with a numbered attempt ({card_id, phase, attempt}, its
// newest number); else, walking the flat rows from the last, the newest
// attempt of a real card's row phase (the row's own number or the tree's,
// whichever is higher); else null.
function defaultAttempt(run) {
  var subtasks = _subtasksOf(run)
  for (var i = 0; i < subtasks.length; i++) {
    var t = subtasks[i]
    if (!_isObject(t) || !_isCardId(t.card_id)) continue
    var phases = _arrayOr(t.phases)
    for (var j = 0; j < phases.length; j++) {
      var p = phases[j]
      if (!_isObject(p) || p.status !== "started" || typeof p.name !== "string" || p.name === "") continue
      if (_isStepPhase(p)) return { card_id: t.card_id, phase: p.name, attempt: 0, step: true }
      var n = _newestAttempt(p)
      if (n > 0) return { card_id: t.card_id, phase: p.name, attempt: n }
    }
  }
  var rows = _isObject(run) ? _arrayOr(run.rows) : []
  for (var r = rows.length - 1; r >= 0; r--) {
    var row = rows[r]
    if (!_isObject(row) || !_isCardId(row.card_id)) continue
    var phase = _stringOr(row.phase)
    if (phase === "") continue
    var newest = Math.max(_attemptNumber(row), _newestAttempt(_findPhase(_findByCardId(subtasks, row.card_id), phase)))
    if (newest > 0) return { card_id: row.card_id, phase: phase, attempt: newest }
  }
  return null
}

// One attempt's status from the run's tree; "" when it is not there.
function attemptStatus(run, cardId, phase, attempt) {
  if (!_isCardId(cardId) || !_isFiniteNumber(attempt) || attempt <= 0) return ""
  var p = _findPhase(_findWork(run, cardId), phase)
  var tries = _isObject(p) ? _arrayOr(p.attempts) : []
  for (var i = tries.length - 1; i >= 0; i--) {
    if (_attemptNumber(tries[i]) === attempt) return _stringOr(tries[i].status)
  }
  return ""
}

// The status of the card's first phase named `phase`, step or agent; "" when
// there is none or its status is not a string.
function phaseStatus(run, cardId, phase) {
  if (!_isCardId(cardId)) return ""
  var p = _findPhase(_findWork(run, cardId), phase)
  return _isObject(p) ? _stringOr(p.status) : ""
}

// Whether a selection is in flight: the run is running and the selection names
// a real card and a phase, and, with `step: true`, the card's first phase of
// that name is started (`attempt` is not read), else the attempt
// {card_id, phase, attempt} is started. Always a boolean.
function isLiveSelection(run, sel) {
  if (runState(run) !== "running" || !_isObject(sel)) return false
  if (!_isCardId(sel.card_id) || typeof sel.phase !== "string" || sel.phase === "") return false
  if (sel.step === true) {
    var p = _findPhase(_findWork(run, sel.card_id), sel.phase)
    return p !== null && p.status === "started"
  }
  return attemptStatus(run, sel.card_id, sel.phase, sel.attempt) === "started"
}

// ---- Run controls (S2 1.1) ---------------------------------------------------------------
//
// Which of pause / resume / cancel a run allows, and the sentence for an unlit
// control error. Pure and never throwing, like the rest of this file. Whether a
// request is already outstanding is the store's business, not these functions'.

var _REASON_INTEGRATE = "Integrate is running; it cannot be paused or cancelled"
var _REASON_FINISHED = "The run has finished"
var _REASON_UNKNOWN = "The run's state is unknown"
var _REASON_PAUSE_NOT_RUNNING = "Only a running run can be paused"
var _REASON_RESUME_RUNNING = "The run is still running"
var _REASON_RESUME_CANCELLED = "A cancelled run cannot be resumed"
var _REASON_RESUME_ESCALATED_CARD = "A card run that needs you cannot be resumed; relaunch it"
var _REASON_CANCEL_CANCELLED = "The run is already cancelled"
var _REASON_CLOSE_RUNNING = "A running run is cancelled, not closed"

// A fresh {enabled, reason}: enabled exactly when there is no reason.
function _action(reason) { return { enabled: reason === "", reason: reason } }

// Integrate: the run holds a lease (an object) that is not accepting requests.
// With no lease, accepting is unknown, so the run is not treated as in Integrate.
function _inIntegrate(run) {
  return _isObject(run) && _isObject(run.lease) && run.lease.accepting !== true
}

// {pause, resume, cancel, close}, each a fresh {enabled, reason}; reason is ""
// when enabled. Pause needs a running run outside Integrate; resume needs dead,
// parked or escalated, except an escalated card run (workflow "task", trimmed),
// and never looks at accepting; cancel needs a run that has not finished and is
// not in Integrate; close needs dead, parked or escalated, escalated card runs
// included, outside Integrate (a running run is cancelled, not closed). The
// state's reason wins over Integrate's.
//
// Action names come in two vocabularies, never mixed. The UI (visibleActions,
// RunControls.actionRequested, RunsScreen.requestControl) says pause, resume,
// cancel, close and relaunch; controls() has keys pause, resume, cancel and
// close. The store (RunControlStore.control, refusalOf) and the backend
// (run-control.py ACTIONS) say pause, resume, cancel and reset, and so does the
// `action` argument of controlError(error, action). UI `close` is store, backend
// and unlit `reset`. `relaunch` is UI only: it starts a fresh run, so it has no
// controls() entry and no store control action.
function controls(run) {
  var state = runState(run)
  var integrate = _inIntegrate(run)
  var pause, resume, cancel, close
  if (state === "running") {
    pause = integrate ? _REASON_INTEGRATE : ""
    resume = _REASON_RESUME_RUNNING
    cancel = integrate ? _REASON_INTEGRATE : ""
    close = _REASON_CLOSE_RUNNING
  } else if (state === "dead" || state === "parked" || state === "escalated") {
    pause = _REASON_PAUSE_NOT_RUNNING
    resume = state === "escalated" && _textOf(run.workflow) === "task" ? _REASON_RESUME_ESCALATED_CARD : ""
    cancel = integrate ? _REASON_INTEGRATE : ""
    close = integrate ? _REASON_INTEGRATE : ""
  } else if (state === "cancelled") {
    pause = _REASON_FINISHED
    resume = _REASON_RESUME_CANCELLED
    cancel = _REASON_CANCEL_CANCELLED
    close = _REASON_CANCEL_CANCELLED
  } else if (state === "done") {
    pause = _REASON_FINISHED
    resume = _REASON_FINISHED
    cancel = _REASON_FINISHED
    close = _REASON_FINISHED
  } else {
    pause = _REASON_UNKNOWN
    resume = _REASON_UNKNOWN
    cancel = _REASON_UNKNOWN
    close = _REASON_UNKNOWN
  }
  return { pause: _action(pause), resume: _action(resume), cancel: _action(cancel), close: _action(close) }
}

// The run's level in the milestone tree: "subtask" for a card run (workflow
// "task", read as controls() reads it: trimmed, case-sensitive), else "story"
// when story_id is a string that is non-empty after trimming (a number or any
// other non-string is no story id), else "milestone". Anything that is not an
// object is "milestone". Never throws.
function runLevel(run) {
  if (!_isObject(run)) return "milestone"
  if (_textOf(run.workflow) === "task") return "subtask"
  if (typeof run.story_id === "string" && run.story_id.trim() !== "") return "story"
  return "milestone"
}

// [state, UI actions] for the Runs row, left to right as rendered. A state not
// listed shows no actions.
var _ACTIONS_BY_STATE = [
  ["running", ["cancel", "pause"]],
  ["parked", ["close", "resume"]],
  ["escalated", ["close", "relaunch"]],
  ["dead", ["close", "relaunch"]]
]

// The UI actions the Runs row shows for a run, a fresh array, left to right as
// rendered: the state's buttons (running: cancel, pause; parked: close, resume;
// escalated and dead: close, relaunch; anything else: none) minus every one
// whose controls(run) entry is disabled. relaunch has no controls() entry and
// is never dropped, and resume is never shown on an escalated or dead run.
// controls(run) is computed once per call. Never throws.
function visibleActions(run) {
  var state = runState(run)
  var allowed = controls(run)
  var out = []
  for (var i = 0; i < _ACTIONS_BY_STATE.length; i++) {
    if (_ACTIONS_BY_STATE[i][0] !== state) continue
    var names = _ACTIONS_BY_STATE[i][1]
    for (var j = 0; j < names.length; j++) {
      if (names[j] === "relaunch" || allowed[names[j]].enabled) out.push(names[j])
    }
  }
  return out
}

// [type, sentence] for each unlit control error, matched with === by linear scan so
// a type such as `constructor` or `__proto__` is just an unknown type.
var _CONTROL_ERRORS = [
  ["UnknownRunError", "The run no longer exists"],
  ["NotRunningError", "The run is not running"],
  ["DeadRunError", "The run's process has died, so nobody can act on this request. Resume picks the run up."],
  ["NotAcceptingError", _REASON_INTEGRATE],
  ["RunIsLiveError", "Another unlit process is still driving this run. Wait for it to stop, or pause it; resume only takes over a run whose process died."],
  ["NotResumableError", "unlit cannot resume this run (cancelled, finished, or a card run that needs you). Relaunch starts a new run of the same work."],
  ["CheckpointMismatchError", "The workflow changed since this run saved its progress, so it cannot be resumed. Relaunch starts those cards again from their first phase."],
  ["ClaimedError", "Another run has already claimed this work"],
  ["LockTimeoutError", "unlit is busy; try again in a moment"],
  ["NotResettableError", "This run cannot be closed (it is finished or already cancelled)."]
]

// RunIsLiveError's sentence on a reset: close takes a paused run, so pausing is
// the way forward, not waiting or resuming.
var _LIVE_ON_RESET = "Another unlit process is still driving this run. Pause it first."

// The trimmed, case-sensitive type of an unlit control error, envelope or bare, the
// way errorText reads it; "" when error is not an object or is ok:true.
function _controlErrorType(error) {
  if (!_isObject(error) || error.ok === true) return ""
  var e = _isObject(error.error) ? error.error : error
  return _textOf(e.type)
}

// The sentence for a failed pause / resume / cancel / reset. A known type gives
// its sentence without unlit's message; anything else gives errorText(error).
// `action` is the store's action name (pause, resume, cancel, reset) and is
// optional. It is read only when it is a string, trimmed and case-sensitive:
// on "reset", a RunIsLiveError gives its own sentence. Every other type, and
// every other action, gives the same sentence as with no action.
function controlError(error, action) {
  var type = _controlErrorType(error)
  if (type === "RunIsLiveError" && typeof action === "string" && action.trim() === "reset") return _LIVE_ON_RESET
  for (var i = 0; i < _CONTROL_ERRORS.length; i++) {
    if (_CONTROL_ERRORS[i][0] === type) return _CONTROL_ERRORS[i][1]
  }
  return errorText(error)
}

// Whether a failed control call is answered by relaunching: true exactly when
// its type (read as controlError reads it) is NotResumableError or
// CheckpointMismatchError, false for anything else.
function offersRelaunch(error) {
  var type = _controlErrorType(error)
  return type === "NotResumableError" || type === "CheckpointMismatchError"
}


// ---- Why it stopped (RR 1.2) -------------------------------------------------------------
//
// What Run detail says about a stopped run: its state, one headline, the card,
// story and phase it names, the attempt the output pane opens, the parked cards
// and the relaunch target. Reads only the normalised run, never unlit status.
// Pure and never throwing, like the rest of this file.

var _HEADLINE_ESCALATED = "Needs you"
var _HEADLINE_DEAD = "The run's process died"
var _HEADLINE_PARKED = "Paused at a phase boundary"
var _HEADLINE_CANCELLED = "Cancelled. A cancelled run cannot be resumed, only relaunched; cards keep their status"

// The run's real subtasks: the objects in tree.subtasks with a real card id, in tree order.
function _realSubtasksOf(run) {
  var subtasks = _subtasksOf(run)
  var out = []
  for (var i = 0; i < subtasks.length; i++) {
    if (_isObject(subtasks[i]) && _isCardId(subtasks[i].card_id)) out.push(subtasks[i])
  }
  return out
}

// The trimmed title of the tree story whose card_id is storyId; "" when storyId
// is "", no story has it or its title is not a string.
function _storyTitleOf(run, storyId) {
  if (storyId === "") return ""
  var story = _findByCardId(_treeOf(run).stories, storyId)
  return story !== null && typeof story.title === "string" ? story.title.trim() : ""
}

// A fresh subject that names nothing.
function _noSubject() {
  return { cardId: "", storyId: "", storyTitle: "", phase: "", detail: "", attempt: null }
}

// A fresh subject for a real subtask at `phase` ("" for none): attempt is
// {card_id, phase, attempt} when phase is not "", else null.
function _subtaskSubject(run, subtask, phase, detail, attempt) {
  var storyId = _stringOr(subtask.story_id)
  return {
    cardId: subtask.card_id,
    storyId: storyId,
    storyTitle: _storyTitleOf(run, storyId),
    phase: phase,
    detail: detail,
    attempt: phase !== "" ? { card_id: subtask.card_id, phase: phase, attempt: attempt } : null
  }
}

// Does the subtask have a phase object whose status is `failed`?
function _hasFailedPhase(subtask) {
  var phases = _arrayOr(subtask.phases)
  for (var i = 0; i < phases.length; i++) {
    if (_isObject(phases[i]) && phases[i].status === "failed") return true
  }
  return false
}

// The subtask's first phase whose status is `failed` and whose name is a
// non-empty string, or null.
function _failedPhaseOf(subtask) {
  var phases = _arrayOr(subtask.phases)
  for (var i = 0; i < phases.length; i++) {
    var p = phases[i]
    if (_isObject(p) && p.status === "failed" && typeof p.name === "string" && p.name !== "") return p
  }
  return null
}

// The first real subtask whose status is `escalated`, else the first with a
// failed phase, else null.
function _escalatedSubtaskOf(subtasks) {
  for (var i = 0; i < subtasks.length; i++) {
    if (subtasks[i].status === "escalated") return subtasks[i]
  }
  for (var j = 0; j < subtasks.length; j++) {
    if (_hasFailedPhase(subtasks[j])) return subtasks[j]
  }
  return null
}

// The last row of cardId whose status is in _FAILURE_STATUSES and whose phase
// is a non-empty string, or null.
function _lastFailedRowOf(run, cardId) {
  var rows = _isObject(run) ? _arrayOr(run.rows) : []
  for (var i = rows.length - 1; i >= 0; i--) {
    var row = rows[i]
    if (_isObject(row) && row.card_id === cardId && _FAILURE_STATUSES.indexOf(row.status) >= 0 &&
        _stringOr(row.phase) !== "") return row
  }
  return null
}

// A phase's trimmed detail, else the first non-empty trimmed detail of its
// attempts from the last back; "" when there is none or phase is not an object.
function _phaseDetailOf(phase) {
  if (!_isObject(phase)) return ""
  var detail = _textOf(phase.detail)
  var attempts = _arrayOr(phase.attempts)
  for (var k = attempts.length - 1; detail === "" && k >= 0; k--) {
    if (_isObject(attempts[k])) detail = _textOf(attempts[k].detail)
  }
  return detail
}

// The synthetic node an escalated run stopped at: {id, phase} of the last row
// whose card_id is synthetic and whose status is in _FAILURE_STATUSES, else
// {id, phase: ""} of the first tree story whose card_id is synthetic and whose
// status is in _FAILURE_STATUSES; null when neither.
function _escalatedNodeOf(run) {
  var rows = _isObject(run) ? _arrayOr(run.rows) : []
  for (var i = rows.length - 1; i >= 0; i--) {
    var row = rows[i]
    if (_isObject(row) && _isSynthetic(row.card_id) && _FAILURE_STATUSES.indexOf(row.status) >= 0) {
      return { id: row.card_id, phase: _stringOr(row.phase) }
    }
  }
  var stories = _arrayOr(_treeOf(run).stories)
  for (var j = 0; j < stories.length; j++) {
    var s = stories[j]
    if (_isObject(s) && _isSynthetic(s.card_id) && _FAILURE_STATUSES.indexOf(s.status) >= 0) return { id: s.card_id, phase: "" }
  }
  return null
}

// What an escalated run names: its escalated subtask at the failed phase (from
// the tree, else from the subtask's last failed row), else a synthetic node by
// its runTree label, else nothing.
function _escalatedSubject(run, subtasks) {
  var subtask = _escalatedSubtaskOf(subtasks)
  if (subtask !== null) {
    var failed = _failedPhaseOf(subtask)
    var row = failed === null ? _lastFailedRowOf(run, subtask.card_id) : null
    var phase = failed !== null ? failed.name : row !== null ? row.phase : ""
    var inTree = failed !== null ? failed : _findPhase(subtask, phase)
    var attempt = Math.max(_newestAttempt(inTree), row !== null ? _attemptNumber(row) : 0)
    return _subtaskSubject(run, subtask, phase, _phaseDetailOf(inTree), attempt)
  }
  var node = _escalatedNodeOf(run)
  if (node === null) return _noSubject()
  var subject = { cardId: "", storyId: node.id, storyTitle: _syntheticLabel(node.id), phase: node.phase, detail: "", attempt: null }
  // The integrate step's own failed work, when unlit's tree carries it.
  var story = _findByCardId(_treeOf(run).stories, node.id)
  var work = story === null ? [] : _arrayOr(story.steps)
  for (var w = 0; w < work.length; w++) {
    var at = _failedPhaseOf(work[w])
    if (at === null) continue
    subject.phase = at.name
    subject.detail = _phaseDetailOf(at)
    subject.attempt = { card_id: work[w].card_id, phase: at.name, attempt: _newestAttempt(at) }
    if (_isStepPhase(at)) subject.attempt.step = true
    break
  }
  return subject
}

// What a dead run names: the first real subtask with a `started` phase whose
// name is a non-empty string, at that phase's newest attempt (0 when it has
// none); else nothing.
function _inFlightSubject(run, subtasks) {
  for (var i = 0; i < subtasks.length; i++) {
    var phases = _arrayOr(subtasks[i].phases)
    for (var j = 0; j < phases.length; j++) {
      var p = phases[j]
      if (_isObject(p) && p.status === "started" && typeof p.name === "string" && p.name !== "") {
        return _subtaskSubject(run, subtasks[i], p.name, "", _newestAttempt(p))
      }
    }
  }
  return _noSubject()
}

// The card_id of every real subtask whose status is `stopped`, in tree order.
function _parkedCardsOf(subtasks) {
  var out = []
  for (var i = 0; i < subtasks.length; i++) {
    if (subtasks[i].status === "stopped") out.push(subtasks[i].card_id)
  }
  return out
}

// What Relaunch starts again, a fresh {level, cardId, prefix, base}: workflow
// (trimmed, case-sensitive) `task` is the run's card_id, `story` its story_id,
// anything else its milestone_id. null when that id is not a string or,
// trimmed, not a real card id.
function _relaunchOf(run) {
  var workflow = _textOf(run.workflow)
  var level = workflow === "task" ? "card" : workflow === "story" ? "story" : "milestone"
  var id = level === "card" ? run.card_id : level === "story" ? run.story_id : run.milestone_id
  if (typeof id !== "string" || !_isCardId(id.trim())) return null
  return { level: level, cardId: id.trim(), prefix: _textOf(run.branch_prefix), base: _textOf(run.base_branch) }
}

// Why a run stopped: null unless runState(run) is escalated, parked, dead or
// cancelled; else a fresh {state, headline, cardId, storyId, storyTitle, phase,
// detail, heartbeatAt, attempt, parked, relaunch}. Escalated names its
// escalated subtask, else a synthetic node; dead names its in-flight phase and
// the lease's heartbeat_at; parked and cancelled name no card. parked and
// relaunch are given for every state. Never mutates the run.
function stopReport(run) {
  var state = runState(run)
  if (state !== "escalated" && state !== "parked" && state !== "dead" && state !== "cancelled") return null
  var subtasks = _realSubtasksOf(run)
  var subject = state === "escalated" ? _escalatedSubject(run, subtasks)
              : state === "dead" ? _inFlightSubject(run, subtasks) : _noSubject()
  var headline
  if (state === "escalated") {
    var at = subject.cardId !== "" ? subject.phase : subject.storyTitle
    headline = at !== "" ? _HEADLINE_ESCALATED + " at " + at : _HEADLINE_ESCALATED
  } else {
    headline = state === "dead" ? _HEADLINE_DEAD : state === "parked" ? _HEADLINE_PARKED : _HEADLINE_CANCELLED
  }
  return {
    state: state,
    headline: headline,
    cardId: subject.cardId,
    storyId: subject.storyId,
    storyTitle: subject.storyTitle,
    phase: subject.phase,
    detail: subject.detail,
    heartbeatAt: state === "dead" && _isObject(run.lease) ? _textOf(run.lease.heartbeat_at) : "",
    attempt: subject.attempt,
    parked: _parkedCardsOf(subtasks),
    relaunch: _relaunchOf(run)
  }
}

var _NOTE_AUTHOR = "unlit"
var _NOTE_KEY_PREFIX = "unlit-key: "
var _NOTE_KIND_PREFIX = "unlit \u00b7 "
var _NOTE_SEPARATOR = " \u00b7 "
var _NOTE_FIELD_KEYS = ["reason", "detail", "next", "why"]

// A note body's lines: split on "\n", each trimmed (a trailing "\r" with it),
// blank lines dropped.
function _noteLinesOf(body) {
  var parts = body.split("\n")
  var out = []
  for (var i = 0; i < parts.length; i++) {
    var line = parts[i].trim()
    if (line !== "") out.push(line)
  }
  return out
}

// The body lines of entry when it is unlit's note for run id: an object whose
// trimmed author is "unlit" and whose string body's last line is
// "unlit-key: <id>/..."; else null.
function _noteLinesFor(entry, id) {
  if (!_isObject(entry) || typeof entry.author !== "string" || entry.author.trim() !== _NOTE_AUTHOR) return null
  if (typeof entry.body !== "string") return null
  var lines = _noteLinesOf(entry.body)
  if (lines.length === 0) return null
  var last = lines[lines.length - 1]
  if (last.indexOf(_NOTE_KEY_PREFIX) !== 0) return null
  return last.substring(_NOTE_KEY_PREFIX.length).indexOf(id + "/") === 0 ? lines : null
}

// The kind a note's first line names: after "unlit \u00b7 ", up to the next " \u00b7 " or
// the line's end, trimmed; "" when the line does not start with "unlit \u00b7 ".
function _noteKindOf(first) {
  if (first.indexOf(_NOTE_KIND_PREFIX) !== 0) return ""
  var rest = first.substring(_NOTE_KIND_PREFIX.length)
  var end = rest.indexOf(_NOTE_SEPARATOR)
  return (end >= 0 ? rest.substring(0, end) : rest).trim()
}

// A fresh [{key, value}] in _NOTE_FIELD_KEYS order: for each key, the first
// line other than the first and the last that starts with "<key>:", its rest
// with every backtick removed, trimmed. Keys with no line or an empty value
// are left out.
function _noteFieldsOf(lines) {
  var out = []
  for (var k = 0; k < _NOTE_FIELD_KEYS.length; k++) {
    var key = _NOTE_FIELD_KEYS[k]
    for (var i = 1; i < lines.length - 1; i++) {
      if (lines[i].indexOf(key + ":") !== 0) continue
      var value = lines[i].substring(key.length + 1).split("`").join("").trim()
      if (value !== "") out.push({ key: key, value: value })
      break
    }
  }
  return out
}

// unlit's note for run runId among one card's comments (oldest first, as
// ExtrasStore.commentsFor gives them): a fresh {createdAt, kind, fields} from
// the newest entry by author "unlit" whose last body line is
// "unlit-key: <runId>/...", else null. null when comments is not an array or
// runId, trimmed, is not a non-empty string. Never mutates its inputs.
function stopComment(comments, runId) {
  var id = typeof runId === "string" ? _textOf(runId) : ""
  if (id === "" || !Compat.isArray(comments)) return null
  for (var i = comments.length - 1; i >= 0; i--) {
    var lines = _noteLinesFor(comments[i], id)
    if (lines === null) continue
    return { createdAt: _stringOr(comments[i].createdAt), kind: _noteKindOf(lines[0]), fields: _noteFieldsOf(lines) }
  }
  return null
}


// ---- Run alerts (S2 1.2) -----------------------------------------------------------------
//
// Which runs newly need a human between two snapshots, for the toast and the
// desktop notification. Pure and never throwing, like the rest of this file.
// Keeping the previous snapshot (and resetting it to null) is the store's job.

var _REASON_DEAD = "process died"

// A run id a run can be matched by: a non-empty string.
function _isRunId(id) { return typeof id === "string" && id !== "" }

// runState of the first object run in list with this id, or "" when there is
// none. Linear === scan, so ids such as `__proto__` match like any other id.
function _previousState(list, id) {
  for (var i = 0; i < list.length; i++) {
    if (_isObject(list[i]) && list[i].id === id) return runState(list[i])
  }
  return ""
}

// Has an alert for this id already been raised in this call?
function _hasAlert(alerts, id) {
  for (var i = 0; i < alerts.length; i++) {
    if (alerts[i].id === id) return true
  }
  return false
}

// One fresh {id, title, state, reason} for each run in nextRuns, in its order,
// that is now escalated or dead and was not in that same state in prevRuns (a
// run absent from prevRuns was neither). A non-array prevRuns -- null is the
// store's "no previous snapshot" -- or nextRuns gives []. At most one alert per
// id; the first prevRuns occurrence of an id is its previous state. A dead
// run's reason is always "process died". title is runTitle with the run's map
// in titlesByRoot (see titlesOfRun); without one it is the fallback title.
function newAlerts(prevRuns, nextRuns, titlesByRoot) {
  if (!Compat.isArray(prevRuns) || !Compat.isArray(nextRuns)) return []
  var out = []
  for (var i = 0; i < nextRuns.length; i++) {
    var run = nextRuns[i]
    if (!_isObject(run) || !_isRunId(run.id)) continue
    var state = runState(run)
    if (state !== "escalated" && state !== "dead") continue
    if (_previousState(prevRuns, run.id) === state) continue
    if (_hasAlert(out, run.id)) continue
    out.push({
      id: run.id,
      title: runTitle(run, titlesOfRun(run, titlesByRoot)),
      state: state,
      reason: state === "dead" ? _REASON_DEAD : escalationReason(run)
    })
  }
  return out
}

// {title, body} of the desktop notification for one alert. run is usable when it is an
// object with a non-empty string id; then the title is runTitle(run), else the short id of
// runId. state "dead": "✕ <title> stopped", body "process died"; any other state:
// "‼ <title> needs you", body escalationReason(run) for a usable run, else "needs you". A
// non-empty string project appends " · <project>" to the title. Fresh object; never throws.
function alertNotification(run, state, project, runId) {
  var usable = _isObject(run) && _isRunId(run.id)
  var title = usable ? runTitle(run) : shortId({ id: runId })
  var suffix = _stringOr(project) !== "" ? " · " + project : ""
  if (state === "dead") return { title: States.sign("dead") + " " + title + " " + States.word("dead") + suffix, body: _REASON_DEAD }
  return { title: States.sign("escalated") + " " + title + " " + States.word("escalated") + suffix,
           body: usable ? escalationReason(run) : States.word("escalated") }
}


// ---- Dispatch (S3 1.1) -------------------------------------------------------------------
//
// What the dispatch dialog may start, and the form's starting values. Pure and
// never throwing, like the rest of this file. The one exception to "every input
// comes from unlit": these read an unlit card as Board.indexTree() leaves it
// ({id, title, status, parentId, depth}) and its {id: card} cardMap. Ids are
// compared with === and looked up only as own keys of cardMap, so ids such as
// `__proto__` behave like any absent id.

var _DISPATCH_NO_CARD = "No card to dispatch"
var _DISPATCH_UNKNOWN_LEVEL = "The card's level is unknown"

// A card id unlit can take as a target: a non-empty string that cannot be read as a flag.
function _isDispatchId(id) { return typeof id === "string" && id !== "" && id.charAt(0) !== "-" }

// A finite number with no fractional part.
function _isWholeNumber(v) { return _isFiniteNumber(v) && Math.floor(v) === v }

// cardMap[id] when cardMap is an object that owns the string key id and the
// entry is an object, else null. Inherited keys never count.
function _ownCard(cardMap, id) {
  if (!_isObject(cardMap) || typeof id !== "string") return null
  if (!Object.prototype.hasOwnProperty.call(cardMap, id)) return null
  return _isObject(cardMap[id]) ? cardMap[id] : null
}

// A fresh plan the dialog may start.
function _offeredPlan(level, command, flags) {
  return { command: command, flags: flags, level: level, offered: true, reason: "", suggest: null }
}

// A fresh plan the dialog must refuse, with the sentence that says why.
function _refusedPlan(level, reason, suggest) {
  return { command: "", flags: [], level: level, offered: false, reason: reason, suggest: suggest }
}

// What the dispatch dialog may start for card. "board" is the whole board;
// otherwise card is an unlit card: depth 0 milestone (--milestone), 1 story
// (--story), 2+ subtask (--card). A finished card is refused at every level.
// cardMap is accepted and not read. Decision order and sentences are pinned in
// docs/superpowers/specs/1-1-runs-js-5eb7ec0c.md and
// docs/superpowers/specs/1-2-runs-js-the-story-a2a74eda.md.
function dispatchPlan(card, cardMap) {
  if (card === "board") return _offeredPlan("board", "board", ["--board"])
  if (!_isObject(card) || !_isDispatchId(card.id)) return _refusedPlan("", _DISPATCH_NO_CARD, null)
  if (!_isWholeNumber(card.depth) || card.depth < 0) return _refusedPlan("", _DISPATCH_UNKNOWN_LEVEL, null)
  var level = card.depth === 0 ? "milestone" : (card.depth === 1 ? "story" : "subtask")
  if (Board.isFinishedStatus(card.status)) return _refusedPlan(level, "The card is " + card.status, null)
  if (level === "milestone") return _offeredPlan("milestone", "milestone", ["--milestone", card.id])
  if (level === "story") return _offeredPlan("story", "story", ["--story", card.id])
  return _offeredPlan("subtask", "card", ["--card", card.id])
}

// The milestone card whose title names the branch prefix: card itself at depth
// 0, else the first card with no parentId (null, undefined or "") reached by
// following parentId through cardMap's own keys. The walk trusts parentId, not
// depth. A missing link, a non-string parentId, a non-object entry or a cycle
// (an id seen twice) gives null, as does no cardMap.
function _milestoneOf(card, cardMap) {
  if (!_isObject(card)) return null
  if (card.depth === 0) return card
  if (!_isObject(cardMap)) return null
  var seen = []
  var current = card
  while (true) {
    var parentId = current.parentId
    if (parentId === null || parentId === undefined || parentId === "") return current
    if (seen.indexOf(parentId) >= 0) return null
    seen.push(parentId)
    current = _ownCard(cardMap, parentId)
    if (current === null) return null
  }
}


// The milestone {id, title}, fresh, of the card _milestoneOf reaches from
// card: card itself at depth 0, a story's parent, a subtask's root. null when
// the walk gives null, the card reached does not have depth exactly 0, or its
// id is not a dispatch id. title is the card's title when it is a string, else "".
function dispatchMilestone(card, cardMap) {
  var milestone = _milestoneOf(card, cardMap)
  if (milestone === null || milestone.depth !== 0 || !_isDispatchId(milestone.id)) return null
  return { id: milestone.id, title: _stringOr(milestone.title) }
}

// The dispatch dialog's target text: `Whole board` for "board"; `No card`
// for a non-object card or one without a dispatch id; else, with T the
// card's title (a string, else ""), `Milestone "T"` at depth 0, `Story "T"
// (milestone "M")` at depth 1 with M dispatchMilestone's title (`Story "T"`
// when it is null), `Subtask "T"` at a whole depth >= 2, and `"T"` for any
// other depth. The card's status is not read.
function dispatchLabel(card, cardMap) {
  if (card === "board") return "Whole board"
  if (!_isObject(card) || !_isDispatchId(card.id)) return "No card"
  var title = _stringOr(card.title)
  if (card.depth === 0) return "Milestone \"" + title + "\""
  if (card.depth === 1) {
    var milestone = dispatchMilestone(card, cardMap)
    return milestone !== null ? "Story \"" + title + "\" (milestone \"" + milestone.title + "\")" : "Story \"" + title + "\""
  }
  if (_isWholeNumber(card.depth) && card.depth >= 2) return "Subtask \"" + title + "\""
  return "\"" + title + "\""
}

// The dispatch dialog's step-2 rows for one project's unlit tree:
// { key, level, card, label, depth }. roots: unlit tree's top-level cards after
// Board.indexTree; cardMap: its {id: card} map, passed to dispatchPlan and
// dispatchLabel and not read otherwise.
// Row 0 is always { key: "board", level: "board", card: "board", label:
// "Whole board", depth: 0 }. Then the forest depth-first, pre-order, roots and
// children in array order (non-array roots or children count as none). A node
// that is not a plain object gives no row and no children; a node object
// reached again is skipped with its subtree. A node gives a row when
// dispatchPlan offers it at level milestone or story, or at level subtask with
// status exactly "todo", and no earlier row has its id. Children are walked
// whether or not their parent gives a row.
// key "card:" + id; level the plan's level; card the node itself; label
// dispatchLabel(card, cardMap); depth the card's depth.
// Returns new rows in a new array. Never mutates, never throws.
function dispatchTargets(roots, cardMap) {
  var rows = [{ key: "board", level: dispatchPlan("board").level, card: "board", label: dispatchLabel("board"), depth: 0 }]
  var visited = []
  var ids = []
  var stack = _arrayOr(roots).slice().reverse()
  while (stack.length > 0) {
    var card = stack.pop()
    if (!_isObject(card) || visited.indexOf(card) >= 0) continue
    visited.push(card)
    var children = _arrayOr(card.children)
    for (var i = children.length - 1; i >= 0; i--) stack.push(children[i])
    var plan = dispatchPlan(card, cardMap)
    if (!plan.offered || (plan.level === "subtask" && card.status !== "todo")) continue
    if (ids.indexOf(card.id) >= 0) continue
    ids.push(card.id)
    rows.push({ key: "card:" + card.id, level: plan.level, card: card, label: dispatchLabel(card, cardMap), depth: card.depth })
  }
  return rows
}

// The branch-prefix stem of a milestone title: lower-case [a-z0-9] tokens; a
// first token like "m3" (letters then digits) is the stem, else the first three
// tokens joined by "-", cut to 24 characters, without a trailing "-".
function _stemOf(title) {
  var words = _textOf(title).split(/\s+/)
  var tokens = []
  for (var i = 0; i < words.length; i++) {
    var token = words[i].toLowerCase().replace(/[^a-z0-9]/g, "")
    if (token !== "") tokens.push(token)
  }
  if (tokens.length === 0) return ""
  if (/^[a-z]+[0-9]+$/.test(tokens[0])) return tokens[0]
  return tokens.slice(0, 3).join("-").slice(0, 24).replace(/-+$/, "")
}

// v trimmed when it is a string, else "".
function _trimmedOr(v) { return typeof v === "string" ? v.trim() : "" }

// The first entry of history that is a non-blank string, trimmed; "" when
// history is not an array or has none.
function _historyPrefix(history) {
  var list = _arrayOr(history)
  for (var i = 0; i < list.length; i++) {
    var prefix = _trimmedOr(list[i])
    if (prefix !== "") return prefix
  }
  return ""
}

// The trimmed branch_prefix of the newest run in runs (newest first, see
// _isNewer) whose milestone_id is key and whose branch_prefix is a non-blank
// string; "" when runs is not an array or has none.
function _runPrefix(runs, key) {
  var list = _arrayOr(runs)
  var newest = -1
  for (var i = 0; i < list.length; i++) {
    var run = list[i]
    if (!_isObject(run) || run.milestone_id !== key || _trimmedOr(run.branch_prefix) === "") continue
    if (newest < 0 || _isNewer(run, i, list[newest], newest)) newest = i
  }
  return newest < 0 ? "" : _trimmedOr(list[newest].branch_prefix)
}

// map's own entry for key, trimmed, when map is an object and the entry a
// string; else "". Inherited keys never count.
function _mapPrefix(map, key) {
  if (!_isObject(map) || !Object.prototype.hasOwnProperty.call(map, key)) return ""
  return _trimmedOr(map[key])
}

// The prefix default for milestone (a card, or null when the card's milestone
// is unknown): "" for null; else the first non-blank of, in order, the newest
// run of the milestone (_runPrefix), settings.prefixByMilestone's own entry for
// the milestone's id (both only when that id is a non-empty string), the first
// prefix of settings.prefixHistory, and the stem of milestone's title.
function _defaultPrefix(milestone, settings, runs) {
  if (milestone === null) return ""
  var key = milestone.id
  if (typeof key === "string" && key !== "") {
    var fromRun = _runPrefix(runs, key)
    if (fromRun !== "") return fromRun
    var fromMap = _mapPrefix(settings.prefixByMilestone, key)
    if (fromMap !== "") return fromMap
  }
  var fromHistory = _historyPrefix(settings.prefixHistory)
  return fromHistory !== "" ? fromHistory : _stemOf(milestone.title)
}

// The dispatch form's starting values. project is {defaultBranch, settings}
// with settings as get-run-settings returns it; runs is the Runs snapshot
// (normalizeRun output, newest first), [] when not an array; any part may be
// missing. base is the trimmed default branch (no fallback: the caller
// resolves it). prefix is "" when the card's milestone is unknown, else the
// first non-blank, trimmed, of: the branch_prefix of the newest run whose
// milestone_id is the milestone's id; settings.prefixByMilestone's own entry
// for that id; the first entry of settings.prefixHistory; the stem of the
// milestone's title. verify is the stored non-blank commands verbatim,
// parallelism the stored whole number >= 1 else 4. The opt-out from
// verification is never pre-ticked.
function dispatchDefaults(project, card, cardMap, runs) {
  var p = _isObject(project) ? project : {}
  var settings = _isObject(p.settings) ? p.settings : {}
  var milestone = _milestoneOf(card, cardMap)
  var stored = _arrayOr(settings.verify)
  var verify = []
  for (var i = 0; i < stored.length; i++) {
    if (typeof stored[i] === "string" && stored[i].trim() !== "") verify.push(stored[i])
  }
  var parallelism = settings.parallelism
  return {
    allowNoVerification: false,
    base: typeof p.defaultBranch === "string" ? _textOf(p.defaultBranch) : "",
    parallelism: _isWholeNumber(parallelism) && parallelism >= 1 ? parallelism : 4,
    prefix: _defaultPrefix(milestone, settings, runs),
    verify: verify
  }
}


// ---- Dispatch form and preview (S3 1.2) --------------------------------------------------
//
// The dispatch form's own checks, and the one-line summary of an `unlit run
// --dry-run` payload (the envelope's data, milestone, story or board). Pure and
// never throwing, like the rest of this file. Rules, sentences and payload
// shapes are pinned in docs/superpowers/specs/1-2-runs-js-45cc9067.md and
// docs/superpowers/specs/1-2-runs-js-the-story-a2a74eda.md.

var _DISPATCH_PREFIX_EMPTY = "Enter a branch prefix"
var _DISPATCH_VERIFY_MISSING = "Add a verify command or choose to run without verification"
var _DISPATCH_PARALLELISM_INVALID = "Parallelism must be a whole number of at least 1"

// A fresh form error.
function _formError(field, message) { return { field: field, message: message } }

// The form's failed rules, in order prefix, verify, parallelism; ok when none
// failed. form has dispatchDefaults' keys; a non-object form is read as {}.
// prefix must be a non-blank string; verify needs one non-blank string command
// unless allowNoVerification is exactly true; parallelism must be a whole
// number >= 1. base is not checked: unlit refuses a bad one through the preview.
function validateDispatch(form) {
  var f = _isObject(form) ? form : {}
  var errors = []
  if (typeof f.prefix !== "string" || f.prefix.trim() === "") errors.push(_formError("prefix", _DISPATCH_PREFIX_EMPTY))
  var commands = _arrayOr(f.verify)
  var count = 0
  for (var i = 0; i < commands.length; i++) {
    if (typeof commands[i] === "string" && commands[i].trim() !== "") count++
  }
  if (count === 0 && f.allowNoVerification !== true) errors.push(_formError("verify", _DISPATCH_VERIFY_MISSING))
  if (!(_isWholeNumber(f.parallelism) && f.parallelism >= 1)) errors.push(_formError("parallelism", _DISPATCH_PARALLELISM_INVALID))
  return { errors: errors, ok: errors.length === 0 }
}


// "<n> <singular>" when n is exactly 1, else "<n> <plural>".
function _countOf(n, singular, plural) { return n + " " + (n === 1 ? singular : plural) }

// The object entries of list, fresh; [] when list is not an array.
function _objectsOf(list) {
  var a = _arrayOr(list)
  var out = []
  for (var i = 0; i < a.length; i++) {
    if (_isObject(a[i])) out.push(a[i])
  }
  return out
}

// How many subtasks a milestone dry-run plan would dispatch: the object entries
// of levels[].stories[].subtasks, skipping non-object levels and stories. A
// non-object plan, and already_done, count nothing.
function _planSubtasks(plan) {
  if (!_isObject(plan)) return 0
  var count = 0
  var levels = _objectsOf(plan.levels)
  for (var i = 0; i < levels.length; i++) {
    var stories = _objectsOf(levels[i].stories)
    for (var j = 0; j < stories.length; j++) count += _objectsOf(stories[j].subtasks).length
  }
  return count
}

// The fresh result for a payload previewSummary cannot read.
function _unreadablePreview() { return { board: false, integrate: "", summary: "" } }

// The first object subtask of a dry-run plan, walking object levels, then
// object stories, then object subtasks, in order; null when there is none.
function _firstPlanSubtask(plan) {
  var levels = _objectsOf(plan.levels)
  for (var i = 0; i < levels.length; i++) {
    var stories = _objectsOf(levels[i].stories)
    for (var j = 0; j < stories.length; j++) {
      var subtasks = _objectsOf(stories[j].subtasks)
      if (subtasks.length > 0) return subtasks[0]
    }
  }
  return null
}

// The story preview of a readable `unlit run --story --dry-run` payload: "<S>
// subtask(s)", then " \u00b7 rooted on <base>" when the first object subtask's
// base is a non-blank string (trimmed); "Nothing left to run" when S is 0.
// integrate, already_done and board are not read.
function _storyPreview(plan) {
  var count = _planSubtasks(plan)
  if (count === 0) return { board: false, integrate: "", summary: "Nothing left to run" }
  var first = _firstPlanSubtask(plan)
  var base = first !== null && typeof first.base === "string" ? _textOf(first.base) : ""
  var summary = _countOf(count, "subtask", "subtasks")
  if (base !== "") summary += " \u00b7 rooted on " + base
  return { board: false, integrate: "", summary: summary }
}

// The dispatch dialog's preview lines for `unlit run --dry-run` data (never the
// {ok, data} envelope). level is the target's level: exactly "story" gives the
// story preview ("<S> subtask(s) \u00b7 rooted on <base>", or "Nothing left to
// run"; never an Integrate line, a done count or board true). Any other level
// reads the payload: a board payload (board exactly true) gives "<N>
// milestone(s), <M> subtask(s)" and no Integrate line; a milestone payload
// gives "<L> level(s) \u00b7 <S> subtask(s)", then " \u00b7 <D> stor(y|ies) already
// done" when D > 0, and "Integrate \u2192 <branch>" when integrate.branch is a
// non-blank string. Only subtasks listed in levels count. No array levels
// means unreadable at every level: board false and both lines "".
function previewSummary(dryRunData, level) {
  if (!_isObject(dryRunData) || !Compat.isArray(dryRunData.levels)) return _unreadablePreview()
  if (level === "story") return _storyPreview(dryRunData)
  var levels = _objectsOf(dryRunData.levels)
  if (dryRunData.board === true) {
    var milestones = 0
    var boardSubtasks = 0
    for (var i = 0; i < levels.length; i++) {
      var entries = _objectsOf(levels[i].milestones)
      milestones += entries.length
      for (var j = 0; j < entries.length; j++) boardSubtasks += _planSubtasks(entries[j].plan)
    }
    return {
      board: true,
      integrate: "",
      summary: _countOf(milestones, "milestone", "milestones") + ", " + _countOf(boardSubtasks, "subtask", "subtasks")
    }
  }
  var summary = _countOf(levels.length, "level", "levels") + " \u00b7 " +
                _countOf(_planSubtasks(dryRunData), "subtask", "subtasks")
  var finished = _objectsOf(dryRunData.already_done)
  var done = 0
  for (var k = 0; k < finished.length; k++) {
    if (finished[k].kind === "story") done++
  }
  if (done > 0) summary += " \u00b7 " + _countOf(done, "story", "stories") + " already done"
  var integrate = dryRunData.integrate
  var branch = _isObject(integrate) && typeof integrate.branch === "string" ? _textOf(integrate.branch) : ""
  return { board: false, integrate: branch !== "" ? "Integrate \u2192 " + branch : "", summary: summary }
}

// ---- Store helpers (split-runstore 2.1) --------------------------------------------------

// The first entry of `runs`, in order, that is truthy and whose `id` is ===
// `id`; null when there is none or `runs` is not an array. The entry itself,
// not a copy.
function runById(runs, id) {
  if (!Compat.isArray(runs)) return null
  for (var i = 0; i < runs.length; i++) {
    if (runs[i] && runs[i].id === id) return runs[i]
  }
  return null
}

// `run.project.root` when `run` is a non-null object whose `project` is a
// non-null object whose `root` is a string (returned as it is, so "" stays
// ""); "" otherwise.
function runRoot(run) {
  var p = run !== null && typeof run === "object" ? run.project : null
  if (p === null || typeof p !== "object" || typeof p.root !== "string") return ""
  return p.root
}

// Whether `map` has `key` as an own property; false for a null or undefined map.
function hasKey(map, key) {
  if (map === null || map === undefined) return false
  return Object.prototype.hasOwnProperty.call(map, key)
}

// A new plain object with every own enumerable key of `map` and its value
// (a shallow copy); {} for null or undefined.
function copyMap(map) {
  var out = {}
  for (var key in map) {
    if (hasKey(map, key)) out[key] = map[key]
  }
  return out
}

// The registry's usable entries, {root, name}, in registry order: an object
// whose root is a non-empty string not starting with "-" (runs-snapshot-all.py
// refuses any other), each root once, at its first position with its first
// name. [] when `projectRoots` has no numeric length.
function usableRoots(projectRoots) {
  var list = projectRoots
  var n = list !== null && typeof list === "object" && typeof list.length === "number" ? list.length : 0
  var out = []
  var seen = {}
  for (var i = 0; i < n; i++) {
    var p = list[i]
    if (p === null || typeof p !== "object" || Compat.isArray(p)) continue
    var root = p.root
    if (typeof root !== "string" || root === "" || root.charAt(0) === "-" || hasKey(seen, root)) continue
    seen[root] = true
    out.push({ root: root, name: p.name })
  }
  return out
}

// The form's verify commands that are non-blank strings, verbatim, in order;
// [] when form.verify is not an array.
function verifyCommands(form) {
  var list = form !== null && typeof form === "object" && Compat.isArray(form.verify) ? form.verify : []
  return list.filter(function(c) { return typeof c === "string" && c.trim() !== "" })
}

// A fresh {milestone id: prefix} map: stored's own entries when stored is
// an object that is not an array, then entry's, which override them, as
// set-run-settings merges prefixByMilestone.
function mergedPrefixes(stored, entry) {
  var merged = stored !== null && typeof stored === "object" && !Compat.isArray(stored) ? copyMap(stored) : {}
  for (var id in entry) merged[id] = entry[id]
  return merged
}
