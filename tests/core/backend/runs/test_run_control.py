"""run-control.py: an `unlit pause|resume|cancel|reset` passthrough, one JSON line on every path.

Hermetic: a fake `unlit` lives on a temp PATH and serves hand-written fixtures from
FAKE_AM_DIR, appending each call's argv to calls.log; HOME and XDG_DATA_HOME are
temp. The real `unlit` and real data are never touched.
"""
import importlib.util
import json
import os
import select
import signal
import stat
import subprocess
import sys
import tempfile
import time

import pytest

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..", "..", "..", "..")
SCRIPT = os.path.join(ROOT, "core", "backend", "runs", "run-control.py")

# The fake unlit logs its argv, then (keyed on the subcommand: pause, resume,
# cancel or reset) writes FAKE_AM_DIR/<name>.err to stderr if present, prints
# FAKE_AM_DIR/<name>.out verbatim and exits with FAKE_AM_DIR/<name>.code
# (default 0). Fixtures are copied as bytes, so they may hold invalid UTF-8. A
# missing .out fixture behaves like real unlit for an unknown run: an
# UnknownRunError envelope and exit 3.
FAKE_AM = '''#!/usr/bin/env python3
import json, os, sys
d = os.environ["FAKE_AM_DIR"]
args = sys.argv[1:]
with open(os.path.join(d, "calls.log"), "a") as f:
    f.write(json.dumps(args) + "\\n")
name = args[0] if args[:1] in (["pause"], ["resume"], ["cancel"], ["reset"]) else "other"
out = os.path.join(d, name + ".out")
if not os.path.exists(out):
    sys.stdout.write(json.dumps({"error": {"message": "unknown run", "type": "UnknownRunError"}, "ok": False}) + "\\n")
    sys.exit(3)
err = os.path.join(d, name + ".err")
if os.path.exists(err):
    with open(err, "rb") as f:
        sys.stderr.buffer.write(f.read())
with open(out, "rb") as f:
    sys.stdout.buffer.write(f.read())
code = os.path.join(d, name + ".code")
sys.exit(int(open(code).read()) if os.path.exists(code) else 0)
'''

UNKNOWN_RUN = {"error": {"message": "unknown run", "type": "UnknownRunError"}, "ok": False}
USAGE = {"ok": False, "error": {"type": "Usage", "message":
         "usage: run-control.py <pause|resume|cancel|reset> RUN REPO"
         " [--verify CMD]... [--allow-no-verification]"}}
TRACEBACK = "Traceback (most recent call last):\nValueError: boom\n"


def write_exec(path, text):
    path.write_text(text)
    path.chmod(path.stat().st_mode | stat.S_IXUSR)


@pytest.fixture
def world(tmp_path):
    """A temp PATH with a fake unlit, its fixture dir, and a temp HOME/XDG_DATA_HOME."""
    bindir = tmp_path / "bin"
    bindir.mkdir()
    write_exec(bindir / "unlit", FAKE_AM)
    amdir = tmp_path / "unlit"
    amdir.mkdir()
    home = tmp_path / "home"
    home.mkdir()
    return {"tmp": tmp_path, "bin": bindir, "am": amdir, "home": home,
            "data": tmp_path / "data"}


def env_for(world, **extra):
    e = {
        "PATH": str(world["bin"]) + os.pathsep + "/usr/bin" + os.pathsep + "/bin",
        "HOME": str(world["home"]),
        "XDG_DATA_HOME": str(world["data"]),
        "FAKE_AM_DIR": str(world["am"]),
    }
    e.update(extra)
    return e


def run(world, args, **extra):
    """Run the helper; assert stdout is exactly one JSON line; return (exit, payload)."""
    p = subprocess.run([sys.executable, SCRIPT, *args], capture_output=True, text=True,
                       env=env_for(world, **extra), timeout=60)
    lines = p.stdout.splitlines()
    assert len(lines) == 1, (p.stdout, p.stderr)
    return p.returncode, json.loads(lines[0])


