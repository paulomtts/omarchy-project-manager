"""The rules of a tidy-up: which proposals can be used, what they would do to the
notes, and whether the notes are in order afterwards.

Pure: notes are {file name: text}, the index is MEMORY.md's text, and nothing here
reads or writes a file. An AI's list is data from outside: every field is checked,
and a proposal that does not hold is left out and counted, never repaired.

A usable proposal is {id, kind, title, reason, files, before, after, left_out, proof,
links, change} where `change` is {"edits": [{file, old, new}]}, {"text", "target"} or
{"remove": true}. A question has `options` ([{label, after, change}]) and `suggested`
in place of `after` and `change`.
"""
import hashlib
import re
from collections import Counter
from difflib import SequenceMatcher

import memory_lib as lib

KINDS = ("merge", "remove", "correct", "shorten", "ask")
MAX_PROPOSALS = 200
LINK_RE = re.compile(r"\[\[([A-Za-z0-9][A-Za-z0-9_.-]*)\]\]")
FILE_LINK_RE = re.compile(r"\[([^\[\]\n]*)\]\((?:\./)?([^()\s/]+\.md)\)")
# Code is left alone: [[ there is a shell test, not a link.
CODE_RE = re.compile(r"(```.*?(?:```|\Z)|`[^`\n]*`)", re.S)

_TEXT = {"type": "string"}


def _object(props, required=None):
    return {"type": "object", "properties": props, "additionalProperties": False,
            "required": list(props) if required is None else required}


def _list(items):
    return {"type": "array", "items": items}


_EDITS = _list(_object({"file": _TEXT, "old": _TEXT, "new": _TEXT}))
SCHEMA = _object({"proposals": _list(_object({
    "kind": {"type": "string", "enum": list(KINDS)},
    "title": _TEXT, "reason": _TEXT, "files": _list(_TEXT),
    "target": _TEXT, "text": _TEXT, "edits": _EDITS,
    "left_out": _TEXT, "dropped": _list(_TEXT), "proof": _list(_TEXT),
    "options": _list(_object({"label": _TEXT, "edits": _EDITS})),
    "suggested": {"type": "integer"},
}, ["kind", "title", "reason", "files", "proof"]))})


def digest_bytes(data):
    return hashlib.sha256(data).hexdigest()


def digest(text):
    return digest_bytes(text.encode("utf-8", "surrogatepass"))


def size(texts):
    return sum(len(t.encode("utf-8", "surrogatepass")) for t in texts)


# --- links ----------------------------------------------------------------

def _keys(name, text):
    """What a [[link]] may call this note: its file name, or its own name."""
    own = lib.frontmatter_of(text).get("name") or ""
    return {name[:-3]} | ({own} if own else set())


def _known(notes):
    return {k for name, text in notes.items() for k in _keys(name, text)}


def _outside_code(text, change):
    """`text` with `change` applied to everything that is not code."""
    return "".join(p if i % 2 else change(p) for i, p in enumerate(CODE_RE.split(text)))


def dead_links(notes):
    """{(file, link)} of every link that points to no note."""
    known, dead = _known(notes), set()
    for name, text in notes.items():
        for i, part in enumerate(CODE_RE.split(text)):
            if i % 2 == 0:
                dead |= {(name, k) for k in LINK_RE.findall(part) if k not in known}
                dead |= {(name, f) for _, f in FILE_LINK_RE.findall(part)
                         if f not in notes and f != lib.MEMORY_INDEX}
    return dead


def _points_to(text, keys, files):
    hit = []
    _outside_code(text, lambda p: hit.extend(
        [k for k in LINK_RE.findall(p) if k in keys]
        + [f for _, f in FILE_LINK_RE.findall(p) if f in files]) or p)
    return bool(hit)


# --- the AI's list --------------------------------------------------------

class _Bad(Exception):
    pass


def _line(value, limit=300):
    """One line of plain text; "" for anything else."""
    return " ".join(value.split())[:limit] if isinstance(value, str) else ""


