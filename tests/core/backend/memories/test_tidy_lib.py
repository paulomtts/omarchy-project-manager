"""tidy_lib.py: which proposals are usable, and what the accepted ones do."""
import copy
import random
from collections import Counter

import pytest

from bakery import ALL, ASK, CORRECT, INDEX, MERGE, NOTES, REMOVE, SHORTEN, note
import memory_lib as lib
import tidy_lib as tidy


def read(*proposals):
    return tidy.read_proposals({"proposals": list(proposals)}, NOTES)


def changed(p, **fields):
    return dict(copy.deepcopy(p), **fields)


def apply(*proposals, line=""):
    usable, unusable = read(*proposals)
    assert unusable == 0
    return tidy.apply(NOTES, INDEX, [(p["files"], p.get("change", {}), line) for p in usable])


def test_every_kind_is_read_and_shows_the_notes_own_words():
    usable, unusable = read(*ALL)
    assert unusable == 0
    assert [p["id"] for p in usable] == ["p1", "p2", "p3", "p4", "p5"]
    merge, correct, remove, _, ask = usable
    assert [b["file"] for b in merge["before"]] == ["release-steps.md", "release-day.md"]
    assert merge["before"][0]["text"].startswith("How a version goes live\n\nRun the checks")
    assert merge["before"][0]["marks"] == ["In May it took an hour."]
    assert merge["links"] == 2, "order-form.md and orders.md point to release-day"
    assert correct["before"] == [{"file": "order-form.md", "text": "The form is in pages/order.html.", "marks": ["pages/order.html"]}]
    assert correct["after"][0]["text"] == "The form is in shop/form.html."
    assert remove["after"] == [] and remove["links"] == 1
    assert ask["options"][0]["after"] == [] and ask["options"][1]["after"][0]["text"] == "Orders arrive the next day."


@pytest.mark.parametrize("bad", [
    "text", None, {}, changed(MERGE, kind="rewrite"), changed(MERGE, title=" "), changed(MERGE, files=[]),
    changed(MERGE, files=["release-steps.md"]), changed(MERGE, files=["release-steps.md", "gone.md"]),
    changed(MERGE, files=["release-steps.md", "release-steps.md"]), changed(MERGE, proof=[]), changed(MERGE, proof=[" "]),
    changed(MERGE, target="../up.md"), changed(MERGE, target="MEMORY.md"), changed(MERGE, target="delivery.md"),
    changed(MERGE, text="no header"), changed(MERGE, text=NOTES["release-steps.md"]), changed(MERGE, text=5),
    changed(MERGE, text=note("a", "b", "x" * 70000)), changed(MERGE, text=note("a", "b", "c", "diary")),
    changed(CORRECT, edits=[]), changed(CORRECT, edits=[{"file": "order-form.md", "old": "not there", "new": "x"}]),
    changed(CORRECT, edits=[{"file": "order-form.md", "old": "e", "new": "x"}]),
    changed(CORRECT, edits=[{"file": "order-form.md", "old": "", "new": "x"}]),
    changed(CORRECT, edits=[{"file": "summer.md", "old": "Delete", "new": "x"}]),
    changed(CORRECT, edits=[{"file": "order-form.md", "old": "name: order-form\n", "new": ""}]),
    changed(REMOVE, files=["summer.md", "orders.md"]), changed(REMOVE, proof=[]),
    changed(SHORTEN, text=note("test-orders", "d", "longer " * 400)), changed(SHORTEN, target="new.md"),
    changed(ASK, options=[]), changed(ASK, options=ASK["options"][:1]), changed(ASK, options=["a", "b"]), changed(MERGE, proof=5), changed(MERGE, files=[["x"]]),
])
def test_a_proposal_that_does_not_hold_is_left_out_and_counted(bad):
    usable, unusable = read(bad, CORRECT)
    assert unusable == 1
    assert [p["kind"] for p in usable] == ["correct"]


def test_edits_cannot_build_on_each_other_or_overlap():
    for second in ({"file": "order-form.md", "old": "shop/form.html", "new": "x"},
                   {"file": "order-form.md", "old": "order.html.", "new": "x"}):
        usable, unusable = read(changed(CORRECT, edits=CORRECT["edits"] + [second]), REMOVE)
        assert unusable == 1 and len(usable) == 1


def test_other_ways_to_write_the_index_are_understood():
    index = INDEX.replace("- [", "* [") + "See also [the menu](summer.md).\n"
    usable, _ = read(REMOVE, CORRECT)
    new, now = tidy.apply(NOTES, index, [(p["files"], p["change"], "") for p in usable])
    assert "summer.md" not in now and "See also the menu." in now
    assert now.count("](delivery.md)") == 1 and "* [delivery](delivery.md)" in now
    assert tidy.check(new, now) == {"missing": [], "stray": [], "dead": []}


def test_a_corrected_fact_is_corrected_in_its_index_line_too():
    index = INDEX.replace("hook of order-form", "In pages/order.html")
    usable, _ = read(CORRECT)
    _, now = tidy.apply(NOTES, index, [(usable[0]["files"], usable[0]["change"], "")])
    assert "- [order-form](order-form.md) — In shop/form.html\n" in now


