.pragma library
.import "board.js" as Board
.import "../../vendor/canvas/layout.js" as Layout

var GRAPH_NODE_W = 230
var GRAPH_NODE_H = 78

// Kept as graph.js's own name for the graph model; the counting itself lives
// in board.js, which the card badge uses too -- one implementation, one test.
function openIssueCount(card, issueMap) {
  return Board.openIssueCount(card, issueMap)
}

function openIssueLabel(count) {
  if (!count) return ""
  return count + (count === 1 ? " open issue" : " open issues")
}

// One node per milestone (top-level card), one edge per blocked_by link between
// two milestones (blocker -> blocked; links to sub-cards, issues or unknown ids
// are not milestone dependencies and are skipped). Each node also carries how
// many open issues block it -- only when unlit reports it blocked, since the
// count is there to explain that status. Positions come from the canvas's own layered
// layout so the panel can navigate by geometry.
// The blocker -> blocked arrows of a card list: only blockers `known` holds (an
// id nothing in the view carries -- an issue, a card of another level, a ghost
// -- is no dependency of it), never a self-link, and the same pair only ONCE
// however often unlit repeats it in blocked_by. `known` is keyed through mapKey,
// so an id like "constructor" cannot match an Object.prototype member.

// Every map in this file that is keyed by a CARD ID goes through this. A card
// is named by unlit, so a card can be called "constructor" -- which matches a
// member every object has -- or "__proto__", which cannot even be written as a
// plain key. The canvas's own positions.js keys its maps exactly this way.
function mapKey(id) { return "id:" + id }

// The value a map holds, or undefined: neither walks the prototype chain, so
// the position maps below -- which cross into QML keyed by card id, not by
// mapKey -- are read just as safely.
function has(map, key) { return !!map && Object.prototype.hasOwnProperty.call(map, key) }
function get(map, key) { return has(map, key) ? map[key] : undefined }

function dependencyEdges(cards, known) {
  var edges = []
  var seen = {}
  ;(cards || []).forEach(function(card) {
    ;(card.blocked_by || []).forEach(function(blocker) {
      if (!has(known, mapKey(blocker)) || blocker === card.id) return
      var id = blocker + ">" + card.id
      if (has(seen, mapKey(id))) return
      seen[mapKey(id)] = true
      edges.push({ id: id, from: blocker, to: card.id })
    })
  })
  return edges
}

// The cards without any archived one, at every depth: an archived card goes with
// its whole subtree, and nothing else changes. The input is not touched (cards
// are copied only where a child was dropped), so the board's own tree keeps its
// archived cards for the toggle to bring back.
function withoutArchived(cards) {
  return (cards || []).filter(function(card) { return card.status !== "archived" }).map(function(card) {
    var children = card.children || []
    var kept = withoutArchived(children)
    if (kept.length === children.length) return card
    var copy = {}
    Object.keys(card).forEach(function(key) { copy[key] = card[key] })
    copy.children = kept
    return copy
  })
}

// ---- Edge lanes -------------------------------------------------------------
// The canvas's layout puts every node in a column by rank and draws an edge as
// one curve from its source to its target. An edge that skips columns would so
// cross the columns in between at whatever height the curve happens to be,
// behind the nodes there. routedLayout gives such an edge a LANE instead: one
// lane node per column it crosses (the classic Sugiyama dummy node), laid out by
// the canvas's own layout like any node -- so the lanes take part in the
// in-column ordering that keeps crossings down, and each one gets a slot of its
// own that no node occupies. The edge is then drawn through those slots.

// A lane is a thin node: the gap the layout keeps around it is what separates
// it from its neighbours.
var LANE_W = 1
var LANE_H = 2
// The vendored layout's own defaults, for a caller that names none.
var LAYOUT_RANK_GAP = 80
var LAYOUT_DEFAULT_W = 160
var LAYOUT_DEFAULT_H = 60

// "\u0000" is never part of an unlit id, so neither a lane nor a waypoint can
// ever be mistaken for a card.
function laneId(edgeId, index) { return "\u0000lane\u0000" + edgeId + "\u0000" + index }
function waypointId(edgeId, index) { return "\u0000point\u0000" + edgeId + "\u0000" + index }
function segmentId(edgeId, index) { return edgeId + "\u0000" + index }

