import QtQml
import "../domain/graph.js" as Graph

// The milestone dependency graph and the keyboard selection that walks it.
// The model follows the board's card roots and issues, which App hands over. Centring the
// view on the selection needs an Item, so that stays in the UI.
QtObject {
  id: graphStore

  property var cardRoots: []   // set by App from BoardStore.cardRoots
  property var issueMap: ({})  // set by App from BoardStore.issueMap

  // Archived cards are out of play, so the Graph hides them (with everything under
  // them) unless this is on. Remembered for the session, like the view.
  property bool showArchived: false
  readonly property var visibleRoots: graphStore.showArchived ? graphStore.cardRoots : Graph.withoutArchived(graphStore.cardRoots)

  readonly property var graph: Graph.graphModel(graphStore.visibleRoots, graphStore.issueMap)

  // The second view: every milestone's stories at once, boxed per milestone.
  readonly property var storyGraph: Graph.storyGraphModel(graphStore.visibleRoots, graphStore.issueMap)

  // Which of the two the section is showing. Remembered for the session --
  // nothing resets it, a project switch included -- and never empty: one of the
  // two chips is always the active one.
  property string graphView: "milestone"

  readonly property var currentNodes: graphStore.graphView === "story" ? graphStore.storyGraph.nodes : graphStore.graph.nodes
  readonly property var currentEdges: graphStore.graphView === "story" ? graphStore.storyGraph.edges : graphStore.graph.edges
  // Where those edges run through the columns they cross, by edge id, so none
  // is drawn behind a node in between (graph.js's routedLayout).
  readonly property var currentRoutes: graphStore.graphView === "story" ? graphStore.storyGraph.routes : graphStore.graph.routes
  // Only the story view groups its nodes; the milestone view has no boxes, and
  // so no box-to-box dependency to draw between them either.
  readonly property var currentGroups: graphStore.graphView === "story" ? graphStore.storyGraph.groups : []
  readonly property var currentGroupEdges: graphStore.graphView === "story" ? graphStore.storyGraph.groupEdges : []
  readonly property var currentGroupRoutes: graphStore.graphView === "story" ? graphStore.storyGraph.groupRoutes : ({})

  property string graphCursor: ""

  // The nodes last shown, and for which view. A reload keeps the selection; if
  // its node is gone, the nearest one left takes it. A change of view or of
  // `showArchived` is not a reload and places its own selection (below).
  property var _shown: ({ view: "", nodes: [] })
  onCurrentNodesChanged: {
    var nodes = graphStore.currentNodes
    if (nodes.length === 0) return
    var before = graphStore._shown
    var view = graphStore.graphView + "|" + graphStore.showArchived
    graphStore._shown = { view: view, nodes: nodes }
    if (before.view === view) graphStore.graphCursor = Graph.nearestNode(before.nodes, nodes, graphStore.graphCursor)
  }

  // Where the user left each graph's pan and zoom, by "<project root>|<view>".
  // Remembered for the session, so closing and opening the panel, a reload or a
  // project round trip all find the camera where it was left.
  property var cameras: ({})

  // Where the user put the nodes and what Organize made, by the same key: the
  // arrangement outlives a reload and the panel closing, like the camera.
  property var layouts: ({})

  function saveLayout(key, layout) {
    var next = Object.assign({}, graphStore.layouts)
    next[key] = layout
    graphStore.layouts = next
  }

  function saveCamera(key, camera) {
    var next = Object.assign({}, graphStore.cameras)
    next[key] = camera
    graphStore.cameras = next
  }

  // Switches view. An unknown name is refused, so the two chips can never end
  // up with neither active. A selection the new view does not have moves to its
  // first node, because the arrow keys and Enter walk THAT model now.
  function setGraphView(name) {
    if (name !== "milestone" && name !== "story") return
    graphStore.graphView = name
    var nodes = graphStore.currentNodes
    var found = false
    nodes.forEach(function(node) { if (node.id === graphStore.graphCursor) found = true })
    if (!found) graphStore.graphCursor = nodes.length > 0 ? nodes[0].id : ""
  }

  // Shows or hides the archived cards. A selection the graph no longer has
  // moves to the first node, as when the view changes.
  function setShowArchived(show) {
    graphStore.showArchived = !!show
    var nodes = graphStore.currentNodes
    var found = false
    nodes.forEach(function(node) { if (node.id === graphStore.graphCursor) found = true })
    if (!found) graphStore.graphCursor = nodes.length > 0 ? nodes[0].id : ""
  }

  // Moves the selection and returns the newly selected id, or "" when there
  // was nothing to move to.
  function moveGraph(direction) {
    var next = Graph.graphMove(graphStore.currentNodes, graphStore.graphCursor, direction)
    if (next === "") return ""
    graphStore.graphCursor = next
    return next
  }

  // The card the selection is on, or "" -- opening it is the screen's job.
  function activateGraphNode() {
    return graphStore.graphCursor
  }
}
