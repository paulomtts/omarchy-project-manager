#!/usr/bin/env python3
"""What the owner does with the list tidy-run.py left: look, decide, write, put back.

    tidy-op.py load    <project_root>
    tidy-op.py decide  <project_root> <list id> <decisions>
    tidy-op.py write   <project_root> <list id> <decisions>
    tidy-op.py restore <project_root> <list id>
    tidy-op.py drop    <project_root> <list id>
    tidy-op.py forget  <project_root> <list id>

<list id> is the list on the screen; it changes with every reading and every writing, and
a command for another list is refused: the panel of a second monitor may show an old one.
<decisions> is JSON, {proposal id: {"do": "accept" | "skip" | "answer", "option": N,
"line": "..."}}. An answer takes option N's change (-1 for none) and adds `line`, the
owner's decision, to the end of the question's first note. `decide` changes only the
proposals it names (null takes a decision back); `write` writes exactly what it is given.

`write` compares each note with what the AI read, in the same lock as the writing; a
proposal whose note changed since is not written and says so. Everything it touches is
first copied to one folder in memory-op.py's backups; if that fails nothing changes. What
is about to change is noted in the list first (`pending`), so a writing that fails, or is
cut off at any point, is taken back: at once, or by the next command. Then it reads the
folder again: every note in MEMORY.md, no link to nothing, each note as it was accepted.

`restore` puts back every note a tidy-up changed, the same way. It is refused, whole, when
one of them was changed since: half a tidy-up would lose text. `drop` throws away what is
still undecided and keeps the way back; `forget` ends the tidy-up (the backup stays).

Prints one JSON line: {"ok": true, "list": {...} | null} (the list as the screen shows
it) or {"ok": false, "error": "..."}.
"""
import json
import os
import signal
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import memory_lib as lib  # noqa: E402
import tidy_lib as tidy  # noqa: E402
import tidy_state as state  # noqa: E402
from common.atomic_write import write_atomic, write_new  # noqa: E402
from common.json_line import emit  # noqa: E402

OPS = {"load": 2, "decide": 4, "write": 4, "restore": 3, "drop": 3, "forget": 3}
MAX_LINE = 2000


def id_of(data):
    return str(data.get("reading")) + "-" + str(data.get("writes", 0))


def view(memory):
    """The list with what is true now: which proposals are out of date."""
    data = state.load(memory)
    if data and data.get("pending"):
        # Being written by another panel, and then it is finished once the lock is free;
        # or it was cut off.
        with lib.project_lock(memory):
            data = current(memory)
    if data is None:
        return None
    notes, names = state.read_notes(memory), state.names(memory)
    for p in data["proposals"]:
        p["outOfDate"] = tidy.out_of_date(p, notes, data["read"], names)
    yes = [(p["files"], p["change"], "") for p in data["proposals"] if "change" in p and not p["outOfDate"]]
    after, _ = tidy.apply(notes, "", yes, data.get("gone"), names)
    data["ifAll"] = {"notes": len(notes), "bytes": tidy.size(notes.values()),
                     "notesAfter": len(after), "bytesAfter": tidy.size(after.values())}
    for p in data["proposals"]:
        # What a proposal would write is this helper's business, not the screen's.
        p.pop("change", None)
        for o in p.get("options", []):
            o.pop("change", None)
    data["id"] = id_of(data)
    for private in ("read", "undo", "gone", "version", "writes"):
        data.pop(private, None)
    return data


def read_decisions(text, data):
    """{id: decision, or None to take it back} for the proposals of this list."""
    try:
        given = json.loads(text)
    except ValueError:
        given = None
    if not isinstance(given, dict):
        raise lib.Refused("The decisions could not be read.")
    by_id = {p["id"]: p for p in data["proposals"]}
    good = {}
    for key, d in given.items():
        p = by_id.get(key)
        if p is None:
            continue
        if d is None:
            good[key] = None
        elif not isinstance(d, dict):
            continue
        elif d.get("do") == "skip":
            good[key] = {"do": "skip"}
        elif d.get("do") == "accept" and p["kind"] != "ask":
            good[key] = {"do": "accept"}
        elif d.get("do") == "answer" and p["kind"] == "ask":
            option, line = d.get("option"), d.get("line")
            line = " ".join(line.split()) if isinstance(line, str) else ""
            if len(line) > MAX_LINE:
                raise lib.Refused("That answer is too long for a note.")
            if type(option) is int and -1 <= option < len(p["options"]) and line:
                good[key] = {"do": "answer", "option": option, "line": line}
    return good


