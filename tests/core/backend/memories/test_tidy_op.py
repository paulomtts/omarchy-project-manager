"""tidy-op.py: deciding, writing with a backup, and putting the old notes back."""
import json

import pytest

from bakery import INDEX, MERGE, NOTES, SHORTEN, Shop

YES = {"do": "accept"}
LINE = "Decided by the owner on 2 January 2027: next day."
ANSWER = {"do": "answer", "option": 1, "line": LINE}


@pytest.fixture
def shop(tmp_path):
    shop = Shop(tmp_path)
    shop.claude()
    assert shop.run()[-1]["ok"] is True
    return shop


def texts(shop):
    return {n: t for n, t in shop.notes().items() if n != "MEMORY.md"}


def test_the_list_is_shown_without_what_only_the_helper_needs(shop):
    found = shop.op("load")["list"]
    assert found["stage"] == "list" and len(found["proposals"]) == 5
    assert not {"read", "undo", "gone", "version"} & set(found)
    assert (found["ifAll"]["notes"], found["ifAll"]["notesAfter"]) == (6, 4)
    assert found["ifAll"]["bytesAfter"] < found["ifAll"]["bytes"] == sum(len(t) for t in NOTES.values())
    assert [bool(p["bytes"]) for p in found["proposals"]] == [True, False, True, True, False]
    assert all("change" not in p and p["outOfDate"] is False for p in found["proposals"])
    assert all("change" not in o for p in found["proposals"] for o in p.get("options", []))


def test_no_list_is_no_error(tmp_path):
    shop = Shop(tmp_path)
    assert shop.op("load") == {"ok": True, "list": None}
    assert shop.op("write", {})["ok"] is False
    assert shop.op("restore")["ok"] is False


def test_decisions_are_kept_and_checked(shop):
    shop.op("decide", {"p1": YES, "p2": {"do": "skip"}, "p5": ANSWER, "p9": YES, "p3": {"do": "burn"}, "p4": "x"})
    assert shop.op("load")["list"]["decisions"] == {"p1": YES, "p2": {"do": "skip"}, "p5": ANSWER}
    shop.op("decide", {"p5": YES, "p1": ANSWER})
    assert shop.op("load")["list"]["decisions"] == {}, "a question is answered, not accepted"
    for bad in (dict(ANSWER, option=9), dict(ANSWER, option=True), dict(ANSWER, line=" ")):
        shop.op("decide", {"p5": bad})
        assert shop.op("load")["list"]["decisions"] == {}
    assert shop.op("decide", [])["ok"] is False


def test_only_what_is_accepted_is_written(shop):
    found = shop.op("write", {"p2": YES, "p1": {"do": "skip"}})["list"]
    assert {n for n, t in texts(shop).items() if t != NOTES[n]} == {"order-form.md"}
    assert "shop/form.html" in texts(shop)["order-form.md"]
    report = found["report"]
    assert found["stage"] == "end" and report["written"] == 1 and report["total"] == 5
    assert {x["id"]: x["why"] for x in report["left"]} == {"p1": "skip", "p3": "open", "p4": "open", "p5": "open"}


def test_everything_written_is_checked_and_backed_up_first(shop):
    report = shop.op("write", {"p1": YES, "p2": YES, "p3": YES, "p4": YES, "p5": ANSWER})["list"]["report"]
    assert report["check"] == {"missing": [], "stray": [], "dead": [], "different": []}
    assert (report["notesBefore"], report["notesAfter"]) == (6, 4)
    assert texts(shop)["delivery.md"].endswith("Orders arrive the next day.\n\n" + LINE + "\n")
    [backup] = shop.backups()
    assert report["backup"] == str(backup)
    assert {p.name: p.read_text() for p in backup.iterdir()} == dict(NOTES, **{"MEMORY.md": INDEX})


def test_a_note_that_changed_meanwhile_is_out_of_date_and_not_written(shop):
    (shop.memory / "release-day.md").write_text("changed by the owner")
    (shop.memory / "new.md").write_text("a new note")
    assert [p["outOfDate"] for p in shop.op("load")["list"]["proposals"]] == [True, False, False, False, False]
    report = shop.op("write", {"p1": YES, "p3": YES})["list"]["report"]
    assert texts(shop)["release-day.md"] == "changed by the owner"
    assert texts(shop)["release-steps.md"] == NOTES["release-steps.md"]
    assert "summer.md" not in texts(shop)
    assert {"id": "p1", "kind": "merge", "title": "Two notes about a release become one", "why": "outOfDate"} in report["left"]
    assert report["check"]["missing"] == [], "the new note has its line"


