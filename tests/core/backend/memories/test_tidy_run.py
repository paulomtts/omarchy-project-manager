"""tidy-run.py with a pretend `claude`: what it hands over, what it keeps, how it ends."""
import json
import os
import signal
import time

import pytest

from bakery import NOTES, Shop
import tidy_agents


@pytest.fixture
def shop(tmp_path):
    return Shop(tmp_path)


def alive(pid):
    try:
        with open("/proc/%d/stat" % pid) as f:
            return f.read().split(")")[-1].split()[0] != "Z"
    except OSError:
        return False


def leftovers(shop):
    return [p.name for p in shop.state.iterdir() if p.name.startswith("reading-")]


def test_a_run_keeps_a_list_and_changes_no_note(shop):
    shop.claude()
    before = shop.notes()
    assert shop.run() == [{"tokens": 105}, {"tokens": 120}, {"ok": True, "proposals": 5}]
    assert shop.notes() == before
    kept = json.loads(shop.list_file.read_text())
    assert kept["numbers"]["tokens"] == 150 and kept["numbers"]["notes"] == 6
    assert shop.list_file.stat().st_mode & 0o777 == 0o600
    assert shop.state.stat().st_mode & 0o777 == 0o700
    assert leftovers(shop) == [], "the copy of the notes is gone"


def test_the_ai_gets_a_copy_of_the_notes_and_none_of_them_on_its_command(shop):
    shop.claude()
    shop.run()
    call = json.loads((shop.tmp / "call.json").read_text())
    assert call["cwd"] == str(shop.root)
    assert {p.name: p.read_text() for p in (shop.tmp / "given" / "notes").iterdir()} == NOTES
    assert (shop.tmp / "given" / "MEMORY.md").exists()
    for text in NOTES.values():
        assert text.split("---")[-1].strip()[:30] not in " ".join(call["argv"])


def test_the_board_is_handed_over_when_there_is_one(shop):
    unlit = shop.bin / "unlit"
    unlit.write_text('#!/bin/sh\necho \'{"ok": true, "data": [{"title": "Spring", "status": "done", '
                     '"children": [{"title": "New form", "status": "todo"}]}]}\'\n')
    unlit.chmod(0o755)
    shop.claude()
    shop.run()
    assert (shop.tmp / "given" / "board.txt").read_text() == "[done] Spring\n  [todo] New form\n"


def test_an_ai_that_was_given_more_than_reading_is_ended(shop):
    shop.claude(tools=("Read", "Bash"), body="time.sleep(30)")
    started = time.monotonic()
    last = shop.run()[-1]
    assert time.monotonic() - started < 15
    assert last["ok"] is False and "more than reading" in last["error"]
    assert not shop.list_file.exists() and leftovers(shop) == []


@pytest.mark.parametrize("body, says", [
    ("say(type='result', is_error=True, result='Please log in'); sys.exit(1)", "Claude stopped: Please log in"),
    ("say(type='result', usage={}); sys.exit(0)", "It gave no list"),
    ("sys.exit(3)", "ended without a list (exit 3)"),
])
def test_a_run_that_fails_says_why_and_keeps_nothing(shop, body, says):
    shop.claude(body=body)
    last = shop.run()[-1]
    assert last["ok"] is False and says in last["error"]
    assert not shop.list_file.exists() and leftovers(shop) == []


def test_an_ai_that_never_said_what_it_may_do_is_not_used(shop):
    shop.claude()
    path = shop.bin / "claude"
    path.write_text("\n".join(l for l in path.read_text().splitlines() if "subtype='init'" not in l))
    assert "did not say" in shop.run()[-1]["error"]


