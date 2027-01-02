# Test helpers

`find.js` is a `.pragma library` with `find(item, name)`, a depth-first search by
`objectName` through `children`, `data` and `contentItem`. Import it from a QML
test with a path relative to the test file:

    .import "../helpers/find.js" as H

(`import "../helpers/find.js" as H` in tests under `tests/ui`; adjust the `..`
count for deeper folders.)

`amFixtures.js` is a `.pragma library` with `load(name)`. It returns a fresh
parse of `tests/fixtures/unlit/<name>` on every call, so edits never leak between
tests, and it throws an `Error` naming `<name>` when the file cannot be read or
parsed. It reads through `XMLHttpRequest`, which needs `QML_XHR_ALLOW_FILE_READ=1`;
`tests/run.sh` sets it. Which tests must build their unlit input from these
fixtures is the rule in `docs/architecture.md`'s Tests section. From a test
under `tests/<dir>/`:

    import "../helpers/amFixtures.js" as F

`edgeGeometry.js` is a `.pragma library` for the tests that check no drawn edge
runs behind a node: `curve(fromBox, toBox)` is the cubic the vendored
`CanvasEdges` draws between two boxes, and `collisions(pieces, nodes)` lists
every drawn piece that passes through a node other than its own two ends.

    import "../helpers/edgeGeometry.js" as Geo

`tidyFixtures.js` is a `.pragma library` with an invented tidy-up list as
`tidy-op.py` prints it: `proposals()`, `list(extra)`, `report(extra)` and
`answer(list)`. Its Python twin is `tests/core/backend/memories/bakery.py`.
Nothing in either comes from real notes, and nothing may.
