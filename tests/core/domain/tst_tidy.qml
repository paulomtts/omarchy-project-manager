// core/domain/tidy.js: reading the helpers' answers, and every word and number the
// Tidy up page says.
import QtQuick
import QtTest
import "../../../core/domain/tidy.js" as Tidy
import "../../helpers/tidyFixtures.js" as F

TestCase {
  name: "DomainTidy"

  function byId(id) { return F.proposals().filter(function(p) { return p.id === id })[0] }

  function test_run_lines() {
    compare(Tidy.parseRunLine('{"tokens": 120}').tokens, 120)
    compare(Tidy.parseRunLine('{"tokens": 120}').ended, false)
    var end = Tidy.parseRunLine('{"ok": true, "proposals": 5}')
    compare(end.ended && end.ok && end.proposals, 5)
    compare(Tidy.parseRunLine('{"ok": false, "error": "No."}').error, "No.")
    compare(Tidy.parseRunLine("noise"), null)
    compare(Tidy.parseRunLine("[]"), null)
    compare(Tidy.parseRunLine('{"other": 1}'), null)
  }

  function test_describe_and_what_keeps_it_from_starting() {
    var info = Tidy.parseDescribe('{"ok": true, "label": "Claude", "available": true, "notes": 24, "bytes": 62000, "last": null}', 0)
    compare(info.last, null)
    compare(Tidy.startRefusal(info), "")
    compare(Tidy.startRefusal(null), "")
    compare(Tidy.startRefusal(Object.assign({}, info, { available: false })), "Claude is not installed.")
    compare(Tidy.startRefusal(Object.assign({}, info, { notes: 0 })), "There are no notes to tidy.")
    compare(Tidy.startRefusal(Object.assign({}, info, { label: "" })), "No AI that can only read is set up.")
    compare(Tidy.startRefusal(Tidy.parseDescribe("", 1)), "Could not look at the notes.")
  }

  // The owner's rule: no number on the start screen that was not measured.
  function test_no_cost_is_shown_before_one_was_measured() {
    var info = { notes: 24, bytes: 62000, last: null }
    compare(Tidy.costText(null, "time"), "not measured yet")
    compare(Tidy.costText(null, "tokens"), "not measured yet")
    compare(Tidy.costNote(info), "It reads 24 notes, 61 KB. What that costs is known after the first time. You can stop it at any moment.")
    var junk = Tidy.parseDescribe('{"ok": true, "label": "C", "available": true, "notes": 1, "bytes": 1, "last": {"seconds": 0, "tokens": 0}}', 0)
    compare(junk.last, null, "a run that measured nothing is no measure")
    var last = { notes: 20, bytes: 50000, seconds: 310, tokens: 52000 }
    compare(Tidy.costText(last, "time"), "5 min the last time")
    compare(Tidy.costText(last, "tokens"), "52,000 the last time")
    verify(Tidy.costNote({ notes: 24, bytes: 62000, last: last }).indexOf("The last time it was 20 notes, 49 KB") > 0)
  }

  function test_numbers() {
    compare(Tidy.grouped(1234567), "1,234,567"); compare(Tidy.grouped(999), "999")
    compare(Tidy.sizeText(1126), "1.1 KB"); compare(Tidy.sizeText(62000), "61 KB")
    compare(Tidy.timeText(40), "40 s"); compare(Tidy.timeText(89), "89 s"); compare(Tidy.timeText(310), "5 min")
  }

  function test_the_questions_come_first() {
    var read = Tidy.parseList(F.answer(F.list()), 0)
    compare(read.list.proposals.map(function(p) { return p.id }).join(), "p5,p1,p2,p3,p4")
    compare(Tidy.parseList('{"ok": true, "list": null}', 0).list, null)
    compare(Tidy.parseList('{"ok": false, "error": "Locked."}', 1).error, "Locked.")
  }

  function test_accept_all_never_takes_a_question_or_an_out_of_date_one() {
    var d = Tidy.acceptAll(F.proposals(), { p3: { "do": "skip" } })
    compare(Object.keys(d).sort().join(), "p1,p2", "only what was open")
    var t = Tidy.tally(F.proposals(), Object.assign({ p3: { "do": "skip" } }, d))
    compare([t.yes, t.open, t.ask, t.skip, t.outOfDate].join(), "2,0,1,1,1")
    compare(Tidy.tallyText(t), "1 waits for your answer · 1 skipped · 1 out of date")
    compare(Tidy.stateOf(byId("p4"), { p4: { "do": "accept" } }), "outOfDate", "out of date wins over a yes")
  }

  function test_facts_and_links() {
    compare(Tidy.factsText(byId("p1")), "2 notes → 1 · 5.2 KB → 1.1 KB")
    compare(Tidy.factsText(byId("p3")), "summer.md")
    compare(Tidy.linksText(byId("p1")), "2 notes point to what goes. The link will lead to steps.md.")
    compare(Tidy.linksText(byId("p3")), "1 note points to what goes. The link becomes plain words.")
    compare(Tidy.linksText(byId("p2")), "")
  }

  function test_an_answer_says_who_decided_and_when() {
    var day = new Date(2027, 0, 2)
    compare(Tidy.decisionLine("Still the same day?", "Next day", day), "Decided by the owner on 2 January 2027: Still the same day? Next day.")
    compare(Tidy.decisionLine("The day", "Monday!", day), "Decided by the owner on 2 January 2027: The day: Monday!")
    var p = byId("p5")
    compare(Tidy.answerPreview(p, 1, "L").map(function(n) { return n.text }).join("|"), "Next day\n\nL")
    compare(Tidy.answerPreview(p, 0, "L").length, 1)
    compare(Tidy.answerPreview(p, -1, "").length, 0)
  }

  // A note is words: whatever markup is in it must be shown, not obeyed.
  function test_marked_text_escapes_everything_else() {
    compare(Tidy.marked("a <img src=x> & b", ["<img src=x>"], "#f00"), 'a <font color="#f00">&lt;img src=x&gt;</font> &amp; b')
    compare(Tidy.marked("one\n  two", [], "#f00"), "one<br>&nbsp;&nbsp;two")
    compare(Tidy.marked("abc", ["ab", "bc", "", "zz"], "#f00"), '<font color="#f00">ab</font>c')
  }

  function test_the_end_says_what_is_not_in_order() {
    var good = F.report()
    compare(Tidy.endTitle(good), "Your notes are tidy")
    verify(Tidy.checks(good).every(function(c) { return c.ok }))
    var bad = F.report({ check: { missing: ["a.md"], stray: [], dead: ["b.md → c"], different: [] } })
    compare(Tidy.endTitle(bad), "Written, but look at the checks")
    compare(Tidy.checks(bad)[0].text, "The index and the notes do not agree: a.md")
    compare(Tidy.checks(bad)[1].ok, false)
    compare(Tidy.endTitle(F.report({ check: { dead: ["b.md → c"] } })), "Your notes are tidy", "an old dead link is not this writing's")
  }
}
