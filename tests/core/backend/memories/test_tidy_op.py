"""tidy-op.py: deciding, writing with a backup, and putting the old notes back."""
import json

import pytest

from bakery import CORRECT, INDEX, MERGE, NOTES, REMOVE, SHORTEN, Shop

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
    shop.op("decide", {"p1": None, "p2": None, "p5": None})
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
    assert {"id": "p1", "kind": "merge", "title": "Two notes about a release become one", "why": "outOfDate", "line": ""} in report["left"]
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


# --- what the review found: no cut, no old screen and no odd file may lose text -------

PAUSE = """
import importlib.util, json, os, signal, sys
sys.path.insert(0, %r)
spec = importlib.util.spec_from_file_location("op", os.path.join(sys.path[0], "tidy-op.py"))
op = importlib.util.module_from_spec(spec); spec.loader.exec_module(op)
real, left = op.Folder.put, [%d]
def put(*a):
    if left[0] == 0:
        os.kill(os.getpid(), signal.SIGKILL)
    left[0] -= 1
    real(*a)
op.Folder.put = put
%s
sys.exit(op.main(sys.argv[1:]))
"""


def cut(shop, op, after, *args, more=""):
    """Run one command that is killed before its file number `after`."""
    import subprocess
    import sys
    from bakery import BACKEND
    return subprocess.run([sys.executable, "-c", PAUSE % (BACKEND, after, more), op, str(shop.root), shop.id(),
                           *[json.dumps(a) for a in args]], env=shop.env, capture_output=True, text=True)


@pytest.mark.parametrize("after", range(6))
def test_a_writing_that_is_cut_off_is_taken_back(shop, after):
    yes = {"p1": YES, "p2": YES, "p3": YES, "p4": YES}
    shop.op("decide", yes)
    assert cut(shop, "write", after, yes).returncode == -9
    found = shop.op("load")["list"]
    assert shop.notes() == dict(NOTES, **{"MEMORY.md": INDEX})
    assert found["stage"] == "list" and found["decisions"] == yes
    assert shop.op("write", yes)["list"]["report"]["written"] == 4


@pytest.mark.parametrize("after", range(6))
def test_a_putting_back_that_is_cut_off_can_be_done_again(shop, after):
    shop.op("write", {"p1": YES, "p2": YES, "p3": YES, "p4": YES})
    tidied = shop.notes()
    assert cut(shop, "restore", after).returncode == -9
    assert shop.op("load")["list"]["stage"] == "end"
    assert shop.notes() == tidied
    assert shop.op("restore")["ok"] is True
    assert shop.notes() == dict(NOTES, **{"MEMORY.md": INDEX})


def test_a_writing_whose_list_cannot_be_saved_is_taken_back(shop):
    more = """
saves, save = [0], op.state.save
def full(*a):
    saves[0] += 1
    if saves[0] == 2: raise OSError(28, "No space left on device")
    save(*a)
op.state.save = full
"""
    proc = cut(shop, "write", 99, {"p1": YES, "p3": YES}, more=more)
    assert "No space left" in json.loads(proc.stdout)["error"]
    assert shop.notes() == dict(NOTES, **{"MEMORY.md": INDEX})
    assert shop.op("load")["list"]["stage"] == "list"


def test_opening_another_project_does_not_cut_a_writing(shop):
    import signal
    import time
    proc = shop.start("tidy-op.py", "write", str(shop.root), shop.id(), json.dumps({"p1": YES, "p3": YES}))
    time.sleep(0.15)
    proc.send_signal(signal.SIGTERM)
    proc.communicate(timeout=20)
    stage = shop.op("load")["list"]["stage"]
    assert stage == ("end" if "summer.md" not in texts(shop) else "list")


def test_an_old_screen_can_do_nothing(shop):
    old = shop.id()
    shop.op("forget")
    shop.claude([REMOVE])
    shop.run()
    before = shop.notes()
    for op, args in (("write", [{"p1": YES}]), ("decide", [{"p1": YES}]), ("drop", []), ("forget", [])):
        answer = shop.op(op, *args, on=old)
        assert answer["ok"] is False and "an old one" in answer["error"], op
    assert shop.notes() == before
    assert shop.op("load")["list"]["decisions"] == {}


def test_a_screen_from_before_the_writing_cannot_throw_away_the_way_back(shop):
    old = shop.id()
    shop.op("write", {"p3": YES})
    assert shop.op("forget", on=old)["ok"] is False
    assert shop.op("restore")["ok"] is True


