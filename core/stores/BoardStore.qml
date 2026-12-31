import QtQml
import Quickshell
import Quickshell.Io
import "../domain/board.js" as Board
import "../domain/compat.js" as Compat

// The kanban board: the card tree from `unlit tree`, the issues from
// `unlit issue list` (a card's blocked_by may name one), what is visible once the
// search has been applied, and which card is open. The project, the watched
// database and the navigation values it needs are handed to it by App -- it
// never reaches for another store. Scrolling and focus stay in the panel.
Scope {
  id: board

  property var project: null          // set by App from ProjectStore.selectedProject
  property string dbPath: ""          // set by App from ProjectStore.watchedDbPath
  property string viewMode: "board"   // set by App from NavigationStore.viewMode
  property string searchQuery: ""     // set by App from NavigationStore.searchQuery
  property string backendDir: ""      // <plugin>/core/backend/, set by App
  property bool panelOpen: false      // set by App; opening the panel refetches
  property bool jobRunning: false     // set by App: this project's agent job is running
  property bool extrasLoading: false  // set by App from ExtrasStore.extrasLoading
  // Whether a database change is worth a refetch: somebody is looking, or a
  // job is counting the cards it creates.
  readonly property bool followsDb: board.panelOpen || board.jobRunning
  // The clock the archive rule reads, in epoch ms; 0 means "the real time".
  // A test pins it so the rule is deterministic.
  property real nowMs: 0

  property var cardRoots: []   // top-level cards from the last unlit tree fetch
  property var cardMap: ({})   // id -> card, from Board.indexTree
  property var issueMap: ({})  // id -> {id, title, status}, from Board.indexIssues
  readonly property var statuses: ["todo", "in_progress", "done", "merged", "canceled", "archived"]
  property string selectedCardId: ""
  // This project's board has been read at least once: an empty board is then
  // really empty, not still on its way.
  property bool loaded: false
  // Fingerprints of the replies on screen ("" when there is none): an equal
  // reply is not applied again, so it redraws nothing.
  property string treePrint: ""
  property string issuePrint: ""

  // Archive finished: the milestones the rule offers, the confirm dialog and
  // the one helper run behind it. `archiveCandidates` follows the board and is
  // recomputed when the dialog opens and again at confirm time, so only what
  // the CURRENT board says is finished is ever handed to the helper.
  property var archiveCandidates: []
  property bool archiveOpen: false
  property string archiveError: ""
  readonly property bool archiveBusy: archiveRunner.busy
  readonly property alias archiveRunner: archiveRunner

  readonly property alias treeRunner: treeRunner
  readonly property alias issueRunner: issueRunner
  readonly property var treeProc: treeRunner.current     // the newest read's Process, or null
  readonly property var issueProc: issueRunner.current
  readonly property alias dbFile: dbFile
  readonly property alias watchTimer: watchTimer

  // The board could not be read, or was read again: the message the panel
  // shows lives on the project store, which App keeps in step.
  signal errored(string message)
  // The open card is gone from the tree: the panel puts its list back.
  signal listViewRequested()
  // The board was (re)fetched: whatever else follows the board -- the extras --
  // is refetched on the same triggers, without this store reaching for it.
  signal refetched()

  // What is on screen stays there until the reply is in, a standing error
  // included; a reply that failed changes nothing but the error.
  function fetchBoard() {
    if (!board.project) return
    treeRunner.run([])
    issueRunner.run([])
    board.refetched()
  }

  // Another project, or none: the one case where the board starts empty.
  function reset() {
    treeRunner.cancel()
    issueRunner.cancel()
    board.applyTreeData([])
    board.applyIssueData([])
    board.loaded = false
    board.errored("")
  }

  function applyTreeReply(text, exitCode) {
    var print = Qt.md5(text)
    if (exitCode === 0 && board.loaded && print === board.treePrint) {
      board.errored("")
      board.refreshArchiveCandidates()   // the rule also reads the clock
      return
    }
    var roots = exitCode === 0 ? Board.parseList(text) : null
    if (roots === null) {
      board.errored("Could not load the board for this project.")
      return
    }
    board.errored("")
    board.applyTreeData(roots)
    board.treePrint = print
  }

  function applyIssueReply(text, exitCode) {
    var print = Qt.md5(text)
    if (exitCode !== 0 || print === board.issuePrint) return
    var issues = Board.parseList(text)
    if (issues === null) return
    board.applyIssueData(issues)
    board.issuePrint = print
  }

  // Changes made while nothing followed the database were skipped, so the
  // panel opens on a fresh read. It also covers a burst still being debounced.
  onPanelOpenChanged: {
    if (!board.panelOpen) return
    watchTimer.stop()
    board.fetchBoard()
  }

  // The board may have changed on disk: one debounced refetch while followsDb.
  function noteChange() {
    if (board.followsDb) watchTimer.restart()
  }

  function applyTreeData(roots) {
    board.loaded = true
    board.treePrint = ""
    board.cardRoots = roots
    var indexed = Board.indexTree(roots)
    board.cardMap = indexed.cardMap
    board.refreshArchiveCandidates()
    if (board.viewMode === "entry" && !board.cardMap[board.selectedCardId]) board.listViewRequested()
  }

  function refreshArchiveCandidates() {
    board.archiveCandidates = Board.archivable(board.cardRoots, board.nowMs > 0 ? board.nowMs : Date.now())
  }

  function openArchive() {
    if (!board.project || board.archiveBusy) return
    board.refreshArchiveCandidates()
    if (board.archiveCandidates.length === 0) return
    board.archiveError = ""
    board.archiveOpen = true
  }

  function cancelArchive() {
    if (board.archiveBusy) return
    board.archiveOpen = false
    board.archiveError = ""
  }

  // A project change: the dialog goes, and so does any answer still on its way.
  function resetArchive() {
    if (board.archiveBusy) board.archiveRunner.cancel()
    board.archiveOpen = false
    board.archiveError = ""
  }

  function archiveAll() {
    if (!board.archiveOpen || board.archiveBusy || !board.project) return
    board.refreshArchiveCandidates()
    var ids = board.archiveCandidates.map(function(c) { return c.id })
    if (ids.length === 0) { board.archiveOpen = false; return }
    board.archiveError = ""
    board.archiveRunner.run([board.project.root_path].concat(ids))
  }

  function applyArchiveResult(stdout, exitCode) {
    var result = Board.parseArchiveResult(stdout, exitCode)
    if (result.ok) {
      board.archiveOpen = false
      board.archiveError = ""
      return
    }
    var titles = {}
    board.archiveCandidates.forEach(function(c) { titles[c.id] = c.title })
    board.archiveError = result.failures.length > 0
      ? result.failures.map(function(f) {
          return "Could not archive " + (titles[f.id] || f.id) + ": " + f.error
        }).join("\n")
      : result.error
  }

  function applyIssueData(issues) {
    board.issuePrint = ""
    board.issueMap = Board.indexIssues(issues)
  }

  readonly property var visibleBoardRoots: board.cardRoots.filter(function(c) {
    return Board.subtreeMatches(c, board.searchQuery)
  })

  function boardColumn(status) {
    return board.visibleBoardRoots.filter(function(c) {
      return Board.effectiveStatus(c) === status
    })
  }

  // All visible Board cards as one list, section by section: the order the
  // keyboard cursor walks them in.
  readonly property var boardCards: Board.boardOrder(board.visibleBoardRoots, board.statuses)

  // The clickable rows of the card being viewed, in display order.
  readonly property var detailLinkList: board.viewMode === "entry"
    ? Board.detailLinks(board.cardMap[board.selectedCardId], board.cardMap, board.issueMap) : []

  function boardIndexOf(id) {
    for (var i = 0; i < board.boardCards.length; i++)
      if (board.boardCards[i].id === id) return i
    return -1
  }

  function linkIndex(section, id) {
    for (var i = 0; i < board.detailLinkList.length; i++)
      if (board.detailLinkList[i].section === section && board.detailLinkList[i].id === id) return i
    return -1
  }

  function statusText(status) {
    if (status === "todo") return "Todo"
    if (status === "in_progress") return "In progress"
    if (status === "done") return "Done"
    if (status === "merged") return "Merged"
    if (status === "canceled") return "Canceled"
    if (status === "archived") return "Archived"
    if (status === "blocked") return "Blocked"
    return String(status || "")
  }

  function statusLabel(status) {
    if (status === "todo") return "Todo"
    if (status === "in_progress") return "In Progress"
    if (status === "merged") return "Merged"
    if (status === "canceled") return "Canceled"
    if (status === "archived") return "Archived"
    return "Done"
  }

  // Selects a card, and says whether there was one to select: the navigation
  // bookkeeping around it is the panel's.
  function openCard(id) {
    if (!board.cardMap[id]) return false
    board.selectedCardId = id
    return true
  }

  function resolvedCard(id) {
    return Board.resolvedCard(id, board.cardMap, board.issueMap)
  }

  // Latest run wins; the guard is the project, so an answer that arrives after
  // a switch is dropped. The board refetches by itself when unlit writes.
  HelperRunner {
    id: archiveRunner
    objectName: "archiveRunner"
    script: board.backendDir + "boards/archive-milestones.py"
    guard: board.project ? board.project.root_path : ""
    onFinished: function(stdout, exitCode) { board.applyArchiveResult(stdout, exitCode) }
  }

  FileView {
    id: dbFile
    objectName: "dbFile"
    path: board.dbPath !== "" ? board.dbPath : ""
    watchChanges: true
    printErrors: false
    // One unlit write touches the database several times, and every touch would
    // otherwise cost a tree + issue + export fetch. The burst is coalesced into
    // a single refetch; Refresh and a project switch call fetchBoard() directly
    // and stay immediate. With the panel closed and no job counting, nothing is
    // fetched: opening the panel reads the board again.
    onFileChanged: board.noteChange()
  }

  Timer {
    id: watchTimer
    objectName: "watchTimer"
    interval: 250
    repeat: false
    // A read still on its way is let finish first: stopping it for every new
    // change would, under a steady stream of them, never show anything new.
    onTriggered: {
      if (!board.followsDb) return
      if (treeRunner.busy || issueRunner.busy || board.extrasLoading) watchTimer.restart()
      else board.fetchBoard()
    }
  }

  // The two board reads. Each run is its own process and only the newest one's
  // reply counts (HelperRunner), so a read that was stopped halfway -- which
  // ends with no output at all -- can never be taken for an empty board, and a
  // late one never overwrites newer data or another project's board.
  HelperRunner {
    id: treeRunner
    objectName: "treeRunner"
    program: ["unlit", "tree"]
    workingDirectory: board.project ? board.project.root_path : ""
    guard: board.project ? board.project.root_path : ""
    onFinished: function(stdout, exitCode) { board.applyTreeReply(stdout, exitCode) }
  }

  // Issues are extra: an unlit too old to have them (or any other failure) just
  // means no new issues, never a board error.
  HelperRunner {
    id: issueRunner
    objectName: "issueRunner"
    program: ["unlit", "issue", "list"]
    workingDirectory: board.project ? board.project.root_path : ""
    guard: board.project ? board.project.root_path : ""
    onFinished: function(stdout, exitCode) { board.applyIssueReply(stdout, exitCode) }
  }
}
