// tests/core/stores/tst_tidy_store.qml
// The tidy-up's states through App: the start dialog, the one reading, the list with
// its decisions, and the writing. What the helpers do is tested in Python.
import QtQuick
import QtTest
import "../../helpers/tidyFixtures.js" as F

TestCase {
  id: tc
  name: "StoresTidyStore"
  property var pA: ({ root_path: "/home/u/my proj", name: "alpha" })
  property var pB: ({ root_path: "/home/u/b", name: "beta" })
  property string ready: '{"ok": true, "label": "Claude", "available": true, "notes": 24, "bytes": 62000, "last": null}'

  function make() {
    var comp = Qt.createComponent("../../../core/stores/App.qml")
    if (comp.status !== Component.Ready) { fail(comp.errorString()); return null }
    var app = comp.createObject(tc, { backendDir: "/plugin/core/backend/" })
    app.projects.applyStoredState('{"last_project": null}', 0)
    app.projects.applyProjectsList([pA, pB])
    return app
  }
  function reply(runner, text, code) { var p = runner.current; p.outText = text; p.exited(code || 0) }
  function listed(extra) {
    var app = make()
    app.tidy.fetch()
    reply(app.tidy.operator, F.answer(F.list(extra)))
    return app
  }
  function reading() {
    var app = make()
    app.tidy.openStart()
    reply(app.tidy.describer, ready)
    app.tidy.start()
    return app
  }
  function args(proc) { return proc.command.slice(1).join("|") }

  function test_the_dialog_asks_first_and_starts_only_when_it_can() {
    var app = make(), t = app.tidy
    t.openStart()
    compare(args(t.describer.current), "/plugin/core/backend/memories/tidy-run.py|--describe|/home/u/my proj")
    compare(t.canStart, false)
    t.start()
    compare(t.running, false, "nothing starts before the answer")
    reply(t.describer, '{"ok": true, "label": "Claude", "available": false, "notes": 24, "bytes": 1, "last": null}')
    compare(t.canStart, false)
    compare(t.refusal, "Claude is not installed.")
    t.cancelStart(); t.openStart()
    reply(t.describer, ready)
    compare(t.canStart, true)
    t.start()
    compare(t.running, true); compare(t.startOpen, false)
    compare(args(t.reader), "/plugin/core/backend/memories/tidy-run.py|/home/u/my proj")
  }

  function test_a_reading_counts_and_then_fetches_its_list() {
    var t = reading().tidy, p = t.reader
    p.stdout.read('{"tokens": 2100}')
    compare(t.tokens, 2100)
    compare(t.runVisible, true)
    t.openStart()
    compare(t.startOpen, false, "one reading at a time")
    p.stdout.read('{"ok": true, "proposals": 5}')
    p.exited(0)
    compare(t.running, false); compare(t.runErrorHere, "")
    compare(args(t.operator.current), "/plugin/core/backend/memories/tidy-op.py|load|/home/u/my proj")
    reply(t.operator, F.answer(F.list()))
    compare(t.stage, "list")
    compare(t.opened.p5, true, "the question is open")
    compare(!!t.opened.p1, false)
  }

  function test_a_failed_reading_says_why() {
    var t = reading().tidy, p = t.reader
    p.stdout.read('{"ok": false, "error": "Claude stopped: Please log in"}')
    p.exited(1)
    compare(t.runErrorHere, "Claude stopped: Please log in")
    t = reading().tidy
    t.reader.exited(1)
    compare(t.runErrorHere, "The reading ended without an answer.")
  }

  function test_stop_ends_the_helper_and_a_late_answer_is_ignored() {
    var t = reading().tidy, p = t.reader
    t.stop()
    compare(p.running, false); compare(t.running, false)
    compare(t.runErrorHere, "Stopped. Nothing was changed.")
    p.stdout.read('{"ok": true, "proposals": 5}')
    compare(t.stage, "")
  }

  function test_a_reading_goes_on_in_another_project_and_shows_only_in_its_own() {
    var app = reading(), t = app.tidy, p = t.reader
    app.projects.chooseProject(pB)
    compare(t.running, true); compare(t.runVisible, false)
    p.stdout.read('{"ok": false, "error": "No."}'); p.exited(1)
    compare(t.runErrorHere, "")
    app.projects.chooseProject(pA)
    compare(t.runErrorHere, "No.")
  }

  function test_decisions_are_kept_as_they_are_made() {
    var t = listed().tidy
    t.accept("p1"); t.skip("p2")
    compare(t.saver.current.command.slice(2).join("|"), 'decide|/home/u/my proj|r1-0|{"p1":{"do":"accept"}}')
    reply(t.saver, F.answer(F.list()))
    compare(t.saver.current.command[5], '{"p2":{"do":"skip"}}', "one after the other, and only what changed")
    compare(t.tally.yes, 1); compare(t.tally.skip, 1)
    t.undecide("p2")
    compare(t.decisions.p2, undefined)
    t.accept("p4")
    compare(t.decisions.p4, undefined, "out of date")
    t.accept("p5")
    compare(t.decisions.p5, undefined, "a question is not accepted")
    t.acceptAll()
    compare(Object.keys(t.decisions).sort().join(), "p1,p2,p3")
  }

  function test_a_question_takes_an_option_or_the_owners_words() {
    var t = listed().tidy, p = t.byId("p5")
    compare(t.pickedOf(p), 1, "the suggestion is looked at first")
    verify(t.answerLine(p).indexOf("Next day.") > 0)
    t.pick("p5", -1)
    compare(t.answerLine(p), "")
    t.answer("p5")
    compare(t.decisions.p5, undefined, "no words, no answer")
    t.setOwnWords("p5", "  Only on Monday ")
    t.answer("p5")
    compare(t.decisions.p5.option, -1)
    verify(/Still the same day\? Only on Monday\.$/.test(t.decisions.p5.line))
  }

  function test_writing_takes_the_decisions_and_shows_the_end() {
    var app = listed(), t = app.tidy
    t.write()
    verify(t.op !== "write", "nothing accepted, nothing written")
    t.accept("p1")
    t.write()
    compare(t.operator.current.command.slice(2, 5).join("|"), "write|/home/u/my proj|r1-0")
    compare(JSON.parse(t.operator.current.command[5]).p1["do"], "accept")
    compare(t.busy, true)
    t.accept("p2")
    compare(t.decisions.p2, undefined, "no deciding while it writes")
    reply(t.operator, F.answer(F.list({ stage: "end", report: F.report(), proposals: [F.proposals()[4]] })))
    compare(t.stage, "end")
    compare(app.memories.memoriesLoading, true, "the notes are listed again")
    t.goOn = true
    compare(t.stage, "list")
    t.fetch(); reply(t.operator, F.answer(F.list({ stage: "end", report: F.report(), proposals: [F.proposals()[4]] })))
    compare(t.stage, "list", "a reload does not take the page away")
  }

  function test_a_refused_writing_keeps_the_list() {
    var t = listed().tidy
    t.accept("p1"); t.write()
    reply(t.operator, '{"ok": false, "error": "Could not write a backup, so nothing was changed."}', 1)
    compare(t.stage, "list"); compare(t.decisions.p1["do"], "accept")
    compare(t.op, "load", "the list is read again")
    reply(t.operator, F.answer(F.list({ id: "r2-0", reading: "r2" })))
    compare(t.error, "Could not write a backup, so nothing was changed.", "and the reason stays")
    compare(t.decisions.p1, undefined, "another list has its own decisions")
  }

  function test_a_refused_writing_gives_back_what_was_not_saved_yet() {
    var t = listed().tidy
    t.accept("p1"); t.skip("p2")
    t.write()
    reply(t.saver, F.answer(F.list()))
    compare(t.saving, null, "what goes along with the writing is not saved apart")
    reply(t.operator, '{"ok": false, "error": "No."}', 1)
    compare(t.saver.current.command[5], '{"p1":{"do":"accept"}}', "the one on its way too: nobody knows if it arrived")
    reply(t.saver, F.answer(F.list()))
    compare(t.saver.current.command[5], '{"p2":{"do":"skip"}}')
    reply(t.operator, F.answer(F.list({ decisions: { p1: { "do": "accept" } } })))
    compare(t.decisions.p2["do"], "skip")
    compare(t.error, "No.")
    t.accept("p3")
    compare(t.error, "", "going on ends the message")
  }

  function test_a_decision_taken_back_goes_along_as_taken_back() {
    var t = listed({ decisions: { p2: { "do": "accept" } } }).tidy
    t.accept("p1"); t.undecide("p2"); t.write()
    compare(JSON.parse(t.operator.current.command[5]).p2, null)
    verify("p2" in JSON.parse(t.operator.current.command[5]))
  }

  function test_a_writing_left_behind_saves_what_it_took_along() {
    var app = listed(), t = app.tidy
    t.accept("p1"); t.skip("p2")
    t.write()
    app.projects.chooseProject(pB)
    reply(t.saver, F.answer(F.list()))
    var sent = []
    for (var i = 0; i < 2; i++) { sent.push(t.saver.current.command[5]); reply(t.saver, '{"ok": false, "error": "old"}', 1) }
    compare(sent.join(), '{"p1":{"do":"accept"}},{"p2":{"do":"skip"}}')
    compare(t.error, "", "a refusal for another list is not shown here")
  }

  function test_a_failed_save_is_not_hidden_by_an_older_failed_load() {
    var t = listed().tidy
    t.fetch(); reply(t.operator, "", 1)
    t.accept("p1")
    reply(t.saver, '{"ok": false, "error": "No space left."}', 1)
    reply(t.operator, F.answer(F.list()))
    compare(t.error, "No space left.")
  }

  function test_a_failed_load_is_forgotten_by_the_next_good_one() {
    var t = listed().tidy
    t.fetch(); reply(t.operator, "", 1)
    verify(t.error !== "")
    t.fetch(); reply(t.operator, F.answer(F.list()))
    compare(t.error, "")
  }

  function test_what_is_typed_stays_through_a_writing() {
    var t = listed().tidy
    t.pick("p5", -1); t.setOwnWords("p5", "Monday")
    t.accept("p1"); t.write()
    reply(t.operator, F.answer(F.list({ id: "r1-1", stage: "end", report: F.report(), proposals: [F.proposals()[4]] })))
    compare(t.ownWords.p5, "Monday"); compare(t.picked.p5, -1)
  }

  function test_a_stored_answer_is_what_is_shown() {
    var t = listed({ decisions: { p5: { "do": "answer", option: -1, line: "ONLY MONDAY" } } }).tidy
    compare(t.pickedOf(t.byId("p5")), -1)
    compare(t.answerLine(t.byId("p5")), "ONLY MONDAY")
  }

  function test_a_decision_on_its_way_reaches_its_own_project() {
    var app = listed(), t = app.tidy
    t.accept("p1"); t.skip("p2")
    app.projects.chooseProject(pB)
    reply(t.saver, F.answer(F.list()))
    compare(t.saver.current.command[3], "/home/u/my proj")
    compare(t.stage, "", "and changes nothing here")
  }

  function test_the_list_is_read_again_when_the_panel_opens() {
    var app = listed()
    app.nav.viewMode = "memories"
    var before = app.tidy.operator.seq
    app.panelOpen = true
    compare(app.tidy.operator.seq, before + 1)
  }

  function test_throwing_away_takes_two_presses() {
    var t = listed().tidy
    var closed = Qt.createQmlObject('import QtTest; SignalSpy {}', tc)
    closed.target = t; closed.signalName = "closed"
    t.forget()
    compare(t.op, "load"); compare(t.reallyForget, true)
    t.accept("p1")
    compare(t.reallyForget, false, "doing something else takes it back")
    t.forget(); t.forget()
    compare(t.op, "drop")
    reply(t.operator, '{"ok": true, "list": null}')
    compare(t.stage, ""); compare(closed.count, 1)
  }

  function test_a_decision_made_during_a_reload_is_kept() {
    var t = listed().tidy
    t.fetch()
    t.accept("p1")
    reply(t.operator, F.answer(F.list()))
    compare(t.decisions.p1["do"], "accept")
  }

  function test_another_project_has_another_list() {
    var app = listed()
    app.projects.chooseProject(pB)
    compare(app.tidy.stage, "")
  }
}
