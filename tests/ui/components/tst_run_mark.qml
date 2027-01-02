// tests/ui/components/tst_run_mark.qml
// ui/components/RunMark.qml: one card's unlit run mark as the Board and the Graph
// draw it -- a RunBadge inside the wrapper that dims it. It shows a sign, with a
// phase when it has one; nothing at all for no mark. A dimmed winner or stale data is drawn at
// half opacity by the wrapper and never pulses.
import QtQuick
import QtTest
import "../../helpers/find.js" as H
import "../../../ui/components" as UI
import "../../../ui/theme" as T

TestCase {
  id: tc
  name: "RunMark"
  when: windowShown
  visible: true
  width: 400; height: 200

  T.Theme { id: testTheme; foreground: "#eeeeee"; dim: "#777777"; urgent: "#ff3300" }

  Component { id: markC; UI.RunMark {} }

  function make(props) {
    var p = props || {}
    p.theme = testTheme
    var mark = createTemporaryObject(markC, tc, p)
    wait(30)
    return mark
  }
  // A Runs.cardRunState-shaped object.
  function st(state, opts) {
    var o = opts || {}
    return { state: state, runId: "r1", dimmed: o.dimmed === true, phase: o.phase || "", attempt: 0 }
  }
  function textOf(mark) { return H.find(mark, "runBadgeText").text }

  function test_a_subtask_shows_its_glyph_and_phase_and_pulses_while_running() {
    var mark = make({ runState: st("running", { phase: "implement" }) })
    compare(mark.objectName, "runMark")
    compare(mark.visible, true)
    compare(textOf(mark), "● implement", "its sign and its phase")
    compare(mark.opacity, 1)
    compare(H.find(mark, "runBadge").pulsing, true)
  }

  function test_a_dead_subtask_reads_dead_and_does_not_pulse() {
    var mark = make({ runState: st("dead", { phase: "review" }) })
    compare(textOf(mark), "✕ review")
    compare(H.find(mark, "runBadge").pulsing, false)
  }

  function test_nothing_to_show_hides_the_mark() {
    compare(make({}).visible, false, "no mark")
    compare(make({ runState: st("none") }).visible, false)
    var garbage = [null, undefined, "running", 5, [], { state: 7 }]
    for (var i = 0; i < garbage.length; i++)
      compare(make({ runState: garbage[i] }).visible, false, "garbage " + i)
  }

  function test_a_dimmed_winner_is_drawn_at_half_opacity_by_the_wrapper() {
    var mark = make({ runState: st("parked", { dimmed: true, phase: "plan" }) })
    compare(textOf(mark), "\uF04C plan")
    compare(mark.dimmed, true)
    compare(mark.opacity, 0.5)
    compare(H.find(mark, "runBadge").active, false)
    compare(H.find(mark, "runBadge").opacity, 1, "the badge's own opacity is left to its pulse")
  }

  function test_stale_data_dims_and_stops_the_pulse() {
    var mark = make({ runState: st("running", { phase: "implement" }), stale: true })
    compare(mark.opacity, 0.5)
    compare(H.find(mark, "runBadge").pulsing, false)
    mark.stale = false
    wait(30)
    compare(mark.opacity, 1)
    compare(H.find(mark, "runBadge").pulsing, true)
  }

  function test_the_owner_can_switch_the_pulse_off() {
    var mark = make({ runState: st("running"), active: false })
    compare(H.find(mark, "runBadge").pulsing, false)
  }
}