function sizeOr(value, fallback) { return isNumber(value) && value > 0 ? value : fallback }

// layout(nodes, edges) with a lane for every column an edge crosses:
// { positions: {id: {x, y}}, routes: {edgeId: route} }. A route is where the
// edge has to pass, in order -- `points`, each {x, y} -- plus where its two
// ends were when it was routed (`from`, `to`), so a drawing can tell whether
// the route still fits the nodes. An edge between two neighbouring columns of
// equal width needs no route and gets none; neither does a back edge of a
// cycle, which the layout does not rank by. Positions are those of `nodes`
// only, which are laid out stripped of any x/y they carry (nothing pinned).
function routedLayout(nodes, edges, options) {
  var result = { positions: Object.create(null), routes: Object.create(null) }
  var list = nodes || []
  if (list.length === 0) return result
  var opts = options || {}
  var rankGap = isNumber(opts.rankGap) && opts.rankGap >= 0 ? opts.rankGap : LAYOUT_RANK_GAP
  var defaultW = sizeOr(opts.defaultWidth, LAYOUT_DEFAULT_W)
  var defaultH = sizeOr(opts.defaultHeight, LAYOUT_DEFAULT_H)

  var size = {}
  var input = []
  list.forEach(function(node) {
    if (has(size, mapKey(node.id))) return
    size[mapKey(node.id)] = { w: sizeOr(node.w, defaultW), h: sizeOr(node.h, defaultH) }
    input.push({ id: node.id, w: size[mapKey(node.id)].w, h: size[mapKey(node.id)].h })
  })

  var ranks = Layout.assignRanks(input, (edges || []).filter(function(edge) {
    return has(size, mapKey(edge.from)) && has(size, mapKey(edge.to))
  }))

  // Every forward edge becomes a chain of one-column links through its lanes.
  // Back edges and self-links are left out: the layout drops them anyway, and
  // leaving them out keeps the ranks of the chained graph exactly the ranks above.
  var chains = []
  var links = []
  ;(edges || []).forEach(function(edge) {
    if (!has(size, mapKey(edge.from)) || !has(size, mapKey(edge.to))) return
    var span = get(ranks, edge.to) - get(ranks, edge.from)
    if (!(span >= 1)) return
    var chain = [edge.from]
    for (var i = 1; i < span; i++) {
      var lane = laneId(edge.id, i)
      input.push({ id: lane, w: LANE_W, h: LANE_H })
      chain.push(lane)
    }
    chain.push(edge.to)
    for (var j = 0; j + 1 < chain.length; j++)
      links.push({ id: segmentId(edge.id, j), from: chain[j], to: chain[j + 1] })
    chains.push({ edge: edge, chain: chain })
  })

  var placed = Layout.layout(input, links, opts)
  list.forEach(function(node) {
    var at = get(placed, node.id)
    if (at && !has(result.positions, node.id)) result.positions[node.id] = { x: at.x, y: at.y }
  })

  chains.forEach(function(entry) {
    var chain = entry.chain
    var points = []
    for (var i = 0; i + 1 < chain.length; i++) {
      var at = get(placed, chain[i])
      var next = get(placed, chain[i + 1])
      if (!at || !next) return
      // Where this column ends: the next column starts one rank gap later.
      var columnEnd = next.x - rankGap
      if (i === 0) {
        // A source narrower than its column first runs straight to the
        // column's end, at its own height, so it cannot cut a wider node of
        // that column on its way out.
        var own = get(size, mapKey(chain[0]))
        if (columnEnd > at.x + own.w + 0.5) points.push({ x: columnEnd, y: at.y + own.h / 2 })
      } else {
        points.push({ x: at.x, y: at.y + LANE_H / 2 })
        points.push({ x: columnEnd, y: at.y + LANE_H / 2 })
      }
    }
    if (points.length === 0) return
    var from = get(placed, entry.edge.from)
    var to = get(placed, entry.edge.to)
    result.routes[entry.edge.id] = { points: points, from: { x: from.x, y: from.y }, to: { x: to.x, y: to.y } }
  })
  return result
}