def test_two_screens_add_to_each_other(shop):
    shop.op("decide", {"p5": ANSWER})
    shop.op("decide", {"p2": YES})
    assert sorted(shop.op("load")["list"]["decisions"]) == ["p2", "p5"]


def test_throwing_away_the_rest_keeps_the_way_back(shop):
    shop.op("write", {"p1": YES})
    found = shop.op("drop")["list"]
    assert found["stage"] == "end" and found["proposals"] == []
    assert {x["why"] for x in found["report"]["left"]} == {"skip"}
    assert shop.op("restore")["ok"] is True
    shop.run()
    assert shop.op("drop")["list"] is None, "before any writing there is nothing to keep"


def test_an_index_line_added_between_two_writings_stays(shop):
    shop.op("write", {"p1": YES})
    (shop.memory / "new.md").write_text("fresh")
    with open(shop.memory / "MEMORY.md", "a") as f:
        f.write("- [New](new.md) — fresh\n")
    shop.op("write", {"p2": YES})
    shop.op("restore")
    now = shop.notes()["MEMORY.md"]
    assert "- [New](new.md) — fresh\n" in now
    for line in INDEX.splitlines():
        assert line in now.splitlines(), "every old line is back, word for word"


def test_three_writings_and_two_strangers_in_the_index(shop):
    add = lambda n: open(shop.memory / "MEMORY.md", "a").write("- [%s](%s.md) — theirs\n" % (n, n))
    for name, yes in (("one", "p1"), ("two", "p2"), (None, "p3")):
        shop.op("write", {yes: YES})
        if name:
            (shop.memory / (name + ".md")).write_text("x")
            add(name)
    shop.op("restore")
    assert shop.notes()["MEMORY.md"] == INDEX + "- [one](one.md) — theirs\n- [two](two.md) — theirs\n"


@pytest.mark.parametrize("after", range(6))
def test_a_stranger_in_the_index_after_a_cut(shop, after):
    yes = {"p1": YES, "p2": YES, "p3": YES, "p4": YES}
    cut(shop, "write", after, yes)
    (shop.memory / "new.md").write_text("x")
    with open(shop.memory / "MEMORY.md", "a") as f:
        f.write("- [New](new.md) — theirs\n")
    shop.op("load")
    assert shop.notes() == dict(NOTES, **{"new.md": "x", "MEMORY.md": INDEX + "- [New](new.md) — theirs\n"})


SORTED = ("# Mine\n\n## Release\n\n- [d](release-day.md) — mine\n- [s](release-steps.md)\n\nAsk Ana.\n\n## Shop\n\n"
          "- [o](orders.md)\n- [o2](orders.md)\n- [f](order-form.md)\n- [d](delivery.md)\n\nAsk Ana.\n")


@pytest.mark.parametrize("after", [0, 1])
def test_an_index_this_writing_never_reached_is_left_alone(shop, after):
    cut(shop, "write", after, {"p1": YES, "p2": YES, "p3": YES, "p4": YES})
    (shop.memory / "MEMORY.md").write_text(SORTED)
    shop.op("load")
    assert shop.notes() == dict(NOTES, **{"MEMORY.md": SORTED})


def test_an_index_that_changes_during_the_writing_is_left_alone(shop):
    more = """
save = op.state.save
def late(memory, data):
    save(memory, data)
    if data.get("pending", {}).get("index", {}).get("placed"):
        open(os.path.join(memory, "MEMORY.md"), "w").write("THEIRS\\n")
op.state.save = late
"""
    proc = cut(shop, "write", 99, {"p1": YES, "p3": YES}, more=more)
    assert "changed just now" in json.loads(proc.stdout)["error"]
    assert shop.notes() == dict(NOTES, **{"MEMORY.md": "THEIRS\n"})


def test_an_index_that_is_merged_is_copied_first(shop):
    cut(shop, "write", 4, {"p1": YES, "p2": YES, "p3": YES, "p4": YES})
    (shop.memory / "MEMORY.md").write_text(SORTED)
    shop.op("load")
    assert SORTED in [p.read_text() for p in (shop.tmp / "cache").rglob("MEMORY.md")]


def test_a_backup_that_cannot_be_read_now_is_tried_again(shop):
    cut(shop, "write", 99, {"p3": YES}, more="op.tidy.check = lambda *a: os.kill(os.getpid(), 9)")
    [copy] = (shop.tmp / "cache").rglob("summer.md")
    copy.chmod(0)
    assert shop.op("load", )["ok"] is False
    copy.chmod(0o644)
    assert shop.op("load")["ok"] is True
    assert shop.notes() == dict(NOTES, **{"MEMORY.md": INDEX})


