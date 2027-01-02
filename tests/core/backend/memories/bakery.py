"""An invented project's notes, and an AI's list about them, for the tidy-up tests."""
import json
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
BACKEND = os.path.join(HERE, "..", "..", "..", "..", "core", "backend", "memories")
sys.path.insert(0, BACKEND)


def note(name, description, body, kind="project"):
    return "---\nname: %s\ndescription: %s\nmetadata:\n  type: %s\n---\n\n%s\n" % (name, description, kind, body)


NOTES = {
    "release-steps.md": note("release-steps", "How a version goes live", "Run the checks, then release. In May it took an hour."),
    "release-day.md": note("release-day", "When to release", "Release on Tuesday, never on Friday.", "feedback"),
    "order-form.md": note("order-form", "Where the form is", "The form is in pages/order.html.\nSee [[release-day]].", "reference"),
    "delivery.md": note("delivery", "The delivery promise", "Orders arrive the same day."),
    "summer.md": note("summer-menu", "Summer cakes", "Delete after 30 September."),
    "orders.md": note("test-orders", "How to test an order", "Use the test card. " + "A long example. " * 40
                      + "\nSee [[summer-menu]] and [the day](release-day.md)."),
}
INDEX = "# Notes\n\nKeep this line.\n\n" + "".join(
    "- [%s](%s) — hook of %s\n" % (n[:-3], n, n[:-3]) for n in NOTES)

RELEASE = note("release-steps", "How and when to release", "Run the checks. Release on Tuesday, never on Friday.")
MERGE = {"kind": "merge", "title": "Two notes about a release become one", "reason": "They overlap",
         "files": ["release-steps.md", "release-day.md"], "target": "release-steps.md", "text": RELEASE,
         "left_out": "The story of May", "dropped": ["In May it took an hour."], "proof": ["release-steps.md says so"]}
CORRECT = {"kind": "correct", "title": "The form has moved", "reason": "One line", "files": ["order-form.md"],
           "edits": [{"file": "order-form.md", "old": "pages/order.html", "new": "shop/form.html"}],
           "proof": ["shop/form.html is there"]}
REMOVE = {"kind": "remove", "title": "The summer menu is over", "reason": "Finished", "files": ["summer.md"],
          "proof": ["The note says: delete after 30 September"]}
SHORTEN = {"kind": "shorten", "title": "Test orders in two lines", "reason": "Long", "files": ["orders.md"],
           "text": note("test-orders", "How to test an order", "Use the test card. See [[summer-menu]]."),
           "left_out": "The example", "proof": ["The example repeats the rule"]}
ASK = {"kind": "ask", "title": "Do you still promise the same day?", "reason": "Nothing settles it",
       "files": ["delivery.md"], "proof": ["A guess"], "suggested": 1,
       "options": [{"label": "Same day", "edits": []},
                   {"label": "Next day", "edits": [{"file": "delivery.md", "old": "the same day", "new": "the next day"}]}]}
ALL = [MERGE, CORRECT, REMOVE, SHORTEN, ASK]


class Shop:
    """A project folder, its memory folder and a private home for the helpers."""

    def __init__(self, tmp_path):
        self.tmp = tmp_path
        self.root = tmp_path / "bakery-shop"
        self.root.mkdir()
        slug = "".join(c if c.isalnum() and c.isascii() else "-" for c in str(self.root))
        self.memory = tmp_path / "projects" / slug / "memory"
        self.memory.mkdir(parents=True)
        for name, text in NOTES.items():
            (self.memory / name).write_text(text)
        (self.memory / "MEMORY.md").write_text(INDEX)
        self.bin = tmp_path / "bin"
        self.bin.mkdir()
        self.env = {"PATH": str(self.bin) + ":/usr/bin:/bin", "HOME": str(tmp_path / "home"),
                    "XDG_STATE_HOME": str(tmp_path / "state"), "XDG_CACHE_HOME": str(tmp_path / "cache"),
                    "CLAUDE_PROJECTS_DIR": str(tmp_path / "projects")}
        self.state = tmp_path / "state" / "omarchy-project-manager" / "tidy"
        self.list_file = self.state / (slug + ".json")

    def claude(self, answer=None, tools=("Read", "Glob", "Grep", "StructuredOutput"), body=""):
        """A pretend `claude`: keeps its command and what it was handed, then answers."""
        path = self.bin / "claude"
        path.write_text("#!%s\n" % sys.executable + "\n".join([
            "import json, os, shutil, sys, time, subprocess",
            "tmp = %r" % str(self.tmp),
            "json.dump({'argv': sys.argv, 'cwd': os.getcwd()}, open(tmp + '/call.json', 'w'))",
            "given = sys.argv[sys.argv.index('--add-dir') + 1]",
            "shutil.copytree(given, tmp + '/given', dirs_exist_ok=True)",
            "say = lambda **e: print(json.dumps(e), flush=True)",
            "say(type='system', subtype='init', tools=%r)" % list(tools),
            "say(type='assistant', message={'id': 'm1', 'usage': {'input_tokens': 100, 'output_tokens': 5}})",
            "say(type='assistant', message={'id': 'm1', 'usage': {'input_tokens': 100, 'output_tokens': 5}})",
            "say(type='assistant', message={'id': 'm2', 'usage': {'input_tokens': 10, 'output_tokens': 5, 'cache_read_input_tokens': 99}})",
            body,
            "say(type='result', subtype='success', usage={'input_tokens': 110, 'output_tokens': 40}, structured_output=json.loads(%r))"
            % json.dumps({"proposals": ALL if answer is None else answer}),
        ]) + "\n")
        path.chmod(0o755)

    def start(self, script, *args, **kw):
        return subprocess.Popen([sys.executable, os.path.join(BACKEND, script), *args], env=dict(self.env, **kw),
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)

    def call(self, script, *args, **kw):
        proc = self.start(script, *args, **kw)
        out, err = proc.communicate(timeout=60)
        assert err == "", err
        return [json.loads(line) for line in out.splitlines()]

    def run(self, **kw):
        return self.call("tidy-run.py", str(self.root), **kw)

    def op(self, op, *args, on=None, **kw):
        """One command for the list as it is now, or for the list `on`."""
        if op != "load":
            args = (on or self.id(),) + tuple(json.dumps(a) for a in args)
        lines = self.call("tidy-op.py", op, str(self.root), *args, **kw)
        assert len(lines) == 1
        return lines[0]

    def id(self):
        found = self.op("load")["list"]
        return found["id"] if found else "none"

    def notes(self):
        return {p.name: p.read_text() for p in self.memory.iterdir()}

    def backups(self):
        return sorted((self.tmp / "cache").glob("omarchy-project-manager/memory-backups/*/*/"))
