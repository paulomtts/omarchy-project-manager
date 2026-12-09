#!/usr/bin/env python3
"""One attempt's stdout as a stream, from `unlit logs ... --follow`.

    runs-logs-follow.py REPO RUN CARD PHASE ATTEMPT [OFFSET]

ATTEMPT and OFFSET are one or more ASCII decimal digits, passed as their
integer. Any other argv is a Usage error (exit 2) and unlit is neither looked up
nor started. REPO, RUN, CARD and PHASE reach unlit verbatim; unlit refuses bad ones
itself. Long-lived. Spawns, as an argv list (no shell, stdin /dev/null),
    unlit logs RUN CARD --phase PHASE [--attempt ATTEMPT] --follow
        [--since-offset OFFSET] --repo-dir REPO
with --attempt omitted when ATTEMPT is 0 and --since-offset omitted when
OFFSET is absent or 0. Prints one compact JSON object per line, flushed at once:
  every JSON object unlit prints that has no `ok` key (the hello, each chunk, the
      end line, any other object), its keys and values unchanged; a hello
      (event "logs") must carry the integer schema 1 or 2, else SchemaMismatch;
  unlit's refusal envelope (an object with an `ok` key read before any line was
      printed), unchanged, as the only line; every later unlit line is ignored;
  {"ok": false, "error": {"type", "message"}}
      as the last line, with type UnlitMissing, FollowUnsupported (unlit exited 2
      without printing anything), SchemaMismatch (unlit is stopped), StreamError
      (unlit exited non-zero after a hello; message: unlit's last stderr line),
      HelperError (any other non-zero exit, or an unexpected failure) or Usage.
Any other line unlit prints (not JSON, not an object, or an `ok` object after a
printed line) is skipped; a non-zero count is written to stderr as
`runs-logs-follow: skipped N non-JSON lines`. unlit exiting 0 adds no line.
Exit 0 on every path except Usage. SIGINT, SIGTERM or a closed stdout stop unlit
(terminate, wait 2 s, kill) and end the helper with exit 0 and nothing more
printed. unlit is never left running. Only the `unlit logs` command is used; unlit's
data dir is never read and the hello's path is never opened.
"""
import json
import os
import shutil
import signal
import subprocess
import sys
import threading

USAGE = "usage: runs-logs-follow.py REPO RUN CARD PHASE ATTEMPT [OFFSET]"


class SchemaMismatch(Exception):
    """A hello whose schema is not the integer 1 or 2."""


class Stop(Exception):
    """SIGINT or SIGTERM: the store (or a user) is done with this stream."""


def on_signal(signum, frame):
    raise Stop()


def say(payload, code=0):
    """Print `payload` as one compact JSON line and flush it now: stdout is a
    pipe, so it is block-buffered."""
    print(json.dumps(payload, separators=(",", ":")))
    sys.stdout.flush()
    return code


def failure(kind, message, code=0):
    return say({"ok": False, "error": {"type": kind, "message": message}}, code)


def number(text):
    """The integer of one or more ASCII decimal digits, else None."""
    return int(text) if text.isascii() and text.isdigit() else None


def parse_args(argv):
    """(repo, run, card, phase, attempt, offset) for 5 or 6 arguments whose
    ATTEMPT and OFFSET (0 when absent) are ASCII digits, else None."""
    if len(argv) not in (5, 6):
        return None
    attempt = number(argv[4])
    offset = number(argv[5]) if len(argv) == 6 else 0
    if attempt is None or offset is None:
        return None
    return argv[0], argv[1], argv[2], argv[3], attempt, offset


def command(unlit, repo, run, card, phase, attempt, offset):
    """unlit's argv: --attempt only when attempt is not 0, --since-offset only when
    offset is not 0."""
    return [unlit, "logs", run, card, "--phase", phase,
            *(["--attempt", str(attempt)] if attempt else []), "--follow",
            *(["--since-offset", str(offset)] if offset else []), "--repo-dir", repo]


def spawn(argv):
    return subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE, text=True, encoding="utf-8",
                            errors="replace")


class Seen:
    """What the helper read from unlit's stdout and printed so far."""

    def __init__(self):
        self.lines = 0  # every stdout line unlit printed, skipped ones included
        self.skipped = 0
        self.printed = False
        self.hello = False  # a hello was printed
        self.refusal = False


def collect(stream, parts):
    """Reader thread: unlit's whole stderr, so a chatty unlit never blocks on a full pipe."""
    parts.append(stream.read())