def test_taking_back_twice_does_not_double_a_line(shop):
    last = INDEX.replace("- [summer](summer.md) — hook of summer\n", "") + "- [summer](summer.md) — hook of summer\n"
    (shop.memory / "MEMORY.md").write_text(last)
    cut(shop, "write", 99, {"p3": YES}, more="op.tidy.check = lambda *a: os.kill(os.getpid(), 9)")
    with open(shop.memory / "MEMORY.md", "a") as f:
        f.write("Mine.\n")
    full = """
save = op.state.save
def once(memory, data):
    if "pending" not in data: raise OSError(28, "No space left on device")
    save(memory, data)
op.state.save = once
"""
    for _ in range(3):
        import subprocess, sys  # noqa: E401
        from bakery import BACKEND
        subprocess.run([sys.executable, "-c", PAUSE % (BACKEND, 99, full), "load", str(shop.root)], env=shop.env, capture_output=True)
    shop.op("load")
    assert shop.notes() == dict(NOTES, **{"MEMORY.md": last + "Mine.\n"})


FULL = """
save = op.state.save
def once(memory, data):
    if "pending" not in data: raise OSError(28, "No space left on device")
    save(memory, data)
op.state.save = once
"""
NO_INDEX = """
real_put = op.Folder.put
def no_index(self, name, content):
    if name == "MEMORY.md": raise OSError(28, "No space left on device")
    real_put(self, name, content)
op.Folder.put = no_index
"""


@pytest.mark.parametrize("where", ["top", "end", "middle"])
@pytest.mark.parametrize("first, second", [
    # the disk is full just before MEMORY.md is written, and then for the list too
    (NO_INDEX + FULL, None),
    # written, and then the way back is cut at MEMORY.md
    ("op.tidy.check = lambda *a: os.kill(os.getpid(), 9)", NO_INDEX),
    ("op.tidy.check = lambda *a: os.kill(os.getpid(), 9)", FULL),
])
def test_an_edit_long_after_trouble_with_the_index(shop, first, second, where):
    import subprocess
    import sys
    from bakery import BACKEND
    index = shop.memory / "MEMORY.md"

    def edit(word):
        lines = index.read_text().split("\n")
        lines.insert({"top": 0, "end": len(lines) - 1, "middle": 5}[where], word)
        index.write_text("\n".join(lines))
    cut(shop, "write", 99, {"p1": YES, "p3": YES}, more=first)
    words = ["Mine."]
    if second:
        subprocess.run([sys.executable, "-c", PAUSE % (BACKEND, 99, second), "load", str(shop.root)], env=shop.env, capture_output=True)
    edit("Mine.")
    shop.op("load")
    now = shop.notes()
    assert {n: now[n] for n in NOTES} == NOTES
    lines = now["MEMORY.md"].split("\n")
    assert [l for l in lines if l not in words] == INDEX.split("\n")
    assert lines.count("Mine.") == 1


def test_a_cut_leaves_no_line_for_a_note_that_goes(tmp_path):
    shop = Shop(tmp_path)
    shop.claude([dict(MERGE, target="release.md")])
    shop.run()
    cut(shop, "write", 99, {"p1": YES}, more="op.tidy.check = lambda *a: os.kill(os.getpid(), 9)")
    index = shop.memory / "MEMORY.md"
    index.write_text(index.read_text().replace("How and when to release", "edited"))
    shop.op("load")
    assert shop.notes() == dict(NOTES, **{"MEMORY.md": INDEX})


def test_a_decision_taken_back_does_not_return_with_a_writing(shop):
    shop.op("decide", {"p2": YES})
    found = shop.op("write", {"p2": None, "p3": YES})["list"]
    assert found["decisions"] == {} and found["report"]["written"] == 1


def test_lost_notes_add_up(shop):
    import shutil
    for yes in ("p3", "p4"):
        cut(shop, "write", 99, {yes: YES}, more="op.tidy.check = lambda *a: os.kill(os.getpid(), 9)")
        shutil.rmtree(shop.tmp / "cache")
        lost = shop.op("load")["list"]["lost"]
    assert lost["files"] == ["orders.md", "summer.md"]


def test_a_refused_writing_keeps_its_decisions(shop):
    (shop.memory / "summer.md").write_text("changed")
    assert shop.op("write", {"p3": YES})["ok"] is False
    assert shop.op("load")["list"]["decisions"] == {"p3": YES}