def test_stop_ends_the_ai_and_what_it_started(shop):
    shop.claude(body="c = subprocess.Popen(['sleep', '60']); open(tmp + '/pids', 'w').write('%d %d ' % (os.getpid(), c.pid)); time.sleep(60)")
    proc = shop.start("tidy-run.py", str(shop.root))
    pids = shop.tmp / "pids"
    for _ in range(200):
        if pids.exists() and pids.read_text().endswith(" "):
            break
        time.sleep(0.05)
    found = [int(p) for p in pids.read_text().split()]
    proc.send_signal(signal.SIGTERM)
    out, _ = proc.communicate(timeout=20)
    assert json.loads(out.splitlines()[-1]) == {"ok": False, "error": "Stopped."}
    assert [p for p in found if alive(p)] == []
    assert leftovers(shop) == [] and not shop.list_file.exists()


def test_the_time_limit_ends_it(shop):
    shop.claude(body="time.sleep(60)")
    assert "took too long" in shop.run(OPM_AGENT_TIMEOUT_SECONDS="1")[-1]["error"]


def test_a_list_that_waits_is_not_overwritten(shop):
    shop.claude()
    shop.run()
    kept = shop.list_file.read_text()
    assert shop.run() == [{"ok": False, "error": "A list of proposals for these notes waits already."}]
    assert shop.list_file.read_text() == kept


def test_one_reading_of_a_project_at_a_time(shop):
    shop.claude(body="time.sleep(60)")
    first = shop.start("tidy-run.py", str(shop.root))
    assert first.stdout.readline() == '{"tokens": 105}\n'
    assert shop.run() == [{"ok": False, "error": "The notes of this project are being read already."}]
    first.send_signal(signal.SIGTERM)
    first.communicate(timeout=20)


def test_old_copies_of_a_killed_run_are_swept_away(shop):
    old = shop.state / "reading-old"
    old.mkdir(parents=True)
    os.utime(old, (1, 1))
    shop.claude()
    shop.run()
    assert leftovers(shop) == []


def test_without_the_ai_or_without_notes_nothing_starts(shop):
    assert shop.run() == [{"ok": False, "error": "Claude is not installed."}]
    shop.claude()
    for p in shop.memory.iterdir():
        p.unlink()
    assert shop.run() == [{"ok": False, "error": "There are no notes to tidy."}]
    assert not (shop.tmp / "call.json").exists()


def test_describe_knows_no_cost_before_the_first_run(shop):
    size = sum(len(t) for t in NOTES.values())
    assert shop.call("tidy-run.py", "--describe", str(shop.root)) == [
        {"ok": True, "label": "Claude", "available": False, "notes": 6, "bytes": size, "last": None}]
    shop.claude()
    shop.run()
    found = shop.call("tidy-run.py", "--describe", str(shop.root))[0]
    assert found["available"] is True
    assert sorted(found["last"]) == ["bytes", "notes", "seconds", "tokens"]


def test_usage(shop):
    assert shop.call("tidy-run.py")[0]["ok"] is False


def test_every_ai_on_offer_only_reads(monkeypatch):
    for name, agent in tidy_agents.ADAPTERS.items():
        assert agent.name == name and agent.read_only is True, name
        assert not {"Bash", "Write", "Edit", "NotebookEdit", "Agent", "Task", "WebFetch"} & agent.tools

    class Loose:
        name, label, read_only, tools = "loose", "Loose", False, frozenset()

        def available(self):
            return True
    monkeypatch.setattr(tidy_agents, "ADAPTERS", {"loose": Loose()})
    assert tidy_agents.chosen() is None


def test_the_command_takes_the_users_model(tmp_path, monkeypatch):
    monkeypatch.setenv("CLAUDE_CONFIG_DIR", str(tmp_path))
    command = lambda: tidy_agents.ClaudeAdapter().build_command("p", "/r", {})
    assert "--model" not in command()
    (tmp_path / "settings.json").write_text('{"model": "opus"}')
    assert command()[command().index("--model") + 1] == "opus"
    for bad in ('{"model": "--dangerously-skip-permissions"}', '{"model": 5}', "[]", "no"):
        (tmp_path / "settings.json").write_text(bad)
        assert "--model" not in command() and "--dangerously-skip-permissions" not in command()