def _edited(notes, edits):
    """{file: new text} after `edits`. Each old text must be in its note exactly once:
    that is what proves the AI read this note, and that the change lands in one place.
    All are found in the note as it is, so none can build on, or cut into, another."""
    spans = {}
    for e in edits:
        text = notes.get(e["file"])
        if text is None or not e["old"] or text.count(e["old"]) != 1:
            raise _Bad()
        at = text.index(e["old"])
        spans.setdefault(e["file"], []).append((at, at + len(e["old"]), e["new"]))
    out = {}
    for name, found in spans.items():
        text, end = notes[name], len(notes[name])
        for start, stop, new in sorted(found, reverse=True):
            if stop > end:
                raise _Bad()
            text, end = text[:start] + new + text[stop:], start
        out[name] = text
    return out


def _edits(raw, files):
    edits = []
    for e in raw if isinstance(raw, list) else []:
        if not (isinstance(e, dict) and all(isinstance(e.get(k), str) for k in ("file", "old", "new"))
                and e["file"] in files and e["old"] != e["new"]):
            raise _Bad()
        edits.append({k: e[k] for k in ("file", "old", "new")})
    return edits


def _check_text(text):
    """A whole note: it must carry what MEMORY.md's line is made of."""
    try:
        lib.check_content(text)
    except lib.Refused:
        raise _Bad()
    front = lib.frontmatter_of(text)
    if not front.get("name") or not front.get("description") or lib.note_type(front.get("type")) == "other":
        raise _Bad()


def _check_edited(before, after):
    try:
        lib.check_content(after)
    except lib.Refused:
        raise _Bad()
    had, has = lib.frontmatter_of(before), lib.frontmatter_of(after)
    if any(had.get(k) and not has.get(k) for k in ("name", "description", "type")):
        raise _Bad()


def _shown(name, text, marks=()):
    """A whole note as the screen shows it: its one-line description, then its text."""
    body = text
    front = lib.frontmatter_of(text)
    if front:
        lines = text.split("\n")
        close = next(i for i in range(1, len(lines)) if lines[i].strip() == "---")
        body = "\n".join(lines[close + 1:])
    head = front.get("description") or ""
    return {"file": name, "text": "\n\n".join(p for p in (head, body.strip()) if p),
            "marks": [m for m in marks if m and m in text]}


def _excerpts(notes, edits, side):
    """Only the lines an edit touches, before (`old`) or after (`new`)."""
    out = []
    for e in edits:
        text = notes[e["file"]]
        at = text.index(e["old"])
        start = text.rfind("\n", 0, at) + 1
        end = text.find("\n", at + len(e["old"]))
        tail = text[at + len(e["old"]):len(text) if end < 0 else end]
        out.append({"file": e["file"], "text": (text[start:at] + e[side] + tail).strip("\n"),
                    "marks": [e[side]] if e[side].strip() else []})
    return out


