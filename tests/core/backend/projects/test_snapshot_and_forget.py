"""snapshot-and-forget.py against a fake `unlit`, in a throwaway HOME: the real
unlit, the real registry, and the user's real ~/Snapshots are never touched."""
import json
import os
import shutil
import stat
import subprocess
import sys
from pathlib import Path

import pytest

SCRIPT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..", "..", "core", "backend", "projects", "snapshot-and-forget.py")

FAKE_UNLIT = """#!/bin/sh
echo "unlit $* (cwd=$(pwd))" >> "$CALLS"
case "$1 $2" in
  "export --all")
    cat "$FAKE_ALL" ;;
  "export ")
    if [ "$FAKE_EXPORT_FAIL" = 1 ]; then
      echo '{"ok": false, "error": {"type": "ProjectNotFoundError", "message": "boom"}}'; exit 1
    fi
    echo '{"ok": true, "data": {"brd_export": 2, "projects": [{"project": {"id": "p"}, "cards": [{"id": "a", "title": "T"}], "issues": [], "documents": [], "comments": [], "tags": [], "refs": []}]}}' ;;
  forget*)
    echo "snapshot_files_at_forget=$(ls "$OMARCHY_PROJECT_MANAGER_SNAPSHOT_DIR"/*/export.json 2>/dev/null | wc -l)" >> "$CALLS"
    if [ "$FAKE_FORGET_FAIL" = 1 ]; then
      echo '{"ok": false, "error": {"type": "ProjectNotFoundError", "message": "nope"}}'; exit 1
    fi
    echo '{"ok": true, "data": {}}' ;;
esac
"""


@pytest.fixture
def box(tmp_path):
    bindir = tmp_path / "bin"
    bindir.mkdir()
    fake = bindir / "unlit"
    fake.write_text(FAKE_UNLIT)
    fake.chmod(fake.stat().st_mode | stat.S_IEXEC)
    for tool in ("cat", "ls", "wc"):  # used by the fake unlit itself
        (bindir / tool).symlink_to(shutil.which(tool))
    home = tmp_path / "home"
    home.mkdir()
    snaps = tmp_path / "snaps"
    project = tmp_path / "my project"
    project.mkdir()
    calls = tmp_path / "calls.log"
    calls.write_text("")
    everything = tmp_path / "export-all.json"
    everything.write_text(json.dumps({"ok": True, "data": {"brd_export": 2, "projects": []}}) + "\n")
    env = {
        "HOME": str(home),
        "XDG_DATA_HOME": str(tmp_path / "xdg"),
        "PATH": str(bindir),
        "CALLS": str(calls),
        "FAKE_ALL": str(everything),
        "OMARCHY_PROJECT_MANAGER_SNAPSHOT_DIR": str(snaps),
    }
    return {"env": env, "tmp": tmp_path, "snaps": snaps, "project": project, "calls": calls, "home": home,
            "all": everything}


def run(box, *args, extra_env=None):
    env = dict(box["env"], **(extra_env or {}))
    proc = subprocess.run([sys.executable, SCRIPT, *args], env=env, capture_output=True, text=True)
    out = proc.stdout.strip().splitlines()
    return proc.returncode, (json.loads(out[-1]) if out else None), proc.stderr


def calls(box):
    return box["calls"].read_text().splitlines()


def register(box, *roots):
    """`unlit export --all` answers one entry per root, each holding one card named after it."""
    entries = [{"project": {"id": "p%d" % i, "name": "n", "root_path": str(root)},
                "cards": [{"id": "card-of-%s" % Path(root).name, "title": "T"}], "issues": [],
                "documents": [], "comments": [], "tags": [], "refs": []}
               for i, root in enumerate(roots)]
    box["all"].write_text(json.dumps({"ok": True, "data": {"brd_export": 2, "projects": entries}}) + "\n")


def test_snapshots_then_forgets(box):
    code, result, err = run(box, str(box["project"]), "My Project")
    assert code == 0 and result["ok"] is True, (result, err)
    snap = Path(result["snapshot"])
    assert snap.is_dir() and str(snap).startswith(str(box["snaps"]))
    export = json.loads((snap / "export.json").read_text())
    assert export["data"]["brd_export"] == 2 and export["data"]["projects"][0]["cards"][0]["id"] == "a"
    assert not (snap / "tree.json").exists()
    meta = json.loads((snap / "project.json").read_text())
    assert meta["name"] == "My Project" and meta["root_path"] == str(box["project"])
    assert 'unlit import "%s"' % (snap / "export.json") in (snap / "RESTORE.txt").read_text()
    log = calls(box)
    assert any(c.startswith("unlit export") and c.endswith("(cwd=%s)" % box["project"]) for c in log)
    assert any(c.startswith("unlit forget %s" % box["project"]) for c in log)


