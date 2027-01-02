import QtQuick
import "../core/domain/board.js" as Board
import "../core/domain/runs.js" as Runs
import "../core/domain/runPage.js" as RunPage

// The ui-side navigation controller: where the panel is, what the cursor is on,
// and the return-stack bookkeeping around an open card or memory note.
// The stores hold the state; this file combines them with the scroll position
// and the focus. Everything that needs an Item is handed in -- `flick` (the
// Flickable, null in tests that do not need it) and `actions`
// (`focusForView()`, `scrollToTop()`, `scrollBy(px)`, `centerOnGraphNode(id)`)
// -- so the navigator never reaches back into Panel.qml.
QtObject {
  id: navi

  property var app: null
  property Item flick: null
  property var actions: null

  function currentList() {
    if (navi.app.nav.viewMode === "board") return navi.app.board.boardCards
    if (navi.app.nav.viewMode === "entry") return navi.app.board.detailLinkList
    if (navi.app.nav.viewMode === "memories") return navi.app.memories.filteredMemories
    if (navi.app.nav.viewMode === "tidy") return navi.app.tidy.stage === "list" ? navi.app.tidy.proposals : []
    if (navi.app.nav.viewMode === "issues") return navi.app.extras.filteredIssues
    if (navi.app.nav.viewMode === "issue") return navi.app.extras.detailLinkList
    if (navi.app.nav.viewMode === "runs") return navi.app.runs.filteredRuns
    if (navi.app.nav.viewMode === "run") return RunPage.rows(navi.app.runs.runById(navi.app.runs.selectedRunId), navi.app.runs.openCardId)
    return []
  }

  // ---- Keeping the cursor on its row. The cursor is an index, and a reload may
  // put other rows before the one it is on, so the row it was last put on is
  // remembered too. When the list is replaced under it, the index follows the
  // row; if the row is gone, the one that took its place has the cursor -- but
  // not past the end of the Runs list, where a key would act on a run the user
  // never chose.
  readonly property var list: navi.app ? navi.currentList() : []
  readonly property int listCursor: navi.app ? navi.app.nav.cursorIndex : 0
  readonly property string listMode: navi.app ? navi.app.nav.viewMode : ""
  property var _onRow: ({ mode: "", key: "" })
  property string _returnKey: ""   // the row an open card, issue, note or run was opened from

  function rowKey(row) {
    return row ? String(row.section || "") + "|" + String(row.id || row.file || "") : ""
  }
  function indexOfKey(key) {
    var list = navi.currentList()
    for (var i = 0; i < list.length; i++) if (navi.rowKey(list[i]) === key) return i
    return -1
  }
  function noteRow() {
    navi._onRow = { mode: navi.listMode, key: navi.rowKey(navi.currentList()[navi.listCursor]) }
  }
  onListCursorChanged: navi.noteRow()
  onListModeChanged: navi.noteRow()
  onListChanged: navi.keepCursor()

  function keepCursor() {
    if (!navi.app || navi.list.length === 0) return
    var was = navi._onRow
    if (was.mode !== navi.app.nav.viewMode || was.key === "") { navi.noteRow(); return }
    // Not a key press: nothing scrolls, and rows sliding under a resting
    // pointer do not take the cursor (NavigationStore.hoverCursor).
    navi.app.nav.scrollOnCursor = false
    navi.app.nav.lastKeyMoveMs = Date.now()
    var at = navi.indexOfKey(was.key)
    if (at >= 0) navi.app.nav.cursorIndex = at
    else if (was.mode !== "runs") navi.app.nav.cursorIndex = Math.min(navi.app.nav.cursorIndex, navi.list.length - 1)
    navi.noteRow()
  }

  function pushReturn(scrollY, mode) {
    navi._returnKey = navi.rowKey(navi.currentList()[navi.app.nav.cursorIndex])
    navi.app.nav.pushReturn(scrollY, mode)
  }
  // The list a detail goes back to may have been reloaded meanwhile.
  function returnedCursor(index) {
    var at = navi._returnKey === "" ? -1 : navi.indexOfKey(navi._returnKey)
    return at >= 0 ? at : index
  }

  function resetSearch() {
    navi.app.nav.resetSearch()
  }

  // ---- Breadcrumbs: where the panel is, as [{ label, clickable, id? }],
  // outermost first. The last crumb is the current location; the first one is
  // the section, and clicking it is what "‹ Back" used to be.
  readonly property var crumbs: navi.buildCrumbs()

  // With no project the run views keep their trail (Runs, Runs > run); every
  // other view is just the panel's name.
  function buildCrumbs() {
    if (!navi.app) return []
    var mode = navi.app.nav.viewMode
    if (!navi.app.projects.selectedProject && mode !== "runs" && mode !== "run")
      return [{ label: "Project Manager", clickable: false }]
    var section = { label: navi.app.nav.sectionTitle,
                    clickable: mode === "entry" || mode === "memory" || mode === "tidy" || mode === "issue" || mode === "run" }
    if (mode === "run")
      return [section, { label: navi.runLabel(navi.app.runs.selectedRunId), clickable: false }]
    if (mode === "issue") {
      var issue = navi.app.extras.selectedIssue
      return [section, { label: issue ? issue.title : navi.app.extras.selectedIssueId, clickable: false }]
    }
    if (mode === "tidy") return [section, { label: "Tidy up", clickable: false }]
    if (mode === "memory") {
      var entry = navi.app.memories.selectedMemoryEntry
      return [section, { label: entry && entry.name ? entry.name : navi.app.memories.selectedMemory, clickable: false }]
    }
    if (mode === "entry") {
      var trail = [section]
      var ids = Board.ancestorIds(navi.app.board.selectedCardId, navi.app.board.cardMap)
      for (var i = 0; i < ids.length; i++)
        trail.push({ label: navi.app.board.cardMap[ids[i]].title, clickable: true, id: ids[i] })
      var card = navi.app.board.cardMap[navi.app.board.selectedCardId]
      trail.push({ label: card ? card.title : navi.app.board.selectedCardId, clickable: false })
      return trail
    }
    return [section]
  }

  // The code in the run's title, else the title (the page's head has it whole);
  // its short id while the run is not in the snapshot.
  function runLabel(id) {
    var run = navi.app.runs.runById(id)
    return run === null ? Runs.shortId({ id: id })
      : RunPage.crumb(Runs.runTitle(run, Runs.titlesOfRun(run, navi.app.runTitles ? navi.app.runTitles.titlesByRoot : null)))
  }

  // A click on a crumb: the section goes back the way "‹ Back" did, an ancestor
  // opens that card, and the current location does nothing.
  function activateCrumb(index) {
    var trail = navi.crumbs
    if (index < 0 || index >= trail.length) return
    var crumb = trail[index]
    if (!crumb.clickable) return
    if (index === 0) { navi.goBack(); return }
    if (crumb.id) navi.openCard(crumb.id)
  }

  function moveGraph(direction) {
    var next = navi.app.graph.moveGraph(direction)
    if (next === "") return
    navi.actions.centerOnGraphNode(next)
  }

  function moveCursor(delta) {
    var list = navi.currentList()
    if (list.length === 0) return
    navi.app.nav.moveCursor(delta, list.length)
    // Reaching the first row of a list shows whatever sits above it in the
    // scrolling content (e.g. the Memories type chips).
    if (navi.app.nav.cursorIndex === 0 && navi.app.nav.viewMode !== "entry") Qt.callLater(navi.actions.scrollToTop)
  }

  function hoverCursor(index) {
    navi.app.nav.hoverCursor(index)
  }

  function activateCursor() {
    var list = navi.currentList()
    if (navi.app.nav.cursorIndex < 0 || navi.app.nav.cursorIndex >= list.length) return
    if (navi.app.nav.viewMode === "memories") navi.openMemory(list[navi.app.nav.cursorIndex].file)
    else if (navi.app.nav.viewMode === "tidy") navi.app.tidy.toggle(list[navi.app.nav.cursorIndex].id)
    else if (navi.app.nav.viewMode === "issues") navi.openIssue(list[navi.app.nav.cursorIndex].id)
    else if (navi.app.nav.viewMode === "issue") navi.openIssueLink(list[navi.app.nav.cursorIndex].id)
    else if (navi.app.nav.viewMode === "entry") navi.openBlocker(list[navi.app.nav.cursorIndex].id)
    else if (navi.app.nav.viewMode === "runs") {
      var run = list[navi.app.nav.cursorIndex]
      navi.openRun(run ? run.id : "")
    }
    else if (navi.app.nav.viewMode === "run") navi.activateRunRow(list[navi.app.nav.cursorIndex])
    else navi.openCard(list[navi.app.nav.cursorIndex].id)
  }

  // A row of the open run: a card opens or closes, a step shows its output.
  function activateRunRow(row) {
    if (row.section === "card") navi.app.runs.toggleCard(row.id)
    else if (row.step || row.attempt > 0) {
      navi.app.runs.selectAttempt(row.card_id, row.phase, row.attempt, row.step)
      navi.app.runs.setDetailTab("output")
    }
  }

  function activateGraphNode() {
    var id = navi.app.graph.activateGraphNode()
    if (id !== "") navi.openCard(id)
  }

  // The user picked a project in the dropdown. A dirty memory draft blocks the
  // switch.
  function chooseProject(project) {
    if (navi.app.memories.memoryEditing && navi.app.memories.memoryDraft !== navi.app.memories.memoryText) {
      navi.closeDropdown()
      navi.app.memories.memoryOpError = "You have unsaved changes. Save them, or choose Cancel to discard, before switching project."
      return
    }
    navi.closeDropdown()
    if (!project) return
    navi.app.projects.chooseProject(project)
    navi.actions.focusForView()
  }

  function toggleDropdown() {
    if (navi.app.deleter.deleteTarget) return
    if (navi.app.nav.dropdownOpen) { navi.closeDropdown(); return }
    var index = 0
    for (var i = 0; i < navi.app.projects.projects.length; i++)
      if (navi.app.projects.selectedProject && navi.app.projects.projects[i].root_path === navi.app.projects.selectedProject.root_path) index = i
    navi.app.nav.toggleDropdown(index)
    navi.actions.focusForView()
  }

  function closeDropdown() {
    if (!navi.app.nav.dropdownOpen) return
    navi.app.nav.closeDropdown()
    navi.actions.focusForView()
  }

  function moveDropdown(delta) {
    navi.app.nav.moveDropdown(delta, navi.app.projects.filteredProjects.length)
  }

  function acceptDropdown() {
    var list = navi.app.projects.filteredProjects
    if (navi.app.nav.dropdownCursor < 0 || navi.app.nav.dropdownCursor >= list.length) return
    navi.chooseProject(list[navi.app.nav.dropdownCursor])
  }

  // Runs is the one section that opens with no project; every other name
  // needs one. A modal or an unsaved memory edit blocks them all.
  function showSection(name) {
    if ((!navi.app.projects.selectedProject && name !== "runs") || navi.app.deleter.deleteTarget || navi.app.memories.memoryDeleteOpen || navi.app.memories.newMemoryOpen || navi.app.tidy.startOpen || navi.app.milestones.dialogOpen || navi.app.board.archiveOpen) return
    if (navi.app.memories.memoryEditing && navi.app.memories.memoryDraft !== navi.app.memories.memoryText) return
    if (navi.app.nav.dropdownOpen) navi.app.nav.dropdownOpen = false
    navi.resetSearch()
    navi.app.nav.scrollOnCursor = false
    navi.app.nav.viewMode = name === "graph" ? "graph"
      : name === "memories" ? "memories" : name === "issues" ? "issues" : name === "runs" ? "runs" : "board"
    navi.app.memories.memoryEditing = false
    if (name === "memories") navi.app.memories.fetchMemories()
    if (name === "graph" && navi.app.graph.graphCursor === "" && navi.app.graph.currentNodes.length > 0) navi.app.graph.graphCursor = navi.app.graph.currentNodes[0].id
    Qt.callLater(navi.actions.scrollToTop)
    navi.actions.focusForView()
  }

  function openCard(id) {
    var from = navi.app.nav.viewMode
    if (!navi.app.board.openCard(id)) return
    // A card opened from an issue comes back to the Issues list, not the board.
    // openIssue() already stored that list's cursor and scroll position, so the
    // return slot is only re-labelled: overwriting it would bring the list back
    // on the detail's link index instead of the row the user left.
    if (from === "issue") navi.app.nav.returnMode = "issues"
    else if (from === "board" || from === "graph")
      navi.pushReturn(navi.flick ? navi.flick.contentY : 0, from)
    navi.app.nav.viewMode = "entry"
    navi.app.nav.scrollOnCursor = false
    navi.app.nav.cursorIndex = 0
    Qt.callLater(navi.actions.scrollToTop)
    navi.actions.focusForView()
  }

  // Leaving a card puts the Board back exactly as it was: same highlighted
  // card, same scroll position.
  function restoreListView() {
    var back = navi.app.nav.popReturn()
    // Back to the Issues list: the issue that led here is no longer open.
    if (back.mode === "issues") navi.app.extras.restoreIssuesList()
    navi.app.nav.viewMode = back.mode
    navi.app.nav.scrollOnCursor = false
    navi.app.nav.cursorIndex = navi.returnedCursor(back.cursor)
    Qt.callLater(function() { if (navi.flick) navi.actions.scrollBy(back.scrollY - navi.flick.contentY) })
    navi.actions.focusForView()
  }

  // ---- Memories: the notes themselves live in MemoriesStore; what stays here
  // is the navigation and focus work around them.
  function openMemory(file) {
    if (!navi.app.memories.openMemory(file)) return
    if (navi.app.nav.viewMode === "memories")
      navi.pushReturn(navi.flick ? navi.flick.contentY : 0)
    navi.app.nav.viewMode = "memory"
    navi.app.nav.scrollOnCursor = false
    navi.app.nav.cursorIndex = 0
    Qt.callLater(navi.actions.scrollToTop)
    navi.actions.focusForView()
  }

  function restoreMemoriesList() {
    navi.app.memories.restoreMemoriesList()
    var back = navi.app.nav.popReturn()
    navi.app.nav.viewMode = "memories"
    navi.app.nav.scrollOnCursor = false
    navi.app.nav.cursorIndex = navi.returnedCursor(back.cursor)
    Qt.callLater(function() { if (navi.flick) navi.actions.scrollBy(back.scrollY - navi.flick.contentY) })
    navi.actions.focusForView()
  }

  // The list of an AI's proposals for the notes (TidyStore): a page of its own
  // under Memories. With no list there is nothing to open.
  function openTidy() {
    if (navi.app.tidy.stage === "" || navi.app.nav.viewMode !== "memories") return
    navi.pushReturn(navi.flick ? navi.flick.contentY : 0)
    navi.app.nav.viewMode = "tidy"
    navi.app.nav.scrollOnCursor = false
    navi.app.nav.cursorIndex = 0
    navi.app.tidy.goOn = false
    navi.app.tidy.fetch()
    Qt.callLater(navi.actions.scrollToTop)
    navi.actions.focusForView()
  }

  // ---- Issues: the issues themselves live in ExtrasStore; the navigation and
  // focus work around them is here, like the cards.
  function openIssue(id) {
    var from = navi.app.nav.viewMode
    if (!navi.app.extras.openIssue(id)) return
    // From a card's blocker row the card stays open behind the issue and its
    // return slot must survive, so only the Issues list pushes one.
    navi.app.nav.issueReturnMode = from === "entry" ? "entry" : "issues"
    if (from !== "entry") navi.pushReturn(navi.flick ? navi.flick.contentY : 0)
    navi.app.nav.viewMode = "issue"
    navi.app.nav.scrollOnCursor = false
    navi.app.nav.cursorIndex = 0
    Qt.callLater(navi.actions.scrollToTop)
    navi.actions.focusForView()
  }

  // A link row of an open issue: a card opens as a card, a known issue as an
  // issue. openIssue() pushes its own return position, so an issue reached from
  // an issue still comes back one step at a time.
  function openIssueLink(id) {
    var resolved = navi.app.extras.resolvedTarget(id)
    if (resolved.inBoard) navi.openCard(id)
    else if (resolved.kind === "issue") navi.openIssue(id)
  }

  // A blocker row of an open card: a card of this board opens as a card, an
  // issue the board knows opens in the Issues section (the same rule
  // openIssueLink() follows for an issue's own link rows).
  function openBlocker(id) {
    var resolved = navi.app.board.resolvedCard(id)
    if (resolved.inBoard) navi.openCard(id)
    else if (resolved.kind === "issue") navi.openIssue(id)
  }

  // Leaving an issue that was opened from a card: back to that card, with the
  // cursor on the blocker row it came from. The card's own return position was
  // never touched, so Back from the card still reaches its list.
  function restoreCardFromIssue() {
    var id = navi.app.extras.selectedIssueId
    navi.app.extras.restoreIssuesList()
    navi.app.nav.issueReturnMode = "issues"
    navi.app.nav.viewMode = "entry"
    navi.app.nav.scrollOnCursor = false
    var index = navi.app.board.linkIndex("blocker", id)
    navi.app.nav.cursorIndex = index >= 0 ? index : 0
    Qt.callLater(navi.actions.scrollToTop)
    navi.actions.focusForView()
  }

  function restoreIssuesList() {
    navi.app.extras.restoreIssuesList()
    var back = navi.app.nav.popReturn()
    navi.app.nav.viewMode = "issues"
    navi.app.nav.scrollOnCursor = false
    navi.app.nav.cursorIndex = navi.returnedCursor(back.cursor)
    Qt.callLater(function() { if (navi.flick) navi.actions.scrollBy(back.scrollY - navi.flick.contentY) })
    navi.actions.focusForView()
  }

  // ---- Runs: the runs themselves live in RunStore; the navigation and focus
  // work around them is here. The run view's body is card 5.2's.
  // `from` is "entry" when a card's RUNS row opens the run: the card stays open
  // behind it and its return slot must survive, so only the Runs list pushes
  // one. Every open says where Back goes, so a Runs-list open always resets it.
  function openRun(id, from) {
    if (typeof id !== "string" || id === "") return
    var runs = navi.app.runs.runs
    var found = false
    for (var i = 0; i < runs.length && !found; i++) found = !!runs[i] && runs[i].id === id
    if (!found) return
    var fromCard = from === "entry"
    navi.app.nav.runReturnMode = fromCard ? "entry" : "runs"
    navi.app.runs.selectedRunId = id
    if (!fromCard) navi.pushReturn(navi.flick ? navi.flick.contentY : 0)
    navi.app.nav.viewMode = "run"
    navi.app.nav.scrollOnCursor = false
    navi.app.nav.cursorIndex = 0
    Qt.callLater(navi.actions.scrollToTop)
    navi.actions.focusForView()
  }

  function restoreRunsList() {
    navi.app.runs.selectedRunId = ""
    var back = navi.app.nav.popReturn()
    navi.app.nav.viewMode = "runs"
    navi.app.nav.scrollOnCursor = false
    navi.app.nav.cursorIndex = navi.returnedCursor(back.cursor)
    Qt.callLater(function() { if (navi.flick) navi.actions.scrollBy(back.scrollY - navi.flick.contentY) })
    navi.actions.focusForView()
  }

  // Leaving a run that was opened from a card: back to that card, at its top.
  // The card's own return slot was never touched, so Back from the card still
  // reaches its list. A card the board dropped meanwhile cannot be shown, so
  // Back goes on to that list instead of a blank card.
  function restoreCardFromRun() {
    navi.app.runs.selectedRunId = ""
    navi.app.nav.runReturnMode = "runs"
    if (!navi.app.board.cardMap[navi.app.board.selectedCardId]) { navi.restoreListView(); return }
    navi.app.nav.viewMode = "entry"
    navi.app.nav.scrollOnCursor = false
    navi.app.nav.cursorIndex = 0
    Qt.callLater(navi.actions.scrollToTop)
    navi.actions.focusForView()
  }

  // ---- After a dispatch (S3 4.2). The store says a run started before its
  // re-snapshot lands, so the run is usually not listed yet: it is awaited,
  // and the next snapshot that lists it opens it -- but only while the panel
  // is still on that project's Runs list. A newer start replaces it.
  property string awaitedRunId: ""
  property string awaitedProject: ""

  function openStartedRun(runId) {
    navi.showSection("runs")
    navi.awaitedRunId = ""
    navi.awaitedProject = ""
    if (typeof runId !== "string" || runId === "") {
      navi.app.runControl.flash("Started — waiting for the run to appear")
      return
    }
    if (navi.app.runs.runById(runId) !== null) {
      navi.openRun(runId, "runs")
      return
    }
    navi.awaitedRunId = runId
    navi.awaitedProject = navi.app.projects.selectedProject ? navi.app.projects.selectedProject.root_path : ""
    navi.app.runControl.flash("Started — opening the run when it appears")
  }

  // Every change of the runs: open the awaited run once it is listed; away
  // from this project's Runs list, forget it.
  function openAwaitedRun() {
    if (navi.awaitedRunId === "") return
    var id = navi.awaitedRunId
    var project = navi.app.projects.selectedProject
    var here = navi.app.nav.viewMode === "runs" && !!project && project.root_path === navi.awaitedProject
    if (here && navi.app.runs.runById(id) === null) return
    navi.awaitedRunId = ""
    navi.awaitedProject = ""
    if (here) navi.openRun(id, "runs")
  }

  function goBack() {
    if (navi.app.nav.viewMode === "issue") {
      if (navi.app.nav.issueReturnMode === "entry") navi.restoreCardFromIssue()
      else navi.restoreIssuesList()
      return
    }
    if (navi.app.nav.viewMode === "memory") { if (navi.app.memories.memoryEditing) navi.app.memories.memoryEscape(); else navi.restoreMemoriesList(); return }
    if (navi.app.nav.viewMode === "tidy") { navi.restoreMemoriesList(); return }
    if (navi.app.nav.viewMode === "entry") { navi.restoreListView(); return }
    if (navi.app.nav.viewMode === "run") {
      if (navi.app.nav.runReturnMode === "entry") navi.restoreCardFromRun()
      else navi.restoreRunsList()
      return
    }
  }
}