def _proposal(raw, notes, taken, names):
    if not isinstance(raw, dict) or raw.get("kind") not in KINDS:
        raise _Bad()
    kind, title, files = raw["kind"], _line(raw.get("title")), raw.get("files")
    if (not title or not isinstance(files, list) or not files
            or not all(isinstance(f, str) and f in notes for f in files) or len(set(files)) != len(files)):
        raise _Bad()
    proof = [p for p in (_line(p, 600) for p in raw.get("proof") or [] if isinstance(p, str)) if p]
    if not proof and kind != "ask":
        raise _Bad()
    if taken & set(files):
        raise _Bad()
    # A list, because the AI may send anything here.
    dropped = raw.get("dropped") if isinstance(raw.get("dropped"), list) else []
    dropped = [d for d in dropped if isinstance(d, str)]
    p = {"kind": kind, "title": title, "reason": _line(raw.get("reason"), 600), "files": files,
         "left_out": _line(raw.get("left_out"), 1200), "proof": proof, "links": 0}
    if kind == "ask":
        options = []
        for o in raw.get("options") or []:
            if not isinstance(o, dict) or not _line(o.get("label"), 120):
                raise _Bad()
            edits = _edits(o.get("edits"), files)
            for name, text in _edited(notes, edits).items():
                _check_edited(notes[name], text)
            options.append({"label": _line(o["label"], 120), "after": _excerpts(notes, edits, "new"),
                            "change": {"edits": edits}})
        if not 2 <= len(options) <= 5:
            raise _Bad()
        suggested = raw.get("suggested")
        p.update(before=[_shown(f, notes[f], dropped) for f in files], options=options,
                 suggested=suggested if type(suggested) is int and 0 <= suggested < len(options) else -1)
    elif kind == "correct":
        edits = _edits(raw.get("edits"), files)
        if not edits:
            raise _Bad()
        for name, text in _edited(notes, edits).items():
            _check_edited(notes[name], text)
        p.update(before=_excerpts(notes, edits, "old"), after=_excerpts(notes, edits, "new"),
                 change={"edits": edits})
    elif kind == "remove":
        if len(files) != 1:
            raise _Bad()
        p.update(before=[_shown(f, notes[f]) for f in files], after=[], change={"remove": True})
    else:
        text, target = raw.get("text"), raw.get("target") or files[0]
        if (kind == "shorten") != (len(files) == 1) or not isinstance(text, str) or not isinstance(target, str):
            raise _Bad()
        if target not in files:
            # Only a merge may make a new note, and never over one that is there.
            try:
                lib.check_filename(target, creating=True)
            except lib.Refused:
                raise _Bad()
            if kind == "shorten" or target in notes or target in names or target in taken:
                raise _Bad()
        text = text.rstrip("\n") + "\n"
        _check_text(text)
        if text == notes.get(target) or (kind == "shorten" and size([text]) >= size([notes[target]])):
            raise _Bad()
        p.update(before=[_shown(f, notes[f], dropped) for f in files], after=[_shown(target, text)],
                 change={"text": text, "target": target})
    after = [] if kind == "remove" else [p["change"]["text"]] if "text" in p.get("change", {}) else None
    p["bytes"] = None if after is None else [size([notes[f] for f in files]), size(after)]
    gone = [f for f in files if "remove" in p.get("change", {}) or ("text" in p.get("change", {}) and f != p["change"]["target"])]
    if gone:
        keys = {k for f in gone for k in _keys(f, notes[f])}
        p["links"] = sum(1 for n, t in notes.items() if n not in files and _points_to(t, keys, set(gone)))
    return p


def read_proposals(raw, notes, names=()):
    """(the usable proposals, how many were left out). A note belongs to one proposal
    only, so that saying yes to one can never spoil another. `names` is everything in
    the folder, notes that could not be read too: no new note may take such a name."""
    given = raw.get("proposals") if isinstance(raw, dict) else None
    if not isinstance(given, list):
        return None, 0
    usable, taken = [], set()
    for entry in given[:MAX_PROPOSALS]:
        try:
            p = _proposal(entry, notes, taken, names)
        except (_Bad, ValueError, TypeError, KeyError, AttributeError):
            # One odd proposal costs itself, never the whole reading.
            continue
        taken |= set(p["files"]) | {p.get("change", {}).get("target") or p["files"][0]}
        p["id"] = "p" + str(len(usable) + 1)
        usable.append(p)
    return usable, len(given) - len(usable)


# --- what accepted proposals do ---------------------------------------------

def out_of_date(proposal, notes, read, names=()):
    """True when a note it speaks of is not what the AI read (`read`: {file: digest}),
    or the new note's name has been taken meanwhile."""
    if any(f not in notes or digest(notes[f]) != read.get(f) for f in proposal["files"]):
        return True
    target = proposal.get("change", {}).get("target")
    return bool(target) and target not in proposal["files"] and (target in notes or target in names)


def still_fits(proposal, notes):
    """False when one of its edits no longer finds its old text exactly once."""
    try:
        for change in [proposal.get("change", {})] + [o["change"] for o in proposal.get("options", [])]:
            _edited(notes, change.get("edits", []))
    except _Bad:
        return False
    return True