def test_nothing_is_written_when_all_is_out_of_date_or_the_backup_fails(shop):
    (shop.memory / "summer.md").write_text("changed")
    before = shop.notes()
    assert "out of date" in shop.op("write", {"p3": YES})["error"]
    cache = shop.tmp / "cache" / "omarchy-project-manager" / "memory-backups"
    cache.chmod(0o500)
    try:
        assert shop.op("write", {"p2": YES})["ok"] is False
    finally:
        cache.chmod(0o700)
    assert shop.notes() == before
    assert shop.op("load")["list"]["stage"] == "list"


def test_a_write_that_fails_halfway_is_taken_back(shop):
    (shop.memory / "MEMORY.md").write_text(INDEX)
    shop.memory.chmod(0o500)
    try:
        assert "Could not write" in shop.op("write", {"p1": YES, "p3": YES})["error"]
    finally:
        shop.memory.chmod(0o700)
    assert shop.notes() == dict(NOTES, **{"MEMORY.md": INDEX})


def test_putting_back_brings_every_note_and_the_index(shop):
    shop.op("write", {"p1": YES, "p2": YES, "p3": YES, "p4": YES})
    assert shop.op("restore") == {"ok": True, "list": None}
    assert shop.notes() == dict(NOTES, **{"MEMORY.md": INDEX})


def test_putting_back_is_refused_when_a_note_changed_since(shop):
    shop.op("write", {"p1": YES, "p2": YES})
    (shop.memory / "order-form.md").write_text("new words")
    before = shop.notes()
    refused = shop.op("restore")
    assert refused["ok"] is False and "order-form.md changed since" in refused["error"]
    assert shop.notes() == before
    assert shop.op("load")["list"]["stage"] == "end", "the end page stays"


def test_putting_back_keeps_a_note_that_was_added_since(shop):
    shop.op("write", {"p1": YES, "p3": YES})
    (shop.memory / "new.md").write_text("fresh")
    with open(shop.memory / "MEMORY.md", "a") as f:
        f.write("- [New](new.md) — fresh\n")
    assert shop.op("restore")["ok"] is True
    now = shop.notes()
    assert {n: now[n] for n in NOTES} == NOTES
    assert now["new.md"] == "fresh" and "- [New](new.md) — fresh\n" in now["MEMORY.md"]
    assert all("](" + n + ")" in now["MEMORY.md"] for n in NOTES)


def test_the_rest_can_be_decided_after_the_writing_and_all_goes_back(shop):
    found = shop.op("write", {"p1": YES, "p3": YES, "p4": {"do": "skip"}})["list"]
    assert [(p["id"], p["outOfDate"]) for p in found["proposals"]] == [("p2", False), ("p5", False)]
    found = shop.op("write", {"p2": YES, "p5": ANSWER})["list"]
    assert found["report"]["written"] == 4 and found["proposals"] == []
    assert [x["why"] for x in found["report"]["left"]] == ["skip"]
    assert "[[release-steps]]" in texts(shop)["order-form.md"] and "shop/form.html" in texts(shop)["order-form.md"]
    assert LINE in texts(shop)["delivery.md"]
    assert shop.op("restore")["ok"] is True
    assert shop.notes() == dict(NOTES, **{"MEMORY.md": INDEX})


def test_a_later_writing_still_knows_where_an_old_name_went(tmp_path):
    shop = Shop(tmp_path)
    late = dict(SHORTEN, text=SHORTEN["text"].replace("summer-menu", "release-day"))
    shop.claude([MERGE, late])
    shop.run()
    shop.op("write", {"p1": YES})
    shop.op("write", {"p2": YES})
    assert "[[release-steps]]" in texts(shop)["orders.md"]


def test_a_note_that_is_not_text_keeps_its_place(shop):
    (shop.memory / "odd.md").write_bytes(b"\xff\xfe")
    (shop.memory / "MEMORY.md").write_text(INDEX + "- [odd](odd.md) — bytes\n")
    shop_list = shop.op("write", {"p3": YES})["list"]
    assert shop_list["report"]["check"]["stray"] == []
    assert (shop.memory / "odd.md").read_bytes() == b"\xff\xfe"
    assert "- [odd](odd.md) — bytes" in (shop.memory / "MEMORY.md").read_text()


def test_forget_drops_the_list_and_no_note(shop):
    assert shop.op("forget") == {"ok": True, "list": None}
    assert shop.op("load")["list"] is None
    assert shop.notes() == dict(NOTES, **{"MEMORY.md": INDEX})


def test_usage(tmp_path):
    shop = Shop(tmp_path)
    for args in ((), ("write",), ("burn", "x")):
        assert shop.call("tidy-op.py", *args)[0]["ok"] is False
