// tests/ui/components/tst_run_rollup_bar.qml
// ui/components/RunRollupBar.qml: what a run does with a milestone or a story, in
// words: its state first, in that state's colour, then the cards that need the
// user, the done and the pending ones; nothing at all for neither.
import QtQuick
import QtTest
import "../../helpers/find.js" as H
import "../../../ui/components" as UI
import "../../../ui/theme" as T

TestCase {
  id: tc
  name: "RunRollupBar"
  when: windowShown
  visible: true
  width: 400; height: 200

  T.Theme { id: testTheme; foreground: "#eeeeee"; dim: "#777777"; urgent: "#ff3300" }
  Component { id: barC; UI.RunRollupBar {} }

  function make(rollup, state) {
    var bar = createTemporaryObject(barC, tc, { theme: testTheme, rollup: rollup, state: state || "" })
    wait(30)
    return bar
  }
  // The words shown, in the order they are drawn.
  function words(bar) {
    return ["runRollupState", "runRollupEscalated", "runRollupDone", "runRollupPending"].map(function(n) { return H.find(bar, n) })
      .filter(function(t) { return t.visible }).sort(function(a, b) { return a.x - b.x }).map(function(t) { return t.text }).join("|")
  }

  function test_words_data() {
    return [
      { tag: "running", r: { running: 1, done: 3, pending: 2, total: 6 }, s: "running", want: "running|3 done|2 pending" },
      { tag: "several running", r: { running: 2, total: 2 }, s: "running", want: "2 running" },
      { tag: "running with one in trouble", r: { running: 1, escalated: 1, total: 2 }, s: "running", want: "running|1 needs you" },
      { tag: "paused, though a card row still reads started", r: { running: 1, pending: 2, total: 3 }, s: "paused", want: "paused|2 pending" },
      { tag: "needs you", r: { escalated: 1, done: 1, total: 2 }, s: "escalated", want: "needs you|1 done" },
      { tag: "several need you", r: { escalated: 2, total: 2 }, s: "escalated", want: "2 need you" },
      { tag: "its process is gone", r: { running: 1, total: 1 }, s: "dead", want: "stopped" },
      { tag: "a finished run", r: { done: 4, total: 4 }, s: "", want: "4 done" },
      { tag: "a state without counts", r: null, s: "running", want: "running" },
      { tag: "garbage counts", r: { running: "2", done: Infinity, pending: 1, total: 4 }, s: "", want: "1 pending" }]
  }
  function test_words(d) {
    var bar = make(d.r, d.s)
    compare(bar.visible, true)
    compare(words(bar), d.want)
  }

  function test_nothing_to_say_hides_the_bar_data() {
    return [{ tag: "null", r: null }, { tag: "zero", r: { done: 0, total: 0 } }, { tag: "empty", r: {} },
            { tag: "a string", r: "garbage" }, { tag: "a numeric string total", r: { done: 1, total: "4" } }]
  }
  function test_nothing_to_say_hides_the_bar(d) { compare(make(d.r).visible, false) }

  function test_each_word_has_its_states_colour() {
    var all = { running: 1, escalated: 1, done: 1, pending: 1, total: 4 }
    var bar = make(all, "running")
    verify(Qt.colorEqual(H.find(bar, "runRollupState").color, testTheme.running))
    verify(Qt.colorEqual(H.find(bar, "runRollupEscalated").color, testTheme.urgent))
    verify(Qt.colorEqual(H.find(bar, "runRollupDone").color, testTheme.dim), "what is done recedes")
    verify(Qt.colorEqual(H.find(bar, "runRollupPending").color, testTheme.dim))
    verify(Qt.colorEqual(H.find(make(all, "paused"), "runRollupState").color, testTheme.paused))
    verify(Qt.colorEqual(H.find(make(all, "escalated"), "runRollupState").color, testTheme.urgent))
    var own = createTemporaryObject(barC, tc, { rollup: all, state: "escalated" })
    verify(Qt.colorEqual(H.find(own, "runRollupState").color, own.palette.urgent), "no theme handed down: its own")
  }
}
