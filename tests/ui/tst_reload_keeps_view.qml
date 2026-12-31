// A reload never empties what is on screen and leaves everything the user set
// where it was: the same items, selection, focus, camera, scroll position.
import QtQuick
import QtTest
import "../helpers/find.js" as H

TestCase {
  id: tc
  name: "ReloadKeepsView"
  when: windowShown
  visible: true
  width: 900; height: 700
  Component { id: hostC; Item { width: 900; height: 700 } }

  property var pA: ({ root_path: "/home/u/a", name: "alpha" })
  property var pB: ({ root_path: "/home/u/b", name: "beta" })

  function card(id, status, children, blockedBy, title) {
    return { id: id, title: title || "T " + id, description: "", status: status, blocked_by: blockedBy || [],
             created_at: "", updated_at: "", children: children || [] }
  }
  function roots() {
    return [card("m1", "todo", [card("s1", "done"), card("s2", "todo", [card("t1", "todo")], ["s1"])]),
            card("m2", "todo", [card("s3", "todo", [], ["s2"])], ["m1"]),
            card("m3", "todo", [], ["m2"])]
  }
  function many(n) {
    var out = []
    for (var i = 0; i < n; i++) out.push(card("c" + i, "todo"))
    return out
  }
  function tree(list) { return JSON.stringify({ ok: true, data: list }) }

  function end(proc, text, code) {
    proc.stdout.text = text
    proc.stdout.streamFinished()
    proc.exited(code)
  }
  function reload(p, list) {
    p.app.board.fetchBoard()
    end(p.app.board.treeProc, tree(list), 0)
    wait(60)
  }

  function make(list) {
    var host = createTemporaryObject(hostC, tc)
    var comp = Qt.createComponent("../../ui/Panel.qml")
    if (comp.status !== Component.Ready) { fail(comp.errorString()); return null }
    var p = comp.createObject(host)
    p.app.projects.stateLoaded = true
    p.app.projects.applyProjectsList([pA, pB])
    p.opened = true
    end(p.app.board.treeProc, tree(list || roots()), 0)
    wait(60)
    return p
  }
  function graph(p, mode) {
    p.navigator.showSection("graph")
    p.app.graph.setGraphView(mode || "milestone")
    wait(120)
    return H.find(p, "graphView")
  }

  // Counts how often the graph was handed no nodes.
  function watchEmpty(gv) {
    var seen = { empty: 0 }
    gv.nodesChanged.connect(function() { if (gv.nodes.length === 0) seen.empty++ })
    return seen
  }

  function test_two_reloads_close_together_never_empty_the_graph_or_remake_a_node() {
    var p = make(); if (!p) return
    var gv = graph(p)
    var seen = watchEmpty(gv)
    var node = H.find(gv, "graphNodem2")
    verify(node)
    p.app.board.fetchBoard()
    var first = p.app.board.treeProc
    p.app.board.fetchBoard()
    // What quickshell reports for the read the second one stopped.
    end(first, "", 15)
    wait(30)
    compare(gv.nodes.length, 3, "the last good graph stays while the reload runs")
    compare(p.app.projects.loadError, "", "and a stopped read is no error")
    var next = roots(); next[1].title = "Renamed"
    end(p.app.board.treeProc, tree(next), 0)
    wait(60)
    compare(seen.empty, 0, "no moment without nodes")
    verify(H.find(gv, "graphNodem2") === node, "the same item")
    compare(H.find(node, "graphNodeTitle").text, "Renamed", "with the new data")
  }

  function test_a_stopped_registry_read_keeps_the_project_and_its_graph() {
    var p = make(); if (!p) return
    var gv = graph(p)
    p.app.projects.refreshProjects()
    var first = p.app.projects.listProc
    p.app.projects.refreshProjects()
    end(first, "", 15)
    compare(p.app.projects.selectedProject.name, "alpha")
    compare(p.app.nav.viewMode, "graph")
    compare(gv.nodes.length, 3)
  }

  function test_a_failed_reload_keeps_the_graph_the_focus_and_shows_the_error() {
    var p = make(); if (!p) return
    var gv = graph(p)
    var node = H.find(gv, "graphNodem2")
    gv.clickNode("m2")
    var answers = [["", 1], ["not json", 0], ['{"ok": false, "error": {"message": "locked"}}', 0], ["", 0]]
    for (var i = 0; i < answers.length; i++) {
      p.app.board.fetchBoard()
      end(p.app.board.treeProc, answers[i][0], answers[i][1])
      wait(30)
      compare(gv.nodes.length, 3, "answer " + i)
      compare(gv.focusedId, "m2")
      verify(H.find(gv, "graphNodem2") === node)
      verify(p.app.projects.loadError !== "", "the error shows")
    }
    reload(p, roots())
    compare(p.app.projects.loadError, "")
  }

  function test_a_late_answer_changes_nothing() {
    var p = make(); if (!p) return
    p.app.board.fetchBoard()
    var old = p.app.board.treeProc
    p.app.board.fetchBoard()
    end(p.app.board.treeProc, tree(many(5)), 0)
    end(old, tree(roots()), 0)
    compare(p.app.board.cardRoots.length, 5, "an older reload")
    p.app.board.fetchBoard()
    old = p.app.board.treeProc
    p.app.projects.chooseProject(pB)
    compare(p.app.board.cardRoots.length, 0, "another project starts empty")
    compare(p.app.board.loaded, false)
    end(old, tree(roots()), 0)
    compare(p.app.board.cardRoots.length, 0, "another project's answer")
    end(p.app.board.treeProc, "", 1)
    compare(p.app.board.cardRoots.length, 0, "a failed first read shows no other project's cards")
  }

  function test_a_reload_keeps_selection_focus_camera_and_positions_data() {
    return [{ tag: "milestone", mode: "milestone", id: "m2" }, { tag: "story", mode: "story", id: "s2" }]
  }
  function test_a_reload_keeps_selection_focus_camera_and_positions(data) {
    var p = make(); if (!p) return
    var gv = graph(p, data.mode)
    var canvas = H.find(gv, "graphCanvas")
    canvas.nodeMoved(data.id, 500, 260)
    gv.clickNode(data.id)
    canvas.panX = -300; canvas.panY = 30; canvas.zoom = 0.8
    wait(30)
    var node = H.find(gv, "graphNode" + data.id)
    var box = data.mode === "story" ? H.find(gv, "graphGroupm1") : null
    verify(node)
    var next = roots()
    next[0].children[1].title = "New title"
    next.push(card("m4", "todo", [card("s4", "todo")]))
    reload(p, next)
    verify(H.find(gv, "graphNode" + data.id) === node, "the same item")
    if (box) verify(H.find(gv, "graphGroupm1") === box, "the same box")
    compare(p.app.graph.graphCursor, data.id)
    compare(gv.focusedId, data.id)
    compare(gv.mode, data.mode)
    compare([canvas.panX, canvas.panY, canvas.zoom].join(), "-300,30,0.8")
    compare(gv.livePositions[data.id].x, 500)
    verify(gv.nodes.length > 3, "the new card is there")
  }

  function test_a_camera_nobody_moved_stays_too_when_a_reload_brings_a_card() {
    var p = make(); if (!p) return
    var gv = graph(p)
    var canvas = H.find(gv, "graphCanvas")
    var before = [canvas.panX, canvas.panY, canvas.zoom].join()
    reload(p, roots().concat([card("m4", "todo", [], ["m3"])]))
    compare(gv.nodes.length, 4)
    compare([canvas.panX, canvas.panY, canvas.zoom].join(), before)
  }

  function test_a_selection_that_is_gone_moves_to_the_nearest_node() {
    var p = make(); if (!p) return
    var gv = graph(p)
    p.app.graph.graphCursor = "m3"
    var canvas = H.find(gv, "graphCanvas")
    canvas.panX = 40
    reload(p, roots().slice(0, 2))
    compare(p.app.graph.graphCursor, "m2")
    compare(canvas.panX, 40)
  }

  function test_an_equal_answer_touches_nothing() {
    var p = make(); if (!p) return
    var gv = graph(p)
    var handed = 0
    gv.nodesChanged.connect(function() { handed++ })
    reload(p, roots())
    compare(handed, 0)
  }

  function test_closing_and_opening_the_panel_keeps_the_graph() {
    var p = make(); if (!p) return
    var gv = graph(p)
    var seen = watchEmpty(gv)
    gv.clickNode("m2")
    var node = H.find(gv, "graphNodem2")
    p.opened = false
    p.opened = true
    end(p.app.projects.listProc, tree([pA, pB]), 0)
    end(p.app.board.treeProc, tree(roots()), 0)
    wait(60)
    compare(seen.empty, 0)
    compare(p.app.nav.viewMode, "graph")
    compare(gv.focusedId, "m2")
    compare(p.app.graph.graphCursor, "m2")
    verify(H.find(gv, "graphNodem2") === node)
  }

  // ---- The Board

  function boardItems(p) {
    var out = []
    function walk(item) {
      if (item.cardIndex !== undefined && item.progress !== undefined) out.push(item)
      var kids = item.children || []
      for (var i = 0; i < kids.length; i++) walk(kids[i])
    }
    walk(p)
    return out
  }
  function boardItem(p, title) {
    return boardItems(p).filter(function(item) { return item.title === title })[0]
  }

  function test_the_board_keeps_its_scroll_its_card_and_its_items() {
    var p = make(many(60)); if (!p) return
    var flick = H.find(p, "panelFlick")
    p.navigator.moveCursor(20)
    wait(60)
    flick.contentY = 300
    var item = boardItem(p, "T c20")
    verify(item)
    compare(item.hasCursor, true)
    var next = many(60)
    next.splice(0, 1)                       // one gone above,
    next.splice(3, 0, card("n1", "todo"), card("n2", "todo"))  // two new above,
    next[40].title = "Changed"              // one changed below
    reload(p, next)
    verify(boardItem(p, "T c20") === item, "the same item")
    compare(item.hasCursor, true, "the cursor stays on its card")
    compare(p.app.nav.cursorIndex, 21)
    compare(flick.contentY, 300)
    verify(boardItem(p, "Changed"))
    compare(boardItems(p).length, 61)
    // The card itself goes: the one that took its place has the cursor.
    reload(p, next.filter(function(c) { return c.id !== "c20" }))
    compare(p.app.nav.cursorIndex, 21)
    compare(boardItem(p, "T c21").hasCursor, true)
    compare(flick.contentY, 300)
  }

  function test_an_open_card_keeps_its_scroll_and_back_finds_its_row() {
    var list = many(10)
    for (var i = 0; i < 60; i++) list[4].children.push(card("k" + i, "todo"))
    var p = make(list); if (!p) return
    var flick = H.find(p, "panelFlick")
    p.navigator.moveCursor(4)
    p.navigator.openCard("c4")
    wait(60)
    p.navigator.moveCursor(5)
    wait(60)
    flick.contentY = 200
    var next = JSON.parse(JSON.stringify(list))
    next.splice(0, 2)
    next[2].children.splice(0, 1)
    next[2].children[30].title = "Changed"
    reload(p, next)
    compare(p.app.nav.viewMode, "entry")
    compare(flick.contentY, 200)
    compare(p.app.board.detailLinkList[p.app.nav.cursorIndex].id, "k5")
    p.navigator.goBack()
    compare(p.app.board.boardCards[p.app.nav.cursorIndex].id, "c4")
  }

  // ---- The other lists

  function test_the_issues_stay_through_a_reload_and_a_failed_one() {
    var p = make(); if (!p) return
    var text = JSON.stringify({ ok: true, data: { cards: [], comments: [], refs: [], issues: [
      { id: "i1", title: "One", status: "open" }, { id: "i2", title: "Two", status: "open" }] } })
    end(p.app.extras.exportProc, text, 0)
    p.navigator.showSection("issues")
    compare(p.app.extras.issues.length, 2)
    p.app.board.fetchBoard()
    compare(p.app.extras.issues.length, 2)
    end(p.app.extras.exportProc, "", 1)
    compare(p.app.extras.issues.length, 2)
    compare(p.app.extras.extrasLoading, false)
  }

  function test_the_memories_stay_through_a_reload_and_a_failed_one() {
    var p = make(); if (!p) return
    var text = JSON.stringify({ ok: true, found: true, memory_dir: "/m", notes: [
      { file: "a.md", name: "A", description: "", type: "user" },
      { file: "b.md", name: "B", description: "", type: "user" }] })
    p.navigator.showSection("memories")
    p.app.memories.applyMemoriesResult(text, 0)
    wait(30)
    verify(H.find(p, "memoryRow1"))
    p.app.memories.fetchMemories()
    wait(30)
    verify(H.find(p, "memoryRow1"), "rows while it loads")
    compare(H.find(p, "memoriesMessage").visible, false)
    p.app.memories.applyMemoriesResult('{"ok": false, "error": "nope"}', 1)
    wait(30)
    verify(H.find(p, "memoryRow1"), "rows after a failure")
    compare(H.find(p, "memoriesMessage").text, "nope")
  }
}
