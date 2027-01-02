"""Where a tidy-up keeps its list until the owner is done with it, and how the notes
are read for it.

<state>/omarchy-project-manager/tidy/<project dir name>.json holds one project's list
(the owner's notes are in it, so only the owner can read the file);
<state>/.../tidy/last-run.json holds the numbers of the last run on this machine and
no text. <state> is XDG_STATE_HOME or ~/.local/state.
"""
import contextlib
import fcntl
import json
import os

import memory_lib as lib
from common.agent_process import state_home
from common.atomic_write import write_atomic
from common.safe_paths import inside

VERSION = 1


def directory():
    path = os.path.join(state_home(), "omarchy-project-manager", "tidy")
    os.makedirs(path, mode=0o700, exist_ok=True)
    os.chmod(path, 0o700)
    return path


def memory_dir(root):
    """The project's memory directory, or Refused."""
    project = lib.find_project_dir(root)
    path = os.path.join(project, "memory") if project else ""
    if not (path and os.path.isdir(path) and not os.path.islink(path)
            and inside(os.path.realpath(lib.projects_root()), os.path.realpath(path))):
        raise lib.Refused("Claude Code has no memory for this project yet.")
    return path


def _file(memory):
    return os.path.join(directory(), os.path.basename(os.path.dirname(memory)) + ".json")


def _read(path):
    try:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, ValueError):
        return None
    return data if isinstance(data, dict) else None


def load(memory):
    """This project's list, or None. One of another version is no list."""
    data = _read(_file(memory))
    return data if data and data.get("version") == VERSION else None


def save(memory, data):
    write_atomic(_file(memory), json.dumps(dict(data, version=VERSION)).encode("utf-8"), 0o600)


def forget(memory):
    try:
        os.unlink(_file(memory))
    except FileNotFoundError:
        pass


@contextlib.contextmanager
def only_reading(memory):
    """The panel runs once per monitor, so two of them could start a reading."""
    with open(_file(memory) + ".lock", "w") as handle:
        try:
            fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            raise lib.Refused("The notes of this project are being read already.")
        yield


def last_run():
    return _read(os.path.join(directory(), "last-run.json"))


def save_last_run(numbers):
    write_atomic(os.path.join(directory(), "last-run.json"), json.dumps(numbers).encode("utf-8"), 0o600)


def _text(path):
    try:
        with open(path, "rb") as f:
            return f.read().decode("utf-8")
    except (OSError, UnicodeDecodeError):
        return None


def read_notes(memory):
    """{file: text}. A note that is not text is left alone: the AI never sees it, but
    it keeps its line in MEMORY.md (see `names`)."""
    found = {name: _text(real) for name, real in lib.note_paths(memory).items()}
    return {name: text for name, text in found.items() if text is not None}


def names(memory):
    """Everything in the folder, whatever it is: names that are taken."""
    return set(os.listdir(memory))


def index_path(memory):
    """The real path of MEMORY.md (which may not be there yet), or Refused."""
    real = os.path.realpath(os.path.join(memory, lib.MEMORY_INDEX))
    if not inside(os.path.realpath(memory), real) or (os.path.lexists(real) and not os.path.isfile(real)):
        raise lib.Refused("MEMORY.md is not a regular file inside the memory directory.")
    return real


def read_index(memory):
    path = index_path(memory)
    if not os.path.exists(path):
        return ""
    text = _text(path)
    if text is None:
        raise lib.Refused("MEMORY.md could not be read as text.")
    return text
