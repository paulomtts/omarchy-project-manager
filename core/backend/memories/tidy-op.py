#!/usr/bin/env python3
"""What the owner does with the list tidy-run.py left: look, decide, write, put back.

    tidy-op.py load    <project_root>
    tidy-op.py decide  <project_root> <decisions>
    tidy-op.py write   <project_root> <decisions>
    tidy-op.py restore <project_root>
    tidy-op.py forget  <project_root>

<decisions> is JSON, {proposal id: {"do": "accept" | "skip" | "answer", "option": N,
"line": "..."}}. An answer takes option N's change (-1 for none) and adds `line`, the
owner's decision, to the end of the question's first note.

`write` compares each note with what the AI read, in the same lock as the writing; a
proposal whose note changed since is not written and says so. Everything it touches is
first copied to one folder in memory-op.py's backups; if that fails nothing changes, and
if a write fails what was written is put back. Then it reads the folder again: every note
in MEMORY.md, no line without a note, no link to nothing, each note as it was accepted.

`restore` puts back every note a tidy-up changed. It is refused, whole, when one of them
was changed since: half a tidy-up would lose text.

Prints one JSON line: {"ok": true, "list": {...} | null} (the list as the screen shows
it) or {"ok": false, "error": "..."}.
"""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import memory_lib as lib  # noqa: E402
import tidy_lib as tidy  # noqa: E402
import tidy_state as state  # noqa: E402
from common.atomic_write import write_atomic  # noqa: E402
from common.json_line import emit  # noqa: E402

OPS = {"load": 2, "decide": 3, "write": 3, "restore": 2, "forget": 2}


def view(memory):
    """The list with what is true now: which proposals are out of date."""
    data = state.load(memory)
    if data is None:
        return None
    notes = state.read_notes(memory)
    for p in data["proposals"]:
        p["outOfDate"] = tidy.out_of_date(p, notes, data["read"])
    yes = [(p["files"], p["change"], "") for p in data["proposals"] if "change" in p and not p["outOfDate"]]
    after, _ = tidy.apply(notes, "", yes, data.get("gone"))
    data["ifAll"] = {"notes": len(notes), "bytes": tidy.size(notes.values()),
                     "notesAfter": len(after), "bytesAfter": tidy.size(after.values())}
    for p in data["proposals"]:
        # What a proposal would write is this helper's business, not the screen's.
        p.pop("change", None)
        for o in p.get("options", []):
            o.pop("change", None)
    for private in ("read", "undo", "gone", "version"):
        data.pop(private, None)
    return data


def read_decisions(text, data):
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
        if p is None or not isinstance(d, dict):
            continue
        if d.get("do") == "skip":
            good[key] = {"do": "skip"}
        elif d.get("do") == "accept" and p["kind"] != "ask":
            good[key] = {"do": "accept"}
        elif d.get("do") == "answer" and p["kind"] == "ask":
            option, line = d.get("option"), d.get("line")
            line = " ".join(line.split()) if isinstance(line, str) else ""
            if type(option) is int and -1 <= option < len(p["options"]) and line:
                good[key] = {"do": "answer", "option": option, "line": line[:2000]}
    return good


def put(memory, files):
    """Write {name: text, or None to remove}; on a failure put back what was there."""
    real = lib.note_paths(memory)
    real[lib.MEMORY_INDEX] = state.index_path(memory)
    before, done = {}, []
    for name in files:
        path = real.setdefault(name, os.path.join(os.path.realpath(memory), name))
        try:
            with open(path, "rb") as f:
                before[name] = f.read()
        except FileNotFoundError:
            before[name] = None

    def one(name, data):
        if data is not None:
            write_atomic(real[name], data)
        elif os.path.lexists(os.path.join(memory, name)):
            os.remove(os.path.join(memory, name))
    try:
        # What is removed goes last: its text is in another note by then.
        for name in sorted(files, key=lambda n: files[n] is None):
            done.append(name)
            one(name, None if files[name] is None else files[name].encode("utf-8"))
    except OSError:
        for name in done:
            try:
                one(name, before[name])
            except OSError:
                pass
        raise


def back_up(memory, names):
    real = lib.note_paths(memory)
    real[lib.MEMORY_INDEX] = state.index_path(memory)
    return lib.make_backup(memory, [(n, real[n]) for n in names if n in real and os.path.exists(real[n])])


def changes_of(old, new):
    return {n: new.get(n) for n in sorted(set(old) | set(new)) if old.get(n) != new.get(n)}


