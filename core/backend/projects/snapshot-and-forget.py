#!/usr/bin/env python3
"""Save a snapshot of an unlit project, then `unlit forget` it.

    snapshot-and-forget.py <root_path> [name]

The snapshot comes first and is mandatory: if nothing can be saved, the
project is NOT forgotten. It lands in $OMARCHY_PROJECT_MANAGER_SNAPSHOT_DIR (default
~/Snapshots/omarchy-project-manager; the old BRD_VIEWER_SNAPSHOT_DIR still works) as <name>-<UTC timestamp>/ holding

  export.json    the whole board (cards, issues, documents, comments, tags,
                 refs), which `unlit import` restores from: `unlit export` run
                 in the project, or, when that cannot run (e.g. the project
                 directory is gone), the project's entry of `unlit export --all`
                 whose root_path is <root_path>
  project.json   name, path and time
  RESTORE.txt    how to bring it back

Prints one JSON line -- {"ok": true, "snapshot": dir} or {"ok": false,
"error": message} -- and exits 0 or non-zero accordingly.
"""
import json
import os
import re
import shutil
import subprocess
import sys
from datetime import datetime, timezone

TIMEOUT_SECONDS = 30
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
from common.json_line import emit  # noqa: E402


def fail(message, code=1):
    return emit({"ok": False, "error": message}, code)


def run_unlit(args, cwd=None):
    try:
        proc = subprocess.run(["unlit", *args], cwd=cwd, capture_output=True, text=True, timeout=TIMEOUT_SECONDS)
    except FileNotFoundError:
        return None, "unlit was not found on PATH"
    except subprocess.TimeoutExpired:
        return None, "unlit timed out"
    return proc, ""


def unlit_ok(proc):
    if proc is None or proc.returncode != 0:
        return False
    try:
        return json.loads(proc.stdout).get("ok") is True
    except ValueError:
        return False


def unlit_error(proc, fallback):
    if proc is None:
        return fallback
    try:
        return str(json.loads(proc.stdout)["error"]["message"])
    except (ValueError, KeyError, TypeError):
        return (proc.stderr or proc.stdout or fallback).strip() or fallback


def entry_from_all(root_path):
    """`unlit export --all` cut down to the entry of the project registered at
    exactly `root_path`, as export text; None when there is none."""
    proc, _ = run_unlit(["export", "--all"])
    if not unlit_ok(proc):
        return None
    try:
        data = json.loads(proc.stdout)["data"]
        entries = [e for e in data["projects"] if e["project"]["root_path"] == root_path]
        if not entries:
            return None
        return json.dumps({"ok": True, "data": {"brd_export": data["brd_export"], "projects": entries}}) + "\n"
    except (KeyError, TypeError):
        return None


def snapshot_base():
    return (os.environ.get("OMARCHY_PROJECT_MANAGER_SNAPSHOT_DIR") or os.environ.get("BRD_VIEWER_SNAPSHOT_DIR")
            or os.path.expanduser("~/Snapshots/omarchy-project-manager"))


def make_snapshot_dir(name):
    safe = re.sub(r"[^A-Za-z0-9._-]+", "-", name).strip("-.") or "project"
    stamp = datetime.now(timezone.utc).strftime("%Y%m%d-%H%M%S")
    os.makedirs(snapshot_base(), exist_ok=True)
    suffix = 0
    while True:
        leaf = "%s-%s" % (safe, stamp) + ("-%d" % suffix if suffix else "")
        path = os.path.join(snapshot_base(), leaf)
        try:
            os.mkdir(path)
            return path
        except FileExistsError:
            suffix += 1


def restore_text(root_path, snapshot):
    lines = ["Restore the unlit project %s" % root_path, ""]
    lines.append('  mkdir -p "%s"   # only if the directory no longer exists' % root_path)
    lines.append('  cd "%s"' % root_path)
    lines.append("  unlit init")
    lines.append('  unlit import "%s"' % os.path.join(snapshot, "export.json"))
    return "\n".join(lines) + "\n"


def main(argv):
    if not argv or not argv[0]:
        return fail("usage: snapshot-and-forget.py <root_path> [name]", 2)
    root_path = argv[0]
    name = argv[1] if len(argv) > 1 and argv[1] else os.path.basename(os.path.normpath(root_path))

    export_text = None
    if os.path.isdir(root_path):
        proc, _ = run_unlit(["export"], cwd=root_path)
        if unlit_ok(proc):
            export_text = proc.stdout
    if export_text is None:
        export_text = entry_from_all(root_path)
    if export_text is None:
        return fail("could not snapshot the project, so it was not removed")

    snapshot = make_snapshot_dir(name)
    try:
        with open(os.path.join(snapshot, "export.json"), "w", encoding="utf-8") as f:
            f.write(export_text)
        with open(os.path.join(snapshot, "project.json"), "w", encoding="utf-8") as f:
            json.dump({"name": name, "root_path": root_path,
                       "saved_at": datetime.now(timezone.utc).isoformat()}, f, indent=2)
        with open(os.path.join(snapshot, "RESTORE.txt"), "w", encoding="utf-8") as f:
            f.write(restore_text(root_path, snapshot))
    except OSError as e:
        shutil.rmtree(snapshot, ignore_errors=True)
        return fail("could not write the snapshot (%s), so the project was not removed" % e)

    proc, problem = run_unlit(["forget", root_path])
    if not unlit_ok(proc):
        return fail("%s (a snapshot was saved to %s)" % (unlit_error(proc, problem or "unlit forget failed"), snapshot))
    return emit({"ok": True, "snapshot": snapshot}, 0)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