// A route moved by (dx, dy), as a new route.
function shiftedRoute(route, dx, dy) {
  return { points: route.points.map(function(p) { return { x: p.x + dx, y: p.y + dy } }),
           from: { x: route.from.x + dx, y: route.from.y + dy },
           to: { x: route.to.x + dx, y: route.to.y + dy } }
}

// What an edge layer draws: every edge, cut at its route's points into links
// between pseudo-nodes the size of a point. `boxes` holds every endpoint as it
// is NOW ({id: {x, y, w, h}}); the result is the edge layer's own input --
// `edges`, and `boxes` keyed by `keyOf(id)` with their visible `keys` -- so
// the layer anchors each link exactly as it anchors any edge.
// A route is followed while it still fits: both ends where they were routed,
// or both moved by the same distance (a whole box dragged), which moves the
// route along. An end moved on its own (a dragged node) drops the route, and
// that edge is drawn straight again until the graph is organized.
function routedEdges(edges, routes, boxes, keyOf) {
  var out = { edges: [], boxes: ({}), keys: [] }
  function addBox(id, box) {
    var key = keyOf(id)
    if (has(out.boxes, key)) return
    out.boxes[key] = box
    out.keys.push(key)
  }
  ;(edges || []).forEach(function(edge) {
    var from = get(boxes, edge.from)
    var to = get(boxes, edge.to)
    if (from) addBox(edge.from, from)
    if (to) addBox(edge.to, to)
    var route = get(routes, edge.id)
    var dx = from && route ? from.x - route.from.x : 0
    var dy = from && route ? from.y - route.from.y : 0
    var fits = !!(route && from && to
                  && Math.abs(to.x - route.to.x - dx) < 0.5 && Math.abs(to.y - route.to.y - dy) < 0.5)
    if (!fits) { out.edges.push(edge); return }
    var stops = [edge.from]
    route.points.forEach(function(point, index) {
      var id = waypointId(edge.id, index)
      addBox(id, { x: point.x + dx, y: point.y + dy - 0.005, w: 0.01, h: 0.01 })
      stops.push(id)
    })
    stops.push(edge.to)
    for (var i = 0; i + 1 < stops.length; i++)
      out.edges.push({ id: segmentId(edge.id, i), from: stops[i], to: stops[i + 1] })
  })
  return out
}

// The boxes routedEdges anchors on, from nodes and where they are now: the
// position `at` holds for a node, else its own.
function nodeBoxes(nodes, at) {
  var out = Object.create(null)
  ;(nodes || []).forEach(function(node) {
    var position = positionOf(node, at)
    if (!isNumber(position.x) || !isNumber(position.y)) return
    out[node.id] = { x: position.x, y: position.y, w: node.w, h: node.h }
  })
  return out
}

function graphModel(roots, issueMap) {
  var cards = roots || []
  var known = {}
  cards.forEach(function(card) { known[mapKey(card.id)] = true })

  var nodes = cards.map(function(card) {
    var counts = Board.subtreeCounts(card)
    return { id: card.id, title: card.title, status: card.status,
             done: counts.done, total: counts.total,
             openIssues: card.status === "blocked" ? openIssueCount(card, issueMap) : 0,
             w: GRAPH_NODE_W, h: GRAPH_NODE_H }
  })
  var edges = dependencyEdges(cards, known)

  var laid = routedLayout(nodes, edges)
  nodes.forEach(function(node) {
    var at = get(laid.positions, node.id)
    node.x = at ? at.x : 0
    node.y = at ? at.y : 0
  })
  return { nodes: nodes, edges: edges, routes: laid.routes }
}

// ---- Story view -----------------------------------------------------------
// One node per STORY (a milestone's direct child), every milestone's stories at
// once, each milestone's stories boxed together. Same node size as a milestone
// node; the done/total text is dropped in favour of one pip per subtask.
var STORY_NODE_W = 230
var STORY_NODE_H = 78
// How many pips a node shows before the rest collapse into a "+N". Six fit
// across the node beside the "+N" at the sizes above.
var STORY_PIP_CAP = 6
// The padding a group box keeps around its stories, and the strip at the top
// that carries the milestone title.
var GROUP_PAD = 16
var GROUP_HEADER = 30

