#!/usr/bin/env python3
"""Ask an AI to read a project's memory notes and keep the list of proposals it gives.
No note is changed here: see tidy-op.py.

    tidy-run.py <project_root>
    tidy-run.py --describe <project_root>

`--describe` prints {"ok", "label", "available", "notes", "bytes", "last"}: who would
do it, how much there is to read, and the numbers of the last run on this machine
({"notes", "bytes", "seconds", "tokens"}) or null. There is no guess in it: before the
first run nobody knows what one costs.

A run copies the notes and the board into a private folder, notes a fingerprint of each
note, and starts the AI of tidy_agents.py in the project with that folder beside it. The
AI can only read, by its command; should it still say it was given any other tool, it is
ended at once. Its output is never stored: what it says is the owner's notes.

Prints one JSON line per step: {"tokens": N} while it reads, and last, on every path,
{"ok": true, "proposals": N} or {"ok": false, "error": "..."}. Cancel (SIGTERM) and the
time limit (OPM_AGENT_TIMEOUT_SECONDS, default 1800) end the AI and all it started.
"""
import json
import os
import queue
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
import uuid

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import memory_lib as lib  # noqa: E402
import tidy_agents  # noqa: E402
import tidy_lib as tidy  # noqa: E402
import tidy_state as state  # noqa: E402
from common.agent_process import env_seconds, stop_group  # noqa: E402
from common.json_line import emit  # noqa: E402

USAGE = "usage: tidy-run.py [--describe] <project_root>"
PROMPT = os.path.join(HERE, "tidy.md")
BOARD_TREE = os.path.join(HERE, "..", "boards", "board-tree.py")
MAX_NOTES = 500


class Stopped(BaseException):
    """Cancel. Not an Exception, so that only main() takes it, after every clean-up."""


def _stop(signum, _frame):
    signal.signal(signum, signal.SIG_IGN)
    raise Stopped()


def sweep(folder):
    """Copies of the notes that a killed run could not remove itself."""
    for name in os.listdir(folder):
        path = os.path.join(folder, name)
        if name.startswith("reading-") and time.time() - os.path.getmtime(path) > 24 * 3600:
            shutil.rmtree(path, ignore_errors=True)


def describe(root):
    agent = tidy_agents.chosen()
    try:
        notes = state.read_notes(state.memory_dir(root))
    except lib.Refused:
        notes = {}
    return emit({"ok": True, "label": agent.label if agent else "", "available": bool(agent and agent.available()),
                 "notes": len(notes), "bytes": tidy.size(notes.values()), "last": state.last_run()})


def board_lines(root):
    """The project's board, one card per line, or [] when it has none."""
    try:
        proc = subprocess.run([sys.executable, BOARD_TREE, root], capture_output=True, text=True,
                              stdin=subprocess.DEVNULL, timeout=30)
        cards = json.loads(proc.stdout).get("data")
    except (OSError, ValueError, AttributeError, subprocess.TimeoutExpired):
        return []
    lines = []

    def walk(items, depth):
        for card in items if isinstance(items, list) else []:
            if isinstance(card, dict):
                lines.append("  " * depth + "[" + str(card.get("status")) + "] " + str(card.get("title")))
                walk(card.get("children"), depth + 1)
    walk(cards, 0)
    return lines


def write_request(folder, memory, notes, root):
    """The notes as the AI gets them: a copy, so it reads what the fingerprints say."""
    os.mkdir(os.path.join(folder, "notes"))
    for name, text in notes.items():
        with open(os.path.join(folder, "notes", name), "wb") as f:
            f.write(text.encode("utf-8"))
    with open(os.path.join(folder, lib.MEMORY_INDEX), "wb") as f:
        f.write(state.read_index(memory).encode("utf-8"))
    board = board_lines(root)
    if board:
        with open(os.path.join(folder, "board.txt"), "w", encoding="utf-8") as f:
            f.write("\n".join(board) + "\n")
    return bool(board)


def build_prompt(folder, has_board):
    with open(PROMPT, encoding="utf-8") as f:
        text = f.read().rstrip("\n")
    return (text + "\n\n## This run\n\n"
            + "- The notes: every file in `" + os.path.join(folder, "notes") + "`. Read them all.\n"
            + "- Their index, one line for each note: `" + os.path.join(folder, lib.MEMORY_INDEX) + "`.\n"
            + ("- The project's board, with the state of every card: `"
               + os.path.join(folder, "board.txt") + "`.\n" if has_board else "")
            + "- The project itself: the current directory.\n"
            + "- Today is " + time.strftime("%Y-%m-%d") + ".\n")