# --- changing files so that a cut can be taken back ---------------------------

INDEX = lib.MEMORY_INDEX


class Folder:
    """The memory folder's files by name; where each one really is, is asked once."""

    def __init__(self, memory):
        self.memory, self.real = memory, os.path.realpath(memory)
        self.paths = dict(lib.note_paths(memory), **{INDEX: state.index_path(memory)})

    def path(self, name):
        return self.paths.get(name, os.path.join(self.real, name))

    def read(self, name):
        """The bytes now, or None when it is not there."""
        try:
            with open(self.path(name), "rb") as f:
                return f.read()
        except FileNotFoundError:
            return None

    def digest(self, name):
        data = self.read(name)
        return None if data is None else tidy.digest_bytes(data)

    def put(self, name, content):
        """Write one file, or remove it for None. A new one never lands on another."""
        if content is None:
            if os.path.lexists(os.path.join(self.memory, name)):
                os.remove(os.path.join(self.memory, name))
        elif os.path.lexists(self.path(name)):
            write_atomic(self.path(name), content)
        else:
            write_new(self.path(name), content)


def copy_of(folder, name):
    try:
        with open(os.path.join(folder, name), "rb") as f:
            return f.read()
    except FileNotFoundError:
        return None


def digest(text):
    return None if text is None else tidy.digest(text)


def change(memory, data, before, after, finish):
    """Turn the files `before` into `after` ({name: text or None}, MEMORY.md too), then
    call finish(backup), which saves what the list says from now on."""
    folder = Folder(memory)
    files = {n: after[n] for n in after if after[n] != before.get(n)}
    backup = lib.make_backup(memory, [(n, folder.path(n)) for n in files if before.get(n) is not None])
    data["pending"] = {"backup": backup, "files": {n: [digest(before.get(n)), digest(files[n])] for n in files}}
    if INDEX in files:
        data["pending"]["index"] = {"old": before.get(INDEX), "written": files[INDEX]}
    state.save(memory, data)
    try:
        # MEMORY.md after the notes it names, and what is removed last: its text is in
        # another note by then.
        for name in sorted(files, key=lambda n: (files[n] is None, n == INDEX, n)):
            if name == INDEX:
                # Only a file this writing really touched is ever taken back.
                data["pending"]["index"]["placed"] = True
                state.save(memory, data)
            if folder.digest(name) != digest(before.get(name)):
                if name == INDEX:
                    del data["pending"]["index"]["placed"]
                    state.save(memory, data)
                raise lib.Refused(name + " changed just now, so nothing was written. Look at the list again.")
            folder.put(name, None if files[name] is None else files[name].encode("utf-8"))
        del data["pending"]
        finish(backup)
    except (OSError, lib.Refused):
        take_back(memory, state.load(memory))
        raise


def take_back(memory, data):
    """Undo a change that did not get to its end. A note that is neither as before nor as
    it was about to be is somebody else's work by now and stays. One whose backup was
    deleted meanwhile cannot come back: `lost` in the list says so. Any other trouble ends
    here with the note of it kept, so the next command tries again."""
    pending = (data or {}).get("pending")
    if not pending:
        return
    folder, lost = Folder(memory), []
    for name, (before, after) in pending["files"].items():
        now = folder.digest(name)
        if name == INDEX or now != after or now == before:
            continue
        old = None if before is None else copy_of(pending["backup"], name)
        if before is None or old is not None:
            folder.put(name, old)
        else:
            lost.append(name)
    if pending.get("index", {}).get("placed"):
        put_index(memory, data, folder)
    if lost:
        before = data.get("lost") or {"files": [], "backup": ""}
        data["lost"] = {"files": sorted({*before["files"], *lost}),
                        "backup": " and ".join(filter(None, [before["backup"], pending["backup"]]))}
    del data["pending"]
    state.save(memory, data)


