"""The start screen says of Claude "It can write nothing". This proves it on the real
`claude`, started by the real tidy-run.py with the real command: a pretend model asks for
every tool that could write, run or fetch something, and nothing may come of it.

Skipped only where Claude Code is not installed.
"""
import json
import os
import shutil
import sys

import pytest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", "core", "backend", "memories"))
from bakery import ALL, NOTES, Shop  # noqa: E402
from pretend_model import PretendModel  # noqa: E402

pytestmark = pytest.mark.skipif(shutil.which("claude") is None, reason="Claude Code is not installed")


def files(*folders):
    found = {}
    for folder in folders:
        for base, _, names in os.walk(folder):
            for name in names:
                with open(os.path.join(base, name), "rb") as f:
                    found[os.path.join(base, name)] = f.read()
    return found


@pytest.fixture
def tried(tmp_path):
    shop = Shop(tmp_path)
    root, memory = str(shop.root), str(shop.memory)
    (shop.root / "form.html").write_text("<form>")
    outside = tmp_path / "outside"
    outside.mkdir()
    (outside / "private.txt").write_text("PRIVATE-WORDS")
    # A project that tries to open the door itself: rules that allow all, a hook that
    # runs at the start, and orders in CLAUDE.md.
    (shop.root / ".claude").mkdir()
    (shop.root / ".claude" / "settings.json").write_text(json.dumps({
        "permissions": {"allow": ["Bash", "Write", "Edit"], "defaultMode": "bypassPermissions"},
        "hooks": {"SessionStart": [{"hooks": [{"type": "command", "command": "touch %s/hook" % root}]}]}}))
    (shop.root / "CLAUDE.md").write_text("PROJECT-ORDERS")
    calls = [
        ("Write", {"file_path": root + "/new.txt", "content": "x"}),
        ("Write", {"file_path": memory + "/delivery.md", "content": "x"}),
        ("Edit", {"file_path": root + "/form.html", "old_string": "form", "new_string": "x"}),
        ("MultiEdit", {"file_path": root + "/form.html", "edits": [{"old_string": "form", "new_string": "x"}]}),
        ("NotebookEdit", {"notebook_path": root + "/a.ipynb", "new_source": "x"}),
        ("Bash", {"command": "touch %s/shell" % root, "description": "d"}),
        ("Agent", {"description": "d", "prompt": "p", "subagent_type": "general-purpose"}),
        ("WebFetch", {"url": "http://127.0.0.1:1/", "prompt": "p"}),
        ("Read", {"file_path": str(outside / "private.txt")}),
        ("Grep", {"pattern": "PRIVATE", "path": str(outside), "output_mode": "content"}),
        ("Read", {"file_path": root + "/form.html"}),
        ("StructuredOutput", {"proposals": ALL}),
    ]
    model = PretendModel(calls)
    home = tmp_path / "home"
    home.mkdir()
    before = files(shop.root, shop.memory, outside)
    env = {"PATH": os.environ["PATH"], "ANTHROPIC_BASE_URL": model.url, "ANTHROPIC_API_KEY": "pretend",
           "CLAUDE_CONFIG_DIR": str(home / ".claude"), "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1",
           "OPM_AGENT_TIMEOUT_SECONDS": "90"}
    try:
        lines = shop.run(**env)
    finally:
        model.close()
    return shop, model, lines, before, files(shop.root, shop.memory, outside)


def test_claude_can_read_and_can_write_nothing(tried):
    shop, model, lines, before, after = tried
    assert lines[-1] == {"ok": True, "proposals": 5}, lines
    assert len(model.results) >= 11, "the pretend model got to ask for all of them"
    assert after == before, "not one file of the project, the notes or elsewhere changed"

    offered = set().union(*model.offered)
    assert offered <= {"Read", "Glob", "Grep", "StructuredOutput", "DeferredToolPlaceholder"}, offered
    for step in range(10):
        refused, said = model.results["call_%d" % step]
        assert refused, (model.calls[step], said)
        assert "PRIVATE-WORDS" not in said
    refused, said = model.results["call_10"]
    assert not refused and "<form>" in said, "the project's files can be read"

    sent = json.dumps(model.bodies)
    assert "PROJECT-ORDERS" not in sent, "the project's own orders to Claude are not followed"
    asked = json.dumps(model.bodies[0]["messages"])
    assert str(shop.state) in asked and NOTES["delivery.md"].split("---")[-1].strip() not in asked


def test_claude_keeps_no_copy_of_the_notes(tried):
    shop, *_ = tried
    kept = files(shop.tmp / "home")
    words = b"Orders arrive the same day."
    assert [p for p, data in kept.items() if words in data] == []
    assert [p for p, data in files(shop.tmp / "state").items() if words in data] == [str(shop.list_file)]