// The status a subtask's pip is coloured by: the card's own, except that a card
// an OPEN issue blocks reads as blocked (unlit already derives that status, and
// this holds even when a board was read before its issues were).
function pipStatus(card, issueMap) {
  if (!card) return "todo"
  if (card.status === "blocked" || openIssueCount(card, issueMap) > 0) return "blocked"
  return card.status
}

// A story's pips: one per direct child, capped. Over the cap, one slot is given
// to the "+N" so the node never grows -- morePips then counts everything the
// visible pips leave out.
function storyPips(story, issueMap) {
  var children = (story && story.children) || []
  var shown = children.length > STORY_PIP_CAP ? STORY_PIP_CAP - 1 : children.length
  var pips = []
  for (var i = 0; i < shown; i++)
    pips.push({ id: children[i].id, status: pipStatus(children[i], issueMap) })
  return { pips: pips, morePips: children.length - shown }
}

function isNumber(value) {
  return typeof value === "number" && isFinite(value)
}

// Where a story actually is: the position `at` holds for it (a dragged story,
// a moved box), else the one the layout gave it.
function positionOf(node, at) {
  return has(at, node.id) ? at[node.id] : node
}

// A position map plus one entry, as a NEW map: QML only notices a var property
// whose object changed, never one written in place. A junk position is no
// position and is dropped rather than stored.
function withPosition(at, id, x, y) {
  var next = copyPositions(at)
  if (isNumber(x) && isNumber(y)) next[id] = { x: x, y: y }
  return next
}

// A position map has no prototype: it is keyed by raw card id (it crosses into
// QML, where a story is looked up by the id it has), so a story called
// "__proto__" would otherwise not be storable at all.
function copyPositions(at) {
  var next = Object.create(null)
  for (var key in at) {
    if (has(at, key)) next[key] = at[key]
  }
  return next
}

// The nodes as they should be drawn: copies carrying the position `at` holds
// for them. The caller's own nodes are never written (the canvas owns its
// model, this only hands it one).
function placedNodes(nodes, at) {
  return (nodes || []).map(function(node) {
    var position = positionOf(node, at)
    var copy = {}
    for (var key in node) {
      if (has(node, key)) copy[key] = node[key]
    }
    copy.x = position.x
    copy.y = position.y
    return copy
  })
}

// The live box of every group: its own stories' bounding box, padded, with the
// strip at the top that carries the label. Membership is the story's
// `milestoneId` and nothing else, so a story dragged over another milestone's
// box is never adopted by it -- its own box follows it instead. A group with no
// placed story draws no box.
function storyGroupRects(groups, nodes, at) {
  var bounds = {}
  ;(nodes || []).forEach(function(node) {
    var position = positionOf(node, at)
    if (!isNumber(position.x) || !isNumber(position.y)) return
    var w = isNumber(node.w) ? node.w : 0
    var h = isNumber(node.h) ? node.h : 0
    var box = get(bounds, mapKey(node.milestoneId))
    if (!box) {
      bounds[mapKey(node.milestoneId)] = { minX: position.x, minY: position.y,
                                           maxX: position.x + w, maxY: position.y + h }
      return
    }
    box.minX = Math.min(box.minX, position.x)
    box.minY = Math.min(box.minY, position.y)
    box.maxX = Math.max(box.maxX, position.x + w)
    box.maxY = Math.max(box.maxY, position.y + h)
  })

  var rects = []
  ;(groups || []).forEach(function(group) {
    var box = get(bounds, mapKey(group.id))
    if (!box) return
    rects.push({ id: group.id, title: group.title,
                 x: box.minX - GROUP_PAD, y: box.minY - GROUP_HEADER,
                 w: (box.maxX - box.minX) + 2 * GROUP_PAD,
                 h: (box.maxY - box.minY) + GROUP_HEADER + GROUP_PAD })
  })
  return rects
}