def read_answer(agent, argv, root):
    """Run the AI to its end. Returns (its list or None, tokens, error)."""
    proc = None
    grace = env_seconds("OPM_AGENT_KILL_GRACE_SECONDS", 5.0, 60.0)
    try:
        proc = subprocess.Popen(argv, cwd=root, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                stderr=subprocess.DEVNULL, start_new_session=True)
        lines = queue.Queue()

        def pump():
            for raw in proc.stdout:
                lines.put(raw)
            lines.put(None)
        threading.Thread(target=pump, daemon=True).start()

        limit = env_seconds("OPM_AGENT_TIMEOUT_SECONDS", 1800.0, 24 * 3600.0)
        deadline = time.monotonic() + limit
        by_message, answer, total, error, checked = {}, None, 0, "", False
        while True:
            if time.monotonic() >= deadline:
                return None, 0, agent.label + " took too long and was stopped."
            try:
                raw = lines.get(timeout=0.2)
            except queue.Empty:
                continue
            if raw is None:
                break
            said = agent.read_line(raw.decode("utf-8", "replace"))
            if "tools" in said:
                checked = True
                if not {str(t) for t in said["tools"]} <= agent.tools:
                    return None, 0, agent.label + " was given more than reading, so it was stopped. Nothing was changed."
            if said.get("tokens") and said["tokens"] != by_message.get(said["message"]):
                by_message[said["message"]] = said["tokens"]
                print(json.dumps({"tokens": sum(by_message.values())}), flush=True)
            answer = said.get("result", answer)
            total = said.get("total", total)
            error = said.get("error", error)
        proc.wait(timeout=grace)
        if error:
            return None, total, agent.label + " stopped: " + " ".join(error.split())[:200]
        if answer is None:
            return None, total, agent.label + " ended without a list (exit " + str(proc.returncode) + ")."
        if not checked:
            return None, total, agent.label + " did not say what it was allowed to do, so its list is not used."
        return answer, total, ""
    except subprocess.TimeoutExpired:
        return None, 0, agent.label + " did not end."
    finally:
        # Every way out of here, a cancel too: the AI may not outlive this helper.
        if proc is not None:
            if proc.poll() is None:
                stop_group(proc, grace)


def run(root):
    if not os.path.isdir(root):
        raise lib.Refused("Project folder not found.")
    agent = tidy_agents.chosen()
    if agent is None or not agent.available():
        raise lib.Refused((agent.label if agent else "An AI that only reads") + " is not installed.")
    memory = state.memory_dir(root)
    with state.only_reading(memory):
        if state.load(memory) is not None:
            # A new list would take the old one's answers, and its way back, with it.
            raise lib.Refused("A list of proposals for these notes waits already.")
        return read(agent, memory, root)


def read(agent, memory, root):
    notes = state.read_notes(memory)
    if not notes:
        raise lib.Refused("There are no notes to tidy.")
    if len(notes) > MAX_NOTES:
        raise lib.Refused("There are more than " + str(MAX_NOTES) + " notes.")
    for sig in (signal.SIGTERM, signal.SIGINT):
        signal.signal(sig, _stop)
    sweep(state.directory())
    started = time.monotonic()
    folder = tempfile.mkdtemp(prefix="reading-", dir=state.directory())
    try:
        prompt = build_prompt(folder, write_request(folder, memory, notes, root))
        answer, tokens, error = read_answer(agent, agent.build_command(prompt, folder, tidy.SCHEMA),
                                            os.path.realpath(root))
    finally:
        shutil.rmtree(folder, ignore_errors=True)
    if error:
        raise lib.Refused(error)
    proposals, unusable = tidy.read_proposals(answer, notes, state.names(memory))
    if proposals is None:
        raise lib.Refused(agent.label + " gave no usable list.")
    numbers = {"notes": len(notes), "bytes": tidy.size(notes.values()),
               "seconds": round(time.monotonic() - started), "tokens": tokens}
    state.save(memory, {"reading": uuid.uuid4().hex, "writes": 0, "stage": "list", "label": agent.label, "numbers": numbers, "unusable": unusable,
                        "read": {n: tidy.digest(t) for n, t in notes.items()},
                        "proposals": proposals, "decisions": {}})
    state.save_last_run(numbers)
    return emit({"ok": True, "proposals": len(proposals)})


def main(argv):
    try:
        if len(argv) == 2 and argv[0] == "--describe":
            return describe(argv[1])
        if len(argv) != 1 or argv[0].startswith("--"):
            return emit({"ok": False, "error": USAGE}, 2)
        return run(argv[0])
    except lib.Refused as e:
        return emit({"ok": False, "error": str(e)}, 1)
    except Stopped:
        return emit({"ok": False, "error": "Stopped."}, 1)
    except Exception as e:  # noqa: BLE001 - the panel waits for one last line on every path
        # The class only: the words of an exception could hold a piece of a note.
        return emit({"ok": False, "error": "The reading failed (" + e.__class__.__name__ + ")."}, 1)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
