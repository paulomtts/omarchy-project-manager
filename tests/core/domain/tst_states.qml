// tests/core/domain/tst_states.qml
// core/domain/states.js: the one colour, word and sign of every state.
import QtQuick
import QtTest
import "../../../core/domain/states.js" as States
import "../../../core/domain/board.js" as Board

TestCase {
  name: "DomainStates"
  property var theme: ({ running: "#010101", paused: "#020202", urgent: "#030303", dim: "#040404" })

  function test_every_run_state_data() {
    return [{ tag: "running", word: "running", color: "#010101" }, { tag: "started", word: "running", color: "#010101" },
            { tag: "paused", word: "paused", color: "#020202" }, { tag: "parked", word: "paused", color: "#020202" },
            { tag: "stopped", word: "paused", color: "#020202" }, { tag: "escalated", word: "needs you", color: "#030303" },
            { tag: "dead", word: "stopped", color: "#030303" }, { tag: "done", word: "done", color: "#7fb069" },
            { tag: "cancelled", word: "cancelled", color: "#040404" }, { tag: "canceled", word: "cancelled", color: "#040404" }]
  }
  function test_every_run_state(d) {
    compare(States.word(d.tag), d.word)
    compare(States.color(d.tag, theme), d.color)
    compare(States.sign(d.tag).length, 1)
  }
  function test_no_state_has_no_word_and_the_dim_colour() {
    ;["", "none", "waiting", "constructor", "__proto__", null, undefined, 5].forEach(function(s) {
      compare(States.word(s), "")
      compare(States.sign(s), "")
      compare(States.color(s, theme), "#040404")
    })
  }
  function test_a_missing_theme_still_gives_a_colour() {
    ;[null, undefined, {}, "x"].forEach(function(t) {
      compare(States.color("running", t), States.runColor("running", true))
      compare(States.color("paused", t), States.runColor("paused", true))
      verify(States.color("escalated", t) !== undefined && States.color("", t) !== undefined)
    })
    verify(States.runColor("running", false) !== States.runColor("running", true), "a light background has its own")
  }
  function test_the_board_reads_the_same_colours() {
    compare(Board.statusColor("done", "x"), States.color("done", theme))
    compare(Board.statusColor("merged", "x"), States.cardColor("merged"))
    compare(Board.statusColor("todo", "x"), "x")
    compare(Board.statusColor("constructor", "x"), "x")
  }
}