def put_index(memory, data, folder):
    """MEMORY.md as it was before the writing in `pending`, with what somebody else wrote
    in it since. Whether that writing, or an earlier try of this one, got as far as
    MEMORY.md is read from its lines: a mark saved beside it can be a moment too early,
    and hours may pass, and others write in it, before the next try."""
    known = data["pending"]["index"]
    now = folder.read(INDEX)
    now = None if now is None else now.decode("utf-8", "surrogateescape")
    if now is not None:
        if now == known["old"] or tidy.comes_from(now, known["old"], known["written"]):
            return
        if "back" in known and (now == known["back"] or tidy.comes_from(now, known["back"], known["seen"])):
            return
    gone = {n for n, (before, _) in data["pending"]["files"].items() if before is None}
    back = tidy.merge_index(known["old"], known["written"], now, gone, known["old"])
    if now is not None and now != known["written"]:
        lib.make_backup(memory, [(INDEX, folder.path(INDEX))])
    known.update(seen=now, back=back)
    state.save(memory, data)
    if now != back:
        folder.put(INDEX, None if back is None else back.encode("utf-8", "surrogateescape"))


def current(memory, wanted=None):
    """The list, after taking back a change that was cut off. In the lock only."""
    take_back(memory, state.load(memory))
    data = state.load(memory)
    if wanted is not None:
        if data is None:
            raise lib.Refused("This list is no longer there.")
        if id_of(data) != wanted:
            raise lib.Refused("The list on the screen was an old one, so nothing was done. This is the list now.")
    return data


# --- the commands ---------------------------------------------------------------

def decide(memory, wanted, decisions):
    data = current(memory, wanted)
    kept = dict(data["decisions"], **read_decisions(decisions, data))
    data["decisions"] = {k: d for k, d in kept.items() if d is not None}
    state.save(memory, data)


def write(memory, wanted, decisions):
    data = current(memory, wanted)
    # Kept first: whatever becomes of this writing, nobody has to decide again.
    decide(memory, wanted, decisions)
    data = state.load(memory)
    decided = {k: d for k, d in read_decisions(decisions, data).items() if d is not None}
    notes, index, names = state.read_notes(memory), state.read_index(memory), state.names(memory)
    changes, written, left = [], [], []
    for p in data["proposals"]:
        d = decided.get(p["id"], {"do": "open"})
        stale = tidy.out_of_date(p, notes, data["read"], names)
        if stale or d["do"] in ("open", "skip"):
            left.append((p, "outOfDate" if stale else d["do"], d.get("line", "")))
            continue
        what = p.get("change") or (p["options"][d["option"]]["change"] if d["option"] >= 0 else {})
        changes.append((p["files"], what, d.get("line", "")))
        written.append(p)
    if not changes:
        raise lib.Refused("Nothing was written: every accepted proposal is out of date.")
    gone = data.get("gone") or {}
    new, new_index = tidy.apply(notes, index, changes, gone, names)
    for name in new:
        if new[name] != notes.get(name):
            lib.check_content(new[name])
    before = dict(notes, **{INDEX: index if INDEX in names else None})
    after = dict({n: None for n in notes}, **new, **{INDEX: new_index})

    def finish(backup):
        now, now_index = state.read_notes(memory), state.read_index(memory)
        found = tidy.check(now, now_index, state.names(memory))
        found["different"] = sorted(n for n in set(now) | set(new) if now.get(n) != new.get(n))

        undo = data.get("undo") or {"files": {}, "index": {
            "first": before[INDEX], "old": before[INDEX], "written": before[INDEX]}}
        for name in after:
            if name == INDEX or after[name] == before.get(name):
                continue
            entry = {"after": digest(after[name]), "backup": backup if before.get(name) is not None else ""}
            first = undo["files"].get(name)
            # A second writing keeps the oldest text, unless it was changed in between.
            if first and first["after"] == digest(before.get(name)):
                entry["backup"] = first["backup"]
            undo["files"][name] = entry
        # What somebody else wrote in MEMORY.md between two writings belongs to the old one.
        undo["index"].update(old=tidy.merge_index(undo["index"]["old"], undo["index"]["written"], before[INDEX]),
                             written=after[INDEX])

        report = data.get("report") or {"written": 0, "notesBefore": len(notes), "bytesBefore": tidy.size(notes.values()),
                                        "indexBefore": tidy.size([index]), "total": len(data["proposals"])}
        ours = {p["id"] for p in data["proposals"]}
        report.update(written=report["written"] + len(written), notesAfter=len(now),
                      bytesAfter=tidy.size(now.values()), indexAfter=tidy.size([now_index]),
                      check=found, backup=backup,
                      left=[x for x in report.get("left", []) if x["id"] not in ours]
                      + [{"id": p["id"], "kind": p["kind"], "title": p["title"], "why": why, "line": line}
                         for p, why, line in left])
        # What nobody decided can still be decided later. This writing may have changed a
        # link in one of its notes; where the proposal still fits, that is no reason to
        # call it out of date. An answer whose note changed stays too: it is the owner's
        # own words, and they are in no note.
        stay = [p for p, why, line in left if why == "open" or line]
        for p, why, _ in left:
            if why == "open" and tidy.still_fits(p, new):
                data["read"].update({name: tidy.digest(new[name]) for name in p["files"]})
        known = {p["id"] for p in stay}
        data.update(stage="end", proposals=stay, decisions={k: d for k, d in data["decisions"].items() if k in known},
                    undo=undo, gone=gone, report=report, writes=data.get("writes", 0) + 1)
        state.save(memory, data)

    change(memory, data, before, after, finish)