def test_no_line_stays_for_a_merged_note_that_goes(tmp_path):
    shop = Shop(tmp_path)
    shop.claude([dict(MERGE, target="release.md"), CORRECT])
    shop.run()
    shop.op("write", {"p1": YES})
    index = shop.memory / "MEMORY.md"
    index.write_text(index.read_text().replace("How and when to release", "edited"))
    shop.op("write", {"p2": YES})
    shop.op("restore")
    assert shop.notes() == dict(NOTES, **{"MEMORY.md": INDEX})


def test_putting_back_works_without_an_index(shop):
    shop.op("write", {"p1": YES})
    (shop.memory / "MEMORY.md").unlink()
    assert shop.op("restore")["ok"] is True
    assert shop.notes() == dict(NOTES, **{"MEMORY.md": INDEX})


def test_a_cut_whose_backup_is_gone_does_not_lock_the_project(shop):
    import shutil
    cut(shop, "write", 3, {"p1": YES, "p3": YES})
    shutil.rmtree(shop.tmp / "cache")
    lost = shop.op("load")["list"]["lost"]
    assert lost["files"] and lost["backup"], "it says which notes, and where their copies were"
    assert shop.op("forget")["ok"] is True
    assert shop.run()[-1]["ok"] is True


def test_two_lines_for_one_note_come_back(shop):
    twice = INDEX + "- [Cakes](summer.md) — again\n"
    (shop.memory / "MEMORY.md").write_text(twice)
    shop.op("write", {"p3": YES})
    with open(shop.memory / "MEMORY.md", "a") as f:
        f.write("A word of mine.\n")
    shop.op("restore")
    assert shop.notes()["MEMORY.md"] == twice + "A word of mine.\n"


def test_a_line_changes_only_with_what_it_says(shop):
    shop.op("write", {"p1": YES, "p2": YES})
    index = shop.notes()["MEMORY.md"]
    assert "- [order-form](order-form.md) — hook of order-form" in index
    assert "- [orders](orders.md) — hook of orders" in index, "only a link in it changed"


def test_an_answer_whose_note_changed_is_kept(shop):
    (shop.memory / "delivery.md").write_text("changed")
    found = shop.op("write", {"p5": dict(ANSWER, option=-1, line="Only on Monday."), "p3": YES})["list"]
    assert [(p["id"], p["outOfDate"]) for p in found["proposals"]][-1] == ("p5", True)
    assert found["decisions"]["p5"]["line"] == "Only on Monday."
    assert [x["line"] for x in found["report"]["left"] if x["id"] == "p5"] == ["Only on Monday."]


def test_an_answer_that_is_too_long_is_refused_not_cut(shop):
    assert "too long" in shop.op("decide", {"p5": dict(ANSWER, line="x" * 2001)})["error"]


def test_a_new_note_never_lands_on_a_file_that_could_not_be_read(tmp_path):
    shop = Shop(tmp_path)
    (shop.memory / "odd.md").write_bytes(b"caf\xe9")
    shop.claude([dict(MERGE, target="odd.md"), dict(CORRECT)])
    shop.run()
    assert [p["kind"] for p in shop.op("load")["list"]["proposals"]] == ["correct"]
    shop.op("forget")
    (shop.memory / "odd.md").unlink()
    shop.run()
    (shop.memory / "odd.md").write_bytes(b"caf\xe9")
    assert shop.op("load")["list"]["proposals"][0]["outOfDate"] is True
    shop.op("write", {"p1": YES, "p2": YES})
    assert (shop.memory / "odd.md").read_bytes() == b"caf\xe9"


def test_a_note_linked_from_elsewhere_keeps_its_line(shop):
    (shop.tmp / "shared.md").write_text("shared")
    (shop.memory / "shared.md").symlink_to(shop.tmp / "shared.md")
    (shop.memory / "MEMORY.md").write_text(INDEX + "- [Shared](shared.md) — everywhere\n")
    found = shop.op("write", {"p3": YES})["list"]
    assert "- [Shared](shared.md) — everywhere" in (shop.memory / "MEMORY.md").read_text()
    assert found["report"]["check"]["stray"] == []


def test_forget_drops_the_list_and_no_note(shop):
    assert shop.op("forget") == {"ok": True, "list": None}
    assert shop.op("load")["list"] is None
    assert shop.notes() == dict(NOTES, **{"MEMORY.md": INDEX})


def test_usage(tmp_path):
    shop = Shop(tmp_path)
    for args in ((), ("write",), ("burn", "x"), ("write", "x", "{}")):
        assert shop.call("tidy-op.py", *args)[0]["ok"] is False