def stop(proc):
    """Terminate unlit if it is still running (kill it after 2 s), and reap it.
    SIGINT and SIGTERM are ignored from here on, so a second one cannot leave unlit
    running."""
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
    signal.signal(signal.SIGINT, signal.SIG_IGN)
    if proc.poll() is None:
        proc.terminate()
        try:
            proc.wait(timeout=2)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()


def check_hello(hello):
    """Raises SchemaMismatch unless the hello's schema is the integer 1 or 2."""
    schema = hello.get("schema")
    if not (type(schema) is int and schema in (1, 2)):
        raise SchemaMismatch("unlit logs speaks schema " + json.dumps(schema)
                             + "; this helper reads schema 1 or 2.")


def stream(lines, seen):
    """Print each of unlit's stdout `lines` that is a JSON object, recording in
    `seen`. An object with an `ok` key read before any printed line is the
    refusal: printed, and every later line ignored. Every other line that is not
    a JSON object without an `ok` key is skipped and counted. A hello is checked
    before it is printed. Raises SchemaMismatch."""
    for raw in lines:
        seen.lines += 1
        if seen.refusal:
            continue
        try:
            line = json.loads(raw)
        except ValueError:
            line = None
        if not isinstance(line, dict) or ("ok" in line and seen.printed):
            seen.skipped += 1
            continue
        if "ok" in line:
            seen.refusal = True
        elif line.get("event") == "logs":
            check_hello(line)
            seen.hello = True
        say(line)
        seen.printed = True


def finish(code, seen, stderr):
    """Print the last line, if any, for how unlit ended; return the helper's exit
    code. `stderr` is unlit's whole stderr; its last non-empty line is the message."""
    if seen.refusal or code == 0:
        return 0
    lines = [line.strip() for line in stderr.splitlines() if line.strip()]
    message = lines[-1] if lines else ""
    if code == 2 and seen.lines == 0:
        if message:
            return failure("FollowUnsupported", "unlit logs cannot follow (exit 2): " + message)
        return failure("FollowUnsupported", "unlit logs cannot follow (exit 2).")
    kind = "StreamError" if seen.hello else "HelperError"
    return failure(kind, message or "unlit logs exited " + str(code) + ".")


def main(argv):
    parsed = parse_args(argv)
    if parsed is None:
        return failure("Usage", USAGE, 2)
    unlit = shutil.which("unlit")
    if unlit is None:
        return failure("UnlitMissing", "unlit is not installed.")
    proc, err, seen = None, [], Seen()
    try:
        proc = spawn(command(unlit, *parsed))
        err_reader = threading.Thread(target=collect, args=(proc.stderr, err), daemon=True)
        err_reader.start()
        try:
            stream(proc.stdout, seen)
        except SchemaMismatch as e:
            stop(proc)
            return failure("SchemaMismatch", str(e))
        code = proc.wait()
        err_reader.join(timeout=2)
    finally:
        if proc is not None:
            stop(proc)  # no-op once unlit has exited; terminates it on every other path
        if seen.skipped:
            sys.stderr.write("runs-logs-follow: skipped %d non-JSON lines\n" % seen.skipped)
            sys.stderr.flush()
    return finish(code, seen, "".join(err))


def quiet_exit():
    """Ended by a signal or a closed stdout: exit 0 without a traceback. stdout
    is pointed at /dev/null so the interpreter's final flush cannot raise."""
    try:
        os.dup2(os.open(os.devnull, os.O_WRONLY), sys.stdout.fileno())
    except OSError:
        pass
    return 0


def guarded(argv):
    """SIGINT, SIGTERM and a closed stdout end the helper quietly with exit 0
    (main's finally has already stopped unlit). Any other unexpected exception ends
    with one HelperError line, exit 0."""
    signal.signal(signal.SIGTERM, on_signal)
    signal.signal(signal.SIGINT, on_signal)  # explicit: SIGINT may be inherited as ignored
    try:
        return main(argv)
    except (Stop, KeyboardInterrupt, BrokenPipeError):
        return quiet_exit()
    except SystemExit:
        raise
    except BaseException as e:  # noqa: BLE001 - deliberate catch-all
        reason = str(e) or e.__class__.__name__
        try:
            return failure("HelperError", "The log follow failed: " + reason)
        except BrokenPipeError:
            return quiet_exit()


if __name__ == "__main__":
    sys.exit(guarded(sys.argv[1:]))
