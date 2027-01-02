"""The colour and the word of a state live in core/domain/states.js and nowhere else."""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "core" / "domain" / "states.js"
# An issue's open/closed chips, a document's type and the theme's general accent are not
# states of a card or a run.
OTHER_MEANINGS = {("core/domain/documents.js", "#5fa8d3"), ("core/domain/brd-extras.js", "#e8954a"), ("core/domain/brd-extras.js", "#7fb069"),
                  ("ui/theme/Theme.qml", "#7fb069")}


def sources():
    for top in ("core", "ui"):
        for path in sorted((ROOT / top).rglob("*")):
            if path.suffix in (".js", ".qml") and path != SOURCE:
                yield path.relative_to(ROOT).as_posix(), path.read_text()


def test_no_second_copy_of_a_state_colour():
    colours = set(re.findall(r'"(#[0-9a-f]{6})"', SOURCE.read_text()))
    assert {"#00e5ff", "#ffe14d", "#9b72cf"} <= colours
    shared = {"#999999", "#ff6b6b"}  # what states.js itself falls back on without a theme
    found = {(name, c) for name, text in sources() for c in colours - shared if c in text.lower()}
    assert found - OTHER_MEANINGS == set()


def test_no_screen_spells_a_state_its_own_way():
    """Text shown to the user never says escalated or parked; those are unlit's words and the code's ids."""
    shown = re.compile(r'"(?:ESCALATED|PAUSED|RUNNING|Escalated|Parked)\b[^"]*"')
    assert {(n, m) for n, text in sources() for m in shown.findall(text)} == set()
