import QtQuick
import QtTest
import "../../ui/components"
import "../../core/domain/graph.js" as Graph
import "../helpers/edgeGeometry.js" as Geo
TestCase {
  id: tc
  name: "GraphView"
  when: windowShown
  visible: true
  width: 600; height: 400

  Component { id: viewC; GraphView { width: 560; height: 360 } }
  property var nodes: [
    { id: "m1", title: "First", status: "done", done: 1, total: 2, x: 0, y: 0, w: 230, h: 78 },
    { id: "m2", title: "Second", status: "todo", done: 0, total: 0, x: 320, y: 0, w: 230, h: 78 }
  ]
  property var edges: [{ id: "m1>m2", from: "m1", to: "m2" }]

  function find(item, name) {
    if (item.objectName === name) return item
    var kids = item.children || []
    for (var i = 0; i < kids.length; i++) { var r = find(kids[i], name); if (r) return r }
    var data = item.data || []
    for (var j = 0; j < data.length; j++) { var d = find(data[j], name); if (d) return d }
    return null
  }

  function test_milestone_nodes_are_instantiated_with_title_and_progress() {
    var v = createTemporaryObject(viewC, tc)
    v.nodes = nodes
    v.edges = edges
    wait(100)
    var first = find(v, "graphNodem1")
    verify(first, "node m1 exists")
    verify(first.width > 0 && first.height > 0)
    compare(find(first, "graphNodeTitle").text, "First")
    compare(find(first, "graphNodeProgress").text, "1/2 done")
    compare(find(find(v, "graphNodem2"), "graphNodeProgress").text, "No stories")
  }

  function test_the_current_node_is_marked() {
    var v = createTemporaryObject(viewC, tc)
    v.nodes = nodes
    v.edges = edges
    v.cursorId = "m2"
    wait(100)
    compare(find(v, "graphNodem2").current, true)
    compare(find(v, "graphNodem1").current, false)
  }

  function test_an_empty_graph_says_so() {
    var v = createTemporaryObject(viewC, tc)
    compare(find(v, "graphEmpty").visible, true)
    v.nodes = nodes
    compare(find(v, "graphEmpty").visible, false)
  }

  function test_a_milestone_blocked_by_open_issues_shows_a_marker() {
    var v = createTemporaryObject(viewC, tc)
    var withIssues = nodes.map(function(n) { return Object.assign({}, n) })
    withIssues[0].openIssues = 2
    withIssues[1].openIssues = 0
    v.nodes = withIssues
    v.edges = edges
    wait(100)
    var marker = find(find(v, "graphNodem1"), "graphNodeIssues")
    verify(marker, "the open-issue marker")
    compare(marker.visible, true)
    compare(marker.text, "\uF024 2 open issues")
    compare(find(find(v, "graphNodem1"), "graphNodeProgress").text, "1/2 done")
    compare(find(find(v, "graphNodem2"), "graphNodeIssues").visible, false)
    v.nodes = nodes.map(function(n) { return Object.assign({}, n, { openIssues: n.id === "m1" ? 1 : 0 }) })
    wait(50)
    compare(find(find(v, "graphNodem1"), "graphNodeIssues").text, "\uF024 1 open issue")
  }

  // ---- Story view: a node per story, pips instead of the progress text, and a
  // labelled box per milestone behind them.

  property var storyNodes: [
    { id: "s1", title: "First story", status: "in_progress", milestoneId: "m1", openIssues: 0,
      pips: [{ id: "t1", status: "done" }, { id: "t2", status: "in_progress" }], morePips: 2,
      x: 20, y: 40, w: 230, h: 78 },
    { id: "s2", title: "Second story", status: "blocked", milestoneId: "m2", openIssues: 1,
      pips: [], morePips: 0, x: 420, y: 40, w: 230, h: 78 }
  ]
  // Only id and title: where a box IS follows its own stories, live.
  property var storyGroups: [
    { id: "m1", title: "Milestone one" },
    { id: "m2", title: "Milestone two" }
  ]
  // What the two boxes above come out as: s1/s2 padded, with the label strip.
  property var boxOne: ({ x: 20 - 16, y: 40 - 30, w: 230 + 32, h: 78 + 46 })
  property var boxTwo: ({ x: 420 - 16, y: 40 - 30, w: 230 + 32, h: 78 + 46 })

  property var storyGroupEdges: [{ id: "m1>m2", from: "m1", to: "m2" }]

  function story() {
    var v = createTemporaryObject(viewC, tc)
    v.mode = "story"
    v.nodes = storyNodes
    v.edges = [{ id: "s1>s2", from: "s1", to: "s2" }]
    v.groups = storyGroups
    v.groupEdges = storyGroupEdges
    wait(100)
    return v
  }

  function box(v, id) { return find(v, "graphGroup" + id) }

  function test_a_box_edge_is_drawn_between_the_two_box_borders() {
    var v = story()
    var layer = find(v, "graphGroupEdges")
    verify(layer, "the box edge layer")
    compare(layer.segments.length, 1, "one edge per box dependency")
    var one = box(v, "m1")
    var two = box(v, "m2")
    var segment = layer.segments[0]
    compare(segment.id, "m1>m2")
    compare(segment.fromX, one.x + one.width, "it leaves m1's right border")
    compare(segment.fromY, one.y + one.height / 2)
    compare(segment.toX, two.x, "and arrives at m2's left border")
    compare(segment.toY, two.y + two.height / 2)
  }

  function test_the_box_edges_are_told_apart_from_the_story_edges() {
    var v = story()
    var boxes = find(v, "graphGroupEdges")
    var stories = find(v, "graphEdges")
    verify(boxes.strokeWidth > stories.strokeWidth, "a thicker line")
    verify(boxes.strokeColor.a < 1, "at a lower opacity")
    verify(find(v, "graphGroupLayer").z < 0, "behind the story nodes")
  }

  function test_the_milestone_view_draws_no_box_edges() {
    var v = createTemporaryObject(viewC, tc)
    v.nodes = nodes
    v.edges = edges
    v.groups = storyGroups
    v.groupEdges = storyGroupEdges
    wait(100)
    compare(find(v, "graphGroupLayer").visible, false, "the whole box layer, edges included, is hidden")
    verify(!find(v, "graphGroupLayer").visible)
  }

  // ---- The boxes contain their stories, wherever the stories are.

  // Where the canvas is actually drawing a node: the same working positions the
  // boxes follow. Moving one is what a drag does, frame by frame.
  function dragNode(v, id, x, y) {
    find(v, "graphCanvas")._moveNode(id, { x: x, y: y })
    wait(50)
  }

  function contains(b, node, at) {
    var x = at ? at.x : node.x
    var y = at ? at.y : node.y
    return b.x <= x && x + node.w <= b.x + b.width && b.y <= y && y + node.h <= b.y + b.height
  }

  function test_a_box_follows_the_story_that_is_dragged_out_of_it() {
    var v = story()
    dragNode(v, "s1", 900, 420)
    var one = box(v, "m1")
    verify(contains(one, storyNodes[0], { x: 900, y: 420 }), "s1 is still inside its own box")
    compare(one.x, 900 - 16, "m1 holds only s1, so its box went with it")
    compare(one.width, boxOne.w)
    compare(box(v, "m2").x, boxTwo.x, "another milestone's box does not adopt it")
    compare(box(v, "m2").width, boxTwo.w)
  }

  function test_the_box_edges_follow_the_boxes() {
    var v = story()
    dragNode(v, "s1", -400, 40)
    var one = box(v, "m1")
    var segment = find(v, "graphGroupEdges").segments[0]
    compare(segment.fromX, one.x + one.width, "still anchored on the live border")
  }

  // ---- Moving a whole box.

  function test_moving_a_box_moves_every_story_it_contains() {
    var v = story()
    var one = box(v, "m1")
    var x = one.x
    var y = one.y
    v.moveGroup("m1", 60, -25)
    wait(50)
    compare(v.livePositions.s1.x, storyNodes[0].x + 60)
    compare(v.livePositions.s1.y, storyNodes[0].y - 25)
    compare(v.livePositions.s2.x, storyNodes[1].x, "a story of another milestone stays put")
    compare(box(v, "m1").x, x + 60)
    compare(box(v, "m1").y, y - 25)
    compare(box(v, "m2").x, boxTwo.x)
  }

  function test_a_box_has_a_drag_handle_on_its_label_strip() {
    var v = story()
    var handle = find(v, "graphGroupHandlem1")
    verify(handle, "the header strip drags the box")
    verify(handle.height > 0 && handle.height <= 40, "and only the header strip")
  }

  // A drag is many small moves, and every one of them has to land: the box
  // delegate, and so the handler driving the gesture, must survive them all.
  function test_dragging_the_label_strip_moves_the_box_by_the_whole_pointer_delta() {
    var v = story()
    var handle = find(v, "graphGroupHandlem1")
    var zoom = find(v, "graphCanvas").zoom
    var at = handle.mapToItem(v, 20, handle.height / 2)
    var before = v.livePositions.s1
    mousePress(v, at.x, at.y)
    for (var i = 1; i <= 8; i++) mouseMove(v, at.x + i * 12, at.y + i * 5)
    mouseRelease(v, at.x + 96, at.y + 40)
    wait(50)
    verify(find(v, "graphGroupHandlem1") === handle, "the same handle drove the whole gesture")
    fuzzyCompare(v.livePositions.s1.x, before.x + 96 / zoom, 0.6)
    fuzzyCompare(v.livePositions.s1.y, before.y + 40 / zoom, 0.6)
    compare(v.livePositions.s2.x, storyNodes[1].x, "another milestone's story stays put")
  }

  function test_a_box_keeps_its_delegate_while_it_moves() {
    var v = story()
    var handle = find(v, "graphGroupHandlem1")
    var one = box(v, "m1")
    v.moveGroup("m1", 30, 15)
    wait(50)
    verify(box(v, "m1") === one, "the box item is updated, not rebuilt")
    verify(find(v, "graphGroupHandlem1") === handle)
    dragNode(v, "s1", 400, 300)
    verify(box(v, "m1") === one, "and a node drag does not rebuild it either")
  }

  function test_a_box_drag_lays_the_graph_out_once_not_once_per_pointer_move() {
    var v = story()
    var canvas = find(v, "graphCanvas")
    var handle = find(v, "graphGroupHandlem1")
    var at = handle.mapToItem(v, 20, handle.height / 2)
    var relayouts = 0
    canvas.nodesChanged.connect(function() { relayouts++ })
    mousePress(v, at.x, at.y)
    for (var i = 1; i <= 8; i++) mouseMove(v, at.x + i * 12, at.y)
    wait(50)
    compare(relayouts, 0, "a pointer move goes through the working positions only")
    mouseRelease(v, at.x + 96, at.y)
    wait(50)
    compare(relayouts, 1, "and the arrangement is committed once, at the end")
  }

  function test_organize_reframes_the_view_in_both_modes() {
    var v = story()
    var canvas = find(v, "graphCanvas")
    canvas.panX = 5000; canvas.panY = 5000; canvas.zoom = 3
    find(v, "organizeButton").clicked()
    wait(150)
    verify(canvas.panX !== 5000 && canvas.zoom !== 3, "the story view frames what it organized")
    var m = createTemporaryObject(viewC, tc)
    m.nodes = nodes.map(function(n) { return Object.assign({}, n, { x: 0, y: 0 }) })
    m.edges = edges
    wait(100)
    var milestoneCanvas = find(m, "graphCanvas")
    milestoneCanvas.panX = 5000; milestoneCanvas.panY = 5000; milestoneCanvas.zoom = 3
    find(m, "organizeButton").clicked()
    wait(150)
    verify(milestoneCanvas.panX !== 5000 && milestoneCanvas.zoom !== 3, "and so does the milestone view")
  }

  // ---- The camera stays where the user left it.

  // A milestone view whose camera the user has already moved.
  function moved() {
    var m = createTemporaryObject(viewC, tc)
    m.cameraKey = "/p|milestone"
    m.nodes = nodes
    m.edges = edges
    wait(100)
    var canvas = find(m, "graphCanvas")
    canvas.panX = 123; canvas.panY = -45; canvas.zoom = 2.5
    return m
  }

  function assertKept(m) {
    var canvas = find(m, "graphCanvas")
    compare(canvas.panX, 123)
    compare(canvas.panY, -45)
    compare(canvas.zoom, 2.5)
  }

  function test_a_reload_with_the_same_cards_keeps_the_camera() {
    var m = moved()
    m.nodes = nodes.map(function(n) { return Object.assign({}, n) })
    m.edges = edges.slice()
    wait(150)
    assertKept(m)
  }

  function test_a_reload_that_briefly_empties_the_board_keeps_the_camera() {
    var m = moved()
    m.nodes = []
    m.edges = []
    wait(20)
    m.nodes = nodes.map(function(n) { return Object.assign({}, n) })
    m.edges = edges.slice()
    wait(150)
    assertKept(m)
  }

  function test_different_cards_do_not_reframe_a_moved_camera() {
    var m = moved()
    m.nodes = [nodes[0]]
    m.edges = []
    wait(150)
    assertKept(m)
  }

  function test_a_resize_or_a_hide_and_show_keeps_the_camera() {
    var m = moved()
    m.width = 420
    wait(100)
    m.visible = false
    wait(50)
    m.visible = true
    wait(100)
    assertKept(m)
  }

  function test_the_camera_comes_back_in_a_new_view() {
    var m = moved()
    var saved = {}
    m.cameraSaved.connect(function(key, camera) { saved[key] = camera })
    find(m, "graphCanvas").panX = 124
    find(m, "graphCanvas").panX = 123
    verify(saved["/p|milestone"], "the move was handed to the owner")
    // The panel closes and opens: a new view, the owner's saved cameras.
    var again = createTemporaryObject(viewC, tc)
    again.cameras = saved
    again.cameraKey = "/p|milestone"
    again.nodes = nodes
    again.edges = edges
    wait(150)
    assertKept(again)
  }

  function test_each_graph_keeps_its_own_camera() {
    var m = moved()
    m.cameraKey = "/p|story"
    wait(100)
    var canvas = find(m, "graphCanvas")
    verify(canvas.panX !== 123 || canvas.zoom !== 2.5, "a graph never moved is framed, not given another one's camera")
    m.cameraKey = "/p|milestone"
    wait(100)
    assertKept(m)
  }

  function test_an_unmoved_camera_frames_the_first_cards_and_then_stays() {
    var m = createTemporaryObject(viewC, tc)
    m.cameraKey = "/p|milestone"
    m.nodes = nodes
    m.edges = edges
    wait(100)
    var canvas = find(m, "graphCanvas")
    function pose() { return canvas.panX + "," + canvas.panY + "," + canvas.zoom }
    var before = pose()
    verify(before !== "0,0,1", "the first cards are framed")
    m.nodes = [nodes[0]]
    m.edges = []
    wait(150)
    compare(pose(), before, "a reload with other cards moves nothing")
    m.width = m.width - 60
    wait(150)
    verify(pose() !== before, "a resize frames again")
  }

  // ---- The arrangement stays where the user put it.

  function reload(v, list) {
    v.nodes = list.map(function(n) { return Object.assign({}, n) })
    wait(80)
  }

  function test_a_moved_box_survives_a_live_refresh() {
    var v = story()
    v.moveGroup("m1", 60, 0)
    wait(50)
    compare(v.livePositions.s1.x, storyNodes[0].x + 60)
    reload(v, storyNodes)
    compare(v.livePositions.s1.x, storyNodes[0].x + 60)
  }

  function test_a_dropped_story_survives_a_live_refresh() {
    var v = story()
    find(v, "graphCanvas").nodeMoved("s1", 900, 420)
    wait(50)
    reload(v, storyNodes)
    compare(v.livePositions.s1.x, 900)
    compare(v.livePositions.s1.y, 420)
  }

  function test_a_dropped_milestone_survives_a_live_refresh_and_an_emptied_board() {
    var m = createTemporaryObject(viewC, tc)
    m.nodes = nodes
    m.edges = edges
    wait(100)
    find(m, "graphCanvas").nodeMoved("m1", 500, 300)
    wait(50)
    reload(m, nodes)
    compare(m.livePositions.m1.x, 500)
    compare(m.livePositions.m1.y, 300)
    m.nodes = []
    wait(20)
    reload(m, nodes)
    compare(m.livePositions.m1.x, 500)
    compare(m.livePositions.m1.y, 300)
  }

  function test_what_organize_made_survives_a_live_refresh() {
    var g = clutteredGraph()
    var v = createTemporaryObject(viewC, tc)
    v.nodes = g.nodes
    v.edges = g.edges
    v.routes = g.routes
    wait(100)
    find(v, "organizeButton").clicked()
    wait(150)
    var organized = JSON.stringify(v.livePositions)
    verify(v.organizedRoutes !== null, "organize made routes")
    reload(v, g.nodes)
    compare(JSON.stringify(v.livePositions), organized)
    verify(v.organizedRoutes !== null, "and its routes stay with it")
  }

  function test_the_arrangement_comes_back_in_a_new_view() {
    var v = createTemporaryObject(viewC, tc)
    var saved = {}
    v.layoutSaved.connect(function(key, layout) { saved[key] = layout })
    v.cameraKey = "/p|milestone"
    v.nodes = nodes
    v.edges = edges
    wait(100)
    find(v, "graphCanvas").nodeMoved("m1", 500, 300)
    wait(50)
    verify(saved["/p|milestone"], "the arrangement was handed to the owner")
    // The panel closes and opens: a new view, the owner's saved layouts.
    var again = createTemporaryObject(viewC, tc)
    again.layouts = saved
    again.cameraKey = "/p|milestone"
    again.nodes = nodes
    again.edges = edges
    wait(150)
    compare(again.livePositions.m1.x, 500)
    compare(again.livePositions.m1.y, 300)
  }

  function test_each_graph_keeps_its_own_arrangement() {
    var v = createTemporaryObject(viewC, tc)
    v.cameraKey = "/p|milestone"
    v.nodes = nodes
    v.edges = edges
    wait(100)
    find(v, "graphCanvas").nodeMoved("m1", 500, 300)
    wait(50)
    v.cameraKey = "/p|other"
    wait(50)
    compare(Object.keys(v.arranged).length, 0)
    v.cameraKey = "/p|milestone"
    wait(50)
    compare(v.arranged.m1.x, 500)
  }

  // ---- Organize.

  function test_organize_lays_the_stories_out_inside_their_own_boxes() {
    var v = story()
    dragNode(v, "s1", 900, 420)
    find(v, "organizeButton").clicked()
    wait(100)
    verify(contains(box(v, "m1"), storyNodes[0], v.livePositions.s1), "s1 is back inside its box")
    verify(contains(box(v, "m2"), storyNodes[1], v.livePositions.s2))
    var one = box(v, "m1")
    var two = box(v, "m2")
    verify(one.x + one.width <= two.x || two.x + two.width <= one.x
           || one.y + one.height <= two.y || two.y + two.height <= one.y, "the boxes do not overlap")
  }

  function test_organize_still_lays_out_the_milestone_view() {
    var v = createTemporaryObject(viewC, tc)
    v.nodes = nodes.map(function(n) { return Object.assign({}, n, { x: 0, y: 0 }) })
    v.edges = edges
    wait(100)
    find(v, "organizeButton").clicked()
    wait(100)
    verify(v.livePositions.m2.x > v.livePositions.m1.x, "the blocked milestone moved to the right")
  }

  function test_a_story_node_shows_its_title_and_a_pip_per_subtask() {
    var v = story()
    var first = find(v, "graphNodes1")
    verify(first, "a node per story")
    compare(find(first, "graphNodeTitle").text, "First story")
    var pips = find(first, "graphNodePips")
    verify(pips, "the pips")
    compare(pips.model.length, 2)
    compare(pips.more, 2)
    compare(pips.visible, true)
    verify(!find(first, "graphNodeProgress"), "the done/total text gives way to the pips")
    compare(find(find(v, "graphNodes2"), "graphNodePips").visible, false, "a story with no subtasks shows no pips")
  }

  function test_a_story_blocked_by_open_issues_is_flagged_like_a_milestone() {
    var v = story()
    var marker = find(find(v, "graphNodes2"), "graphNodeIssues")
    compare(marker.visible, true)
    compare(marker.text, "\uF024 1 open issue")
    compare(find(find(v, "graphNodes1"), "graphNodeIssues").visible, false)
  }

  function test_every_group_draws_a_labelled_box_around_its_stories() {
    var v = story()
    var box = find(v, "graphGroupm1")
    verify(box, "a box per milestone")
    compare(box.x, boxOne.x)
    compare(box.y, boxOne.y)
    compare(box.width, boxOne.w)
    compare(box.height, boxOne.h)
    compare(find(v, "graphGroupLabelm1").text, "Milestone one")
    compare(find(v, "graphGroupLabelm2").text, "Milestone two")
    verify(find(v, "graphGroupLayer").z < 0, "the boxes sit behind the nodes")
  }

  function test_the_milestone_view_draws_no_boxes() {
    var v = createTemporaryObject(viewC, tc)
    v.nodes = nodes
    v.edges = edges
    v.groups = storyGroups
    wait(100)
    compare(find(v, "graphGroupLayer").visible, false)
    verify(find(v, "graphNodem1"), "and keeps the milestone nodes")
  }

  function test_the_boxes_follow_the_canvas_camera() {
    var v = story()
    var layer = find(v, "graphGroupLayer")
    var canvas = find(v, "graphCanvas")
    canvas.panX = 37
    canvas.panY = -12
    canvas.zoom = 2
    wait(50)
    compare(layer.x, 37)
    compare(layer.y, -12)
    compare(layer.scale, 2)
  }

  function test_hiding_the_graph_stops_the_pips_pulsing() {
    var v = story()
    var pips = find(find(v, "graphNodes1"), "graphNodePips")
    compare(pips.pulsing, true, "a subtask is in progress")
    v.visible = false
    wait(60)
    compare(pips.pulsing, false, "a graph nobody is looking at animates nothing")
    v.visible = true
    wait(60)
    compare(pips.pulsing, true)
  }

  function test_the_fit_frames_the_boxes_and_not_only_the_nodes() {
    // A wide, short viewport: the node alone would be framed at a zoom that
    // pushes the box's label strip off the top edge.
    var v = createTemporaryObject(viewC, tc, { width: 600, height: 200 })
    v.mode = "story"
    // One milestone, one story: the box is the node plus its padding and the
    // strip that carries the label, and all of it has to be on screen.
    v.nodes = [{ id: "s1", title: "Only", status: "todo", milestoneId: "m1", openIssues: 0,
                 pips: [], morePips: 0, x: 16, y: 30, w: 230, h: 78 }]
    v.groups = [{ id: "m1", title: "Milestone one", x: 0, y: 0, w: 262, h: 124 }]
    wait(200)
    var box = find(v, "graphGroupm1")
    var topLeft = box.mapToItem(v, 0, 0)
    var bottomRight = box.mapToItem(v, box.width, box.height)
    verify(topLeft.x >= 0 && topLeft.y >= 0,
           "the box's label strip and padding are framed (" + topLeft.x + "," + topLeft.y + ")")
    verify(bottomRight.x <= v.width && bottomRight.y <= v.height,
           "and so is its far corner (" + bottomRight.x + "," + bottomRight.y + ")")
  }

  function test_an_empty_story_graph_says_so() {
    var v = createTemporaryObject(viewC, tc)
    v.mode = "story"
    wait(50)
    compare(find(v, "graphEmpty").visible, true)
    compare(find(v, "graphEmpty").text, "No stories in this project.")
  }

  // ---- 5.3: unlit run marks, handed in by GraphScreen.

  function runMark(state, dimmed) { return { state: state, runId: "r1", dimmed: dimmed === true, phase: "", attempt: 0 } }

  function test_a_running_milestone_is_coloured_and_says_so_in_words() {
    var v = createTemporaryObject(viewC, tc)
    v.nodes = nodes
    v.edges = edges
    v.runMarks = { m1: runMark("running") }
    v.runStates = { m1: "running" }
    v.runRollups = { m1: { running: 1, parked: 0, escalated: 0, done: 1, pending: 2, total: 4 } }
    wait(100)
    var first = find(v, "graphNodem1")
    verify(Qt.colorEqual(first.tint, v.theme.running), "the running colour, not the card's")
    compare(find(first, "runMark").visible, false, "no icon says it again")
    var bar = find(first, "runRollupBar")
    compare(bar.visible, true)
    compare(find(bar, "runRollupState").text, "running")
    compare(find(bar, "runRollupRunning").visible, false)
    compare(find(bar, "runRollupDone").text, "1 done")
    compare(find(bar, "runRollupPending").text, "2 pending")
    compare(find(first, "graphNodeTitle").text, "First", "the title stays")
    compare(find(first, "graphNodeProgress").text, "1/2 done", "and so does the unlit progress")
    var second = find(v, "graphNodem2")
    compare(find(second, "runMark").visible, false, "a node with no entry draws no mark")
    compare(find(second, "runRollupBar").visible, false)
  }

  function test_without_run_props_no_node_draws_a_run_mark() {
    var v = createTemporaryObject(viewC, tc)
    v.nodes = nodes
    v.edges = edges
    wait(100)
    compare(find(find(v, "graphNodem1"), "runMark").visible, false)
    compare(find(find(v, "graphNodem1"), "runRollupBar").visible, false)
    var s = story()
    compare(find(find(s, "graphNodes1"), "runMark").visible, false)
    compare(find(find(s, "graphNodes1"), "statusPipt2").ringed, false)
  }

  function test_run_marks_draw_on_story_nodes_and_ring_the_running_pip() {
    var v = story()
    v.runMarks = { s1: runMark("escalated", true) }
    v.runStates = { s1: "escalated" }
    v.runRollups = { s1: { running: 0, parked: 0, escalated: 1, done: 0, pending: 0, total: 1 } }
    v.runRinged = ["t2"]
    wait(50)
    var first = find(v, "graphNodes1")
    var mark = find(first, "runMark")
    compare(mark.visible, true)
    compare(find(first, "runBadge").text, "‼")
    verify(Qt.colorEqual(first.tint, v.theme.urgent))
    compare(mark.opacity, 1, "it needs the user now, though its run has ended")
    compare(find(find(first, "runRollupBar"), "runRollupState").text, "needs you")
    compare(find(first, "runRollupBar").opacity, 1)
    var pips = find(first, "graphNodePips")
    compare(find(pips, "statusPipt2").ringed, true)
    compare(find(pips, "statusPipt1").ringed, false)
    compare(find(find(v, "graphNodes2"), "runMark").visible, false)
  }

  function test_stale_run_data_dims_the_node_marks() {
    var v = createTemporaryObject(viewC, tc)
    v.nodes = nodes
    v.edges = edges
    v.runStates = { m1: "escalated" }
    wait(100)
    var mark = find(find(v, "graphNodem1"), "runMark"), bar = find(find(v, "graphNodem1"), "runRollupBar")
    compare(mark.opacity, 1)
    compare(bar.opacity, 1)
    v.runStale = true
    wait(30)
    compare(mark.opacity, 0.5)
    compare(bar.opacity, 0.5)
  }

  function test_run_props_of_the_wrong_shape_draw_nothing() {
    var v = story()
    var withOdd = storyNodes.map(function(n) { return Object.assign({}, n) })
    withOdd[1].id = "constructor"
    v.nodes = withOdd
    wait(50)
    var bad = [null, "s1", ["s1"], 5]
    for (var i = 0; i < bad.length; i++) {
      v.runMarks = bad[i]
      v.runRollups = bad[i]
      v.runRinged = bad[i]
      v.runStates = bad[i]
      v.runPaused = bad[i]
      wait(20)
      compare(find(find(v, "graphNodes1"), "runMark").visible, false, "bad " + i)
      compare(find(find(v, "graphNodes1"), "statusPipt2").ringed, false, "bad " + i)
    }
    v.runMarks = ({})
    v.runRollups = ({})
    wait(20)
    compare(find(find(v, "graphNodeconstructor"), "runMark").visible, false, "an inherited name is not an entry")
    compare(find(find(v, "graphNodeconstructor"), "runRollupBar").visible, false)
  }

  // ---- Edge lanes: what is DRAWN never runs behind a node.

  function card(id, blockedBy) {
    return { id: id, title: id, status: "todo", blocked_by: blockedBy || [], children: [] }
  }

  // Long links across busy columns (see tst_graph.qml's clutteredRoots).
  function clutteredGraph() {
    return Graph.graphModel([
      card("m1"), card("m2", ["m1"]), card("m3", ["m2"]), card("m4", ["m3", "m1"]),
      card("m5", ["m1"]), card("m6", ["m5", "m2"]), card("m7", ["m6", "m4", "m1"]),
      card("m8", ["m2"]), card("m9", ["m8", "m5"]), card("m10", ["m9", "m3"])])
  }

  // The drawn curves of the edge layer, each with the two ends it joins, and
  // where every node is drawn right now.
  function drawnCollisions(v) {
    var links = {}
    v.edgeLayerModel.edges.forEach(function(link) { links[link.id] = link })
    var pieces = find(v, "graphEdges").segments.map(function(segment) {
      var link = links[segment.id]
      return { edgeId: segment.id.split("\u0000")[0], from: link.from, to: link.to, segment: segment }
    })
    var nodes = v.nodes.map(function(n) {
      var at = v.livePositions[n.id] || n
      return { id: n.id, x: at.x, y: at.y, w: n.w, h: n.h }
    })
    return Geo.collisions(pieces, nodes)
  }

  function test_no_drawn_edge_runs_behind_a_milestone() {
    var g = clutteredGraph()
    var v = createTemporaryObject(viewC, tc)
    v.nodes = g.nodes
    v.edges = g.edges
    v.routes = g.routes
    wait(100)
    var layer = find(v, "graphEdges")
    verify(layer, "the routed edge layer")
    verify(layer.segments.length > g.edges.length, "long edges are drawn through their lanes")
    compare(drawnCollisions(v).join("; "), "")
    compare(find(find(v, "graphCanvas"), "canvasEdges").segments.length, 0,
            "the canvas draws no second, unrouted copy of an edge")
    verify(find(v, "graphEdgeLayer").z < 0, "the edges sit behind the nodes")
  }

  function test_organize_routes_the_milestone_edges_again() {
    var g = clutteredGraph()
    var v = createTemporaryObject(viewC, tc)
    // Every node handed over on one spot, and no routes: organizing has to
    // lay the graph out AND route it.
    v.nodes = g.nodes.map(function(n) { return Object.assign({}, n, { x: 0, y: 0 }) })
    v.edges = g.edges
    wait(100)
    find(v, "organizeButton").clicked()
    wait(150)
    verify(v.livePositions.m4.x > v.livePositions.m1.x, "laid out left to right")
    compare(drawnCollisions(v).join("; "), "")
  }

  function test_a_dragged_milestone_takes_its_edges_with_it() {
    var g = clutteredGraph()
    var v = createTemporaryObject(viewC, tc)
    v.nodes = g.nodes
    v.edges = g.edges
    v.routes = g.routes
    wait(100)
    var before = find(v, "graphEdges").segments.length
    dragNode(v, "m4", v.livePositions.m4.x, v.livePositions.m4.y + 400)
    var segments = find(v, "graphEdges").segments
    verify(segments.length < before, "the routes into m4 no longer fit, so they are dropped")
    var direct = segments.filter(function(s) { return s.id === "m1>m4" })[0]
    verify(direct, "m1 -> m4 is drawn as one curve again")
    compare(direct.toY, v.livePositions.m4.y + 78 / 2, "ending on m4 where it is now")
  }

  // ---- A click focuses a branch; the eye asks for the card.

  // a -> b -> c, with b2 beside b and an unrelated z. The camera is set by hand
  // so every node is on screen and drawn at a known scale.
  function mapNode(id, x, y) {
    return { id: id, title: "Node " + id, status: "todo", done: 0, total: 0, openIssues: 0, x: x, y: y, w: 230, h: 78 }
  }
  property var mapNodes: [mapNode("a", 0, 0), mapNode("b", 300, 0), mapNode("b2", 300, 120),
                          mapNode("c", 600, 0), mapNode("z", 0, 240)]
  property var mapEdges: [{ id: "a>b", from: "a", to: "b" }, { id: "a>b2", from: "a", to: "b2" },
                          { id: "b>c", from: "b", to: "c" }]
  SignalSpy { id: clickedSpy; signalName: "nodeClicked" }
  SignalSpy { id: viewSpy; signalName: "viewRequested" }

  function focusView() {
    var v = createTemporaryObject(viewC, tc)
    v.cameraKey = "/p|milestone"
    v.nodes = mapNodes
    v.edges = mapEdges
    wait(100)
    var canvas = find(v, "graphCanvas")
    canvas.zoom = 0.6; canvas.panX = 10; canvas.panY = 10
    clickedSpy.target = v; clickedSpy.clear()
    viewSpy.target = v; viewSpy.clear()
    wait(50)
    return v
  }
  // The opacity a node is really drawn at: the canvas's node, ports included.
  function strength(v, id) {
    var node = find(v, "graphNode" + id)
    return node.parent.parent.opacity * node.opacity
  }
  function faded(v) {
    return v.nodes.filter(function(n) { return strength(v, n.id) < 0.5 }).map(function(n) { return n.id }).join(",")
  }
  function drawn(v, layer) {
    return find(v, layer).segments.map(function(s) { return s.id }).join(",")
  }
  function clickNodeBody(v, id) {
    mouseClick(find(v, "graphNode" + id), 60, 60)
    wait(30)
  }
  function clickEye(v, id) {
    var button = find(find(v, "graphNode" + id), "graphNodeViewButton")
    mouseClick(button, button.width / 2, button.height / 2)
    wait(30)
  }

  function test_clicking_a_node_fades_all_but_its_branch_and_opens_nothing() {
    var v = focusView()
    compare(faded(v), "")
    compare(drawn(v, "graphEdgesFaded"), "")
    clickNodeBody(v, "b")
    compare(v.focusedId, "b")
    compare(clickedSpy.count, 1)
    compare(viewSpy.count, 0, "the card is not asked for")
    compare(faded(v), "b2,z")
    compare(drawn(v, "graphEdges"), "a>b,b>c")
    compare(drawn(v, "graphEdgesFaded"), "a>b2")
    verify(find(v, "graphEdgesFaded").opacity < 0.5)
    clickNodeBody(v, "b2")
    compare(v.focusedId, "b2", "a faded node is still clickable, and the focus moves to it")
    compare(faded(v), "b,c,z")
  }

  function test_clicking_the_focused_node_again_clears_the_focus() {
    var v = focusView()
    clickNodeBody(v, "b")
    clickNodeBody(v, "b")
    compare(v.focusedId, "")
    compare(faded(v), "")
    compare(drawn(v, "graphEdgesFaded"), "")
  }

  function test_clicking_the_empty_canvas_clears_the_focus_but_a_pan_does_not() {
    var v = focusView()
    clickNodeBody(v, "b")
    var canvas = find(v, "graphCanvas")
    var pan = canvas.panX
    mousePress(v, 300, 280)
    for (var i = 1; i <= 6; i++) mouseMove(v, 300 + i * 8, 280)
    mouseRelease(v, 348, 280)
    wait(30)
    verify(canvas.panX !== pan, "it panned")
    compare(v.focusedId, "b")
    mouseClick(v, 300, 280)
    wait(30)
    compare(v.focusedId, "")
  }

  function test_the_canvas_controls_do_not_clear_the_focus() {
    var v = focusView()
    clickNodeBody(v, "b")
    var fit = find(v, "organizeButton")
    mouseClick(fit, fit.width / 2, fit.height / 2)
    wait(100)
    compare(v.focusedId, "b")
  }

  function test_the_eye_asks_for_the_card_and_leaves_the_focus_alone() {
    var v = focusView()
    clickEye(v, "c")
    compare(viewSpy.count, 1)
    compare(viewSpy.signalArguments[0][0], "c")
    compare(clickedSpy.count, 0)
    compare(v.focusedId, "")
    clickNodeBody(v, "b")
    clickEye(v, "b")
    clickEye(v, "z")
    compare(viewSpy.count, 3, "a faded node's eye works too")
    compare(v.focusedId, "b")
  }

  function test_a_drag_from_the_eye_moves_neither_the_node_nor_the_canvas() {
    var v = focusView()
    var canvas = find(v, "graphCanvas")
    var pan = canvas.panX
    var at = find(find(v, "graphNodeb"), "graphNodeViewButton").mapToItem(v, 6, 6)
    mousePress(v, at.x, at.y)
    for (var i = 1; i <= 8; i++) mouseMove(v, at.x + i * 8, at.y + i * 6)
    mouseRelease(v, at.x + 64, at.y + 48)
    wait(50)
    compare(v.livePositions.b.x, 300)
    compare(v.livePositions.b.y, 0)
    compare(canvas.panX, pan)
    compare(v.focusedId, "")
    compare(viewSpy.count, 0, "and it is not a click")
  }

  function test_dragging_a_node_does_not_change_the_focus() {
    var v = focusView()
    clickNodeBody(v, "b")
    var at = find(v, "graphNodez").mapToItem(v, 60, 60)
    mousePress(v, at.x, at.y)
    for (var i = 1; i <= 8; i++) mouseMove(v, at.x + i * 8, at.y)
    mouseRelease(v, at.x + 64, at.y)
    wait(50)
    verify(v.livePositions.z.x > 50, "it was dragged")
    compare(v.focusedId, "b")
    compare(faded(v), "b2,z")
  }

  function test_the_focus_survives_a_refresh_and_ends_with_its_node_the_mode_or_the_project() {
    var v = focusView()
    v.clickNode("b")
    reload(v, mapNodes)
    compare(v.focusedId, "b")
    compare(faded(v), "b2,z")
    reload(v, mapNodes.filter(function(n) { return n.id !== "b" }))
    compare(v.focusedId, "", "its node is gone")
    reload(v, mapNodes)
    compare(v.focusedId, "", "and coming back does not bring the focus back")
    v.clickNode("b")
    v.cameraKey = "/other|milestone"
    compare(v.focusedId, "", "another project")
    v.clickNode("b")
    v.mode = "story"
    compare(v.focusedId, "", "another view")
  }

  function test_the_eye_sits_beside_the_title_and_the_run_mark() {
    var v = focusView()
    v.nodes = mapNodes.map(function(n) { return Object.assign({}, n, { title: "A very long title that has to be cut short somewhere" }) })
    v.runStates = { b: "escalated" }
    wait(80)
    var node = find(v, "graphNodeb")
    var eye = find(node, "graphNodeView")
    var mark = find(node, "runMark")
    var title = find(node, "graphNodeTitle")
    compare(eye.visible, true)
    compare(mark.visible, true)
    verify(mark.x + mark.width <= eye.x, "the mark ends before the eye")
    verify(title.x + title.width <= mark.x, "the title ends before the mark")
    var bare = find(v, "graphNodea")
    verify(find(bare, "graphNodeTitle").x + find(bare, "graphNodeTitle").width <= find(bare, "graphNodeView").x)
    var top = eye.mapToItem(node, 0, 0)
    verify(top.y >= 0 && top.x + eye.width <= node.width, "inside the node")
    var progress = find(node, "graphNodeProgress")
    verify(top.y + eye.height <= progress.mapToItem(node, 0, 0).y + 2, "clear of the line below")
  }

  function test_the_fade_multiplies_with_the_run_mark_dimming() {
    var v = focusView()
    v.runMarks = { z: runMark("done", true) }
    v.clickNode("b")
    wait(50)
    compare(find(find(v, "graphNodez"), "runRollupBar").opacity, 0.5, "the bar keeps its own dimming")
    verify(strength(v, "z") < 0.5, "inside a faded node")
  }

  function test_a_story_focus_fades_the_boxes_and_box_edges_outside_the_branch() {
    var v = story()
    v.nodes = storyNodes.concat([{ id: "s3", title: "Third", status: "todo", milestoneId: "m3", openIssues: 0,
      pips: [], morePips: 0, x: 820, y: 40, w: 230, h: 78 }])
    v.groups = storyGroups.concat([{ id: "m3", title: "Milestone three" }])
    v.groupEdges = storyGroupEdges.concat([{ id: "m2>m3", from: "m2", to: "m3" }])
    wait(100)
    v.clickNode("s1")
    wait(50)
    compare(faded(v), "s3")
    compare(box(v, "m1").opacity, 1)
    compare(box(v, "m2").opacity, 1)
    verify(box(v, "m3").opacity < 0.5)
    compare(drawn(v, "graphGroupEdges"), "m1>m2")
    compare(drawn(v, "graphGroupEdgesFaded"), "m2>m3")
    verify(find(find(v, "graphNodes1"), "graphNodeView").visible, "story nodes have the eye too")
  }

  function test_a_routed_edge_outside_the_branch_fades_with_all_its_pieces() {
    var g = clutteredGraph()
    var v = createTemporaryObject(viewC, tc)
    v.nodes = g.nodes
    v.edges = g.edges
    v.routes = g.routes
    wait(100)
    var all = find(v, "graphEdges").segments.length
    v.clickNode("m5")
    wait(50)
    var strong = find(v, "graphEdges").segments
    var weak = find(v, "graphEdgesFaded").segments
    compare(strong.length + weak.length, all, "every piece is drawn once")
    var inside = {}
    strong.forEach(function(s) { inside[s.id.split("\u0000")[0]] = true })
    verify(inside["m1>m5"] && inside["m5>m6"] && inside["m5>m9"] && inside["m6>m7"] && inside["m9>m10"])
    compare(Object.keys(inside).length, 5)
  }

  // ---- What a run does is the node's colour.

  function test_every_run_state_has_a_colour_of_its_own() {
    var v = focusView()
    v.nodes = mapNodes.map(function(n) { return Object.assign({}, n, { status: "in_progress" }) })
    var plain = String(find(v, "graphNodea").tint)
    v.runStates = { a: "running", b: "paused", c: "escalated", b2: "dead" }
    v.runRollups = { b: { running: 1, parked: 0, escalated: 0, done: 2, pending: 3, total: 6 } }
    wait(30)
    verify(Qt.colorEqual(find(v, "graphNodea").tint, v.theme.running))
    verify(Qt.colorEqual(find(v, "graphNodeb").tint, v.theme.paused))
    verify(Qt.colorEqual(find(v, "graphNodec").tint, v.theme.urgent))
    verify(Qt.colorEqual(find(v, "graphNodeb2").tint, v.theme.urgent))
    compare(String(find(v, "graphNodez").tint), plain, "no run: the card's own status")
    compare(find(find(v, "graphNodeb"), "runMark").visible, false, "paused is no icon")
    var bar = find(find(v, "graphNodeb"), "runRollupBar")
    compare(find(bar, "runRollupState").text, "paused")
    compare(find(bar, "runRollupRunning").visible, false, "a paused run's card is not running")
    compare(find(find(v, "graphNodec"), "runMark").visible, true, "what needs the user keeps its mark")
    compare(find(find(find(v, "graphNodea"), "runRollupBar"), "runRollupState").visible, true, "also without counts")
  }

  function test_a_running_node_with_a_card_that_needs_the_user_keeps_the_mark() {
    var v = focusView()
    v.runStates = { a: "running" }
    v.runRollups = { a: { running: 2, parked: 0, escalated: 1, done: 0, pending: 0, total: 3 } }
    wait(30)
    verify(Qt.colorEqual(find(v, "graphNodea").tint, v.theme.running))
    compare(find(find(v, "graphNodea"), "runBadge").text, "‼")
    compare(find(find(v, "graphNodea"), "runRollupState").text, "2 running")
    compare(find(find(v, "graphNodea"), "runRollupEscalated").text, "1 needs you")
  }

  function test_the_pips_of_held_and_running_cards_take_the_same_colours() {
    var v = story()
    v.runRinged = ["t2"]
    v.runPaused = ["t1"]
    wait(30)
    var pips = find(find(v, "graphNodes1"), "graphNodePips")
    verify(Qt.colorEqual(find(pips, "statusPipt2").color, v.theme.running))
    verify(Qt.colorEqual(find(pips, "statusPipt1").color, v.theme.paused))
  }

  // ---- The button that selects the running nodes.

  SignalSpy { id: runningSpy; signalName: "runningSelected" }

  function test_the_button_counts_the_running_nodes_and_is_off_with_none() {
    var v = focusView()
    var button = find(v, "graphRunningButton")
    compare(button.text, "None running")
    compare(button.enabled, false)
    v.selectRunning()
    compare(v.focusedIds.length, 0, "the key does nothing either")
    v.runStates = { b: "running", z: "running", a: "paused" }
    compare(button.text, "2 running")
    compare(button.enabled, true)
    compare(button.tooltipText, "Select the running nodes (r)")
    verify(button.x < 20 && button.y + button.height > v.height - 20, "bottom left")
  }

  function test_the_button_selects_every_running_node_and_keeps_their_branches() {
    var v = focusView()
    runningSpy.target = v; runningSpy.clear()
    v.runStates = { b: "running", z: "running" }
    var button = find(v, "graphRunningButton")
    mouseClick(button, button.width / 2, button.height / 2)
    wait(30)
    compare(v.focusedIds.join(","), "b,z")
    compare(faded(v), "b2", "what is in either branch stays")
    compare(drawn(v, "graphEdges"), "a>b,b>c")
    compare(find(v, "graphNodeb").border.width, 2)
    compare(find(v, "graphNodez").border.width, 2)
    compare(find(v, "graphNodea").border.width, 1, "in the branch, but not selected")
    compare(runningSpy.signalArguments[0][0].join(","), "b,z")
  }

  function test_they_pulse_for_a_moment_and_stay_selected() {
    var v = focusView()
    v.runStates = { b: "running" }
    var end = find(v, "graphPulseEnd")
    verify(end.interval >= 2000 && end.interval <= 8000, "a few seconds")
    end.interval = 120
    v.selectRunning()
    compare(find(find(v, "graphNodeb"), "graphGlow").visible, true)
    compare(find(find(v, "graphNodea"), "graphGlow").visible, false)
    tryCompare(v, "pulsingIds", [], 1000)
    compare(find(find(v, "graphNodeb"), "graphGlow").visible, false)
    compare(v.focusedIds.join(","), "b")
  }

  function test_running_nodes_off_screen_are_brought_into_view() {
    var v = focusView()
    var canvas = find(v, "graphCanvas")
    v.runStates = { b: "running", c: "running" }
    function visible(id) {
      var n = mapNodes.filter(function(x) { return x.id === id })[0], z = canvas.zoom
      var x = n.x * z + canvas.panX, y = n.y * z + canvas.panY
      return x >= 0 && y >= 0 && x + n.w * z <= canvas.width && y + n.h * z <= canvas.height
    }
    var before = [canvas.panX, canvas.panY, canvas.zoom].join()
    verify(visible("b") && visible("c"))
    v.selectRunning()
    compare([canvas.panX, canvas.panY, canvas.zoom].join(), before, "all in view: the picture stays")
    canvas.panX = -3000
    v.selectRunning()
    verify(visible("b") && visible("c"))
    compare(canvas.zoom, 0.6, "moved, not zoomed in")
    canvas.zoom = 2
    v.selectRunning()
    verify(visible("b") && visible("c"), "made smaller when they need the room")
    canvas.zoom = 0.1; canvas.panX = 10; canvas.panY = 10
    v.selectRunning()
    verify(canvas.zoom > 0.5 && canvas.zoom <= 1, "too small to read: brought closer")
    verify(visible("b") && visible("c"))
  }

  function test_a_selection_ends_like_a_focus_and_loses_only_the_nodes_that_go() {
    var v = focusView()
    v.runStates = { b: "running", z: "running" }
    v.selectRunning()
    reload(v, mapNodes)
    compare(v.focusedIds.join(","), "b,z", "a reload keeps it")
    v.runStates = { z: "running" }
    compare(v.focusedIds.join(","), "b,z", "and so does a node that stops running")
    reload(v, mapNodes.filter(function(n) { return n.id !== "z" }))
    compare(v.focusedIds.join(","), "b")
    compare(v.clearFocus(), true)
    compare(v.clearFocus(), false, "nothing left to end")
    reload(v, mapNodes)
    v.runStates = { b: "running", z: "running" }
    v.selectRunning()
    clickNodeBody(v, "b")
    compare(v.focusedIds.join(","), "b", "a click on one of them keeps that one")
    v.selectRunning()
    mouseClick(v, 300, 280)
    wait(30)
    compare(v.focusedIds.length, 0, "the empty canvas ends it")
  }
}
