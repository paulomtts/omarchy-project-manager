import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Cm
import "../../vendor/canvas" as Local
import "../../vendor/canvas/positions.js" as Positions
import "../../core/domain/board.js" as Board
import "../../core/domain/graph.js" as Graph
import "../components" as UI
import "../theme" as T
import "../../core/domain/compat.js" as Compat

// The Graph section on a pan/zoom canvas, in either of its two views: one node
// per milestone, or one per story with a labelled box around each milestone's
// own. It renders and emits only; the store owns the model and the cursor.
Item {
  id: view
  objectName: "graphView"

  // False until the project's board has been read once: an empty `nodes` then
  // says nothing yet.
  property bool loaded: true
  property var nodes: []
  property var edges: []
  // "milestone" or "story": which delegate the nodes take, and whether the
  // boxes below are drawn at all.
  property string mode: "milestone"
  // [{ id, title }] -- the story view's milestone boxes, empty in the milestone
  // view. Where a box IS is not taken from the model: it is derived below from
  // the stories it holds, wherever they currently are.
  property var groups: []
  // [{ id, from, to }] between two of those boxes: the milestone-level reading
  // of the story view, empty in the milestone view.
  property var groupEdges: []
  // Where an edge runs through the columns it crosses, by edge id (graph.js's
  // routedLayout): `routes` for `edges`, `groupRoutes` for `groupEdges`. An
  // edge with no route is drawn as one curve, as an edge between neighbouring
  // columns always is.
  property var routes: ({})
  property var groupRoutes: ({})
  property string cursorId: ""
  // ---- unlit run marks (5.3), handed in by GraphScreen, which reads the run
  // store: this view has no `app`. By card id -- runMarks: Runs.cardRunState,
  // runRollups: Runs.rollup -- plus the subtask pips to ring and whether the run
  // data is stale (drawn dimmed). A missing or inherited id draws nothing.
  property var runMarks: ({})
  property var runRollups: ({})
  property var runRinged: []
  property bool runStale: false
  // What unlit does with each node now, by card id: Runs.nodeRunState ("running"
  // | "paused" | "escalated" | "dead"), absent or "" for a node whose own status
  // is all there is. It is the node's colour; only a node that needs the user
  // carries a mark as well. runPaused: the subtask pips a paused run holds.
  property var runStates: ({})
  property var runPaused: []

  function nodeState(id) { var s = view._ownValue(view.runStates, id); return typeof s === "string" ? s : "" }
  function nodeTint(entry) {
    var s = view.nodeState(entry.id)
    return s === "running" ? view.theme.running : s === "paused" ? view.theme.paused
      : s === "escalated" || s === "dead" ? view.theme.urgent
      : Board.statusColor(entry.status, view.theme.dim)
  }
  // The mark of a node that needs the user, also while the rest of its run goes on.
  function alertOf(id) {
    var s = view.nodeState(id), rollup = view.runRollupOf(id)
    if (s === "escalated" || s === "dead") return { state: s, dimmed: false }
    return s === "running" && rollup !== null && rollup.escalated > 0 ? { state: "escalated", dimmed: false } : null
  }
  // A finished run that speaks for a card is drawn dim, unless it still says
  // something about now; old run data is always dim.
  function rollupStrength(id) {
    var mark = view.runMarkOf(id)
    return view.runStale || (view.nodeState(id) === "" && mark !== null && mark.dimmed === true) ? 0.5 : 1
  }

  // ---- The running nodes ------------------------------------------------------
  readonly property var runningIds: (view.nodes || []).map(function(n) { return n.id })
    .filter(function(id) { return view.nodeState(id) === "running" })
  // The nodes that pulse for a moment after selectRunning; [] otherwise.
  property var pulsingIds: []
  signal runningSelected(var ids)

  // Selects every node unlit works on now, brings them into view and lets them
  // pulse for a moment. The selection stays; with none running nothing changes.
  function selectRunning() {
    var ids = view.runningIds
    if (ids.length === 0) return
    view.focusedIds = ids
    view.showNodes(ids)
    view.pulsingIds = ids
    pulseEnd.restart()
    view.runningSelected(ids)
  }

  // Moves the camera only when one of them is not wholly on screen or the
  // picture is too small to read, as a whole story graph often is. It zooms in
  // only for the latter, and to no more than a comfortable size.
  readonly property real _readableZoom: 0.5
  function showNodes(ids) {
    var rect = null, hidden = false
    Graph.placedNodes(view.nodes, view.livePositions).forEach(function(n) {
      if (ids.indexOf(n.id) < 0 || !isFinite(n.x) || !isFinite(n.y)) return
      var x = n.x * canvas.zoom + canvas.panX, y = n.y * canvas.zoom + canvas.panY
      if (x < 0 || y < 0 || x + n.w * canvas.zoom > canvas.width || y + n.h * canvas.zoom > canvas.height) hidden = true
      var right = rect === null ? n.x + n.w : Math.max(rect.x + rect.w, n.x + n.w)
      var bottom = rect === null ? n.y + n.h : Math.max(rect.y + rect.h, n.y + n.h)
      var left = rect === null ? n.x : Math.min(rect.x, n.x), top = rect === null ? n.y : Math.min(rect.y, n.y)
      rect = { x: left, y: top, w: right - left, h: bottom - top }
    })
    var small = canvas.zoom < view._readableZoom
    if (rect === null || !(hidden || small)) return
    var zoom = small ? 1 : canvas.zoom
    canvas.fitBounds(rect)
    if (canvas.zoom <= zoom) return
    canvas.zoom = zoom
    canvas.panX = canvas.width / 2 - (rect.x + rect.w / 2) * zoom
    canvas.panY = canvas.height / 2 - (rect.y + rect.h / 2) * zoom
  }

  Timer { id: pulseEnd; objectName: "graphPulseEnd"; interval: 4800; onTriggered: view.pulsingIds = [] }
  // Three swings of the panel's one fade; still, for a user who wants no motion.
  UI.Pulse { id: runningPulse; running: view.visible && view.pulsingIds.length > 0 && Style.reduceMotion !== true }

  function _ownValue(map, id) {
    return map !== null && map !== undefined && typeof map === "object" && !Compat.isArray(map)
      && typeof id === "string" && id !== "" && Object.prototype.hasOwnProperty.call(map, id) ? map[id] : null
  }
  function runMarkOf(id) { return view._ownValue(view.runMarks, id) }
  function runRollupOf(id) { return view._ownValue(view.runRollups, id) }
  // The one input for every colour and font: Panel passes its Theme down,
  // and a standalone instance renders with the shell defaults.
  property var theme: T.Theme {}

  // A click on a node, which also focuses its branch (below), and a click on
  // its eye, which asks for its card.
  signal nodeClicked(string id)
  signal viewRequested(string id)

  // ---- The focused branch ---------------------------------------------------
  //
  // A click on a node keeps its branch -- the node, its ancestors, its
  // descendants and the edges between them -- at full strength and fades
  // everything else. Clicking it again, or the empty canvas, ends it. It is a
  // way of looking, not an arrangement: nothing saves it, and it ends with its
  // node, the view or the project. An ordinary reload keeps it.
  // The button that selects the running nodes focuses several at once: what is
  // in any of their branches stays.
  property var focusedIds: []
  readonly property string focusedId: view.focusedIds.length === 1 ? view.focusedIds[0] : ""
  function isFocused(id) { return view.focusedIds.indexOf(id) >= 0 }
  readonly property real fadedStrength: 0.2
  readonly property var branch: Graph.branchesOf(view.edges, view.focusedIds)
  readonly property var groupBranch: view.branch === null ? null
    : Graph.groupBranchOf(view.nodes, view.edges, view.groupEdges, view.branch)

  function clickNode(id) {
    view.focusedIds = view.focusedId === id ? [] : [id]
    view.pulsingIds = []
    view.nodeClicked(id)
  }
  // True when there was a focus to end.
  function clearFocus() {
    var had = view.focusedIds.length > 0
    view.focusedIds = []
    view.pulsingIds = []
    return had
  }

  function nodeStrength(id) { return Graph.inBranch(view.branch, "nodes", id) ? 1 : view.fadedStrength }
  function groupStrength(id) { return Graph.inBranch(view.groupBranch, "nodes", id) ? 1 : view.fadedStrength }

  // The edges in (or out of) the branch, for the two layers that draw them.
  function edgesOf(edges, branch, inside) {
    return (edges || []).filter(function(edge) { return Graph.inBranch(branch, "edges", edge.id) === inside })
  }

  onModeChanged: view.clearFocus()
  onNodesChanged: {
    var left = view.focusedIds.filter(function(id) { return (view.nodes || []).some(function(node) { return node.id === id }) })
    if (left.length === 0) view.clearFocus()
    else if (left.length < view.focusedIds.length) view.focusedIds = left
  }

  function centerOn(id) { canvas.centerOn(id) }

  // ---- Where things are -----------------------------------------------------
  //
  // The user's own arrangement: the position a node was dropped at (a story, or
  // a milestone), or a story moved with its whole box, by card id. It overrides
  // what the layout decided, and it is the user's: a reload, a model rebuilt for
  // any reason, the panel closing and opening -- none of them undoes it. Only
  // the Organize button does, and a card that is gone leaves its entry behind,
  // unseen. Like the camera, it is handed to the owner on every change
  // (`layoutSaved`) and given back through `layouts`, by `cameraKey`, so it
  // outlives this view.
  property var arranged: ({})
  // The routes of the milestone view's own Organize, which lays the graph out
  // again; null while the model's routes stand. They belong to the arrangement
  // Organize made, so they stay with it; an edge whose route no longer fits its
  // nodes is drawn straight (see Graph.routedEdges).
  property var organizedRoutes: null
  property var layouts: ({})
  signal layoutSaved(string key, var layout)

  property var _savedLayouts: ({})
  property bool _loadingLayout: false

  onArrangedChanged: view.saveLayout()
  onOrganizedRoutesChanged: view.saveLayout()
  Component.onCompleted: view.loadLayout()

  function saveLayout() {
    if (view._loadingLayout || view.cameraKey === "") return
    var layout = { arranged: view.arranged, routes: view.organizedRoutes }
    var next = Object.assign({}, view._savedLayouts)
    next[view.cameraKey] = layout
    view._savedLayouts = next
    view.layoutSaved(view.cameraKey, layout)
  }

  // The layout the owner holds for this graph, or a clean one.
  function loadLayout() {
    var own = Object.prototype.hasOwnProperty
    var layout = null
    if (view.cameraKey !== "") {
      if (own.call(view._savedLayouts, view.cameraKey)) layout = view._savedLayouts[view.cameraKey]
      else if (view.layouts && own.call(view.layouts, view.cameraKey)) layout = view.layouts[view.cameraKey]
    }
    view._loadingLayout = true
    view.arranged = layout ? layout.arranged : ({})
    view.organizedRoutes = layout ? layout.routes : null
    view._loadingLayout = false
  }

  // The routes the edges are drawn on: the model's, with what Organize made laid
  // over them, so an edge Organize never saw still has its model route.
  readonly property var effectiveRoutes: {
    var out = Graph.copyPositions(view.routes)
    if (view.organizedRoutes !== null) {
      for (var key in view.organizedRoutes) {
        if (Object.prototype.hasOwnProperty.call(view.organizedRoutes, key)) out[key] = view.organizedRoutes[key]
      }
    }
    return out
  }

  // What the canvas is actually given: the nodes at their arranged positions.
  // The canvas treats a node's coordinates as pinned, so this is what makes an
  // arrangement outlive a model rebuild the canvas does for its own reasons.
  readonly property var placedNodes: Graph.placedNodes(view.nodes, view.arranged)

  // Where every node IS right now, by card id -- a node halfway through a drag
  // included, because the canvas's working positions are what it draws from.
  // Read-only, and the one place this view reads the canvas's own bookkeeping
  // (documented exception, docs/architecture.md).
  readonly property var livePositions: {
    var out = ({})
    var live = canvas._positions || ({})
    ;(view.nodes || []).forEach(function(node) {
      var at = live[Positions.key(node.id)]
      if (at) out[node.id] = { x: at.x, y: at.y }
    })
    return out
  }

  // The boxes as they are now: each milestone's own stories' bounding box, so a
  // story can never be outside its box, however it was dragged. Membership is
  // the story's milestone and nothing else -- a story dropped over another
  // milestone's box is not adopted by it.
  readonly property var liveGroups: Graph.storyGroupRects(view.groups, view.nodes, view.livePositions)

  // The live boxes by the canvas's own key, which is how each box delegate
  // looks its rect up.
  readonly property var boxByKey: {
    var out = ({})
    ;(view.liveGroups || []).forEach(function(box) { out[Positions.key(box.id)] = box })
    return out
  }

  // What the two edge layers draw: every edge cut into links at the points of
  // its route, anchored on the nodes (or boxes) where they are NOW. A route
  // stays while it fits the nodes it was made for -- see Graph.routedEdges.
  // While a branch is focused the edges outside it move to a second, faded
  // layer; without one, that layer is empty.
  readonly property var edgeLayerModel: view.routedPart(true)
  readonly property var fadedEdgeLayerModel: view.routedPart(false)
  readonly property var groupEdgeLayerModel: view.routedGroupPart(true)
  readonly property var fadedGroupEdgeLayerModel: view.routedGroupPart(false)

  function routedPart(inside) {
    return Graph.routedEdges(view.edgesOf(view.edges, view.branch, inside), view.effectiveRoutes,
                             Graph.nodeBoxes(view.nodes, view.livePositions), Positions.key)
  }
  function routedGroupPart(inside) {
    var boxes = Object.create(null)
    ;(view.liveGroups || []).forEach(function(box) { boxes[box.id] = box })
    return Graph.routedEdges(view.mode === "story" ? view.edgesOf(view.groupEdges, view.groupBranch, inside) : [],
                             view.groupRoutes, boxes, Positions.key)
  }

  // One frame of a box move: the stories it holds are moved in the canvas's own
  // working positions, so the boxes, the box edges and the nodes all follow the
  // pointer WITHOUT a new nodes array -- which would lay the whole graph out
  // again, on every pointer event.
  function moveGroupLive(id, dx, dy) {
    var moved = Graph.moveGroupPositions(view.nodes, id, dx, dy, view.livePositions)
    ;(view.nodes || []).forEach(function(node) {
      if (node.milestoneId === id) canvas._moveNode(node.id, moved[node.id])
    })
  }

  // The end of a box move: where its stories ended up becomes the arrangement,
  // once, so it survives the next model rebuild like any dropped node.
  function commitGroup(id) {
    view.arranged = Graph.adoptGroupPositions(view.nodes, id, view.arranged, view.livePositions)
  }

  // Moving a whole box by a world delta, frames and commit in one: every story
  // it holds moves with it, and nothing else does.
  function moveGroup(id, dx, dy) {
    view.moveGroupLive(id, dx, dy)
    view.commitGroup(id)
  }

  // The organize button. In the story view the model's own layout already puts
  // every story inside its own box and keeps the boxes apart, so organizing is
  // dropping the arrangement and going back to it -- a fresh (empty) map is
  // assigned even when there was none, so the canvas re-reads the model and a
  // dragged story returns too.
  // The milestone view lays its nodes out again instead, with the model's own
  // routed layout -- never the canvas's, which knows nothing of routes -- so
  // a graph handed over with stacked nodes comes apart too.
  function organize() {
    if (view.mode !== "story") {
      var laid = Graph.routedLayout(view.nodes, view.edges)
      view.organizedRoutes = laid.routes
      view.arranged = laid.positions
    } else {
      view.arranged = ({})
    }
    Qt.callLater(view.fitAll)
  }

  // Frame the whole graph. The canvas only knows its nodes, so in the story
  // view the boxes -- which reach past their stories by their padding and their
  // label strip -- are added here and the union is what gets framed.
  function fitAll() {
    var rect = view.contentBounds()
    if (rect === null) { canvas.fitAll(); return }
    canvas.fitBounds(rect)
  }

  // The union of every node and every box, in world coordinates, or null when
  // there is nothing (or nothing measurable) to frame.
  function contentBounds() {
    var boxes = (view.mode === "story" ? view.liveGroups : []) || []
    if (boxes.length === 0) return null
    var rect = null
    function add(item) {
      if (!item || !isFinite(item.x) || !isFinite(item.y) || !(item.w > 0) || !(item.h > 0)) return
      if (rect === null) { rect = { x: item.x, y: item.y, w: item.w, h: item.h }; return }
      var right = Math.max(rect.x + rect.w, item.x + item.w)
      var bottom = Math.max(rect.y + rect.h, item.y + item.h)
      rect.x = Math.min(rect.x, item.x)
      rect.y = Math.min(rect.y, item.y)
      rect.w = right - rect.x
      rect.h = bottom - rect.y
    }
    boxes.forEach(add)
    // At their live positions: a dragged story is inside its box anyway, and a
    // stale model coordinate would frame emptiness.
    Graph.placedNodes(view.nodes, view.livePositions).forEach(add)
    return rect
  }

  // ---- Touchpad wheel -------------------------------------------------------
  //
  // Two fingers moving APART zoom (the canvas's PinchHandler, untouched); two
  // fingers moving TOGETHER must pan. The canvas's own wheel entry point
  // already pans when the event carries a pixel delta -- but a touchpad slide
  // does not always arrive that way: Qt on Wayland may report it with an angle
  // delta only, which that entry point reads as a mouse notch, and a slide then
  // zooms (or, when the notch is horizontal, does nothing at all).
  //
  // So touchpad wheels are taken HERE, in front of the canvas, normalised to a
  // pixel delta, and handed to the canvas's one wheel entry point -- no camera
  // arithmetic is reimplemented. A WheelHandler that fires blocks the items
  // behind it, so the canvas never sees the same event twice; and mouse wheels
  // never reach this handler at all (acceptedDevices), so wheel-zoom and
  // Ctrl+wheel are exactly what they were.

  // One mouse notch is 120 angle units; this is what a notch is worth in pixels
  // when a touchpad slide reports no pixel delta of its own. A tuning constant.
  readonly property real _wheelNotchPixels: 50

  // How far the canvas moves per pixel of touchpad slide, applied to either
  // source above. 1 = the content tracks the fingers exactly; higher is
  // more sensitive. A tuning constant.
  readonly property real _panGain: 1.8

  // The pan delta a touchpad wheel asks for: its own pixel delta when it has a
  // usable one, else its angle delta at _wheelNotchPixels per notch. Both carry
  // the same sign convention (positive = up / away), so the fallback pans the
  // way the pixel delta would. Non-finite fields count as zero.
  function _touchpadPixels(pixelDelta, angleDelta) {
    function number(value) { return (typeof value === "number" && isFinite(value)) ? value : 0 }
    var px = number(pixelDelta ? pixelDelta.x : 0)
    var py = number(pixelDelta ? pixelDelta.y : 0)
    if (px !== 0 || py !== 0) return { x: px, y: py }
    var ax = number(angleDelta ? angleDelta.x : 0)
    var ay = number(angleDelta ? angleDelta.y : 0)
    return { x: ax / 120 * view._wheelNotchPixels, y: ay / 120 * view._wheelNotchPixels }
  }

  // A whole touchpad wheel event. Ctrl is the zoom modifier and is forwarded
  // untouched, so Ctrl+slide still zooms about the cursor exactly as before;
  // everything else becomes a pan. An event that asks for nothing is dropped
  // rather than forwarded, so a stray zero can never be read as a notch.
  function _handleTouchpadWheel(pixelDelta, angleDelta, modifiers, point) {
    if ((modifiers & Qt.ControlModifier) !== 0) {
      canvas._handleWheel(pixelDelta, angleDelta, modifiers, point)
      return
    }
    var delta = view._touchpadPixels(pixelDelta, angleDelta)
    if (delta.x === 0 && delta.y === 0) return
    canvas._handleWheel({ x: delta.x * view._panGain, y: delta.y * view._panGain },
                        { x: 0, y: 0 }, Qt.NoModifier, point)
  }

  // Opt-in tracing of every wheel event that reaches the graph, so the shape a
  // real device delivers can be read off the shell log. Run the shell with
  // OPM_DEBUG_WHEEL=1 (see README) -- off, nothing below runs.
  readonly property bool _debugWheel: view._envIsOne("OPM_DEBUG_WHEEL")

  // An unset variable reads back as undefined, and a host that cannot answer at
  // all must not take the graph down with it: anything but "1" means off.
  function _envIsOne(name) {
    try { return ("" + Quickshell.env(name)) === "1" } catch (error) { return false }
  }

  function _logWheel(where, event) {
    var device = event.device
    console.log("[opm wheel] " + where
                + " device=" + (device ? device.type : "?")
                + " name=" + (device ? device.name : "?")
                + " pixelDelta=" + event.pixelDelta.x + "," + event.pixelDelta.y
                + " angleDelta=" + event.angleDelta.x + "," + event.angleDelta.y
                + " phase=" + event.phase
                + " modifiers=" + event.modifiers
                + " inverted=" + event.inverted)
  }

  Local.Canvas {
    id: canvas
    objectName: "graphCanvas"
    anchors.fill: parent
    nodes: view.placedNodes
    // The edges are drawn by this view's own edge layer below, routed; the
    // canvas draws none of its own.
    edges: []
    nodeDelegate: view.mode === "story" ? storyDelegate : milestoneDelegate
    // A dropped story keeps its place: the arrangement is this view's, so the
    // canvas is handed the new coordinates rather than owning them alone.
    onNodeMoved: function(id, x, y) {
      view.arranged = Graph.withPosition(view.arranged, id, x, y)
    }
    // Read-only board: the canvas may drag nodes around, but never draws a
    // dependency of its own.
    canConnect: function() { return false }
    onNodeClicked: function(id) { view.clickNode(id) }

    // A click on the empty canvas ends the focus. The default gesture policy,
    // like the canvas's own background handler: a node or a button under the
    // pointer has taken the click, and a pan is not one.
    TapHandler {
      objectName: "graphBackgroundTapHandler"
      acceptedButtons: Qt.LeftButton
      onTapped: view.clearFocus()
    }

    onWidthChanged: Qt.callLater(view.settle)
    Component.onCompleted: Qt.callLater(view.settle)
    onPanXChanged: view.noteCamera()
    onPanYChanged: view.noteCamera()
    onZoomChanged: view.noteCamera()

    // The story view's milestone boxes. The canvas draws nodes and edges only,
    // so this layer sits inside it, applies the very same camera, and is pushed
    // behind the canvas's own world item -- the boxes must never cover a node.
    Item {
      id: groupLayer
      objectName: "graphGroupLayer"
      z: -1
      visible: view.mode === "story"
      x: canvas.panX
      y: canvas.panY
      scale: canvas.zoom
      transformOrigin: Item.TopLeft

      // The dependency BETWEEN the boxes, the canvas's own edge layer drawing
      // it: one curve from a box's right border to the next box's left border,
      // exactly as the milestone view draws a milestone's. Declared first, so
      // it paints behind the boxes and their stories, and thicker and fainter
      // than a story edge so the two are never confused. No hit width: a box
      // edge is not clickable, and must not swallow a pan.
      Local.CanvasEdges {
        objectName: "graphGroupEdgesFaded"
        edges: view.fadedGroupEdgeLayerModel.edges
        positions: view.fadedGroupEdgeLayerModel.boxes
        nodeByKey: view.fadedGroupEdgeLayerModel.boxes
        visibleKeys: view.fadedGroupEdgeLayerModel.keys
        strokeColor: Qt.alpha(view.theme.foreground, 0.22)
        strokeWidth: 5
        hitWidth: 0
        opacity: view.fadedStrength
      }

      Local.CanvasEdges {
        objectName: "graphGroupEdges"
        edges: view.groupEdgeLayerModel.edges
        // The box rects serve as both: {x, y} to anchor on, {w, h} to size.
        positions: view.groupEdgeLayerModel.boxes
        nodeByKey: view.groupEdgeLayerModel.boxes
        visibleKeys: view.groupEdgeLayerModel.keys
        strokeColor: Qt.alpha(view.theme.foreground, 0.22)
        strokeWidth: 5
        hitWidth: 0
      }

      // The model is the STABLE list of groups, never the live rects: a drag
      // recomputes those on every pointer move, and a Repeater told its model
      // changed rebuilds its delegates -- which would destroy the very handler
      // driving the gesture. Each box looks its own rect up instead, so the
      // geometry follows without the item ever being replaced.
      // Keyed by group id for the same reason: a reload hands over a new list,
      // and a box that is still in it keeps its item.
      UI.KeyedModel {
        id: groupKeys
        keys: (view.groups || []).map(function(group) { return group.id })
      }

      Repeater {
        model: groupKeys.list

        delegate: Rectangle {
          id: box
          required property string key

          readonly property string boxId: box.key
          readonly property var modelData: (view.groups || []).filter(function(group) { return group.id === box.key })[0] || null
          readonly property var rect: view.boxByKey[Positions.key(box.boxId)]

          objectName: "graphGroup" + box.boxId
          // A group whose stories are all gone has no rect, and no box.
          visible: !!box.rect
          // A box with no story in the focused branch fades with its stories.
          opacity: view.groupStrength(box.boxId)
          x: box.rect ? box.rect.x : 0
          y: box.rect ? box.rect.y : 0
          width: box.rect ? box.rect.w : 0
          height: box.rect ? box.rect.h : 0
          radius: 12
          color: Qt.alpha(view.theme.foreground, 0.04)
          border.width: 1
          border.color: Qt.alpha(view.theme.foreground, 0.18)

          // The label strip drags the whole box. Only the strip: the rest of a
          // box is either a story (which drags itself) or empty space, where a
          // drag has to stay the canvas's pan.
          Item {
            id: handle
            objectName: "graphGroupHandle" + box.boxId
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: Graph.GROUP_HEADER

            DragHandler {
              id: boxDrag
              target: null

              // A SCENE point in world coordinates. The layer carries the
              // camera but not this box, so the mapping holds still while the
              // box follows the drag -- read in the box's own frame, every
              // frame after the first would measure nothing.
              function world(scenePoint) {
                return groupLayer.mapFromItem(null, scenePoint.x, scenePoint.y)
              }

              property var last: null
              // The gesture starts at the PRESS, not where the drag threshold
              // was crossed, so the box lands exactly where the pointer took
              // it; and it is committed ONCE, when it ends (a release or a
              // cancelled grab both end it), because the frames below moved the
              // stories in the canvas's working positions only.
              onActiveChanged: {
                if (boxDrag.active) {
                  boxDrag.last = boxDrag.world(centroid.scenePressPosition)
                  return
                }
                boxDrag.last = null
                view.commitGroup(box.boxId)
              }
              onCentroidChanged: {
                if (!boxDrag.active || !boxDrag.last) return
                var now = boxDrag.world(centroid.scenePosition)
                view.moveGroupLive(box.boxId, now.x - boxDrag.last.x, now.y - boxDrag.last.y)
                boxDrag.last = now
              }
            }
          }

          UI.ThemedText {
            objectName: "graphGroupLabel" + (box.modelData ? box.modelData.id : "")
            variant: "caption"
            theme: view.theme
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.leftMargin: 10
            anchors.topMargin: 6
            anchors.right: parent.right
            anchors.rightMargin: 10
            text: box.modelData ? box.modelData.title : ""
            font.bold: true
            elide: Text.ElideRight
          }
        }
      }
    }

    // The node edges, routed. Like the boxes, an Item inside the canvas under
    // the same camera and pushed behind its world item, so an edge never paints
    // over a node; declared after the boxes, so it paints over them. Drawn by
    // the canvas's own edge layer -- same curve, same anchors, same ink -- fed
    // the edges cut at their routes' points. Not clickable (`hitWidth: 0`): the
    // board is read-only, and an edge must not swallow a pan.
    Item {
      id: edgeLayer
      objectName: "graphEdgeLayer"
      z: -1
      x: canvas.panX
      y: canvas.panY
      scale: canvas.zoom
      transformOrigin: Item.TopLeft

      // The edges outside the focused branch, under the ones in it.
      Local.CanvasEdges {
        objectName: "graphEdgesFaded"
        edges: view.fadedEdgeLayerModel.edges
        positions: view.fadedEdgeLayerModel.boxes
        nodeByKey: view.fadedEdgeLayerModel.boxes
        visibleKeys: view.fadedEdgeLayerModel.keys
        hitWidth: 0
        opacity: view.fadedStrength
      }

      Local.CanvasEdges {
        objectName: "graphEdges"
        edges: view.edgeLayerModel.edges
        positions: view.edgeLayerModel.boxes
        nodeByKey: view.edgeLayerModel.boxes
        visibleKeys: view.edgeLayerModel.keys
        hitWidth: 0
      }
    }
  }

  // The wheel layer, in front of the canvas and behind nothing that matters: it
  // carries wheel handlers ONLY, so presses, drags, taps and the pinch all fall
  // straight through to the canvas and its nodes, boxes and controls.
  Item {
    id: wheelLayer
    objectName: "graphWheelLayer"
    anchors.fill: parent

    // Touchpad only. It blocks (the default), so the canvas's own wheel
    // handler never sees the event -- this one has already forwarded it.
    WheelHandler {
      objectName: "graphTouchpadWheelHandler"
      target: null
      acceptedDevices: PointerDevice.TouchPad

      onWheel: function(event) {
        if (view._debugWheel) view._logWheel("touchpad", event)
        var at = canvas.mapFromItem(wheelLayer, event.x, event.y)
        view._handleTouchpadWheel(event.pixelDelta, event.angleDelta, event.modifiers,
                                  { x: at.x, y: at.y })
      }
    }

    // Tracing only, for every device: `blocking: false` so it never takes an
    // event away from the handler above or from the canvas, and `enabled` so
    // nothing of it runs unless OPM_DEBUG_WHEEL=1 asked for it.
    WheelHandler {
      objectName: "graphWheelLogHandler"
      target: null
      enabled: view._debugWheel
      blocking: false
      onWheel: function(event) { view._logWheel("seen", event) }
    }
  }

  // ---- The camera ------------------------------------------------------
  //
  // Where the user left the pan and zoom is theirs: once they have moved the
  // camera for a graph (a project's milestone view, its story view), nothing
  // reframes it again -- not a reload, not an emptied board, not a resize, not
  // the panel closing and opening. The camera is handed to the owner on every
  // move (`cameraSaved`) and given back through `cameras`, by `cameraKey`, so
  // it outlives this view. Until the first move the view frames itself: once
  // when it first has something to show, and again when it is resized. A reload
  // that brings other cards does not move the picture (`_framedKey`). The Fit
  // and Organize buttons are the user's own moves and do reframe.
  property var cameras: ({})
  property string cameraKey: ""
  signal cameraSaved(string key, var camera)

  property var _saved: ({})
  property bool _applying: false
  property string _restoredKey: ""
  property string _framedKey: ""   // the graph framed, while on screen, with nodes in it

  function _storedCamera() {
    if (view.cameraKey === "") return null
    var own = Object.prototype.hasOwnProperty
    if (own.call(view._saved, view.cameraKey)) return view._saved[view.cameraKey]
    if (view.cameras && own.call(view.cameras, view.cameraKey)) return view.cameras[view.cameraKey]
    return null
  }

  // The automatic framing: put back the camera the user left, or, when they
  // never moved it, frame the graph.
  function settle() {
    var camera = view._storedCamera()
    view._applying = true
    if (camera === null) {
      view._restoredKey = ""
      view.fitAll()
      view._framedKey = view.visible && view.nodes.length > 0 ? view.cameraKey : ""
    } else if (view._restoredKey !== view.cameraKey) {
      view._restoredKey = view.cameraKey
      canvas.panX = camera.panX
      canvas.panY = camera.panY
      canvas.zoom = camera.zoom
    }
    view._applying = false
  }

  function noteCamera() {
    if (view._applying || view.cameraKey === "") return
    var camera = { panX: canvas.panX, panY: canvas.panY, zoom: canvas.zoom }
    var next = Object.assign({}, view._saved)
    next[view.cameraKey] = camera
    view._saved = next
    view._restoredKey = view.cameraKey
    view.cameraSaved(view.cameraKey, camera)
  }

  readonly property string idKey: nodes.map(function(n) { return n.id }).join("|")
  function settleOnce() {
    if (view.cameraKey === "" || view._framedKey !== view.cameraKey) view.settle()
  }
  onIdKeyChanged: Qt.callLater(view.settleOnce)
  onCameraKeyChanged: { view.clearFocus(); view.loadLayout(); Qt.callLater(view.settle) }
  onVisibleChanged: if (visible) Qt.callLater(view.settleOnce)

  // The vendored controls drive a canvas; here they drive the VIEW where the
  // view knows more than the canvas does -- organizing a story graph is per
  // box, and framing it has to take the boxes in. Zoom and culling are the
  // canvas's own.
  QtObject {
    id: controlsTarget
    readonly property bool culling: canvas.culling
    function zoomBy(factor) { canvas.zoomBy(factor) }
    function fitAll() { view.fitAll() }
    function organize() { view.organize() }
  }

  Local.CanvasControls { canvas: controlsTarget; showCulling: false }

  // Lower left, across from the zoom buttons and as tall as they are.
  UI.ActionButton {
    objectName: "graphRunningButton"
    theme: view.theme
    z: 1
    anchors.left: parent.left
    anchors.bottom: parent.bottom
    anchors.margins: Style.space(8)
    height: Style.space(32)
    // Solid: an edge that runs under it must not cut through the words.
    background: Cm.Color.background
    visible: view.nodes.length > 0
    enabled: view.runningIds.length > 0
    text: enabled ? view.runningIds.length + " running" : "None running"
    tooltipText: "Select the running nodes (r)"
    onClicked: view.selectRunning()
  }

  UI.ThemedText {
    objectName: "graphEmpty"
    variant: "dim"
    theme: view.theme
    anchors.centerIn: parent
    visible: view.loaded && view.nodes.length === 0
    text: view.mode === "story" ? "No stories in this project." : "No milestones in this project."
  }

  // Fades a whole node. The canvas draws a node's two ports itself, beside the
  // delegate, so the strength goes on the canvas's node around both rather than
  // on the delegate, which would leave the ports of a faded node at full ink.
  component BranchFade: Binding {
    property Item delegate: null
    property real strength: 1
    target: delegate && delegate.parent ? delegate.parent.parent : null
    property: "opacity"
    value: strength
  }

  // Around a node that pulses, in the running colour.
  component RunningGlow: Rectangle {
    property string nodeId: ""
    readonly property bool on: nodeId !== "" && view.pulsingIds.indexOf(nodeId) >= 0
    objectName: "graphGlow"
    z: -1
    anchors.fill: parent
    anchors.margins: -5
    radius: 13
    visible: on
    color: Qt.alpha(view.theme.running, 0.18)
    border.width: 3
    border.color: view.theme.running
    opacity: runningPulse.level
  }

  Component {
    id: milestoneDelegate

    Rectangle {
      id: node
      // The canvas's Loader clears modelData while it tears a node down.
      readonly property var entry: modelData ? modelData : ({ id: "", title: "", status: "", done: 0, total: 0, openIssues: 0 })
      readonly property bool current: entry.id !== "" && view.cursorId === entry.id
      readonly property color tint: view.nodeTint(entry)
      readonly property bool marked: current || view.isFocused(entry.id)
      objectName: "graphNode" + entry.id
      RunningGlow { nodeId: node.entry.id }
      BranchFade { delegate: node; strength: view.nodeStrength(node.entry.id) }
      implicitWidth: Graph.GRAPH_NODE_W
      implicitHeight: Graph.GRAPH_NODE_H
      radius: 8
      color: Qt.alpha(view.theme.foreground, marked ? 0.14 : 0.06)
      border.width: marked ? 2 : 1
      border.color: marked ? view.theme.foreground : Qt.alpha(view.theme.foreground, 0.25)

      Rectangle {
        width: 5
        height: parent.height - 2 * node.radius
        anchors.left: parent.left
        anchors.leftMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        radius: 2
        color: node.tint
      }

      Column {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 20
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        spacing: 4

        Item {
          width: parent.width
          height: Math.max(nodeTitle.implicitHeight, nodeRunMark.shown ? nodeRunMark.height : 0)

          UI.ThemedText {
            id: nodeTitle
            objectName: "graphNodeTitle"
            theme: view.theme
            anchors.left: parent.left
            anchors.right: nodeRunMark.shown ? nodeRunMark.left : nodeEye.left
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            text: node.entry.title
            font.bold: true
            elide: Text.ElideRight
          }

          // Opens the card. Taller than the title line it sits on, which it
          // overlaps into the node's own padding rather than growing the row.
          UI.ViewCardButton {
            id: nodeEye
            theme: view.theme
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            onClicked: view.viewRequested(node.entry.id)
          }

          UI.RunMark {
            id: nodeRunMark
            theme: view.theme
            anchors.right: nodeEye.left
            anchors.rightMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            runState: view.alertOf(node.entry.id)
            stale: view.runStale
            active: view.visible
          }
        }

        Item {
          width: parent.width
          height: progress.implicitHeight

          UI.ThemedText {
            id: progress
            objectName: "graphNodeProgress"
            variant: "caption"
            theme: view.theme
            anchors.left: parent.left
            anchors.right: issues.visible ? issues.left : parent.right
            anchors.rightMargin: issues.visible ? 6 : 0
            text: node.entry.total > 0 ? node.entry.done + "/" + node.entry.total + " done" : "No stories"
            elide: Text.ElideRight
          }

          // Open issues blocking this milestone; closed ones add nothing.
          UI.ThemedText {
            id: issues
            objectName: "graphNodeIssues"
            variant: "caption"
            theme: view.theme
            anchors.right: parent.right
            visible: (node.entry.openIssues || 0) > 0
            text: "\uF024 " + Graph.openIssueLabel(node.entry.openIssues || 0)
            color: Board.statusColor("blocked", view.theme.dim)
          }
        }

        // The milestone's unlit run rollup; hides itself without one.
        UI.RunRollupBar {
          theme: view.theme
          rollup: view.runRollupOf(node.entry.id)
          words: true
          state: view.nodeState(node.entry.id)
          opacity: view.rollupStrength(node.entry.id)
        }
      }
    }
  }

  // A story node: the same frame, status stripe and open-issue flag as a
  // milestone, with one pip per subtask where the milestone shows done/total.
  Component {
    id: storyDelegate

    Rectangle {
      id: storyNode
      readonly property var entry: modelData ? modelData
        : ({ id: "", title: "", status: "", openIssues: 0, pips: [], morePips: 0 })
      readonly property bool current: entry.id !== "" && view.cursorId === entry.id
      readonly property color tint: view.nodeTint(entry)
      readonly property bool marked: current || view.isFocused(entry.id)
      objectName: "graphNode" + entry.id
      RunningGlow { nodeId: storyNode.entry.id }
      BranchFade { delegate: storyNode; strength: view.nodeStrength(storyNode.entry.id) }
      implicitWidth: Graph.STORY_NODE_W
      implicitHeight: Graph.STORY_NODE_H
      radius: 8
      color: Qt.alpha(view.theme.foreground, marked ? 0.14 : 0.06)
      border.width: marked ? 2 : 1
      border.color: marked ? view.theme.foreground : Qt.alpha(view.theme.foreground, 0.25)

      Rectangle {
        width: 5
        height: parent.height - 2 * storyNode.radius
        anchors.left: parent.left
        anchors.leftMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        radius: 2
        color: storyNode.tint
      }

      Column {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 20
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        spacing: 6

        Item {
          width: parent.width
          height: Math.max(storyTitle.implicitHeight, storyRunMark.shown ? storyRunMark.height : 0)

          UI.ThemedText {
            id: storyTitle
            objectName: "graphNodeTitle"
            theme: view.theme
            anchors.left: parent.left
            anchors.right: storyRunMark.shown ? storyRunMark.left : storyEye.left
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            text: storyNode.entry.title
            font.bold: true
            elide: Text.ElideRight
          }

          // Opens the card. Taller than the title line it sits on, which it
          // overlaps into the node's own padding rather than growing the row.
          UI.ViewCardButton {
            id: storyEye
            theme: view.theme
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            onClicked: view.viewRequested(storyNode.entry.id)
          }

          UI.RunMark {
            id: storyRunMark
            theme: view.theme
            anchors.right: storyEye.left
            anchors.rightMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            runState: view.alertOf(storyNode.entry.id)
            stale: view.runStale
            active: view.visible
          }
        }

        Item {
          width: parent.width
          height: Math.max(pips.implicitHeight, storyIssues.implicitHeight)

          UI.StatusPips {
            id: pips
            objectName: "graphNodePips"
            theme: view.theme
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            model: storyNode.entry.pips || []
            more: storyNode.entry.morePips || 0
            // The subtasks an unlit run is working on right now.
            ringedIds: view.runRinged
            pausedIds: view.runPaused
            // The section hides the whole view; a delegate inside the canvas is
            // not always told, so the verdict is handed down explicitly and the
            // pulse never runs for a graph nobody is looking at.
            active: view.visible
          }

          UI.ThemedText {
            id: storyIssues
            objectName: "graphNodeIssues"
            variant: "caption"
            theme: view.theme
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            visible: (storyNode.entry.openIssues || 0) > 0
            text: "\uF024 " + Graph.openIssueLabel(storyNode.entry.openIssues || 0)
            color: Board.statusColor("blocked", view.theme.dim)
          }
        }

        // The story's unlit run rollup; hides itself without one.
        UI.RunRollupBar {
          theme: view.theme
          rollup: view.runRollupOf(storyNode.entry.id)
          words: true
          state: view.nodeState(storyNode.entry.id)
          opacity: view.rollupStrength(storyNode.entry.id)
        }
      }
    }
  }
}
