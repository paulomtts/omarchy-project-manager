#!/usr/bin/env python3
"""Pause, resume, cancel or reset one run: an `unlit pause|resume|cancel|reset` passthrough.

    run-control.py <pause|resume|cancel|reset> RUN REPO [--verify CMD]... [--allow-no-verification]

Runs `unlit ACTION RUN --repo-dir REPO` as an argv list (no shell, stdin
/dev/null). Only resume takes options: every `--verify CMD` pair is forwarded
in the order given (CMD is the next argument verbatim, even if it starts with
`-`), then `--allow-no-verification`. --pretty is never sent. RUN, REPO and CMD
reach unlit unaltered; unlit refuses a bad repo or an unknown run itself.

pause, cancel and reset answer at once and run with a 60 s timeout. An accepted resume
is the run itself and must outlive this helper, so unlit is started in its own
session with its output going to unlinked temp files: the helper waits up to
RESUME_GRACE seconds and, if unlit is still going, reports it detached and leaves
it running (never killed, signalled or waited for).

Prints exactly one JSON line on EVERY path:
- unlit's envelope, unchanged, whether {"ok": true, "data": ...} or
  {"ok": false, "error": ...}. The envelope's `ok` decides, not unlit's exit code;
- {"ok": true, "data": {"action": "resume", "run_id": RUN, "detached": true}}
  when resume is still running after RESUME_GRACE;
- {"ok": false, "error": {"type": "UnlitFailed", ...}} when unlit exited non-zero
  without an envelope; the message is the tail of unlit's stderr;
- {"ok": false, "error": {"type": "UnlitBadOutput", ...}} when unlit exited 0
  without an envelope;
- {"ok": false, "error": {"type": "UnlitMissing", ...}} when unlit is not on PATH;
- {"ok": false, "error": {"type": "HelperError", ...}} on any unexpected
  failure (a pause/cancel/reset timeout, an unlit that cannot start);
- {"ok": false, "error": {"type": "Usage", ...}} for any other command line.
Exit 0 whenever a line was printed, refusals and errors included; exit 2 for
Usage only.
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
from common.json_line import emit  # noqa: E402

USAGE = ("usage: run-control.py <pause|resume|cancel|reset> RUN REPO"
         " [--verify CMD]... [--allow-no-verification]")
ACTIONS = ("pause", "resume", "cancel", "reset")
AM_TIMEOUT = 60
RESUME_GRACE = 10
TAIL_LINES = 20
TAIL_CHARS = 2000


class BadOutput(Exception):
    """unlit printed something that is not an envelope; the message says what."""


def failure(kind, message, code=0):
    return emit({"ok": False, "error": {"type": kind, "message": message}}, code)


def parse(argv):
    """(action, run, repo, verify, allow) for a command line USAGE allows, else None."""
    if len(argv) < 3:
        return None
    action, run, repo = argv[:3]
    if action not in ACTIONS or not run or run.startswith("-") or not repo:
        return None
    verify, allow, rest = [], False, argv[3:]
    while rest:
        if rest[0] == "--verify" and len(rest) > 1:
            verify.append(rest[1])
            rest = rest[2:]
        elif rest[0] == "--allow-no-verification":
            allow = True
            rest = rest[1:]
        else:
            return None
    if action != "resume" and (verify or allow):
        return None
    return action, run, repo, verify, allow


def control_argv(action, run, repo, verify, allow):
    """unlit's argv after the executable: every --verify pair, then --allow-no-verification."""
    argv = [action, run, "--repo-dir", repo]
    for cmd in verify:
        argv += ["--verify", cmd]
    if allow:
        argv.append("--allow-no-verification")
    return argv


def envelope_of(action, stdout, returncode):
    """unlit's envelope, checked only for shape: a JSON object with a boolean `ok`."""
    name = "unlit " + action
    exit_note = " (exit " + str(returncode) + ")."
    try:
        envelope = json.loads(stdout)
    except ValueError:
        raise BadOutput(name + " did not print JSON" + exit_note)
    if not isinstance(envelope, dict):
        raise BadOutput(name + " printed JSON that is not an object" + exit_note)
    if not isinstance(envelope.get("ok"), bool):
        raise BadOutput(name + " printed an object without a boolean ok field" + exit_note)
    return envelope


def stderr_tail(stderr):
    """The end of unlit's stderr, where a crash names its cause: at most TAIL_LINES
    lines, and of those at most TAIL_CHARS characters."""
    lines = stderr.rstrip().splitlines()[-TAIL_LINES:]
    return "\n".join(lines)[-TAIL_CHARS:]


def report(action, stdout, stderr, returncode):
    try:
        envelope = envelope_of(action, stdout, returncode)
    except BadOutput as e:
        if returncode == 0:
            return failure("UnlitBadOutput", str(e))
        tail = stderr_tail(stderr)
        return failure("UnlitFailed", tail or "unlit " + action + " exited "
                       + str(returncode) + " with no output.")
    return emit(envelope)


def run_am(unlit, argv):
    """pause/cancel/reset: unlit answers at once. Returns (stdout, stderr, returncode)."""
    proc = subprocess.run([unlit, *argv], capture_output=True, encoding="utf-8",
                          errors="replace", stdin=subprocess.DEVNULL, timeout=AM_TIMEOUT)
    return proc.stdout, proc.stderr, proc.returncode


def start_resume(unlit, argv):
    """resume: (stdout, stderr, returncode) if unlit exits within RESUME_GRACE, else None.

    unlit gets its own session, so a signal to this helper's process group does not
    reach it, and unlinked temp files instead of pipes, so it can keep writing
    after this helper exits. On None unlit is left running, never killed or waited for."""
    with tempfile.TemporaryFile() as out, tempfile.TemporaryFile() as err:
        proc = subprocess.Popen([unlit, *argv], stdin=subprocess.DEVNULL, stdout=out,
                                stderr=err, start_new_session=True)
        try:
            returncode = proc.wait(timeout=RESUME_GRACE)
        except subprocess.TimeoutExpired:
            return None
        out.seek(0)
        err.seek(0)
        return (out.read().decode("utf-8", "replace"),
                err.read().decode("utf-8", "replace"), returncode)


def main(argv):
    parsed = parse(argv)
    if parsed is None:
        return failure("Usage", USAGE, 2)
    unlit = shutil.which("unlit")
    if unlit is None:
        return failure("UnlitMissing", "unlit is not installed.")
    action, run = parsed[0], parsed[1]
    if action != "resume":
        return report(action, *run_am(unlit, control_argv(*parsed)))
    result = start_resume(unlit, control_argv(*parsed))
    if result is None:
        return emit({"ok": True, "data": {"action": "resume", "run_id": run, "detached": True}})
    return report(action, *result)


def guarded(argv):
    """The store parses stdout for exactly one JSON line, so no path - not even an
    unexpected exception (a timeout, an unlit that cannot start) - may end without one."""
    try:
        return main(argv)
    except SystemExit:
        raise
    except BaseException as e:  # noqa: BLE001 - deliberate catch-all
        reason = str(e) or e.__class__.__name__
        return failure("HelperError", "The run control failed: " + reason)


if __name__ == "__main__":
    sys.exit(guarded(sys.argv[1:]))