def apply(notes, index, changes, gone=None, names=()):
    """(notes, index) after `changes`: [(files, change, line)], where `line` is an
    owner's decision to add to the end of the first file ("" for none).

    Links to a note that goes follow it into the merged note, or become plain words
    when the note is removed. MEMORY.md gets one line for every note and keeps none
    for a file that is not there (`names`: everything in the folder). A line changes only
    with what it says of its note, and whatever else the index says stays. `gone` ({"links", "files"})
    remembers from one writing of a list to the next where each old name went."""
    gone = {} if gone is None else gone
    new, moved, moved_files = dict(notes), gone.setdefault("links", {}), gone.setdefault("files", {})
    for files, change, line in changes:
        for name, text in _edited(new, change.get("edits", [])).items():
            was, now = lib.frontmatter_of(new[name]).get("name"), lib.frontmatter_of(text).get("name")
            if was and now != was:
                moved[was] = now if LINK_RE.fullmatch("[[" + now + "]]") else name[:-3]
            new[name] = text
        if line:
            new[files[0]] = new[files[0]].rstrip("\n") + "\n\n" + line + "\n"
        if "text" in change or "remove" in change:
            target = change.get("target")
            heir = None
            if target:
                heir = lib.frontmatter_of(change["text"]).get("name")
                heir = heir if LINK_RE.fullmatch("[[" + heir + "]]") else target[:-3]
            for f in files:
                moved.update({k: heir for k in _keys(f, notes[f])})
                if f != target:
                    moved_files[f] = target
                    del new[f]
            if target:
                new[target] = change["text"]
    known = _known(new)
    before = {k for _, k in dead_links(notes)}

    def link(m):
        key = m.group(1)
        if key in known:
            return m.group(0)
        if moved.get(key):
            return "[[" + moved[key] + "]]"
        # A link the notes already had to nothing is the owner's; one this tidy-up
        # made (or the AI invented) becomes plain words.
        return key if key in moved or key not in before else m.group(0)

    def file_link(m):
        if m.group(2) not in moved_files or m.group(2) in new:
            return m.group(0)
        to = moved_files[m.group(2)]
        return "[" + m.group(1) + "](" + to + ")" if to else m.group(1)

    def follow(text):
        return _outside_code(text, lambda p: FILE_LINK_RE.sub(file_link, LINK_RE.sub(link, p)))

    for name in new:
        new[name] = follow(new[name])
    edits = [e for _, change, _ in changes for e in change.get("edits", [])]
    lines = []
    for piece in index.split("\n"):
        entry = lib.index_link(piece)
        # Of a note's own line only the words after the link are anybody's to change.
        at = piece.rfind(entry[2]) if entry else 0
        words = piece[at:] if at or not entry else ""
        # Here a link is touched only when its note went in this tidy-up.
        words = _outside_code(words, lambda p: FILE_LINK_RE.sub(
            file_link, LINK_RE.sub(lambda m: link(m) if m.group(1) in moved else m.group(0), p)))
        if entry:
            words = _corrected(words, [e for e in edits if e["file"] == entry[1]])
        lines.append(piece[:len(piece) - len(piece[at:])] + words if words or not entry else piece)
    return new, _index_of(notes, new, "\n".join(lines), set(names) - set(notes))


def _corrected(words, edits):
    """A line's words with the corrections of its note: each only where the very same
    words stand there once, whole, and not as a part of a number, a path or a name."""
    spans = []
    for e in edits:
        found = list(re.finditer(r"(?<!\w)(?<!\w[.,:/-])" + re.escape(e["old"]) + r"(?!\w)(?![.,:/-]\w)", words))
        if len(found) == 1 and "\n" not in e["new"]:
            spans.append((found[0].start(), found[0].end(), e["new"]))
    end = len(words)
    for start, stop, new in sorted(spans, reverse=True):
        if stop <= end:
            words, end = words[:start] + new + words[stop:], start
    return words


def _says(text):
    front = lib.frontmatter_of(text)
    return front.get("name"), front.get("description")


