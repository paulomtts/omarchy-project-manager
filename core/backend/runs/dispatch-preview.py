#!/usr/bin/env python3
"""Preview a dispatch: an `unlit run --dry-run` passthrough, and the repo's default branch.

    dispatch-preview.py ROOT (milestone ID | story ID | board) [--base-branch B]
                        [--branch-prefix P] [--max-concurrent N] [--verify CMD]...
                        [--allow-no-verification]
    dispatch-preview.py --defaults ROOT

Preview runs `unlit run (--milestone ID | --story ID | --board) --dry-run --repo-dir ROOT`,
then the options given in a fixed order (--base-branch, --branch-prefix,
--max-concurrent, every --verify pair in the order given,
--allow-no-verification), as an argv list (no shell, stdin /dev/null, 60 s
timeout). The target is a literal word: `story board` names the story "board".
Every value is the next argument verbatim, even if it starts with `-`; unlit
refuses bad ones itself. --pretty, --detach and --card are never sent.
A dry run writes nothing, so unlit is not detached: the store SIGTERMs this helper
when a newer preview starts, and unlit finishing alone harms nothing.

--defaults never runs unlit. It asks git, read-only (stdin /dev/null, 10 s timeout
each): `git -C ROOT symbolic-ref refs/remotes/origin/HEAD` names the default
branch (source "origin"), else `git -C ROOT symbolic-ref --short HEAD` names
the checked-out one, unborn included (source "current"). It never fetches and
never writes to the repo.

Prints exactly one JSON line on EVERY path:
- preview: unlit's envelope, unchanged, whether {"ok": true, "data": ...} or
  {"ok": false, "error": ...}. The envelope's `ok` decides, not unlit's exit code;
  `data` is never inspected (previewSummary in runs.js reads it);
- {"ok": false, "error": {"type": "UnlitFailed", ...}} when unlit exited non-zero
  without an envelope; the message is the tail of unlit's stderr;
- {"ok": false, "error": {"type": "UnlitBadOutput", ...}} when unlit exited 0
  without an envelope;
- {"ok": false, "error": {"type": "UnlitMissing", ...}} when unlit is not on PATH;
- defaults: {"ok": true, "data": {"default_branch": B, "source": S}}, or an
  error of type NotAGitRepo, NoDefaultBranch (detached HEAD, no origin/HEAD)
  or GitMissing;
- {"ok": false, "error": {"type": "HelperError", ...}} on any unexpected
  failure (a timeout, an unlit that cannot start);
- {"ok": false, "error": {"type": "Usage", ...}} for any other command line.
Exit 0 whenever a line was printed, refusals and errors included; exit 2 for
Usage only.
"""
import json
import os
import shutil
import subprocess
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
from common.json_line import emit  # noqa: E402

USAGE = ("usage: dispatch-preview.py ROOT (milestone ID | story ID | board) [--base-branch B]"
         " [--branch-prefix P] [--max-concurrent N] [--verify CMD]..."
         " [--allow-no-verification] | dispatch-preview.py --defaults ROOT")
VALUED = ("--base-branch", "--branch-prefix", "--max-concurrent")
TARGETS = ("milestone", "story")
AM_TIMEOUT = 60
GIT_TIMEOUT = 10
TAIL_LINES = 20
TAIL_CHARS = 2000
ORIGIN = "refs/remotes/origin/"


class BadOutput(Exception):
    """unlit printed something that is not an envelope; the message says what."""


def failure(kind, message, code=0):
    return emit({"ok": False, "error": {"type": kind, "message": message}}, code)


def good_root(root):
    return bool(root) and not root.startswith("-")


def parse(argv):
    """("defaults", root) or ("preview", root, target, id, options) for a command
    line USAGE allows, else None.

    target is "milestone", "story" or "board"; id is None for the board. options
    always maps "--verify" to the list of commands in the order given, maps each
    given VALUED flag to its value and "--allow-no-verification" to True when
    given; a once-only flag given twice is a usage error."""
    if argv[:1] == ["--defaults"]:
        if len(argv) != 2 or not good_root(argv[1]):
            return None
        return "defaults", argv[1]
    if len(argv) < 2 or not good_root(argv[0]):
        return None
    root, target, rest = argv[0], argv[1], argv[2:]
    if target in TARGETS:
        if not rest or not rest[0]:
            return None
        ident, rest = rest[0], rest[1:]
    elif target == "board":
        ident = None
    else:
        return None
    options = {"--verify": []}
    while rest:
        flag = rest[0]
        if flag == "--verify" and len(rest) > 1:
            options["--verify"].append(rest[1])
            rest = rest[2:]
        elif flag in VALUED and len(rest) > 1 and flag not in options:
            options[flag] = rest[1]
            rest = rest[2:]
        elif flag == "--allow-no-verification" and flag not in options:
            options[flag] = True
            rest = rest[1:]
        else:
            return None
    return "preview", root, target, ident, options


