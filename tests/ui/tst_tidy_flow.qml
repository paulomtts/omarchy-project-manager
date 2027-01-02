// tests/ui/tst_tidy_flow.qml
// Tidy up through the real panel: the button, the start dialog, the strip, the page
// with its buttons and keys, the end, and the ways back.
import QtQuick
import QtTest
import "../helpers/find.js" as H
import "../helpers/tidyFixtures.js" as F

TestCase {
  id: tc
  name: "TidyFlow"
  when: windowShown
  visible: true
  width: 1200; height: 900
  Component { id: hostC; Item { width: 1200; height: 900 } }
  property var pA: ({ root_path: "/home/u/shop", name: "bakery-shop" })
  property string notes: '{"ok": true, "found": true, "memory_dir": "/c/x/memory", "notes": [' +
    '{"file": "steps.md", "name": "Steps", "description": "d", "type": "project", "size": 10, "indexed": true}]}'

  function make() {
    var host = createTemporaryObject(hostC, tc)
    var comp = Qt.createComponent("../../ui/Panel.qml")
    if (comp.status !== Component.Ready) { fail(comp.errorString()); return null }
    var p = comp.createObject(host)
    p.opened = true
    p.app.projects.stateLoaded = true
    p.app.projects.applyProjectsList([pA])
    p.navigator.showSection("memories")
    p.app.memories.applyMemoriesResult(notes, 0)
    return p
  }
  function load(p, list) {
    p.app.tidy.fetch()
    var proc = p.app.tidy.operator.current
    proc.outText = F.answer(list); proc.exited(0)
  }
  function onPage(extra) {
    var p = make()
    load(p, F.list(extra))
    p.navigator.openTidy()
    p.app.tidy.operator.cancel()
    wait(20)
    return p
  }
  function item(p, name) { var i = H.find(p.parent, name); verify(i, name); return i }
  function key(p, k) { return p.shortcuts.handleTidyKey({ key: k, modifiers: Qt.NoModifier }) }

  function test_the_button_opens_the_dialog_which_claims_no_cost() {
    var p = make()
    item(p, "tidyButton").clicked()
    compare(item(p, "tidyStartDialog").visible, true)
    compare(p.focusItem.objectName, "tidyStartKeys")
    compare(p.shortcuts.modalOpen(), true)
    compare(item(p, "tidyStartGo").enabled, false)
    var proc = p.app.tidy.describer.current
    proc.outText = '{"ok": true, "label": "Claude", "available": true, "notes": 24, "bytes": 62000, "last": null}'; proc.exited(0)
    compare(item(p, "tidyFact0").text, "Claude")
    compare(item(p, "tidyFact2").text, "not measured yet")
    compare(item(p, "tidyFact3").text, "not measured yet")
    p.shortcuts.closeRequested()
    compare(p.app.tidy.startOpen, false); compare(p.opened, true)
    p.app.tidy.openStart(); proc = p.app.tidy.describer.current
    proc.outText = '{"ok": true, "label": "Claude", "available": true, "notes": 24, "bytes": 62000, "last": null}'; proc.exited(0)
    item(p, "tidyStartGo").clicked()
    compare(p.app.tidy.running, true)
    compare(item(p, "tidyStripTitle").text, "Claude is reading the notes")
    compare(item(p, "tidyButton").enabled, false)
    item(p, "tidyStop").clicked()
    compare(p.app.tidy.running, false)
    compare(item(p, "tidyStripDetail").text, "Stopped. Nothing was changed.")
    item(p, "tidyDismiss").clicked()
    compare(item(p, "tidyStrip").visible, false)
  }

  function test_a_waiting_list_opens_and_back_returns_to_the_notes() {
    var p = make()
    load(p, F.list())
    compare(item(p, "tidyStripTitle").text, "5 proposals wait for you")
    item(p, "tidyOpen").clicked()
    compare(p.app.nav.viewMode, "tidy"); compare(p.app.nav.section, "memories")
    compare(p.navigator.crumbs.map(function(c) { return c.label }).join(" › "), "Memories › Tidy up")
    compare(item(p, "tidyFooter").visible, true)
    p.navigator.goBack()
    compare(p.app.nav.viewMode, "memories")
    item(p, "tidyButton").clicked()
    compare(p.app.nav.viewMode, "tidy", "the button never starts over a list that waits")
  }

  function test_the_cards_say_and_do_what_they_should() {
    var p = onPage(), t = p.app.tidy
    compare(item(p, "tidyHeading").text, "5 proposals for 24 notes")
    compare(item(p, "tidyTitle0").text, "Still the same day?")
    verify(H.find(p.parent, "tidyAfter0"), "the question is open")
    compare(H.find(p.parent, "tidyAfter1"), null, "the others are closed")
    compare(item(p, "tidyAccept0").visible, false)
    compare(item(p, "tidyMark4").text, "Out of date")
    compare(item(p, "tidyAccept4").visible, false); compare(item(p, "tidyUndo4").visible, false)
    item(p, "tidyAccept1").clicked()
    compare(item(p, "tidyMark1").text, "✓ Accepted")
    compare(item(p, "tidyWrite").text, "Write the 1 accepted")
    compare(item(p, "tidyAcceptAll").text, "Accept the other 2")
    item(p, "tidyUndo1").clicked()
    compare(item(p, "tidyWrite").enabled, false)
    item(p, "tidyAcceptAll").clicked()
    compare(t.tally.yes, 3)
    item(p, "tidyOption0_0").clicked()
    compare(t.pickedOf(t.byId("p5")), 0)
    item(p, "tidyAnswer0").clicked()
    compare(item(p, "tidyMark0").text, "✓ Answered")
    compare(t.tally.yes, 4)
  }

  function test_own_words_are_an_answer() {
    var p = onPage()
    item(p, "tidyOption0_-1").clicked()
    compare(item(p, "tidyAnswer0").enabled, false)
    item(p, "tidyWords0").text = "On Monday"
    compare(item(p, "tidyAnswer0").enabled, true)
    item(p, "tidyAnswer0").clicked()
    compare(p.app.tidy.decisions.p5.option, -1)
  }

  function test_keys_move_open_accept_and_skip() {
    var p = onPage(), t = p.app.tidy
    key(p, Qt.Key_A)
    compare(t.decisions.p5, undefined, "a question is not accepted with a key")
    p.shortcuts.handleMove(0, 1)
    compare(p.app.nav.cursorIndex, 1)
    p.shortcuts.handleActivate()
    compare(t.opened.p1, true)
    compare(key(p, Qt.Key_A), true)
    compare(t.decisions.p1["do"], "accept")
    compare(key(p, Qt.Key_S), false, "decided: undo first")
    p.shortcuts.handleMove(0, 1)
    key(p, Qt.Key_S)
    compare(t.decisions.p2["do"], "skip")
    p.shortcuts.handleMove(-1, 0)
    compare(p.app.nav.viewMode, "memories")
    compare(key(p, Qt.Key_A), false, "only on the page")
  }

  function test_a_chip_shows_one_kind() {
    var p = onPage()
    item(p, "tidyChipmerge").clicked()
    compare(p.app.tidy.proposals.length, 1)
    compare(item(p, "tidyTitle0").text, "Two notes about a release")
  }

  function test_the_end_page_and_its_ways_out() {
    var p = onPage({ stage: "end", report: F.report(), proposals: [F.proposals()[4]] }), t = p.app.tidy
    compare(item(p, "tidyEndTitle").text, "✓ Your notes are tidy")
    compare(item(p, "tidyEndText").text, "3 of 5 proposals written. The reading took 5 min and 52,000 tokens.")
    compare(item(p, "tidyBackup").text, "~/.cache/b/1")
    compare(item(p, "tidyFooter").visible, false)
    item(p, "tidyRestore").clicked()
    compare(t.op, "restore")
    var proc = t.operator.current
    proc.outText = '{"ok": false, "error": "Not put back: a.md changed since."}'; proc.exited(1)
    compare(item(p, "tidyEndError").text, "Not put back: a.md changed since.")
    compare(t.stage, "end")
    item(p, "tidyGoOn").clicked()
    compare(item(p, "tidyFooter").visible, true)
    compare(item(p, "tidyForget").text, "Throw the rest away")
    item(p, "tidyBack").clicked()
    compare(t.stage, "end", "the way back to the old notes is never lost")
    item(p, "tidyDone").clicked()
    proc = t.operator.current
    proc.outText = '{"ok": true, "list": null}'; proc.exited(0)
    compare(p.app.nav.viewMode, "memories", "the page has nothing to show any more")
  }

  function test_notes_that_are_lost_are_named_on_both_pages() {
    var lost = { files: ["a.md"], backup: "/b" }
    compare(item(onPage(), "tidyLost").visible, false)
    verify(item(onPage({ lost: lost }), "tidyLost").text.indexOf("a.md. The copies were in /b") > 0)
    compare(item(onPage({ stage: "end", report: F.report(), lost: lost }), "tidyLost").visible, true)
  }

  function test_an_empty_list_says_so() {
    var p = onPage({ proposals: [], unusable: 2 })
    compare(item(p, "tidyHeading").text, "Nothing to tidy")
    compare(item(p, "tidyUnusable").visible, true)
    compare(item(p, "tidyWrite").enabled, false)
  }
}
