import QtQml
import "../domain/compat.js" as Compat
import "../domain/runPage.js" as RunPage

// The panel's non-visual state, in one place, plus the wiring between stores:
// a store never reaches for another one, App composes them and hands each
// what it needs through properties and signals.
QtObject {
  id: app

  property string backendDir: ""
  property bool panelOpen: false   // the panel is open; Panel.qml binds it to its `opened`

  readonly property NavigationStore nav: NavigationStore {}

  readonly property ProjectStore projects: ProjectStore {
    backendDir: app.backendDir
    dropdownQuery: app.nav.dropdownQuery
    onSelected: function(project) {
      app.nav.viewMode = "board"
      app.nav.resetSearch()
      app.graph.graphCursor = ""
      app.extras.reset()
      app.board.resetArchive()
      app.board.reset()
      app.board.fetchBoard()
      app.docs.reset()
      app.memories.resetMemories()
      app.milestones.reset()
    }
    onCleared: {
      app.nav.viewMode = "board"
      app.board.resetArchive()
      app.board.reset()
      app.graph.graphCursor = ""
      app.extras.reset()
      app.docs.reset()
      app.memories.resetMemories()
      app.milestones.reset()
    }
    onChosen: app.deleter.lastSnapshot = ""
    onOpened: {
      app.nav.dropdownOpen = false
      app.nav.dropdownQuery = ""
      app.deleter.onPanelOpened()
    }
  }

  readonly property BoardStore board: BoardStore {
    backendDir: app.backendDir
    project: app.projects.selectedProject
    dbPath: app.projects.watchedDbPath
    panelOpen: app.panelOpen
    jobRunning: app.milestones.jobState === "running" && app.milestones.jobVisible
    extrasLoading: app.extras.extrasLoading
    viewMode: app.nav.viewMode
    searchQuery: app.nav.searchQuery
    onErrored: function(message) { app.projects.loadError = message }
    onRefetched: app.extras.fetchExtras()
  }

  // The extras follow the board: same triggers, one extra read-only unlit call.
  // They never feed the board back -- the blocker rows and the graph keep
  // reading BoardStore's own issue map.
  readonly property ExtrasStore extras: ExtrasStore {
    project: app.projects.selectedProject
    cardMap: app.board.cardMap
    issueMap: app.board.issueMap
    viewMode: app.nav.viewMode
    searchQuery: app.nav.searchQuery
    onStatusToggled: {
      app.nav.cursorIndex = 0
      app.nav.scrollOnCursor = false
    }
  }

  readonly property DocumentsStore docs: DocumentsStore {
    backendDir: app.backendDir
    project: app.projects.selectedProject
  }

  readonly property MemoriesStore memories: MemoriesStore {
    backendDir: app.backendDir
    project: app.projects.selectedProject
    viewMode: app.nav.viewMode
    searchQuery: app.nav.searchQuery
    onTypeToggled: {
      app.nav.cursorIndex = 0
      app.nav.scrollOnCursor = false
    }
  }

  // Tidying the notes never imports the memories store: App hands it the
  // project and refetches the listing when notes were written or put back.
  readonly property TidyStore tidy: TidyStore {
    backendDir: app.backendDir
    project: app.projects.selectedProject
    shown: app.panelOpen && app.nav.section === "memories"
    onNotesChanged: app.memories.fetchMemories()
  }

  // The milestone store never imports the board store: the number of cards the
  // board knows about is handed in, and its refresh request is routed here.
  readonly property MilestoneStore milestones: MilestoneStore {
    backendDir: app.backendDir
    project: app.projects.selectedProject
    cardCount: Object.keys(app.board.cardMap).length
    onBoardRefreshRequested: app.board.fetchBoard()
  }

  // The run store never imports the project or board store: App hands it the
  // registry's roots and names in registry order, the selected project's root
  // path (never the project object), the open project's card id -> title map
  // (titles, from the board's cardMap), the panel-open flag that starts and
  // stops its watch, the run history's pages flattened root by root and the
  // run titles' map.
  readonly property RunStore runs: RunStore {
    backendDir: app.backendDir
    projectRoots: app.projects.projects.map(function(p) { return { root: p.root_path, name: p.name } })
    project: app.projects.selectedProject ? app.projects.selectedProject.root_path : ""
    titles: {
      var map = app.board.cardMap || {}
      var out = {}
      var ids = Object.keys(map)
      for (var i = 0; i < ids.length; i++) {
        var card = map[ids[i]]
        if (card && typeof card.title === "string") out[ids[i]] = card.title
      }
      return out
    }
    active: app.panelOpen
    searchQuery: app.nav.searchQuery
    historyRuns: {
      var byProject = app.runHistory.historyByProject
      var roots = Object.keys(byProject)
      var out = []
      for (var i = 0; i < roots.length; i++) {
        var entry = byProject[roots[i]]
        if (entry !== null && typeof entry === "object" && Compat.isArray(entry.runs)) out = out.concat(entry.runs)
      }
      return out
    }
    titlesByRoot: app.runTitles.titlesByRoot
    onRunFilterToggled: {
      app.nav.cursorIndex = 0
      app.nav.scrollOnCursor = false
    }
    onProjectFilterToggled: {
      app.nav.cursorIndex = 0
      app.nav.scrollOnCursor = false
    }
    // The board database is in WAL mode and a running `unlit run` holds it
    // open, so the cards it writes may not touch the file the board watches.
    onRunsNudged: app.board.noteChange()
    onSnapshotReplied: function(root, outcome, previousRuns, runs) {
      if (outcome === "ok") app.runControl.settleAfterSnapshot()
      app.runAlerts.snapshotReplied(root, outcome, previousRuns, runs)
    }
  }

  // The run controls never import the run store: App hands them the backend
  // directory, the open project's root, the panel-open flag and the run list,
  // settles their requests on each ok snapshot reply, routes their
  // refreshRequested to the run store, their runSettingsSaveFailed to the
  // dispatch's dispatchSaveFailed and their runSettingsLoaded to the
  // dispatch's dispatchSettingsReplied.
  readonly property RunControlStore runControl: RunControlStore {
    backendDir: app.backendDir
    project: app.runs.project
    active: app.panelOpen
    runs: app.runs.runs
    onRefreshRequested: function(roots) {
      if (roots === "all") app.runs.refresh()
      else app.runs.requestSnapshot(roots)
    }
    onRunSettingsSaveFailed: function(root, patch) { app.runDispatch.dispatchSaveFailed(root, patch) }
    onRunSettingsLoaded: function(root, settings) { app.runDispatch.dispatchSettingsReplied(root, settings) }
  }

  // The run alerts never import the run store: App hands them the panel-open
  // flag, the registry and the run titles' map, and routes every project's
  // snapshot reply (runs.snapshotReplied) here.
  readonly property RunAlertsStore runAlerts: RunAlertsStore {
    active: app.panelOpen
    projectRoots: app.runs.projectRoots
    titlesByRoot: app.runTitles.titlesByRoot
  }

  // The run titles never import the run or board store: App hands them the
  // backend directory, the panel-open flag, the registry, the open project's
  // root and card map and the run list. App routes no signal from them.
  readonly property RunTitlesStore runTitles: RunTitlesStore {
    backendDir: app.backendDir
    active: app.panelOpen
    projectRoots: app.runs.projectRoots
    openRoot: app.runs.project
    openCardMap: app.board.cardMap
    runs: app.runs.runs
  }

  // The run history never imports the run store: App hands it the backend
  // directory, the panel-open flag, the run store's per-project snapshot, its
  // chip and its finished rows. App routes no signal from it.
  readonly property RunHistoryStore runHistory: RunHistoryStore {
    backendDir: app.backendDir
    active: app.panelOpen
    snapshotByProject: app.runs.runsByProject
    runFilter: app.runs.runFilter
    finishedState: app.runs.finishedState
    finishedAge: app.runs.finishedAge
  }

  // The dispatch never imports the run store or run control: App hands it the
  // backend directory, the open project's root, the registry, the panel-open
  // flag, the run list and the open project's run settings from run control,
  // routes its refreshRequested to the run store, its noticeRequested to run
  // control's flash, and its runSettingsWanted and runSettingsSaveRequested
  // to run control's loadRunSettings and saveRunSettings.
  readonly property RunDispatchStore runDispatch: RunDispatchStore {
    backendDir: app.backendDir
    project: app.runs.project
    active: app.panelOpen
    runs: app.runs.runs
    runSettings: app.runControl.runSettingsOf(app.runs.project)
    projectRoots: app.runs.projectRoots
    onRefreshRequested: function(roots) {
      if (roots === "all") app.runs.refresh()
      else app.runs.requestSnapshot(roots)
    }
    onNoticeRequested: function(text) { app.runControl.flash(text) }
    onRunSettingsWanted: function(root) { app.runControl.loadRunSettings(root) }
    onRunSettingsSaveRequested: function(root, patch) { app.runControl.saveRunSettings(root, patch) }
  }

  // The live output store never imports the run store: App hands it the
  // selected run (normalized, from the run store's snapshot), the attempt or
  // step Run detail shows (selectedAttempt) and the two presence flags --
  // the panel open and the view mode "run" -- and routes its snapshot
  // request to the run store's refreshLogs.
  readonly property RunOutputStore runOutput: RunOutputStore {
    backendDir: app.backendDir
    active: app.panelOpen
    inRunDetail: app.nav.viewMode === "run"
    run: app.runs.runById(app.runs.selectedRunId)
    selection: app.runs.selectedAttempt
    onSnapshotWanted: app.runs.refreshLogs()
  }

  // The output of the steps at work, for Run detail's "Now" box, whatever the
  // user has opened below it: one follower per step, at most three, and none
  // for the step `runOutput` follows already.
  readonly property var nowSteps: app.panelOpen && app.nav.viewMode === "run"
    ? RunPage.liveSteps(app.runs.runById(app.runs.selectedRunId), 3) : []
  readonly property RunOutputStore nowOutput0: NowOutput { at: 0 }
  readonly property RunOutputStore nowOutput1: NowOutput { at: 1 }
  readonly property RunOutputStore nowOutput2: NowOutput { at: 2 }
  component NowOutput: RunOutputStore {
    property int at: 0
    backendDir: app.backendDir
    active: app.panelOpen
    inRunDetail: app.nav.viewMode === "run"
    run: app.runs.runById(app.runs.selectedRunId)
    selection: {
      var step = app.nowSteps[at] || null
      return step !== null && app.isSelected(step) ? null : step
    }
  }
  function isSelected(step) {
    var s = app.runs.selectedAttempt
    return !!s && s.card_id === step.card_id && s.phase === step.phase && s.attempt === step.attempt
  }
  // The text a step at work has written so far; "" when none follows it.
  function nowTextOf(step) {
    if (!step) return ""
    if (app.isSelected(step)) return app.runOutput.liveText
    var all = [app.nowOutput0, app.nowOutput1, app.nowOutput2]
    for (var i = 0; i < all.length; i++) {
      var k = all[i].followKey
      if (k && k.card_id === step.card_id && k.phase === step.phase && k.attempt === step.attempt) return all[i].liveText
    }
    return ""
  }

  readonly property GraphStore graph: GraphStore {
    cardRoots: app.board.cardRoots
    issueMap: app.board.issueMap
  }

  readonly property ProjectDeleteStore deleter: ProjectDeleteStore {
    backendDir: app.backendDir
    projects: app.projects
    onRequested: app.nav.dropdownOpen = false
    onDeleted: app.nav.cursorIndex = 0
  }
}
