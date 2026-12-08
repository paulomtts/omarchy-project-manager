#!/usr/bin/env python3
"""Print the on-disk path of the unlit board database to watch for changes,
without opening or touching it.

unlit keeps every project's board in one database,
$XDG_DATA_HOME/unlit/unlit.db (~/.local/share/unlit/unlit.db when
XDG_DATA_HOME is unset or empty), so the path is the same whichever project is
open. The database is in WAL mode: a write reaches this file when the last
connection to it closes, not while a long-lived process holds it open.
"""
import os
import sys
from pathlib import Path


def live_db_path():
    xdg = os.environ.get("XDG_DATA_HOME")
    if xdg:
        return Path(xdg) / "unlit" / "unlit.db"
    if os.environ.get("HOME"):
        return Path(os.environ["HOME"]) / ".local" / "share" / "unlit" / "unlit.db"
    return None


def main():
    if len(sys.argv) != 2 or sys.argv[1] == "":
        return 1
    path = live_db_path()
    if path is None:
        return 1
    print(str(path))
    return 0


if __name__ == "__main__":
    sys.exit(main())