def test_snapshot_exists_before_forget_runs(box):
    code, result, _ = run(box, str(box["project"]), "p")
    assert code == 0
    assert "snapshot_files_at_forget=1" in calls(box)


def only_entry(snapshot):
    [entry] = json.loads((snapshot / "export.json").read_text())["data"]["projects"]
    return entry


def test_falls_back_to_the_projects_entry_of_export_all_when_export_fails(box):
    register(box, box["tmp"] / "other", box["project"])
    code, result, err = run(box, str(box["project"]), "p", extra_env={"FAKE_EXPORT_FAIL": "1"})
    assert code == 0 and result["ok"] is True, (result, err)
    snap = Path(result["snapshot"])
    assert only_entry(snap)["project"]["root_path"] == str(box["project"])
    assert json.loads((snap / "export.json").read_text())["data"]["brd_export"] == 2
    assert 'unlit import "%s"' % (snap / "export.json") in (snap / "RESTORE.txt").read_text()
    assert "snapshot_files_at_forget=1" in calls(box)
    assert any(c.startswith("unlit forget") for c in calls(box))


def test_missing_project_dir_is_taken_from_export_all(box):
    gone = box["tmp"] / "deleted-dir"
    register(box, gone, box["project"])
    code, result, err = run(box, str(gone), "gone")
    assert code == 0 and result["ok"] is True, (result, err)
    assert only_entry(Path(result["snapshot"]))["cards"][0]["id"] == "card-of-deleted-dir"
    assert not any(c.startswith("unlit export (") for c in calls(box))
    assert any(c.startswith("unlit forget %s" % gone) for c in calls(box))


def test_refuses_to_forget_when_nothing_can_be_snapshotted(box):
    register(box, box["tmp"] / "other")
    code, result, _ = run(box, str(box["project"]), "p", extra_env={"FAKE_EXPORT_FAIL": "1"})
    assert code != 0 and result["ok"] is False
    assert not any(c.startswith("unlit forget") for c in calls(box))
    assert not box["snaps"].exists() or not any(box["snaps"].iterdir())


def test_forget_failure_is_reported_and_the_snapshot_is_kept(box):
    code, result, _ = run(box, str(box["project"]), "p", extra_env={"FAKE_FORGET_FAIL": "1"})
    assert code != 0 and result["ok"] is False
    assert "nope" in result["error"]
    assert list(box["snaps"].iterdir())


def test_two_snapshots_of_the_same_project_do_not_collide(box):
    first = run(box, str(box["project"]), "same")[1]["snapshot"]
    second = run(box, str(box["project"]), "same")[1]["snapshot"]
    assert first != second and Path(first).is_dir() and Path(second).is_dir()


def test_unsafe_names_are_sanitised_and_stay_inside_the_snapshot_dir(box):
    code, result, _ = run(box, str(box["project"]), "../../evil name/x")
    assert code == 0
    snap = Path(result["snapshot"]).resolve()
    assert snap.parent == box["snaps"].resolve()


def test_name_defaults_to_the_directory_name(box):
    code, result, _ = run(box, str(box["project"]))
    assert code == 0
    assert "my-project" in Path(result["snapshot"]).name


def test_default_snapshot_dir_is_under_home(box):
    env = dict(box["env"])
    del env["OMARCHY_PROJECT_MANAGER_SNAPSHOT_DIR"]
    box["env"] = env
    code, result, _ = run(box, str(box["project"]), "p")
    assert code == 0
    assert result["snapshot"].startswith(str(box["home"] / "Snapshots" / "omarchy-project-manager"))


def test_requires_a_path_argument(box):
    code, result, _ = run(box)
    assert code != 0 and result["ok"] is False
    assert calls(box) == []


def test_the_old_snapshot_dir_variable_is_still_honoured(box):
    env = dict(box["env"])
    env["BRD_VIEWER_SNAPSHOT_DIR"] = env.pop("OMARCHY_PROJECT_MANAGER_SNAPSHOT_DIR")
    box["env"] = env
    code, result, _ = run(box, str(box["project"]), "p")
    assert code == 0
    assert Path(result["snapshot"]).resolve().parent == box["snaps"].resolve()