// Moving a whole box: every story of that milestone shifts by the same world
// delta, from where it is NOW, and nothing else moves. Returns a new position
// map (see withPosition); a junk delta moves nothing.
function moveGroupPositions(nodes, groupId, dx, dy, at) {
  var next = copyPositions(at)
  if (!isNumber(dx) || !isNumber(dy)) return next
  ;(nodes || []).forEach(function(node) {
    if (node.milestoneId !== groupId) return
    var position = positionOf(node, at)
    if (!isNumber(position.x) || !isNumber(position.y)) return
    next[node.id] = { x: position.x + dx, y: position.y + dy }
  })
  return next
}

// Adopting where one box's stories have ENDED UP: the arrangement gains that
// box's members at the positions `live` reports for them, and nothing else
// changes. This is what a finished box drag keeps -- the drag itself moves the
// stories through the canvas's working positions, frame by frame, without
// laying the graph out again.
function adoptGroupPositions(nodes, groupId, at, live) {
  var next = copyPositions(at)
  ;(nodes || []).forEach(function(node) {
    if (node.milestoneId !== groupId) return
    var position = get(live, node.id)
    if (!position || !isNumber(position.x) || !isNumber(position.y)) return
    next[node.id] = { x: position.x, y: position.y }
  })
  return next
}