@pytest.mark.parametrize("old, new, hook", [
    ("5", "6", "after 15 orders"), ("5", "6", "since v1.5"), ("5", "6", "at 5:30"), ("v2", "v3", "twice v2 and v2"), ("order-form", "x", "the long words")])
def test_a_correction_never_damages_an_index_line(old, new, hook):
    notes = {"v2.md": note("api", "d", "It is %s." % old)}
    index = "- [v2](v2.md) — %s\n" % hook
    _, now = tidy.apply(notes, index, [(["v2.md"], {"edits": [{"file": "v2.md", "old": old, "new": new}]}, "")])
    assert now == index


def test_corrections_in_an_index_line_do_not_build_on_each_other():
    notes = {"a.md": note("a", "d", "Opens Monday, closes Tuesday.")}
    edits = [{"file": "a.md", "old": "Monday", "new": "Tuesday"}, {"file": "a.md", "old": "closes Tuesday", "new": "closes Wednesday"}]
    _, now = tidy.apply(notes, "- [a](a.md) — Monday; closes Tuesday\n", [(["a.md"], {"edits": edits}, "")])
    assert now == "- [a](a.md) — Tuesday; closes Wednesday\n"


def test_the_owners_own_words_in_the_index_stay():
    index = "Ideas: [[future-note]] and [[summer-menu]].\n" + INDEX.replace("hook of delivery", "see [menu](summer.md)")
    usable, _ = read(REMOVE)
    new, now = tidy.apply(NOTES, index, [(["summer.md"], usable[0]["change"], "")])
    assert now.startswith("Ideas: [[future-note]] and summer-menu.\n")
    assert "- [delivery](delivery.md) — see menu\n" in now
    assert tidy.check(new, now) == {"missing": [], "stray": [], "dead": []}


OLD = "# Notes\n\n- [a](a.md) — A\n- [b](b.md) — B\n- [c](c.md) — C\n\nAsk Ana.\n"
WROTE = "# Notes\n\n- [a](a.md) — AB\n- [c](c.md) — C\n\nAsk Ana.\n"


@pytest.mark.parametrize("now, then", [
    (WROTE, OLD), (None, OLD),
    # added: on top, at the end, a second line for a note, a line that is there already
    ("Top.\n\n" + WROTE, "Top.\n\n" + OLD), (WROTE + "- [d](d.md)\n", OLD + "- [d](d.md)\n"),
    (WROTE + "- [Cee](c.md) — again\n", OLD + "- [Cee](c.md) — again\n"),
    (WROTE + "\n## More\n\nAsk Ana.\n", OLD + "\n## More\n\nAsk Ana.\n"),
    ("```\nx\n\ny\n```\n" + WROTE, "```\nx\n\ny\n```\n" + OLD),
    # beside what the tidy-up changed
    (WROTE.replace("- [a]", "## Shop\n\n- [a]"), OLD.replace("- [a]", "## Shop\n\n- [a]")),
    (WROTE.replace("— AB\n", "— AB\n- [d](d.md)\n"), OLD.replace("— B\n", "— B\n- [d](d.md)\n")),
    # changed, moved and taken out
    (WROTE.replace("— C", "— mine"), OLD.replace("— C", "— mine")),
    (WROTE.replace("Ask Ana.\n", ""), OLD.replace("Ask Ana.\n", "")),
    (WROTE.replace("- [c](c.md) — C\n", "") + "- [c](c.md) — C\n", OLD.replace("- [c](c.md) — C\n", "") + "- [c](c.md) — C\n"),
    # a line the tidy-up wrote, changed by somebody else: both stay
    (WROTE.replace("AB", "mine"), OLD.replace("- [c]", "- [a](a.md) — mine\n- [c]")),
    (WROTE.replace("\n", "\r\n"), OLD.replace("\n", "\r\n")),
])
def test_merge_index_puts_back_our_part_and_nothing_else(now, then):
    assert tidy.merge_index(OLD, WROTE, now) == then


def test_merge_index_keeps_every_line_ending_when_nobody_else_was_there():
    mixed = "# Notes\r\n- [a](a.md) — A\n- [b](b.md)\r\nEnd"
    assert tidy.merge_index(mixed, "x", "x") == mixed
    assert tidy.merge_index(mixed, "# Notes\r\n- [b](b.md)\r\nEnd", "# Notes\r\n- [b](b.md)\r\nEnd\nMine") == mixed + "\nMine"


def test_merge_index_never_loses_an_added_or_an_old_line():
    rnd, words = random.Random(7), ["a", "b", "Ask Ana.", "c", "", "z"]
    for _ in range(20000):
        old = [rnd.choice(words) for _ in range(rnd.randint(0, 6))]
        edit = lambda lines, new: [x for l in lines for x in ([l] if rnd.random() < .7 else [] if rnd.random() < .5 else [l + new])]
        wrote = edit(old, " tidied")
        now = edit(wrote, " theirs")
        for _ in range(rnd.randint(0, 3)):
            now.insert(rnd.randint(0, len(now)), rnd.choice(words))
        out = Counter(tidy.merge_index("\n".join(old), "\n".join(wrote), "\n".join(now)).split("\n"))
        for text, base in ((now, wrote), (old, wrote)):
            lost = Counter(text) - Counter(base) - out
            assert not +Counter({k: v for k, v in lost.items() if k}), (old, wrote, now)


