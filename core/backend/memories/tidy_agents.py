"""The AIs that can tidy a project's memory notes, each behind the same small interface.

The screen knows an AI only by its `label`. To add one, write one more class with the
members of `TidyAdapter` and put it in ADAPTERS; nothing else changes.

An AI is offered only when `read_only` is True: its COMMAND must make writing
impossible, not its instructions. The runner checks what the AI says it was given
(`read_line`'s "tools") and ends it at once when that holds more than `tools`.

`build_command` returns an argv array, so nothing passes through a shell. The notes
never go on it: every user of the machine can read a command line.
"""
import json
import os
import shutil
from typing import Protocol


class TidyAdapter(Protocol):
    name: str
    label: str
    read_only: bool
    tools: frozenset  # all the AI may have; nothing in here can write or run anything

    def available(self) -> bool: ...

    def build_command(self, prompt: str, request_dir: str, schema: dict) -> list: ...

    # One line of the AI's output as a dict with any of: "tools" (a list, what it was
    # given), "message" and "tokens" (the tokens of that message so far), "result"
    # (the list of proposals), "total" (all tokens), "error" (a short reason).
    def read_line(self, line: str) -> dict: ...


def _count(usage):
    """New tokens read plus tokens written. What the AI reads again from its own
    cache is left out: it is the same text, counted once."""
    if not isinstance(usage, dict):
        return 0
    return sum(v for v in (usage.get(k) for k in (
        "input_tokens", "cache_creation_input_tokens", "output_tokens")) if type(v) is int and v > 0)


class ClaudeAdapter:
    """Claude Code without a screen (2.1.332). The lines of `claude --help` it stands on:

    --tools <tools...>      "Built-in tools to make available": the three that only read.
    --restricted            "removes the built-in tools that run commands or code ... ignores
                            user, project and local settings files ... confines the file tools
                            to the working directories (--add-dir included)"
    --safe-mode             no hooks, plugins, skills, CLAUDE.md or MCP servers
    --strict-mcp-config     "Only use MCP servers from --mcp-config": none is given
    --permission-mode dontAsk   what is not allowed is refused, never asked
    --no-session-persistence    the notes are not kept in a transcript
    --json-schema           the answer is data of this shape

    A Claude Code too old for one of these stops with "unknown option" and reads nothing.
    tests/contract/test_tidy_claude.py runs the real program against a pretend model that
    asks for the tools that write.
    """
    name = "claude"
    label = "Claude"
    read_only = True
    # StructuredOutput is how Claude Code hands back the answer --json-schema asks for.
    tools = frozenset({"Read", "Glob", "Grep", "StructuredOutput"})

    def available(self):
        return shutil.which("claude") is not None

    def _model(self):
        """The model the user chose in Claude Code: --restricted does not read it."""
        home = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.expanduser("~/.claude")
        try:
            with open(os.path.join(home, "settings.json"), encoding="utf-8") as f:
                model = json.load(f).get("model")
        except (OSError, ValueError, AttributeError):
            return []
        # A value that starts with "-" would be read as another option.
        return ["--model", model] if isinstance(model, str) and model and model[0] != "-" else []

    def build_command(self, prompt, request_dir, schema):
        # --tools and --add-dir take every word that follows, so an option closes each.
        return ["claude", "--tools", "Read,Glob,Grep", "--add-dir", request_dir,
                "--restricted", "--safe-mode", "--strict-mcp-config",
                "--permission-mode", "dontAsk", "--no-session-persistence", *self._model(),
                "--output-format", "stream-json", "--verbose",
                "--json-schema", json.dumps(schema), "-p", prompt]

    def read_line(self, line):
        try:
            event = json.loads(line)
        except ValueError:
            return {}
        if not isinstance(event, dict):
            return {}
        kind = event.get("type")
        if kind == "system" and event.get("subtype") == "init":
            tools = event.get("tools")
            return {"tools": tools if isinstance(tools, list) else ["unknown"]}
        if kind == "assistant" and isinstance(event.get("message"), dict):
            message = event["message"]
            return {"message": str(message.get("id")), "tokens": _count(message.get("usage"))}
        if kind == "result":
            found = {"total": _count(event.get("usage"))}
            answer = event.get("structured_output")
            if event.get("is_error") or not isinstance(answer, dict):
                reason = event.get("result") if event.get("is_error") else ""
                found["error"] = reason if isinstance(reason, str) and reason else "It gave no list of proposals."
            else:
                found["result"] = answer
            return found
        return {}


ADAPTERS = {"claude": ClaudeAdapter()}


def chosen():
    """The AI to use: the first that only reads and is installed, else the first that
    only reads (so the screen can name what is missing), else None."""
    able = [a for a in ADAPTERS.values() if a.read_only]
    return next((a for a in able if a.available()), able[0] if able else None)
