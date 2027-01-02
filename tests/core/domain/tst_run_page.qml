// tests/core/domain/tst_run_page.qml
// What Run detail says about a run (core/domain/runPage.js): times, parts, the
// "Now" box, the rows the keyboard walks. Real runs come from the captures.
import QtQuick
import QtTest
import "../../../core/domain/runPage.js" as P
import "../../../core/domain/runs.js" as Runs
import "../../helpers/amFixtures.js" as F

TestCase {
  name: "DomainRunPage"

  readonly property real t0: Date.parse("2026-10-08T10:00:00Z")
  function iso(minutes) { return new Date(t0 + minutes * 60000).toISOString() }
  function agent(name, status, from, to, tries) {
    return { name: name, kind: "agent", status: status, started_at: iso(from), ended_at: to === null ? null : iso(to), attempts: tries }
  }
  function step(name, status, from, to, detail) {
    return { name: name, kind: "deterministic", status: status, started_at: iso(from), ended_at: to === null ? null : iso(to),
             detail: detail === undefined ? null : detail, attempts: [] }
  }
  function ok(n, minutes) { return { n: n, status: "ok", duration: minutes * 60 } }
  function card(id, status, phases) { return { card_id: id, status: status, phases: phases || [] } }
  function run(status, cards, extra) {
    var r = { id: "r1", status: status, started_at: iso(0), lease: status === "started" ? { live: true } : null, rows: [],
              tree: { stories: [{ card_id: "s1", status: "started", subtasks: cards.map(function(c) { return c.card_id }) }], subtasks: cards } }
    if (extra) r.tree.stories.push(extra)
    return r
  }
  function title(id) { return "T " + id }
  function real(name) {
    var f = F.load(name)
    return Runs.normalizeRun({ row: f._am_runs_row || {}, status: f.data })
  }

  function test_times_read_as_words_data() {
    return [{ tag: "none", ms: -1, text: "" }, { tag: "nan", ms: NaN, text: "" }, { tag: "short", ms: 20000, text: "under 1 min" },
            { tag: "minutes", ms: 47 * 60000, text: "47 min" }, { tag: "hours", ms: 306 * 60000, text: "5 h 06 min" }]
  }
  function test_times_read_as_words(d) { compare(P.timeText(d.ms), d.text) }

  function test_a_leading_card_code_goes_and_a_plain_word_stays_data() {
    return [{ tag: "WAW-C-2b lines are seen", to: "lines are seen" }, { tag: "WAW.A The trial", to: "The trial" },
            { tag: "WG1-A-1 one stream", to: "one stream" }, { tag: "4.2: The list", to: "The list" }, { tag: "S3 4.2 The list", to: "S3 4.2 The list" },
            { tag: "Re-export the names", to: "Re-export the names" }, { tag: "UI-fix the bar", to: "UI-fix the bar" },
            { tag: "WAW-C-2b", to: "WAW-C-2b" }, { tag: "…b5ba34f8", to: "…b5ba34f8" }]
  }
  function test_a_leading_card_code_goes_and_a_plain_word_stays(d) { compare(P.plainTitle(d.tag), d.to) }

  function test_the_trail_names_a_run_by_its_code() {
    compare(P.crumb("WAW: The window"), "WAW")
    compare(P.crumb("The window"), "The window")
  }

  // unlit overwrites a phase's start on a resume; the attempts keep their own time.
  function test_a_pause_between_two_tries_is_not_work() {
    var p = agent("implement", "done", 100, 113, [{ n: 1, status: "harness_error", duration: 1800 }, ok(2, 13)])
    compare(P.phaseMs(p, t0), 43 * 60000)
  }
  function test_a_step_at_work_counts_up_to_now() {
    compare(P.phaseMs(step("verify", "started", 10, null), t0 + 14 * 60000), 4 * 60000)
    compare(P.phaseMs(step("verify", "started", 10, null), 0), 0, "no clock, no guess")
    compare(P.phaseMs(agent("implement", "started", 50, null, [ok(1, 30), { n: 2, status: "started", duration: null }]), t0 + 55 * 60000),
            35 * 60000, "a try from before a pause is added")
    compare(P.phaseMs(agent("implement", "started", 10, null, [ok(1, 30), { n: 2, status: "started", duration: null }]), t0 + 50 * 60000),
            40 * 60000, "one inside the same stretch is not counted twice")
  }

  function test_a_cards_time_falls_into_four_parts_and_the_books_are_left_out() {
    var m = P.model(run("done", [card("a", "done", [step("worktree", "done", 0, 1), agent("explore", "done", 1, 3, [ok(1, 2)]),
      agent("plan", "done", 3, 6, [ok(1, 3)]), step("docs_commit", "done", 6, 7), agent("implement", "done", 7, 17, [ok(1, 10)]),
      agent("review", "done", 17, 21, [ok(1, 4)]), step("verify", "done", 21, 27), step("mark_done", "done", 27, 28)])]), 0)
    var c = m.cards[0]
    compare(JSON.stringify(c.parts), JSON.stringify({ plan: 300000, build: 600000, review: 240000, test: 360000 }))
    compare(c.ms, 25 * 60000)
    compare(c.steps.map(function(s) { return s.phase }).join(","), "explore,plan,implement,review,verify")
    compare(m.scaleMs, c.ms)
  }

  function test_a_bookkeeping_step_shows_only_when_it_fails() {
    var c = P.model(run("escalated", [card("a", "escalated", [step("worktree", "failed", 0, 1, "no room on the disk")])]), 0).cards[0]
    compare(c.steps.length, 1)
    compare(c.steps[0].phase, "worktree")
    compare(c.opens.phase, "worktree")
  }

  function test_the_time_left_is_the_average_of_the_done_times_the_rest() {
    var done = [card("a", "done", [agent("plan", "done", 0, 30, [ok(1, 30)])]), card("b", "done", [agent("plan", "done", 30, 40, [ok(1, 10)])])]
    var rest = [card("c", "started", [agent("plan", "started", 40, null, [{ n: 1, status: "started" }])]), card("d", "pending")]
    var r = run("started", done.concat(rest)), now = t0 + 45 * 60000
    compare(P.leftMs(P.model(r, now)), 40 * 60000)
    compare(P.clockText(r, P.model(r, now), now, ""), "45 min so far, about 40 min left")
    var early = run("started", done.slice(0, 1).concat(rest))
    compare(P.leftMs(P.model(early, now)), -1, "one done card is no average")
    compare(P.clockText(early, P.model(early, now), now, ""), "45 min so far")
    compare(P.leftMs(P.model(run("started", done), now)), -1, "nothing left")
    compare(P.leftMs(P.model(run("stopped", done.concat(rest)), now)), -1, "a paused run gets nowhere by itself")
  }

  function test_the_end_is_the_events_word_else_the_last_step() {
    var r = run("done", [card("a", "done", [agent("plan", "done", 0, 30, [ok(1, 30)])])])
    compare(P.elapsedMs(r, t0 + 9e9, iso(41)), 41 * 60000)
    compare(P.elapsedMs(r, t0 + 9e9, ""), 30 * 60000)
    compare(P.clockText(r, P.model(r, 0), 0, iso(41)), "41 min in all")
  }

  function entry(r, now) { return P.now(r, P.model(r, now || 0), title) }

  function test_now_names_every_card_at_work() {
    var r = run("started", [card("a", "started", [step("verify", "started", 0, null)]),
                            card("b", "started", [agent("implement", "started", 2, null, [ok(1, 1), { n: 2, status: "started" }])]), card("c", "pending")])
    var e = entry(r, t0 + 7 * 60000)
    compare(e.map(function(x) { return x.title + "|" + x.right }).join(" ; "), "T a|testing, 7 min ; T b|building, try 2, 5 min")
    compare(JSON.stringify(P.liveSteps(r, 3)), JSON.stringify([{ card_id: "a", phase: "verify", attempt: 0, step: true },
                                                               { card_id: "b", phase: "implement", attempt: 2 }]))
    compare(P.liveSteps(r, 1).length, 1)
  }
  function test_now_says_when_a_card_waits_for_its_turn() {
    var r = run("started", [card("a", "started", [step("verify", "started", 0, null, "waiting for a gate slot: 1 running, limit 1 (memory)")])])
    compare(entry(r, t0 + 3 * 60000)[0].right, "waiting for its turn to test, 3 min")
    compare(P.liveSteps(r, 3).length, 0, "it writes nothing yet")
    compare(entry(run("started", [card("a", "pending")]))[0].title, "Between two cards")
  }
  function test_a_card_that_needs_the_user_comes_first_even_while_others_work() {
    var r = run("started", [card("a", "started", [step("verify", "started", 0, null)]),
                            card("b", "escalated", [Object.assign(step("verify", "failed", 0, 1), { detail: "tests red" })])])
    var e = entry(r, t0)
    compare(e[0].cardId, "b")
    compare(e[0].urgent, true)
    compare(e[0].right, "stopped while testing")
    compare(e[0].sentence, "tests red")
    compare(e[1].urgent, false)
  }
  function test_now_for_runs_that_do_not_run() {
    var cards = [card("a", "started", [agent("implement", "started", 0, null, [{ n: 1, status: "started" }])])]
    compare(entry(run("stopped", cards))[0].title, "Paused")
    compare(entry(run("canceled", cards))[0].title, "Cancelled")
    compare(entry(run("done", cards))[0].title, "Finished")
    var dead = run("started", cards); dead.lease = null
    compare(entry(dead)[0].title + "|" + entry(dead)[0].right + "|" + entry(dead)[0].urgent, "T a|stopped while building|true")
    compare(entry(run("escalated", [card("a", "done")]))[0].urgent, true, "a stop that names no card still asks for the user")
    compare(entry(null)[0].title, "The run's state is unknown")
  }

  function test_the_reason_is_one_sentence_data() {
    return [
      { tag: "tests", from: "phase 'verify' gate 'verification_passed_gate' failed: blocked=verification, detail=verification failed: nice uv run pytest -q — exit 1 — 7 failed, 6501 passed, 82 warnings in 171.18s (0:02:51)",
        to: "The tests failed: 7 failed, 6501 passed, 82 warnings." },
      { tag: "tests without a tail", from: "verification failed: ruff check . — exit 1", to: "The tests failed." },
      { tag: "first sentence", from: "phase 'x' gate 'y' failed: blocked=validation, detail=No rule exists (I7). The owner must choose.", to: "No rule exists (I7)." },
      { tag: "a dot inside a name", from: "Cannot read runs.db here", to: "Cannot read runs.db here" },
      { tag: "none", from: "", to: "unlit recorded no reason." }]
  }
  function test_the_reason_is_one_sentence(d) { compare(P.reasonText(d.from, ""), d.to) }
  function test_a_long_reason_is_cut() {
    var words = ""; for (var i = 0; i < 90; i++) words += "word "
    verify(P.reasonText(words, "").length <= 221)
    compare(P.reasonText("", "harness_error"), "The step stopped without a result.")
  }

  function test_the_useful_lines_are_results_before_noise() {
    var log = "==> uv run pytest (exit 0)\nbringing up nodes...\n......  [ 50%]\n..... [100%]\n===== 34706 passed in 141.08s =====\n\ncounterpart read 19 sources\n"
    compare(P.usefulLines(log, 2).join("|"), "34706 passed in 141.08s")
    compare(P.usefulLines("12 passed in 1s\n....F. [ 61%]\n", 2).join("|"), "12 passed in 1s|61 % of these tests")
    compare(P.usefulLines("one\n\ntwo\nthree\n", 2).join("|"), "two|three")
    compare(P.usefulLines("", 2).length, 0)
    compare(P.usefulLines(null, 2).length, 0)
  }

  function test_the_rows_are_the_cards_and_the_open_ones_steps() {
    var joined = { card_id: "integrate", status: "done", tip_branch: "x-integrate", subtasks: ["s1"],
                   steps: [card("s1", "done", [agent("resolve", "done", 40, 42, [ok(1, 2)]), step("verify", "done", 42, 50)])] }
    var r = run("done", [card("a", "done", [agent("plan", "done", 0, 30, [ok(1, 30)])]), card("b", "done", [])], joined)
    function ids(open) { return P.rows(r, open).map(function(x) { return x.section + ":" + x.id }).join(",") }
    compare(ids(""), "card:a,card:b,card:integrate")
    compare(ids("a"), "card:a,step:a/plan/1,card:b,card:integrate")
    compare(ids("integrate"), "card:a,card:b,card:integrate,step:s1/resolve/1,step:s1/verify/step")
    compare(P.rowOf(r, "s1"), "integrate", "the orchestrator's own work belongs to its row")
    compare(P.rowOf(r, "a"), "a")
    compare(P.model(r, 0).total, 2, "joining is not a card")
    compare(P.branchToMerge(r), "x-integrate")
    compare(P.opensOn(r, "b"), null)
    compare(P.opensOn(r, "integrate").phase, "resolve")
  }

  function test_the_captured_runs_data() {
    return [{ tag: "status-done.json", state: "done", done: 10, total: 10 }, { tag: "status-started.json", state: "running", done: 3, total: 8 },
            { tag: "status-escalated.json", state: "escalated" }, { tag: "status-escalated-integrate.json", state: "escalated", done: 2, total: 2 },
            { tag: "status-done-integrate.json", state: "done", done: 2, total: 2 }]
  }
  function test_the_captured_runs(d) {
    var r = real(d.tag)
    if (d.tag === "status-started.json") r.lease = { live: true }
    var m = P.model(r, Date.now())
    compare(m.state, d.state)
    if (d.total !== undefined) compare(P.doneText(m), d.done + " of " + d.total + " cards done")
    var e = P.now(r, m, title)
    verify(e.length > 0 && e[0].title !== "")
    compare(e[0].urgent, d.state === "escalated")
    if (d.tag === "status-escalated-integrate.json") {
      // This capture's status has no integrate story: the box can only say so.
      compare(e[0].cardId, "")
      compare(e[0].sentence, "Every card is done. It stopped after them, and unlit names no step for it.")
    }
  }

  function test_a_failed_join_is_named_and_opens_on_its_step() {
    var joined = { card_id: "integrate", status: "escalated", subtasks: ["s1"], steps: [card("s1", "escalated", [
      agent("resolve", "done", 40, 42, [ok(1, 2)]), Object.assign(step("verify", "failed", 42, 50), { detail: "verification failed: pytest — exit 1 — 7 failed" })])] }
    var r = run("escalated", [card("a", "done")], joined)
    var e = entry(r)
    compare(e[0].cardId + "|" + e[0].right + "|" + e[0].sentence, "integrate|stopped while testing|The tests failed: 7 failed.")
    compare(JSON.stringify(Runs.stopReport(r).attempt), JSON.stringify({ card_id: "s1", phase: "verify", attempt: 0, step: true }))
    compare(Runs.stopReport(r).detail, "verification failed: pytest — exit 1 — 7 failed")
  }

  function test_nothing_throws_on_garbage() {
    var bad = [null, undefined, 5, "x", {}, { tree: 5 }, { status: "started", lease: { live: true }, tree: { stories: [null, 5], subtasks: [null, { card_id: "a", phases: [null, 7, { name: 4 }, { name: "plan", attempts: "x" }] }] } }]
    bad.forEach(function(r) {
      var m = P.model(r, 1000)
      P.now(r, m, title); P.rows(r, "a"); P.clockText(r, m, 1000, null); P.branchToMerge(r); P.liveSteps(r, 3); P.opensOn(r, "a"); P.rowOf(r, "a"); P.retries(m, title)
    })
  }
}
