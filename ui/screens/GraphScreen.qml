import QtQuick
import qs.Commons
import "../../core/domain/board.js" as Board
import "../../core/domain/runs.js" as Runs
import "../components" as UI
import "../theme" as T
import "../../core/domain/compat.js" as Compat

// The Graph section: the shared GraphView, fed from the graph store. The
// wrapper exists so the panel can keep reaching the view (it centres the
// canvas on the keyboard cursor) without reaching into the screen's markup.
Item {
  id: graphScreen

  property var app
  property var navigator
  property var theme: T.Theme {}

  // The height of the panel's Flickable: the graph takes whatever is left of it
  // below its own y, exactly as the view did when it sat in the panel directly.
  property real viewportHeight: 0

  // Panel's `centerOnGraphNode` action drives the canvas through this.
  readonly property var graphView: view

  visible: graphScreen.app.nav.viewMode === "graph" && !!graphScreen.app.projects.selectedProject
  height: Math.max(Style.space(240), graphScreen.viewportHeight - graphScreen.y - Style.space(12))

  // ---- unlit run marks (5.3): computed here from the run store and handed to the
  // view, which has no `app`. A merged or canceled node (or archived, should
  // unlit ever report it) gets none -- a visibility rule only, never a run state
  // -- and no node gets any while unlit is not installed. Maps by card id with no
  // prototype, so any card id is just a key.
  readonly property var runMarkData: graphScreen.buildRunMarks(graphScreen.app.graph.currentNodes,
                                                               graphScreen.app.runs.runs, graphScreen.app.runs.amStatus)

  function hidesRunMarks(status) {
    return Board.isClosedStatus(status)
  }

  // { marks: id -> Runs.cardRunState, rollups: id -> Runs.rollup, states: id ->
  // Runs.nodeRunState, ringed: [pip id], paused: [pip id] }. A story the board
  // has done is done, whatever an older stop said about it; a milestone keeps its
  // run's word, since joining its done stories is the run's work too.
  // A pip is ringed when its run is live and running AND its own subtask status is in the
  // running bucket: the subtask unlit is working on now, not every subtask of the run.
  function buildRunMarks(nodes, runs, amStatus) {
    var marks = Object.create(null)
    var rollups = Object.create(null)
    var ringed = []
    var states = Object.create(null)
    var paused = []
    var out = { marks: marks, rollups: rollups, ringed: ringed, states: states, paused: paused }
    if (amStatus === "missing" || !Compat.isArray(nodes)) return out
    for (var i = 0; i < nodes.length; i++) {
      var node = nodes[i]
      if (!node || typeof node.id !== "string" || graphScreen.hidesRunMarks(node.status)) continue
      marks[node.id] = Runs.cardRunState(runs, node.id)
      rollups[node.id] = Runs.rollup(runs, { id: node.id })
      var state = Runs.nodeRunState(runs, node.id)
      states[node.id] = node.status === "done" && node.milestoneId !== undefined && state !== "running" ? "" : state
      var pips = Compat.isArray(node.pips) ? node.pips : []
      for (var j = 0; j < pips.length; j++) {
        var pip = pips[j]
        if (!pip || typeof pip.id !== "string" || graphScreen.hidesRunMarks(pip.status)) continue
        if (Runs.cardRunState(runs, pip.id).state === "running" && Runs.rollup(runs, { id: pip.id }).running > 0)
          ringed.push(pip.id)
        else if (pip.status !== "done" && Runs.nodeRunState(runs, pip.id) === "paused") paused.push(pip.id)
      }
    }
    return out
  }

  UI.GraphView {
    id: view
    anchors.fill: parent
    loaded: graphScreen.app.board.loaded
    nodes: graphScreen.app.graph.currentNodes
    edges: graphScreen.app.graph.currentEdges
    routes: graphScreen.app.graph.currentRoutes
    groups: graphScreen.app.graph.currentGroups
    groupEdges: graphScreen.app.graph.currentGroupEdges
    groupRoutes: graphScreen.app.graph.currentGroupRoutes
    mode: graphScreen.app.graph.graphView
    cursorId: graphScreen.app.graph.graphCursor
    cameras: graphScreen.app.graph.cameras
    cameraKey: (graphScreen.app.projects.selectedProject ? graphScreen.app.projects.selectedProject.root_path : "")
               + "|" + graphScreen.app.graph.graphView
    layouts: graphScreen.app.graph.layouts
    onLayoutSaved: function(key, layout) { graphScreen.app.graph.saveLayout(key, layout) }
    onCameraSaved: function(key, camera) { graphScreen.app.graph.saveCamera(key, camera) }
    theme: graphScreen.theme
    runMarks: graphScreen.runMarkData.marks
    runRollups: graphScreen.runMarkData.rollups
    runRinged: graphScreen.runMarkData.ringed
    runStates: graphScreen.runMarkData.states
    runPaused: graphScreen.runMarkData.paused
    // The keyboard goes on from the first of them.
    onRunningSelected: function(ids) { graphScreen.app.graph.graphCursor = ids[0] }
    runStale: graphScreen.app.runs.stale
    // A click selects the node (the view focuses its branch); its eye opens it.
    onNodeClicked: function(id) { graphScreen.app.graph.graphCursor = id }
    onViewRequested: function(id) { graphScreen.app.graph.graphCursor = id; graphScreen.navigator.openCard(id) }
  }
}
