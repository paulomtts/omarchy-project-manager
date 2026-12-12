.pragma library

// Where a drawn edge goes, for the tests that check no edge runs behind a node.
// A link is drawn exactly as vendor/canvas/CanvasEdges.qml draws one: a cubic
// from the right middle of its `from` box to the left middle of its `to` box,
// its control points pulled out horizontally by max(40, half the span).

function curve(fromBox, toBox) {
  var fromX = fromBox.x + fromBox.w
  var fromY = fromBox.y + fromBox.h / 2
  var toX = toBox.x
  var toY = toBox.y + toBox.h / 2
  var offset = Math.max(40, Math.abs(toX - fromX) * 0.5)
  return { fromX: fromX, fromY: fromY, toX: toX, toY: toY,
           c1X: fromX + offset, c1Y: fromY, c2X: toX - offset, c2Y: toY }
}

// The curve as a polyline of `samples` chords.
function flatten(s, samples) {
  var n = samples || 64
  var points = []
  for (var i = 0; i <= n; i++) {
    var t = i / n
    var u = 1 - t
    points.push({
      x: u * u * u * s.fromX + 3 * u * u * t * s.c1X + 3 * u * t * t * s.c2X + t * t * t * s.toX,
      y: u * u * u * s.fromY + 3 * u * u * t * s.c1Y + 3 * u * t * t * s.c2Y + t * t * t * s.toY
    })
  }
  return points
}

// Whether the chord a-b passes through the INSIDE of the box (Liang-Barsky
// clipping against the box shrunk by `inset`, so grazing a border is not a hit).
function chordHitsBox(a, b, box, inset) {
  var pad = inset === undefined ? 1 : inset
  var minX = box.x + pad, maxX = box.x + box.w - pad
  var minY = box.y + pad, maxY = box.y + box.h - pad
  if (minX >= maxX || minY >= maxY) return false
  var dx = b.x - a.x, dy = b.y - a.y
  var t0 = 0, t1 = 1
  var p = [-dx, dx, -dy, dy]
  var q = [a.x - minX, maxX - a.x, a.y - minY, maxY - a.y]
  for (var i = 0; i < 4; i++) {
    if (p[i] === 0) {
      if (q[i] < 0) return false
    } else {
      var r = q[i] / p[i]
      if (p[i] < 0) { if (r > t1) return false; if (r > t0) t0 = r }
      else { if (r < t0) return false; if (r < t1) t1 = r }
    }
  }
  return t0 <= t1
}

function segmentHitsBox(segment, box) {
  var points = flatten(segment)
  for (var i = 0; i + 1 < points.length; i++) {
    if (chordHitsBox(points[i], points[i + 1], box)) return true
  }
  return false
}

// Every (edge, node) pair where a drawn piece of `edgeId` runs through `node`,
// as "edge under node" strings. `pieces` is [{edgeId, from, to, segment}],
// `nodes` [{id, x, y, w, h}]; a node never counts against its own edges.
function collisions(pieces, nodes) {
  var out = []
  pieces.forEach(function(piece) {
    nodes.forEach(function(node) {
      if (node.id === piece.from || node.id === piece.to) return
      if (segmentHitsBox(piece.segment, node)) out.push(piece.edgeId + " under " + node.id)
    })
  })
  return out
}