def test_merge_index_keeps_a_line_that_was_there_from_the_start():
    early = OLD + "- [n](n.md) — to write one day\n"
    assert tidy.merge_index(early, WROTE, WROTE, {"n.md"}, early) == early


def test_merge_index_drops_lines_of_files_that_go():
    assert tidy.merge_index(OLD, WROTE + "- [n](n.md)\n", WROTE + "- [n](n.md) — mine\n", {"n.md"}) == OLD


def test_a_note_is_in_one_proposal_only():
    usable, unusable = read(MERGE, changed(REMOVE, files=["release-day.md"]))
    assert len(usable) == 1 and unusable == 1


def test_an_answer_that_is_no_list_is_told_apart_from_an_empty_one():
    for bad in (None, [], {}, {"proposals": "x"}):
        assert tidy.read_proposals(bad, NOTES) == (None, 0)
    assert read() == ([], 0)


def test_a_bad_suggestion_suggests_nothing():
    for bad in (7, -3, "1", True, None):
        assert read(changed(ASK, suggested=bad))[0][0]["suggested"] == -1


def test_all_accepted_leaves_every_note_in_the_index_and_no_dead_link():
    new, index = apply(*ALL[:4])
    assert sorted(new) == ["delivery.md", "order-form.md", "orders.md", "release-steps.md"]
    assert tidy.check(new, index) == {"missing": [], "stray": [], "dead": []}
    assert "See [[release-steps]]." in new["order-form.md"], "the link follows the merged note"
    assert "See summer-menu." in new["orders.md"], "a link to a removed note becomes plain words"
    assert index.startswith("# Notes\n\nKeep this line.\n\n")
    assert "- [release-steps](release-steps.md) — How and when to release\n" in index
    assert "- [delivery](delivery.md) — hook of delivery\n" in index, "an untouched note keeps its line"


def test_file_links_follow_too_and_code_is_left_alone():
    notes = dict(NOTES, **{"shell.md": note("shell", "d", "`[[release-day]]`\n```\n[[release-day]]\n```\n[x](release-day.md)")})
    usable, _ = tidy.read_proposals({"proposals": [MERGE]}, notes)
    new, _ = tidy.apply(notes, INDEX, [(usable[0]["files"], usable[0]["change"], "")])
    assert new["shell.md"].count("[[release-day]]") == 2
    assert "[x](release-steps.md)" in new["shell.md"]


def test_a_link_that_was_dead_before_is_the_owners():
    notes = dict(NOTES, **{"delivery.md": note("delivery", "d", "See [[to-write-later]].")})
    new, index = tidy.apply(notes, INDEX, [])
    assert new["delivery.md"] == notes["delivery.md"]
    assert tidy.check(new, index)["dead"] == ["delivery.md → to-write-later"]


def test_a_link_the_ai_invents_becomes_plain_words():
    new, index = apply(changed(MERGE, text=note("release-steps", "d", "See [[nowhere]].")))
    assert "See nowhere." in new["release-steps.md"]
    assert tidy.check(new, index)["dead"] == []


def test_a_new_name_takes_its_links_along():
    new, _ = apply(changed(CORRECT, files=["summer.md"], edits=[
        {"file": "summer.md", "old": "name: summer-menu", "new": "name: summer-cakes"}]))
    assert "[[summer-cakes]]" in new["orders.md"]


def test_an_answer_adds_the_owners_words_with_no_other_change():
    usable, _ = read(ASK)
    new, _ = tidy.apply(NOTES, INDEX, [(["delivery.md"], usable[0]["options"][0]["change"], "Decided.")])
    assert new["delivery.md"] == NOTES["delivery.md"] + "\nDecided.\n"


def test_the_index_is_put_in_step_even_where_it_was_not():
    index = "- [ghost](ghost.md) — x\n- [web](https://example.com/a.md) — y\n"
    new, now = tidy.apply(NOTES, index, [])
    assert "ghost" not in now and "https://example.com/a.md" in now
    assert sorted(n for n in lib.index_targets(now) if "/" not in n) == sorted(NOTES)
    assert new == NOTES


def test_out_of_date_follows_every_note_of_the_proposal():
    p = read(changed(MERGE, target="releases.md"))[0][0]
    was = {n: tidy.digest(t) for n, t in NOTES.items()}
    assert not tidy.out_of_date(p, NOTES, was)
    assert tidy.out_of_date(p, dict(NOTES, **{"release-day.md": "x"}), was)
    assert tidy.out_of_date(p, {k: v for k, v in NOTES.items() if k != "release-day.md"}, was)
    assert tidy.out_of_date(p, dict(NOTES, **{"releases.md": "taken"}), was)
    assert not tidy.out_of_date(p, dict(NOTES, **{"delivery.md": "x"}), was)