// The story graph: {nodes, edges, groups, groupEdges}. `nodes` are the stories of every
// milestone in board order, `edges` their story-to-story blocked_by links
// (a blocker in another milestone simply draws across two boxes), and `groups`
// one labelled box per milestone that HAS stories, enclosing exactly its own.
// Positions come from the canvas layout twice: once inside each box, once over
// the boxes themselves, so no two boxes overlap.
function storyGraphModel(roots, issueMap) {
  var milestones = roots || []
  var nodes = []
  var cards = []
  var groups = []
  var groupOf = {}

  milestones.forEach(function(milestone) {
    var stories = milestone.children || []
    if (stories.length === 0) return
    var group = { id: milestone.id, title: milestone.title, stories: [], x: 0, y: 0, w: 0, h: 0 }
    stories.forEach(function(story) {
      var pips = storyPips(story, issueMap)
      var node = { id: story.id, title: story.title, status: story.status,
                   milestoneId: milestone.id,
                   openIssues: story.status === "blocked" ? openIssueCount(story, issueMap) : 0,
                   pips: pips.pips, morePips: pips.morePips,
                   w: STORY_NODE_W, h: STORY_NODE_H }
      groupOf[mapKey(story.id)] = milestone.id
      group.stories.push(node)
      nodes.push(node)
      cards.push(story)
    })
    groups.push(group)
  })

  // Story links only: a blocker that is a milestone, a subtask, an issue or an
  // unknown id is not a story dependency.
  var edges = dependencyEdges(cards, groupOf)

  // Inside every box: the stories of that milestone, laid out by the links that
  // stay inside it. The box is the bounding box of the result, padded, with a
  // strip at the top for the label.
  var offsets = {}
  var innerRoutes = []
  groups.forEach(function(group) {
    var inner = edges.filter(function(edge) {
      return get(groupOf, mapKey(edge.from)) === group.id && get(groupOf, mapKey(edge.to)) === group.id
    })
    var laid = routedLayout(group.stories, inner,
                            { rankGap: 60, nodeGap: 24,
                              defaultWidth: STORY_NODE_W, defaultHeight: STORY_NODE_H })
    var minX = 0, minY = 0, maxX = 0, maxY = 0
    group.stories.forEach(function(node, index) {
      var at = get(laid.positions, node.id) || { x: 0, y: 0 }
      if (index === 0) { minX = at.x; minY = at.y; maxX = at.x + node.w; maxY = at.y + node.h }
      minX = Math.min(minX, at.x); minY = Math.min(minY, at.y)
      maxX = Math.max(maxX, at.x + node.w); maxY = Math.max(maxY, at.y + node.h)
      offsets[mapKey(node.id)] = at
    })
    // The box keeps room for its lanes too, so the next box is never laid
    // over a lane that runs past the edge of this one's stories.
    for (var id in laid.routes) {
      laid.routes[id].points.forEach(function(p) {
        minY = Math.min(minY, p.y); maxY = Math.max(maxY, p.y)
      })
    }
    group.stories.forEach(function(node) {
      offsets[mapKey(node.id)] = { x: get(offsets, mapKey(node.id)).x - minX + GROUP_PAD,
                                   y: get(offsets, mapKey(node.id)).y - minY + GROUP_HEADER }
    })
    for (var edgeId in laid.routes)
      innerRoutes.push({ group: group, id: edgeId,
                         route: shiftedRoute(laid.routes[edgeId], GROUP_PAD - minX, GROUP_HEADER - minY) })
    group.w = (maxX - minX) + 2 * GROUP_PAD
    group.h = (maxY - minY) + GROUP_HEADER + GROUP_PAD
  })

  // Between the boxes, and ONE derivation for both what ranks them and what is
  // drawn between them: box A -> B when unlit says milestone B is blocked by
  // milestone A (the milestone view's own edges, restricted to the milestones
  // that have a box), and when any story of B is blocked by a story of A.
  // Deduplicated, never a box to itself, never to a milestone without a box.
  var boxed = {}
  var boxedCards = []
  groups.forEach(function(group) { boxed[mapKey(group.id)] = true })
  milestones.forEach(function(milestone) {
    if (has(boxed, mapKey(milestone.id))) boxedCards.push(milestone)
  })
  var groupEdges = dependencyEdges(boxedCards, boxed)
  var seenGroupEdge = {}
  groupEdges.forEach(function(edge) { seenGroupEdge[mapKey(edge.id)] = true })
  edges.forEach(function(edge) {
    var from = get(groupOf, mapKey(edge.from))
    var to = get(groupOf, mapKey(edge.to))
    if (from === to) return
    var key = from + ">" + to
    if (has(seenGroupEdge, mapKey(key))) return
    seenGroupEdge[mapKey(key)] = true
    groupEdges.push({ id: key, from: from, to: to })
  })

  var laidGroups = routedLayout(groups.map(function(group) { return { id: group.id, w: group.w, h: group.h } }),
                                groupEdges, { rankGap: 100, nodeGap: 60 })
  groups.forEach(function(group) {
    var at = get(laidGroups.positions, group.id) || { x: 0, y: 0 }
    group.x = at.x
    group.y = at.y
    group.stories.forEach(function(node) {
      node.x = group.x + get(offsets, mapKey(node.id)).x
      node.y = group.y + get(offsets, mapKey(node.id)).y
    })
  })

  var routes = Object.create(null)
  innerRoutes.forEach(function(entry) {
    routes[entry.id] = shiftedRoute(entry.route, entry.group.x, entry.group.y)
  })

  // The boxes themselves come from the stories' final positions, through the
  // very function the view re-runs live while a story is dragged: the model's
  // boxes and the drawn ones are one derivation, so they cannot drift apart.
  var rects = storyGroupRects(groups, nodes, {})

  // A box edge's route was laid out around the room each box keeps; it is
  // drawn from the box as it is drawn, so that is where its ends are recorded.
  var rectOf = {}
  rects.forEach(function(rect) { rectOf[mapKey(rect.id)] = rect })
  var groupRoutes = Object.create(null)
  groupEdges.forEach(function(edge) {
    var route = get(laidGroups.routes, edge.id)
    var from = get(rectOf, mapKey(edge.from))
    var to = get(rectOf, mapKey(edge.to))
    if (!route || !from || !to) return
    groupRoutes[edge.id] = { points: route.points, from: { x: from.x, y: from.y }, to: { x: to.x, y: to.y } }
  })

  return { nodes: nodes, edges: edges, routes: routes, groupEdges: groupEdges,
           groupRoutes: groupRoutes, groups: rects }
}

