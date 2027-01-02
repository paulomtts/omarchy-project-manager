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

def real_path(memory, name):
    if name == lib.MEMORY_INDEX:
        return state.index_path(memory)
    return lib.note_paths(memory).get(name, os.path.join(os.path.realpath(memory), name))


def on_disk(memory, name):
    """The digest of a file now, or None when it is not there."""
    path = real_path(memory, name)
    if not os.path.lexists(path):
        return None
    with open(path, "rb") as f:
        return tidy.digest_bytes(f.read())


def copy_of(folder, name):
    try:
        with open(os.path.join(folder, name), "rb") as f:
            return f.read()
    except OSError:
        raise lib.Refused("The backup of " + name + " could not be read.")


def put(memory, name, content):
    """Write one file, or remove it for None. A new one never lands on another."""
    path = real_path(memory, name)
    if content is None:
        if os.path.lexists(os.path.join(memory, name)):
            os.remove(os.path.join(memory, name))
    elif os.path.lexists(path):
        write_atomic(path, content)
    else:
        write_new(path, content)


def change(memory, data, before, after, finish):
    """Turn the files `before` into `after` ({name: text or None}, MEMORY.md too), then
    call finish(backup), which saves what the list says from now on."""
    files = {n: after[n] for n in sorted(after) if after[n] != before.get(n)}
    backup = lib.make_backup(memory, [(n, real_path(memory, n)) for n in files if before.get(n) is not None])
    digests = {n: [None if t is None else tidy.digest(t) for t in (before.get(n), files[n])] for n in files}
    data["pending"] = {"backup": backup, "files": digests}
    state.save(memory, data)
    try:
        # What is removed goes last: its text is in another note by then.
        for name in sorted(files, key=lambda n: files[n] is None):
            if on_disk(memory, name) != digests[name][0]:
                raise lib.Refused(name + " changed just now, so nothing was written. Look at the list again.")
            put(memory, name, None if files[name] is None else files[name].encode("utf-8"))
        del data["pending"]
        finish(backup)
    except (OSError, lib.Refused):
        take_back(memory, state.load(memory))
        raise


def take_back(memory, data):
    """Undo a change that did not get to its end. A file that is neither as before nor as
    it was about to be is somebody else's work by now and stays."""
    pending = (data or {}).get("pending")
    if not pending:
        return
    for name, (before, after) in pending["files"].items():
        now = on_disk(memory, name)
        if now == after and now != before:
            put(memory, name, None if before is None else copy_of(pending["backup"], name))
    del data["pending"]
    state.save(memory, data)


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
    had_index = os.path.lexists(os.path.join(memory, lib.MEMORY_INDEX))
    before = dict(notes, **{lib.MEMORY_INDEX: index if had_index else None})
    after = dict({n: None for n in notes}, **new, **{lib.MEMORY_INDEX: new_index})

    def finish(backup):
        now, now_index = state.read_notes(memory), state.read_index(memory)
        found = tidy.check(now, now_index, state.names(memory))
        found["different"] = sorted(n for n in set(now) | set(new) if now.get(n) != new.get(n))

        undo = data.get("undo") or {"files": {}}
        for name in after:
            if after[name] == before.get(name):
                continue
            entry = {"after": None if after[name] is None else tidy.digest(after[name]),
                     "backup": backup if before.get(name) is not None else ""}
            first = undo["files"].get(name)
            # A second writing keeps the oldest text, unless it was changed in between.
            if first and first["after"] == (None if before.get(name) is None else tidy.digest(before[name])):
                entry["backup"] = first["backup"]
            elif first and name == lib.MEMORY_INDEX:
                entry.update(backup=first["backup"], mixed=True)
            undo["files"][name] = entry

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
        kept = dict(data["decisions"], **decided)
        data.update(stage="end", proposals=stay, decisions={k: d for k, d in kept.items() if k in known},
                    undo=undo, gone=gone, report=report, writes=data.get("writes", 0) + 1)
        state.save(memory, data)

    change(memory, data, before, after, finish)


def restore(memory, wanted):
    data = current(memory, wanted)
    undo = data.get("undo")
    if not undo:
        raise lib.Refused("There is nothing to put back.")
    files = {n: e for n, e in undo["files"].items() if n != lib.MEMORY_INDEX}
    changed = [n for n, e in files.items() if on_disk(memory, n) != e["after"]]
    if changed:
        raise lib.Refused("Not put back: " + ", ".join(sorted(changed))
                          + " changed since. The old notes are still in the backup folder.")
    notes, index = state.read_notes(memory), state.read_index(memory)
    before = dict({n: notes.get(n) for n in files}, **{lib.MEMORY_INDEX: index})
    after = {n: copy_of(e["backup"], n).decode("utf-8") if e["backup"] else None for n, e in files.items()}
    entry = undo["files"].get(lib.MEMORY_INDEX)
    if entry is None:
        after[lib.MEMORY_INDEX] = index
    else:
        old = copy_of(entry["backup"], lib.MEMORY_INDEX).decode("utf-8") if entry["backup"] else None
        if entry.get("mixed") or on_disk(memory, lib.MEMORY_INDEX) != entry["after"]:
            # Somebody else wrote in it too: bring back only the lines of these notes.
            for name in files:
                index = lib.index_with_line(index, name, lib.index_line(old or "", name))
            old = index
        after[lib.MEMORY_INDEX] = old
    change(memory, data, before, after, lambda _: state.forget(memory))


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
