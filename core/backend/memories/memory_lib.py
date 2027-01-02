"""Shared rules for Claude Code's on-disk memory layout, used by
list-memories.py, memory-op.py and the tidy-up helpers.

A project's memory lives at ~/.claude/projects/<slug>/memory/: a MEMORY.md
index plus one Markdown note per memory. Nothing here prints; the scripts own
all I/O reporting.
"""
import contextlib
import fcntl
import json
import os
import re
import shutil
import sys
from datetime import datetime, timezone

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
from common.safe_paths import inside  # noqa: E402

MEMORY_INDEX = "MEMORY.md"
MAX_NOTE_BYTES = 65536
HEAD_BYTES = 65536
TYPES = ["user", "feedback", "project", "reference"]

INDEX_LINE_RE = re.compile(r"^\s*[-*+]\s*\[([^\]]+)\]\(([^)]+)\)\s*(.*)$")
BULLET_RE = re.compile(r"^\s*[-*+]\s*")

_TRANSCRIPT_DIRS = 1000
_TRANSCRIPTS_PER_DIR = 5
_TRANSCRIPT_BYTES = 32768
_TRANSCRIPT_LINES = 50


class Refused(Exception):
    pass


def projects_root():
    return os.environ.get("CLAUDE_PROJECTS_DIR") or os.path.expanduser("~/.claude/projects")


def cache_root():
    return os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache")


def slug_of(path):
    return re.sub(r"[^A-Za-z0-9]", "-", path)


def normalize_href(href):
    href = href.strip()
    return href[2:] if href.startswith("./") else href


def parse_link(line):
    """(title, raw href, hook) for a MEMORY.md note link line, else None."""
    m = INDEX_LINE_RE.match(line.rstrip("\r"))
    if not m:
        return None
    return m.group(1).strip(), m.group(2), m.group(3).strip().lstrip("—–- ").strip()


def index_link(line):
    """(title, normalised file, hook) for a note link line, else None."""
    link = parse_link(line)
    return (link[0], normalize_href(link[1]), link[2]) if link else None


def read_head(path, limit=HEAD_BYTES):
    try:
        with open(path, "rb") as f:
            return f.read(limit).decode("utf-8", errors="replace")
    except OSError:
        return ""


def _unquote(value):
    v = value.strip()
    if len(v) >= 2 and v[0] == v[-1] and v[0] in "\"'":
        v = v[1:-1]
    return v


def frontmatter_of(text):
    """{name, description, type} from a leading ---...--- block, {} when there
    is none or it never closes. `type` may sit at top level or, as Claude
    Code writes it, indented under `metadata:`; top level wins."""
    # Deliberately not common.frontmatter: it splits with splitlines() and strips
    # trailing # comments, which would change what Claude Code notes parse to.
    lines = text.split("\n")
    if not lines or lines[0].strip() != "---":
        return {}
    close = None
    for i in range(1, len(lines)):
        if lines[i].strip() == "---":
            close = i
            break
    if close is None:
        return {}
    fields, nested, in_meta = {}, "", False
    for raw in lines[1:close]:
        line = raw.rstrip("\r")
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        key, sep, value = line.strip().partition(":")
        if not sep:
            continue
        key = key.strip().lower()
        if line[0] not in " \t":
            in_meta = key == "metadata" and value.strip() == ""
            if key in ("name", "description", "type"):
                fields[key] = _unquote(value)
        elif in_meta and key == "type":
            nested = _unquote(value)
    if not fields.get("type") and nested:
        fields["type"] = nested
    return fields


def note_type(value):
    value = (value or "").strip().lower()
    return value if value in TYPES else "other"


# --- locating a project's memory ---------------------------------------

def _transcript_cwds(project_dir):
    try:
        names = sorted(n for n in os.listdir(project_dir) if n.endswith(".jsonl"))
    except OSError:
        return
    for name in names[:_TRANSCRIPTS_PER_DIR]:
        try:
            with open(os.path.join(project_dir, name), "rb") as f:
                head = f.read(_TRANSCRIPT_BYTES).decode("utf-8", errors="replace")
        except OSError:
            continue
        for line in head.splitlines()[:_TRANSCRIPT_LINES]:
            try:
                cwd = json.loads(line).get("cwd")
            except (ValueError, AttributeError):
                continue
            if isinstance(cwd, str):
                yield cwd


def find_project_dir(root_path):
    """The Claude project directory for a project path, or None. First by the
    slug Claude derives from the path, then by a session transcript that
    recorded exactly this path as its working directory."""
    root = projects_root()
    if not os.path.isdir(root):
        return None
    wanted = os.path.normpath(root_path)
    paths = [wanted]
    real = os.path.realpath(wanted)
    if real != wanted:
        paths.append(real)
    for path in paths:
        candidate = os.path.join(root, slug_of(path))
        if os.path.isdir(candidate):
            return candidate
    try:
        entries = sorted(os.listdir(root))[:_TRANSCRIPT_DIRS]
    except OSError:
        return None
    for entry in entries:
        candidate = os.path.join(root, entry)
        if not os.path.isdir(candidate):
            continue
        for cwd in _transcript_cwds(candidate):
            if os.path.normpath(cwd) in paths:
                return candidate
    return None


# --- MEMORY.md ----------------------------------------------------------

def index_targets(text):
    """{normalised file: (title, hook)} for every note link in an index."""
    found = {}
    for line in text.split("\n"):
        link = index_link(line)
        if link and link[1] not in found:
            found[link[1]] = (link[0], link[2])
    return found


def _newline_of(text):
    first = text.find("\n")
    return "\r\n" if first > 0 and text[first - 1] == "\r" else "\n"