def preview_argv(root, target, ident, options):
    """unlit's argv after the executable, in a fixed order whatever order the options came in."""
    argv = ["run", "--board"] if target == "board" else ["run", "--" + target, ident]
    argv += ["--dry-run", "--repo-dir", root]
    for flag in VALUED:
        if flag in options:
            argv += [flag, options[flag]]
    for cmd in options["--verify"]:
        argv += ["--verify", cmd]
    if "--allow-no-verification" in options:
        argv.append("--allow-no-verification")
    return argv


def envelope_of(stdout, returncode):
    """unlit's envelope, checked only for shape: a JSON object with a boolean `ok`."""
    exit_note = " (exit " + str(returncode) + ")."
    try:
        envelope = json.loads(stdout)
    except ValueError:
        raise BadOutput("unlit run did not print JSON" + exit_note)
    if not isinstance(envelope, dict):
        raise BadOutput("unlit run printed JSON that is not an object" + exit_note)
    if not isinstance(envelope.get("ok"), bool):
        raise BadOutput("unlit run printed an object without a boolean ok field" + exit_note)
    return envelope


def stderr_tail(stderr):
    """The end of unlit's stderr, where click's usage box or a crash names its cause:
    at most TAIL_LINES lines, and of those at most TAIL_CHARS characters."""
    lines = stderr.rstrip().splitlines()[-TAIL_LINES:]
    return "\n".join(lines)[-TAIL_CHARS:]


def report(stdout, stderr, returncode):
    try:
        envelope = envelope_of(stdout, returncode)
    except BadOutput as e:
        if returncode == 0:
            return failure("UnlitBadOutput", str(e))
        tail = stderr_tail(stderr)
        return failure("UnlitFailed", tail or "unlit run exited " + str(returncode) + " with no output.")
    return emit(envelope)


def run_am(unlit, argv):
    """(stdout, stderr, returncode) of one dry run."""
    proc = subprocess.run([unlit, *argv], capture_output=True, encoding="utf-8",
                          errors="replace", stdin=subprocess.DEVNULL, timeout=AM_TIMEOUT)
    return proc.stdout, proc.stderr, proc.returncode


def preview(root, target, ident, options):
    unlit = shutil.which("unlit")
    if unlit is None:
        return failure("UnlitMissing", "unlit is not installed.")
    return report(*run_am(unlit, preview_argv(root, target, ident, options)))


def git(exe, root, *args):
    """(returncode, stripped stdout) of one read-only `git -C ROOT ARGS`."""
    proc = subprocess.run([exe, "-C", root, *args], capture_output=True, encoding="utf-8",
                          errors="replace", stdin=subprocess.DEVNULL, timeout=GIT_TIMEOUT)
    return proc.returncode, proc.stdout.strip()


def defaults(root):
    """The branch a dispatch should start from: origin/HEAD's, else the checked-out one."""
    exe = shutil.which("git")
    if exe is None:
        return failure("GitMissing", "git is not installed.")
    if git(exe, root, "rev-parse", "--git-dir")[0] != 0:
        return failure("NotAGitRepo", root + " is not a git repository.")
    code, ref = git(exe, root, "symbolic-ref", ORIGIN + "HEAD")
    if code == 0 and ref.startswith(ORIGIN) and ref[len(ORIGIN):]:
        return emit({"ok": True, "data": {"default_branch": ref[len(ORIGIN):], "source": "origin"}})
    code, branch = git(exe, root, "symbolic-ref", "--short", "HEAD")
    if code == 0 and branch:
        return emit({"ok": True, "data": {"default_branch": branch, "source": "current"}})
    return failure("NoDefaultBranch", "No origin/HEAD and HEAD is detached; enter a base branch.")


def main(argv):
    parsed = parse(argv)
    if parsed is None:
        return failure("Usage", USAGE, 2)
    if parsed[0] == "defaults":
        return defaults(parsed[1])
    return preview(*parsed[1:])


def guarded(argv):
    """The store parses stdout for exactly one JSON line, so no path - not even an
    unexpected exception (a timeout, an unlit or git that cannot start) - may end without one."""
    try:
        return main(argv)
    except SystemExit:
        raise
    except BaseException as e:  # noqa: BLE001 - deliberate catch-all
        reason = str(e) or e.__class__.__name__
        return failure("HelperError", "The dispatch preview failed: " + reason)


if __name__ == "__main__":
    sys.exit(guarded(sys.argv[1:]))