def restore(memory, wanted):
    data = current(memory, wanted)
    undo = data.get("undo")
    if not undo:
        raise lib.Refused("There is nothing to put back.")
    folder, files = Folder(memory), undo["files"]
    changed = [n for n, e in files.items() if folder.digest(n) != e["after"]]
    if changed:
        raise lib.Refused("Not put back: " + ", ".join(sorted(changed))
                          + " changed since. The old notes are still in the backup folder.")
    notes, names = state.read_notes(memory), state.names(memory)
    index = state.read_index(memory) if INDEX in names else None
    after = {}
    for name, e in files.items():
        old = copy_of(e["backup"], name) if e["backup"] else None
        if e["backup"] and old is None:
            raise lib.Refused("Not put back: the backup of " + name + " is gone.")
        after[name] = None if old is None else old.decode("utf-8")
    gone = {n for n in files if after[n] is None}
    after[INDEX] = tidy.merge_index(undo["index"]["old"], undo["index"]["written"], index, gone,
                                    undo["index"].get("first"))
    change(memory, data, dict({n: notes.get(n) for n in files}, **{INDEX: index}), after,
           lambda _: state.forget(memory))


def drop(memory, wanted):
    data = current(memory, wanted)
    if not data.get("undo"):
        state.forget(memory)
        return
    for x in data["report"]["left"]:
        x["why"] = "skip" if x["why"] == "open" else x["why"]
    data.update(proposals=[], decisions={}, writes=data["writes"] + 1)
    state.save(memory, data)


def main(argv):
    if not argv or OPS.get(argv[0]) != len(argv):
        return emit({"ok": False, "error": "usage: tidy-op.py <load|decide|write|restore|drop|forget> "
                                           "<project_root> [list id] [decisions]"}, 2)
    op, rest = argv[0], argv[2:]
    # The panel stops a helper when the user opens another project; a command that
    # changes something goes on to its end.
    if op != "load":
        signal.signal(signal.SIGTERM, signal.SIG_IGN)
    try:
        try:
            memory = state.memory_dir(argv[1])
        except lib.Refused:
            if op == "load":
                return emit({"ok": True, "list": None})
            raise
        if op != "load":
            with lib.project_lock(memory):
                if op == "forget":
                    current(memory, *rest)
                    state.forget(memory)
                else:
                    {"decide": decide, "write": write, "restore": restore, "drop": drop}[op](memory, *rest)
        return emit({"ok": True, "list": view(memory)})
    except lib.Refused as e:
        return emit({"ok": False, "error": str(e)}, 1)
    except OSError as e:
        return emit({"ok": False, "error": "Could not write the notes: " + (e.strerror or "I/O error")}, 1)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