// The branch through one node: the node itself, everything it depends on and
// everything that depends on it, at any distance, and the edges those walks
// follow -- so an edge belongs to the branch exactly when it lies on a path
// through the node. Each walk keeps its own direction: a sibling is neither
// above nor below, and an edge that goes past the node from an ancestor to a
// descendant is no part of its branch. A node is walked from once per
// direction, so a cycle ends. Returns { nodes, edges }, both `true` by mapKey
// of the id.
function branchOf(edges, id) {
  var out = { nodes: {}, edges: {} }
  out.nodes[mapKey(id)] = true
  function walk(near, far) {
    var next = {}
    ;(edges || []).forEach(function(edge) {
      var key = mapKey(edge[near])
      if (!has(next, key)) next[key] = []
      next[key].push(edge)
    })
    var seen = {}
    seen[mapKey(id)] = true
    var queue = [id]
    while (queue.length > 0) {
      ;(get(next, mapKey(queue.pop())) || []).forEach(function(edge) {
        out.edges[mapKey(edge.id)] = true
        if (has(seen, mapKey(edge[far]))) return
        seen[mapKey(edge[far])] = true
        out.nodes[mapKey(edge[far])] = true
        queue.push(edge[far])
      })
    }
  }
  walk("to", "from")
  walk("from", "to")
  return out
}

// The branches of several nodes as one: whatever is in any of them. null for
// no node, which inBranch reads as "everything".
function branchesOf(edges, ids) {
  var out = null
  ;(ids || []).forEach(function(id) {
    var one = branchOf(edges, id)
    if (out === null) { out = one; return }
    Object.keys(one.nodes).forEach(function(key) { out.nodes[key] = true })
    Object.keys(one.edges).forEach(function(key) { out.edges[key] = true })
  })
  return out
}

// The same branch as the story view's boxes read it: a box is in it when it
// holds a story of the branch, and a box edge when an edge of the branch
// crosses between its two boxes. Same shape as branchOf.
function groupBranchOf(nodes, edges, groupEdges, branch) {
  var out = { nodes: {}, edges: {} }
  var groupOf = {}
  ;(nodes || []).forEach(function(node) {
    groupOf[mapKey(node.id)] = node.milestoneId
    if (has(branch.nodes, mapKey(node.id))) out.nodes[mapKey(node.milestoneId)] = true
  })
  var crossed = {}
  ;(edges || []).forEach(function(edge) {
    if (!has(branch.edges, mapKey(edge.id))) return
    crossed[mapKey(get(groupOf, mapKey(edge.from)) + ">" + get(groupOf, mapKey(edge.to)))] = true
  })
  ;(groupEdges || []).forEach(function(edge) {
    if (has(crossed, mapKey(edge.from + ">" + edge.to))) out.edges[mapKey(edge.id)] = true
  })
  return out
}

// Whether a branch holds an id; no branch (null) holds everything. `part` is
// "nodes" or "edges".
function inBranch(branch, part, id) {
  return !branch || has(branch[part], mapKey(id))
}

// Keyboard selection on the graph: the nearest node whose centre lies in the
// given direction ("left"|"right"|"up"|"down"), preferring nodes in line with
// the current one. Nothing selected (or an unknown id) picks the first node.
function graphMove(nodes, currentId, direction) {
  var list = nodes || []
  if (list.length === 0) return ""
  var current = null
  list.forEach(function(n) { if (n.id === currentId) current = n })
  if (!current) return list[0].id

  function cx(n) { return n.x + (n.w || 0) / 2 }
  function cy(n) { return n.y + (n.h || 0) / 2 }
  var best = null
  var bestScore = Infinity
  list.forEach(function(n) {
    if (n === current) return
    var dx = cx(n) - cx(current)
    var dy = cy(n) - cy(current)
    var along = direction === "right" ? dx : direction === "left" ? -dx : direction === "down" ? dy : -dy
    var across = (direction === "left" || direction === "right") ? dy : dx
    if (along <= 0) return
    var score = along + 2 * Math.abs(across)
    if (score < bestScore) { bestScore = score; best = n }
  })
  return best ? best.id : current.id
}

// Where a selection goes when its node has left the graph: the surviving node
// nearest to where it was in `before`, or the first one when even that is not
// known. A selection still in `nodes`, or none at all, is kept as it is.
function nearestNode(before, nodes, id) {
  function find(list) { return list.filter(function(n) { return n.id === id })[0] || null }
  if (id === "" || nodes.length === 0 || find(nodes)) return id
  var was = find(before)
  if (!was) return nodes[0].id
  function distance(n) { return Math.pow(n.x - was.x, 2) + Math.pow(n.y - was.y, 2) }
  return nodes.reduce(function(best, n) { return distance(n) < distance(best) ? n : best }).id
}