def set_raw(world, name, text, code=0, stderr=None):
    """unlit <name> prints `text` (str or bytes), writes `stderr` and exits `code`."""
    out = world["am"] / (name + ".out")
    out.write_bytes(text if isinstance(text, bytes) else text.encode())
    (world["am"] / (name + ".code")).write_text(str(code))
    if stderr is not None:
        err = world["am"] / (name + ".err")
        err.write_bytes(stderr if isinstance(stderr, bytes) else stderr.encode())


def set_envelope(world, name, envelope, code=0):
    set_raw(world, name, json.dumps(envelope) + "\n", code)


def calls(world):
    log = world["am"] / "calls.log"
    return [json.loads(line) for line in log.read_text().splitlines()] if log.exists() else []


def load_helper():
    """The script as a module (its name has a hyphen, so no plain import)."""
    spec = importlib.util.spec_from_file_location("run_control", SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def use_world(world, monkeypatch):
    for key, value in env_for(world).items():
        monkeypatch.setenv(key, value)


def one_line(capsys):
    lines = capsys.readouterr().out.splitlines()
    assert len(lines) == 1, lines
    return json.loads(lines[0])


OK = {"ok": True, "data": {"run_id": "r1"}}


# --- unlit argv -----------------------------------------------------------------

def test_pause_argv(world):
    set_envelope(world, "pause", OK)
    code, _ = run(world, ["pause", "r1", "/p"])
    assert code == 0
    made = calls(world)
    assert made == [["pause", "r1", "--repo-dir", "/p"]]
    assert "--pretty" not in made[0]
    assert "--verify" not in made[0]


def test_cancel_argv(world):
    set_envelope(world, "cancel", OK)
    code, _ = run(world, ["cancel", "r1", "/p"])
    assert code == 0
    assert calls(world) == [["cancel", "r1", "--repo-dir", "/p"]]


def test_reset_argv(world):
    set_envelope(world, "reset", OK)
    code, _ = run(world, ["reset", "r1", "/p"])
    assert code == 0
    made = calls(world)
    assert made == [["reset", "r1", "--repo-dir", "/p"]]
    assert "--pretty" not in made[0]
    assert "--verify" not in made[0]


def test_resume_argv_bare(world):
    set_envelope(world, "resume", OK)
    code, _ = run(world, ["resume", "r1", "/p"])
    assert code == 0
    assert calls(world) == [["resume", "r1", "--repo-dir", "/p"]]


def test_resume_argv_repeated_verify_in_order(world):
    set_envelope(world, "resume", OK)
    code, _ = run(world, ["resume", "r1", "/p", "--verify", "pytest -q", "--verify", "npm test"])
    assert code == 0
    assert calls(world) == [["resume", "r1", "--repo-dir", "/p",
                             "--verify", "pytest -q", "--verify", "npm test"]]


def test_resume_argv_allow_no_verification(world):
    set_envelope(world, "resume", OK)
    code, _ = run(world, ["resume", "r1", "/p", "--allow-no-verification"])
    assert code == 0
    assert calls(world) == [["resume", "r1", "--repo-dir", "/p", "--allow-no-verification"]]


def test_resume_argv_verify_then_allow(world):
    # Both flags: every --verify pair first, in the order given, then the allow flag.
    set_envelope(world, "resume", OK)
    code, _ = run(world, ["resume", "r1", "/p", "--allow-no-verification",
                          "--verify", "make check", "--verify", "ruff ."])
    assert code == 0
    assert calls(world) == [["resume", "r1", "--repo-dir", "/p", "--verify", "make check",
                             "--verify", "ruff .", "--allow-no-verification"]]


def test_args_reach_am_verbatim(world):
    # Spaces, shell metacharacters and a leading dash each arrive as one argv
    # element; a --verify value that looks like a flag is a value, not a flag.
    set_envelope(world, "resume", OK)
    code, _ = run(world, ["resume", "r 1; echo x", "/p $(whoami) & y",
                          "--verify", "-x", "--verify", "--allow-no-verification",
                          "--verify", "echo hi; ls $(pwd) &"])
    assert code == 0
    assert calls(world) == [["resume", "r 1; echo x", "--repo-dir", "/p $(whoami) & y",
                             "--verify", "-x", "--verify", "--allow-no-verification",
                             "--verify", "echo hi; ls $(pwd) &"]]


def test_reset_args_reach_am_verbatim(world):
    # reset has no options, but RUN and REPO still arrive as one argv element each.
    set_envelope(world, "reset", OK)
    code, _ = run(world, ["reset", "r 1; echo x", "/p $(whoami) & y"])
    assert code == 0
    assert calls(world) == [["reset", "r 1; echo x", "--repo-dir", "/p $(whoami) & y"]]


# --- envelope passthrough ------------------------------------------------------

@pytest.mark.parametrize("action,data", [
    ("pause", {"run_id": "r1", "action": "pause", "already_requested": True}),
    ("cancel", {"run_id": "r1", "action": "cancel", "already_requested": False}),
    ("resume", {"run_id": "r1", "status": "done"}),
    ("reset", {"run_id": "r1", "action": "reset", "status": "canceled", "open_in": []}),
])
def test_ok_envelope_passed_through(world, action, data):
    # resume's fake exits at once, so it lands inside the grace window.
    envelope = {"ok": True, "data": data}
    set_envelope(world, action, envelope)
    code, out = run(world, [action, "r1", "/p"])  # run() asserts exactly one JSON line
    assert code == 0
    assert out == envelope


@pytest.mark.parametrize("action,kind", [
    ("pause", "UnknownRunError"),
    ("pause", "NotRunningError"),
    ("cancel", "DeadRunError"),
    ("pause", "NotAcceptingError"),
    ("resume", "RunIsLiveError"),
    ("resume", "NotResumableError"),
    ("resume", "ClaimedError"),
    ("cancel", "LockTimeoutError"),
    ("reset", "RunIsLiveError"),
    ("reset", "NotResettableError"),
])
def test_refusal_passed_through_exit_0(world, action, kind):
    refusal = {"ok": False, "error": {"type": kind, "message": "refused: " + kind}}
    set_envelope(world, action, refusal, code=3)
    code, out = run(world, [action, "r1", "/p"])
    assert code == 0
    assert out == refusal


def test_missing_fixture_unknown_run(world):
    # No pause.out: the fake unlit answers UnknownRunError with exit 3.
    code, out = run(world, ["pause", "r1", "/p"])
    assert code == 0
    assert out == UNKNOWN_RUN
    assert calls(world) == [["pause", "r1", "--repo-dir", "/p"]]


def test_reset_missing_fixture_unknown_run(world):
    # No reset.out: the fake unlit answers UnknownRunError with exit 3.
    code, out = run(world, ["reset", "r1", "/p"])
    assert code == 0
    assert out == UNKNOWN_RUN
    assert calls(world) == [["reset", "r1", "--repo-dir", "/p"]]


def test_ok_wins_over_exit_code_and_stderr(world):
    # The envelope's `ok` decides, not unlit's exit code; unlit's stderr never reaches
    # the helper's stdout line.
    envelope = {"ok": True, "data": {"run_id": "r1", "already_requested": True}}
    set_raw(world, "cancel", json.dumps(envelope) + "\n", code=3,
            stderr="warning: noisy\nmore noise\n")
    code, out = run(world, ["cancel", "r1", "/p"])
    assert code == 0
    assert out == envelope


def test_pretty_printed_output_becomes_one_line(world):
    envelope = {"ok": True, "data": {"run_id": "r1", "already_requested": False}}
    set_raw(world, "pause", json.dumps(envelope, indent=2) + "\n")
    code, out = run(world, ["pause", "r1", "/p"])  # run() asserts exactly one line
    assert code == 0
    assert out == envelope


# --- failures -------------------------------------------------------------------

NOT_ENVELOPES = ["", "not json\n", "[1, 2]\n", '{"data": {}}\n', '{"ok": "true"}\n']
NOT_ENVELOPE_IDS = ["empty", "not-json", "list", "no-ok", "ok-string"]


@pytest.mark.parametrize("text", NOT_ENVELOPES, ids=NOT_ENVELOPE_IDS)
def test_exit_0_without_envelope_is_am_bad_output(world, text):
    set_raw(world, "pause", text, code=0, stderr=TRACEBACK)
    code, out = run(world, ["pause", "r1", "/p"])
    assert code == 0
    assert out["ok"] is False
    assert out["error"]["type"] == "UnlitBadOutput"
    assert out["error"]["message"].startswith("unlit pause ")
    assert out["error"]["message"].endswith("(exit 0).")


def test_reset_bad_output_names_reset(world):
    set_raw(world, "reset", "not json\n", code=0, stderr=TRACEBACK)
    code, out = run(world, ["reset", "r1", "/p"])
    assert code == 0
    assert out["ok"] is False
    assert out["error"]["type"] == "UnlitBadOutput"
    assert out["error"]["message"].startswith("unlit reset ")
    assert out["error"]["message"].endswith("(exit 0).")


def test_unlit_missing(world):
    empty = world["tmp"] / "empty-bin"
    empty.mkdir()
    code, out = run(world, ["pause", "r1", "/p"], PATH=str(empty))
    assert code == 0
    assert out == {"ok": False, "error": {"type": "UnlitMissing", "message": "unlit is not installed."}}
    assert calls(world) == []


def test_reset_am_missing(world):
    empty = world["tmp"] / "empty-bin"
    empty.mkdir()
    code, out = run(world, ["reset", "r1", "/p"], PATH=str(empty))
    assert code == 0
    assert out == {"ok": False, "error": {"type": "UnlitMissing", "message": "unlit is not installed."}}
    assert calls(world) == []


def test_usage_wins_over_am_missing(world):
    # The arguments are checked before unlit is looked for.
    empty = world["tmp"] / "empty-bin"
    empty.mkdir()
    code, out = run(world, ["stop", "r1", "/p"], PATH=str(empty))
    assert code == 2
    assert out == USAGE


@pytest.mark.parametrize("args", [
    [],
    ["pause", "r1"],
    ["stop", "r1", "/p"],
    ["pause", "r1", "/p", "extra"],
    ["pause", "r1", "/p", "--verify", "pytest"],
    ["cancel", "r1", "/p", "--verify", "pytest"],
    ["pause", "r1", "/p", "--allow-no-verification"],
    ["resume", "r1", "/p", "--verify"],
    ["resume", "r1", "/p", "--pretty"],
    ["pause", "", "/p"],
    ["pause", "r1", ""],
    ["pause", "-r1", "/p"],
    ["reset", "r1", "/p", "--verify", "pytest"],
    ["reset", "r1", "/p", "--allow-no-verification"],
    ["reset", "r1", "/p", "extra"],
    ["Reset", "r1", "/p"],
    ["reset", "-r1", "/p"],
    ["reset", "", "/p"],
    ["reset", "r1"],
], ids=["none", "two", "unknown-action", "extra-positional", "verify-pause",
        "verify-cancel", "allow-pause", "verify-last", "unknown-option",
        "empty-run", "empty-repo", "dash-run", "verify-reset", "allow-reset",
        "extra-reset", "capital-reset", "dash-run-reset", "empty-run-reset",
        "two-reset"])
def test_usage(world, args):
    code, out = run(world, args)
    assert code == 2
    assert out == USAGE
    assert calls(world) == []


@pytest.mark.parametrize("action", ["pause", "resume", "reset"])
def test_unlit_cannot_start_is_helper_error(world, action):
    # Executable (so shutil.which finds it) but unstartable: subprocess raises
    # OSError and guarded() must still print exactly one JSON line.
    write_exec(world["bin"] / "unlit", "#!/nonexistent/interpreter\n")
    code, out = run(world, [action, "r1", "/p"])
    assert code == 0
    assert out["ok"] is False
    assert out["error"]["type"] == "HelperError"
    assert out["error"]["message"].startswith("The run control failed: ")


def test_unlit_does_not_inherit_stdin(world):
    # The helper's stdin is an open pipe that never sends EOF. An unlit that reads
    # stdin must get EOF at once (stdin is /dev/null), not block on that pipe.
    write_exec(world["bin"] / "unlit",
               "#!/usr/bin/env python3\nimport json, sys\nsys.stdin.read()\n"
               "print(json.dumps({'ok': True, 'data': {'run_id': 'r1'}}))\n")
    p = subprocess.Popen([sys.executable, SCRIPT, "pause", "r1", "/p"], stdin=subprocess.PIPE,
                         stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                         env=env_for(world))
    try:
        code = p.wait(timeout=15)
    except subprocess.TimeoutExpired:
        p.kill()
        p.wait()
        pytest.fail("unlit blocked reading the helper's stdin")
    finally:
        p.stdin.close()
    lines = p.stdout.read().splitlines()
    p.stdout.close()
    p.stderr.close()
    assert code == 0
    assert len(lines) == 1
    assert json.loads(lines[0]) == {"ok": True, "data": {"run_id": "r1"}}


# --- timing ---------------------------------------------------------------------

def test_pause_timeout_is_helper_error(world, monkeypatch, capsys):
    # An unlit that hangs is cut off after AM_TIMEOUT and reported as HelperError
    # (shortened here so the test does not wait the real 60 s).
    write_exec(world["bin"] / "unlit", "#!/usr/bin/env python3\nimport time\ntime.sleep(10)\n")
    helper = load_helper()
    assert helper.AM_TIMEOUT == 60
    monkeypatch.setattr(helper, "AM_TIMEOUT", 0.5)
    use_world(world, monkeypatch)
    code = helper.guarded(["pause", "r1", "/p"])
    out = one_line(capsys)
    assert code == 0
    assert out["ok"] is False
    assert out["error"]["type"] == "HelperError"
    assert out["error"]["message"].startswith("The run control failed: ")


def test_reset_timeout_is_helper_error(world, monkeypatch, capsys):
    # reset answers at once like pause: a hanging unlit is cut off after AM_TIMEOUT.
    write_exec(world["bin"] / "unlit", "#!/usr/bin/env python3\nimport time\ntime.sleep(10)\n")
    helper = load_helper()
    assert helper.AM_TIMEOUT == 60
    monkeypatch.setattr(helper, "AM_TIMEOUT", 0.5)
    use_world(world, monkeypatch)
    code = helper.guarded(["reset", "r1", "/p"])
    out = one_line(capsys)
    assert code == 0
    assert out["ok"] is False
    assert out["error"]["type"] == "HelperError"
    assert out["error"]["message"].startswith("The run control failed: ")


def test_reset_is_never_detached(world, monkeypatch, capsys):
    # An unlit reset slower than RESUME_GRACE is still waited for and its envelope
    # printed: only resume is ever started detached.
    envelope = {"ok": True, "data": {"run_id": "r1", "action": "reset",
                                     "status": "canceled", "open_in": []}}
    write_exec(world["bin"] / "unlit",
               "#!/usr/bin/env python3\nimport json, time\ntime.sleep(1)\n"
               "print(json.dumps(%r))\n" % (envelope,))
    helper = load_helper()
    monkeypatch.setattr(helper, "RESUME_GRACE", 0.2)
    use_world(world, monkeypatch)
    code = helper.guarded(["reset", "r1", "/p"])
    out = one_line(capsys)
    assert code == 0
    assert out == envelope


# --- unlit crashed -----------------------------------------------------------------


@pytest.mark.parametrize("text", NOT_ENVELOPES, ids=NOT_ENVELOPE_IDS)
def test_nonzero_exit_without_envelope_is_am_failed(world, text):
    set_raw(world, "cancel", text, code=1, stderr=TRACEBACK)
    code, out = run(world, ["cancel", "r1", "/p"])
    assert code == 0
    assert out["ok"] is False
    assert out["error"]["type"] == "UnlitFailed"
    assert out["error"]["message"].endswith("ValueError: boom")


def test_unlit_failed_message_is_the_stderr_tail(world):
    lines = ["line %02d" % i for i in range(50)]
    set_raw(world, "cancel", "", code=1, stderr="\n".join(lines) + "\n")
    _, out = run(world, ["cancel", "r1", "/p"])
    assert out["error"]["type"] == "UnlitFailed"
    assert out["error"]["message"] == "\n".join(lines[30:])

    set_raw(world, "cancel", "", code=1, stderr="a" * 3000 + "b" * 2000 + "\n")
    _, out = run(world, ["cancel", "r1", "/p"])
    assert out["error"]["type"] == "UnlitFailed"
    assert out["error"]["message"] == "b" * 2000


def test_unlit_failed_tail_drops_trailing_whitespace(world):
    set_raw(world, "cancel", "", code=1, stderr="boom\n\n  \n\t\n")
    _, out = run(world, ["cancel", "r1", "/p"])
    assert out["error"] == {"type": "UnlitFailed", "message": "boom"}


def test_unlit_failed_with_no_stderr(world):
    set_raw(world, "cancel", "", code=1)
    code, out = run(world, ["cancel", "r1", "/p"])
    assert code == 0
    assert out == {"ok": False, "error": {"type": "UnlitFailed",
                                          "message": "unlit cancel exited 1 with no output."}}


def test_reset_am_failed(world):
    set_raw(world, "reset", "", code=1, stderr=TRACEBACK)
    code, out = run(world, ["reset", "r1", "/p"])
    assert code == 0
    assert out == {"ok": False, "error": {"type": "UnlitFailed",
                                          "message": "Traceback (most recent call last):\n"
                                                     "ValueError: boom"}}


def test_reset_am_failed_with_no_stderr(world):
    set_raw(world, "reset", "", code=1)
    code, out = run(world, ["reset", "r1", "/p"])
    assert code == 0
    assert out == {"ok": False, "error": {"type": "UnlitFailed",
                                          "message": "unlit reset exited 1 with no output."}}


def test_unlit_failed_with_invalid_utf8_stderr(world):
    # Bytes that are not UTF-8 must not turn into a HelperError.
    set_raw(world, "cancel", b"", code=1, stderr=b"bad \xff byte\n")
    code, out = run(world, ["cancel", "r1", "/p"])
    assert code == 0
    assert out["error"] == {"type": "UnlitFailed", "message": "bad \ufffd byte"}


# --- resume ---------------------------------------------------------------------

# A resume that unlit accepted: it logs its argv, keeps driving the run for 3 s,
# then leaves a marker file (proof it was neither killed nor waited for).
SLOW_AM = '''#!/usr/bin/env python3
import json, os, sys, time
d = os.environ["FAKE_AM_DIR"]
with open(os.path.join(d, "calls.log"), "a") as f:
    f.write(json.dumps(sys.argv[1:]) + "\\n")
time.sleep(3)
with open(os.path.join(d, "marker"), "w") as f:
    f.write("still ran")
print(json.dumps({"ok": True, "data": {"status": "done"}}))
'''


def wait_for(path, seconds=10):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        if path.exists():
            return True
        time.sleep(0.05)
    return False


DETACHED = {"ok": True, "data": {"action": "resume", "run_id": "r1", "detached": True}}


def test_resume_still_running_after_grace_is_detached(world, monkeypatch, capsys):
    # An accepted resume keeps unlit alive driving the run: the helper reports it
    # detached after RESUME_GRACE and leaves it running.
    write_exec(world["bin"] / "unlit", SLOW_AM)
    helper = load_helper()
    assert helper.RESUME_GRACE == 10
    monkeypatch.setattr(helper, "RESUME_GRACE", 0.5)
    use_world(world, monkeypatch)
    started = time.monotonic()
    code = helper.guarded(["resume", "r1", "/p"])
    elapsed = time.monotonic() - started
    out = one_line(capsys)
    assert code == 0
    assert out == DETACHED
    assert elapsed < 2.5
    assert not (world["am"] / "marker").exists()  # unlit was not waited for...
    assert wait_for(world["am"] / "marker")  # ...and not killed
    assert calls(world) == [["resume", "r1", "--repo-dir", "/p"]]


def test_detached_envelope_echoes_run_verbatim(world, monkeypatch, capsys):
    write_exec(world["bin"] / "unlit", SLOW_AM)
    helper = load_helper()
    monkeypatch.setattr(helper, "RESUME_GRACE", 0.5)
    use_world(world, monkeypatch)
    code = helper.guarded(["resume", "r 1; $(x)", "/p"])
    assert code == 0
    assert one_line(capsys) == {"ok": True, "data": {"action": "resume",
                                                     "run_id": "r 1; $(x)", "detached": True}}
    assert wait_for(world["am"] / "marker")


def test_detached_resume_leaves_no_temp_files(world, monkeypatch, capsys, tmp_path):
    # unlit's output goes to anonymous (already unlinked) temp files.
    scratch = tmp_path / "scratch"
    scratch.mkdir()
    monkeypatch.setattr(tempfile, "tempdir", str(scratch))
    write_exec(world["bin"] / "unlit", SLOW_AM)
    helper = load_helper()
    monkeypatch.setattr(helper, "RESUME_GRACE", 0.5)
    use_world(world, monkeypatch)
    assert helper.guarded(["resume", "r1", "/p"]) == 0
    assert one_line(capsys) == DETACHED
    assert list(scratch.iterdir()) == []
    assert wait_for(world["am"] / "marker")
    assert list(scratch.iterdir()) == []


def test_detached_resume_survives_the_helper_group_being_killed(world, tmp_path):
    # HelperRunner stopping the helper, or the panel closing, signals the
    # helper's process group. unlit runs in its own session, so it must survive.
    write_exec(world["bin"] / "unlit", SLOW_AM)
    driver = tmp_path / "driver.py"
    driver.write_text(
        "import importlib.util, sys, time\n"
        "spec = importlib.util.spec_from_file_location('run_control', %r)\n"
        "m = importlib.util.module_from_spec(spec)\n"
        "spec.loader.exec_module(m)\n"
        "m.RESUME_GRACE = 0.5\n"
        "m.guarded(['resume', 'r1', '/p'])\n"
        "sys.stdout.flush()\n"
        "time.sleep(30)\n" % SCRIPT)
    p = subprocess.Popen([sys.executable, str(driver)], stdout=subprocess.PIPE,
                         stderr=subprocess.DEVNULL, text=True, env=env_for(world),
                         start_new_session=True)
    try:
        ready, _, _ = select.select([p.stdout], [], [], 15)
        assert ready, "the helper printed nothing"
        assert json.loads(p.stdout.readline()) == DETACHED
        assert not (world["am"] / "marker").exists()
    finally:
        os.killpg(p.pid, signal.SIGKILL)
        p.wait()
        p.stdout.close()
    assert wait_for(world["am"] / "marker")


def test_resume_refusal_within_grace_passed_through(world):
    # A refusal comes back at once: no wait for the (real, 10 s) grace window.
    refusal = {"ok": False, "error": {"type": "RunIsLiveError", "message": "run r1 is live"}}
    set_envelope(world, "resume", refusal, code=3)
    started = time.monotonic()
    code, out = run(world, ["resume", "r1", "/p"])
    assert time.monotonic() - started < 5
    assert code == 0
    assert out == refusal


def test_resume_am_failed_within_grace(world):
    # Proves the temp-file path reads unlit's stderr back.
    set_raw(world, "resume", "", code=1, stderr=TRACEBACK)
    code, out = run(world, ["resume", "r1", "/p"])
    assert code == 0
    assert out == {"ok": False, "error": {"type": "UnlitFailed",
                                          "message": "Traceback (most recent call last):\n"
                                                     "ValueError: boom"}}


def test_resume_invalid_utf8_stderr(world):
    set_raw(world, "resume", b"", code=1, stderr=b"bad \xff byte\n")
    code, out = run(world, ["resume", "r1", "/p"])
    assert code == 0
    assert out["error"] == {"type": "UnlitFailed", "message": "bad \ufffd byte"}