def _index_of(old, new, index, others):
    for name in set(lib.index_targets(index)) - set(new) - others:
        if "/" not in name and name.endswith(".md"):
            index = lib.index_without_note(index, name)
    listed = lib.index_targets(index)
    for name in sorted(new):
        if name not in listed or (name in old and _says(new[name]) != _says(old[name])):
            index = lib.index_with_note(index, name, new[name])
    return index


def _merged(old, wrote, now):
    """One piece of MEMORY.md, as lines, that both the tidy-up (old -> wrote) and somebody
    else (wrote -> now) may have changed."""
    if now == wrote:
        return old
    if old == wrote or old == now:
        return now
    # Both did. What the tidy-up changed goes back, what the other added stays, and what
    # the other took out of the lines the tidy-up had left alone stays out.
    if now[:len(wrote)] == wrote:
        return old + now[len(wrote):]
    if now[len(now) - len(wrote):] == wrote:
        return now[:len(now) - len(wrote)] + old
    taken, added = Counter(wrote) - Counter(now), Counter(now) - Counter(wrote) - (Counter(old) - Counter(wrote))
    kept = []
    for line in old:
        if taken[line] > 0:
            taken[line] -= 1
        else:
            kept.append(line)
    for line in now:
        if added[line] > 0:
            added[line] -= 1
            kept.append(line)
    return kept


class _Line(str):
    """A line that equals another whatever its ending, and remembers its own."""
    raw = ""


def _lines(text):
    out = []
    for raw in (text or "").split("\n"):
        line = _Line(raw.rstrip("\r"))
        line.raw = raw
        out.append(line)
    return out


def _ending(lines):
    """"\r" or "" when all lines end that way, else None."""
    found = {line.raw[len(line):] for line in lines[:-1]}
    return found.pop() if len(found) == 1 else None


def merge_index(old, written, now, gone=(), first=None):
    """MEMORY.md as it was (`old`) before a tidy-up had it `written`, with everything
    somebody else did to it since, in its place, when it is `now` something else. A line
    for one of the files `gone` goes too, unless the index had it from the start
    (`first`). None is a missing file."""
    was, alone = _lines(old), now is None or now == written
    if alone:
        if old is None:
            return None
        out = was
    else:
        wrote, have = _lines(written), _lines(now)
        if None not in (_ending(was), _ending(have)) and _ending(was) != _ending(have):
            for line in was[:-1]:
                line.raw = str(line) + _ending(have)

        def same(other):
            blocks = SequenceMatcher(None, wrote, other, autojunk=False).get_matching_blocks()
            return {b.a + k: b.b + k for b in blocks for k in range(b.size)}
        in_was, in_have = same(was), same(have)
        out, w, o, n = [], 0, 0, 0
        for i in sorted(set(in_was) & set(in_have)):
            out += _merged(was[o:in_was[i]], wrote[w:i], have[n:in_have[i]]) + [have[in_have[i]]]
            w, o, n = i + 1, in_was[i] + 1, in_have[i] + 1
        out += _merged(was[o:], wrote[w:], have[n:])
    keep = set(_lines(first))
    return "\n".join(l.raw for l in out if l in keep or (lib.index_link(l) or ("", ""))[1] not in gone)


def comes_from(now, one, other):
    """True when `now`, perhaps edited by somebody, is nearer to `one` than to `other`:
    it has more of the lines only `one` has, and fewer of those only `other` has."""
    now, one, other = (Counter(_lines(t)) for t in (now, one, other))
    ours, theirs = one - other, other - one
    return ((ours - now) + (theirs & now)).total() < ((theirs - now) + (ours & now)).total()


def check(notes, index, names=()):
    """What is not in order: notes the index does not list, links in the index to no
    file, and links between notes to nothing."""
    listed = {n for n in lib.index_targets(index) if "/" not in n and n.endswith(".md")}
    linked = listed | {f for _, f in FILE_LINK_RE.findall(index)}
    return {"missing": sorted(set(notes) - listed), "stray": sorted(linked - set(notes) - set(names)),
            "dead": sorted({name + " → " + key for name, key in dead_links(notes)})}