def _clean_title(title, stem):
    title = re.sub(r"[\[\]\r\n]+", " ", title or "").strip()
    return title or stem


def _clean_hook(hook):
    return re.sub(r"[\r\n]+", " ", hook or "").strip()


def _link_line(title, href, hook, bullet="- "):
    return bullet + "[" + title + "](" + href + ")" + (" — " + hook if hook else "")


def index_with_note(text, filename, content):
    """MEMORY.md text with this note's line rewritten in place (original href
    spelling kept) or appended, for a note whose new content is `content`."""
    front = frontmatter_of(content)
    stem = filename[:-3]
    title = _clean_title(front.get("name"), stem)
    hook = _clean_hook(front.get("description"))
    newline = _newline_of(text)
    pieces = text.split("\n")
    changed = False
    for i, piece in enumerate(pieces):
        link = parse_link(piece)
        if link and normalize_href(link[1]) == filename:
            tail = "\r" if piece.endswith("\r") else ""
            pieces[i] = _link_line(title, link[1].strip(), hook, BULLET_RE.match(piece).group(0)) + tail
            changed = True
    if changed:
        return "\n".join(pieces)
    line = _link_line(title, filename, hook)
    if text == "":
        return line + newline
    if not text.endswith("\n"):
        text += newline
    return text + line + newline


def index_without_note(text, filename):
    """MEMORY.md text minus the link lines pointing at `filename`, or None
    when it had none."""
    pieces = text.split("\n")
    kept = []
    for piece in pieces:
        link = parse_link(piece)
        if link and normalize_href(link[1]) == filename:
            continue
        kept.append(piece)
    return None if len(kept) == len(pieces) else "\n".join(kept)


def index_line(text, filename):
    """This note's own line in an index, as it stands there, or None."""
    for piece in text.split("\n"):
        link = parse_link(piece)
        if link and normalize_href(link[1]) == filename:
            return piece.rstrip("\r")
    return None


def index_with_line(text, filename, line):
    """`text` with exactly `line` for this note, where its line was or at the end;
    with none for None."""
    newline, out, placed = _newline_of(text), [], False
    for piece in text.split("\n"):
        link = parse_link(piece)
        if link and normalize_href(link[1]) == filename:
            if line is not None and not placed:
                out.append(line + ("\r" if piece.endswith("\r") else ""))
                placed = True
            continue
        out.append(piece)
    text = "\n".join(out)
    if line is None or placed:
        return text
    return text + (newline if text and not text.endswith("\n") else "") + line + newline


# --- validation ---------------------------------------------------------

def check_filename(name, creating=False):
    if (not isinstance(name, str) or name in ("", ".", "..") or "/" in name
            or any(ord(c) < 32 or ord(c) == 127 for c in name)
            or not name.endswith(".md") or name == MEMORY_INDEX):
        raise Refused("That is not a valid memory note file name.")
    # A new name must survive the "- [Title](file.md)" index syntax; notes that
    # already exist under other names can still be saved and deleted.
    if creating and any(c in name for c in "()[]"):
        raise Refused("A new note's file name cannot contain ( ) [ ].")
    return name


def check_content(content):
    """The note's bytes, or Refused."""
    if not isinstance(content, str) or "\x00" in content:
        raise Refused("The note text is not valid.")
    try:
        data = content.encode("utf-8")
    except UnicodeEncodeError:
        raise Refused("The note text is not valid UTF-8.")
    if len(data) > MAX_NOTE_BYTES:
        raise Refused("The note is too large (over 64 KB).")
    return data


# --- the notes on disk --------------------------------------------------

def note_paths(memory_dir):
    """{file name: real path} of the notes directly in `memory_dir`, by name.
    MEMORY.md, and a link that leads out of the directory, are not notes."""
    memory_real = os.path.realpath(memory_dir)
    found = {}
    for name in sorted(os.listdir(memory_dir)):
        if not name.endswith(".md") or name == MEMORY_INDEX:
            continue
        real = os.path.realpath(os.path.join(memory_dir, name))
        if os.path.isfile(real) and inside(memory_real, real):
            found[name] = real
    return found


# --- changing them safely ------------------------------------------------

def make_backup(memory_dir, files):
    """Copy `files` (names inside memory_dir that exist) into a fresh backup
    directory and return its path; "" when there is nothing to copy."""
    if not files:
        return ""
    project = os.path.basename(os.path.dirname(os.path.abspath(memory_dir))) or "unknown"
    base = os.path.join(cache_root(), "omarchy-project-manager", "memory-backups", project)
    try:
        os.makedirs(base, exist_ok=True)
        for _ in range(5):
            stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
            dest = os.path.join(base, stamp)
            try:
                os.mkdir(dest)
                break
            except FileExistsError:
                continue
        else:
            raise OSError("no free backup directory")
        for name, real in files:
            shutil.copy2(real, os.path.join(dest, name))
    except OSError:
        raise Refused("Could not write a backup, so nothing was changed.")
    return dest


@contextlib.contextmanager
def project_lock(memory_dir):
    project = os.path.basename(os.path.dirname(os.path.abspath(memory_dir))) or "unknown"
    base = os.path.join(cache_root(), "omarchy-project-manager", "memory-backups")
    try:
        os.makedirs(base, exist_ok=True)
        handle = open(os.path.join(base, project + ".lock"), "w")
        fcntl.flock(handle, fcntl.LOCK_EX)
    except OSError:
        raise Refused("Could not lock the memory directory, so nothing was changed.")
    try:
        yield
    finally:
        handle.close()