def write(memory, decisions):
    with lib.project_lock(memory):
        data = state.load(memory)
        if data is None:
            raise lib.Refused("This list is no longer there.")
        decided = read_decisions(decisions, data)
        notes, index = state.read_notes(memory), state.read_index(memory)
        changes, written, left = [], [], []
        for p in data["proposals"]:
            d = decided.get(p["id"], {"do": "open"})
            stale = tidy.out_of_date(p, notes, data["read"])
            if stale or d["do"] in ("open", "skip"):
                left.append((p, "outOfDate" if stale else d["do"]))
                continue
            change = p.get("change") or (p["options"][d["option"]]["change"] if d["option"] >= 0 else {})
            changes.append((p["files"], change, d.get("line", "")))
            written.append(p)
        if not changes:
            raise lib.Refused("Nothing was written: every accepted proposal is out of date.")
        gone = data.get("gone") or {}
        new, new_index = tidy.apply(notes, index, changes, gone)
        for name in new:
            if new[name] != notes.get(name):
                lib.check_content(new[name])
        others = state.unreadable(memory)
        for name in others:
            # A note that is no text was not read, but it is a note: it keeps its line.
            had = lib.index_targets(index).get(name)
            if had and name not in lib.index_targets(new_index):
                new_index = new_index.rstrip("\n") + "\n- [" + had[0] + "](" + name + ")" + (" — " + had[1] if had[1] else "") + "\n"
        files = changes_of(notes, new)
        backup = back_up(memory, [*files, lib.MEMORY_INDEX])
        todo = dict(files)
        if new_index != index:
            todo[lib.MEMORY_INDEX] = new_index
        put(memory, todo)

        now, now_index = state.read_notes(memory), state.read_index(memory)
        found = tidy.check(now, now_index)
        found["stray"] = [n for n in found["stray"] if n not in others]
        found["different"] = sorted(n for n in set(now) | set(new) if now.get(n) != new.get(n))

        undo = data.get("undo") or {"files": {}, "index": {}}
        for name in files:
            entry = {"after": None if new.get(name) is None else tidy.digest(new[name]),
                     "backup": backup if name in notes else ""}
            first = undo["files"].get(name)
            # A second writing keeps the oldest text, unless the owner changed it in between.
            if first and first["after"] == (tidy.digest(notes[name]) if name in notes else None):
                entry["backup"] = first["backup"]
            undo["files"][name] = entry
        undo["index"] = {"after": tidy.digest(new_index), "backup": undo["index"].get("backup") or backup,
                         "before": undo["index"].get("before", index != "")}

        report = data.get("report") or {"written": 0, "notesBefore": len(notes), "bytesBefore": tidy.size(notes.values()),
                                        "indexBefore": tidy.size([index]), "total": len(data["proposals"])}
        report.update(written=report["written"] + len(written), notesAfter=len(now),
                      bytesAfter=tidy.size(now.values()), indexAfter=tidy.size([now_index]),
                      check=found, backup=backup,
                      left=[x for x in report.get("left", []) if x["id"] not in {p["id"] for p in data["proposals"]}]
                      + [{"id": p["id"], "kind": p["kind"], "title": p["title"], "why": why} for p, why in left])
        # What nobody decided can still be decided later. This writing may have changed a
        # link in one of its notes; where the proposal still fits, that is no reason to
        # call it out of date.
        open_now = [p for p, why in left if why == "open"]
        for p in open_now:
            if tidy.still_fits(p, now):
                data["read"].update({name: tidy.digest(now[name]) for name in p["files"]})
        data.update(stage="end", proposals=open_now, decisions={}, undo=undo, gone=gone, report=report)
        state.save(memory, data)


def restore(memory):
    with lib.project_lock(memory):
        data = state.load(memory)
        undo = (data or {}).get("undo")
        if not undo:
            raise lib.Refused("There is nothing to put back.")
        notes, index = state.read_notes(memory), state.read_index(memory)
        changed = [n for n, e in undo["files"].items()
                   if (tidy.digest(notes[n]) if n in notes else None) != e["after"]]
        if changed:
            raise lib.Refused("Not put back: " + ", ".join(sorted(changed))
                              + " changed since. The old notes are still in the backup folder.")
        new = dict(notes)
        for name, e in undo["files"].items():
            new.pop(name, None)
            if e["backup"]:
                new[name] = _copy(e["backup"], name)
        if tidy.digest(index) == undo["index"]["after"]:
            old_index = _copy(undo["index"]["backup"], lib.MEMORY_INDEX) if undo["index"]["before"] else ""
        else:
            # Another note was added since: keep its line, and bring back the old ones.
            old_index = index
            for name in undo["files"]:
                if name not in new:
                    cut = lib.index_without_note(old_index, name)
                    old_index = old_index if cut is None else cut
                else:
                    old_index = lib.index_with_note(old_index, name, new[name])
        files = changes_of(notes, new)
        back_up(memory, [*files, lib.MEMORY_INDEX])
        put(memory, dict(files, **{lib.MEMORY_INDEX: old_index}))
        state.forget(memory)


def _copy(folder, name):
    try:
        with open(os.path.join(folder, name), "rb") as f:
            return f.read().decode("utf-8")
    except (OSError, UnicodeDecodeError):
        raise lib.Refused("Not put back: the backup of " + name + " could not be read.")


def main(argv):
    if not argv or OPS.get(argv[0]) != len(argv):
        return emit({"ok": False, "error": "usage: tidy-op.py <load|decide|write|restore|forget> <project_root> [decisions]"}, 2)
    try:
        try:
            memory = state.memory_dir(argv[1])
        except lib.Refused:
            if argv[0] == "load":
                return emit({"ok": True, "list": None})
            raise
        if argv[0] == "decide":
            with lib.project_lock(memory):
                data = state.load(memory)
                if data is not None:
                    state.save(memory, dict(data, decisions=read_decisions(argv[2], data)))
        elif argv[0] == "write":
            write(memory, argv[2])
        elif argv[0] == "restore":
            restore(memory)
        elif argv[0] == "forget":
            with lib.project_lock(memory):
                state.forget(memory)
        return emit({"ok": True, "list": view(memory)})
    except lib.Refused as e:
        return emit({"ok": False, "error": str(e)}, 1)
    except OSError as e:
        return emit({"ok": False, "error": "Could not write the notes: " + (e.strerror or "I/O error")}, 1)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
