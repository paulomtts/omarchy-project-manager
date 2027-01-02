import QtQuick
import qs.Commons
import "../../core/domain/board.js" as Board
import "../../core/domain/runs.js" as Runs
import "../../core/domain/runPage.js" as RunPage
import "../components/runGlyphs.js" as RunGlyphs
import "../components/runControlFacts.js" as ControlFacts
import "../components" as UI
import "../theme" as T
import "../../core/domain/compat.js" as Compat

// One unlit run (the "run" view), for three questions: how far is it, what
// happens now, does anything need me. All of it is RunPage's reading of the
// run's `unlit status` and events, never of an unlit card's status.
//
// Top to bottom: the run's title and state, with Details (app.runs.detailsShown)
// for its ids, branches and lease; one progress bar with a piece per card, the
// count and the time; the "Now" box (RunPage.now), which says the steps at work
// with their last lines of output, or why the run stopped, and holds
// StopReasonBlock: its buttons always, its full text under Details; the run's
// controls; then the cards by story, a row each, all bars on one scale, and the
// integrate step last. Bases and Base rows follow when unlit has them.
//
// app.runs.openCardId is the one open card: its steps and the two tabs
// (app.runs.detailTab) sit right under its row. Output shows ONE selected
// attempt or step. While app.runOutput's followStatus is connecting, following,
// ended or error it is live: app.runOutput's text in a TailScroll under a live /
// ended label, closed by an end line once ended, and no Refresh. Otherwise it
// is the selection's `unlit logs` snapshot labelled with its age, with Refresh.
// Events is the run's whole timeline, so with no card open it is still offered,
// at the end of the page. Steps that only keep the books show when they fail.
//
// Titles come from the run's own project map in app.runTitles, without their
// codes; the code and the id show in the open card. unlit's board only
// says which cards it has closed and holds the card Relaunch opens. The screen owns no
// state; a run outside the open project shows no note, and its Open card and
// Relaunch are disabled with the reason. Times are read against the clock when
// a logs reply lands or a snapshot replaces the runs (every few seconds while a
// run is running): no timer.
Column {
  id: screen
  objectName: "runDetailView"

  property var app
  property var navigator
  property var theme: T.Theme {}

  // The panel scrolls; Panel wires this like every other screen's.
  signal revealRequested(var item)
  // The run's Cancel was clicked. Cancelling needs a typed confirmation, which
  // is the owner's to ask for; nothing here cancels a run.
  signal cancelRequested(string runId)
  // The run's Close was clicked. Closing (unlit's reset) asks first, in a
  // dialog that is the owner's; nothing here resets a run.
  signal closeRequested(string runId)

  readonly property var run: screen.runById(screen.app.runs.runs, screen.app.runs.selectedRunId)
  readonly property var tree: Runs.runTree(screen.run)
  readonly property string runState: Runs.runState(screen.run)
  readonly property var page: RunPage.model(screen.run, screen.nowMs)
  readonly property var nowEntries: screen.run ? RunPage.now(screen.run, screen.page, screen.titleOf) : []
  readonly property string openCardId: screen.app.runs.openCardId
  // The rows the keyboard walks, and where its cursor is.
  readonly property var rows: RunPage.rows(screen.run, screen.openCardId)
  // Where the open card keeps its tabs; null while no card is open.
  property Item openSlot: null
  // The run's project titles map (titlesOfRun); {} without app.runTitles.
  readonly property var titles: Runs.titlesOfRun(screen.run, screen.app.runTitles ? screen.app.runTitles.titlesByRoot : null)
  readonly property var selection: screen.app.runs.selectedAttempt
  // Re-read whenever a logs reply lands or a snapshot replaces the runs.
  readonly property real nowMs: screen.app.runs.logsFetchedMs >= 0 && screen.app.runs.runs ? Date.now() : 0
  readonly property var stopReport: Runs.stopReport(screen.run)
  readonly property bool inOpenProject: screen.belongsTo(screen.run, screen.app.runs.project)
  readonly property var stopNoteFound: screen.noteOf(screen.run, screen.stopReport, screen.inOpenProject)
  readonly property var stopNote: screen.stopNoteFound.note
  readonly property string stopNoteCardId: screen.stopNoteFound.cardId
  // The rows the store holds; 0 when `events` is not an array.
  readonly property int eventsHeld: Compat.isArray(screen.app.runs.events) ? screen.app.runs.events.length : 0
  // app.runOutput, or null when the app has none.
  readonly property var ro: screen.app.runOutput || null
  // ro's followStatus; "idle" without ro or for anything it does not name.
  readonly property string followStatus: {
    var f = screen.ro ? screen.ro.followStatus : "idle"
    return ["connecting", "following", "ended", "error", "unsupported"].indexOf(f) >= 0 ? f : "idle"
  }
  // The pane presents ro (live mode) rather than the snapshot.
  readonly property bool live: ["connecting", "following", "ended", "error"].indexOf(screen.followStatus) >= 0

  visible: screen.app.nav.viewMode === "run"
  spacing: Style.space(6)

  function runById(list, id) {
    if (!list || typeof id !== "string" || id === "") return null
    for (var i = 0; i < list.length; i++) {
      if (list[i] && list[i].id === id) return list[i]
    }
    return null
  }

  // "Run <id> · Milestone M3 · prefix m3 · base master · lease pid 4121 live"; empty parts
  // are left out, and a run without a lease says so.
  function metaText(run) {
    if (!run) return ""
    var parts = []
    if (typeof run.id === "string" && run.id !== "") parts.push("Run " + run.id)
    if (typeof run.milestone_id === "string" && run.milestone_id !== "") parts.push("Milestone " + run.milestone_id)
    if (typeof run.branch_prefix === "string" && run.branch_prefix !== "") parts.push("prefix " + run.branch_prefix)
    if (typeof run.base_branch === "string" && run.base_branch !== "") parts.push("base " + run.base_branch)
    var lease = run.lease
    if (lease !== null && typeof lease === "object") {
      var pid = lease.pid === undefined || lease.pid === null || lease.pid === "" ? "" : " pid " + lease.pid
      parts.push("lease" + pid + (lease.live === true ? " live" : " not live"))
    } else {
      parts.push("no lease")
    }
    return parts.join(" · ")
  }

  // The unlit card behind an id on the open board, or null. Own keys only, so
  // "__proto__" is no card.
  function cardOf(id) {
    var map = screen.app.board ? screen.app.board.cardMap : null
    if (!map || typeof id !== "string" || id === "") return null
    return Object.prototype.hasOwnProperty.call(map, id) ? map[id] : null
  }

  // The card's title in the run's map (cardTitle), else "…" and the id's last
  // 8 characters (all of a shorter one); "" for a non-string or empty id.
  function nameOf(id) {
    var title = Runs.cardTitle(id, screen.run, screen.titles)
    if (title !== "") return title
    return typeof id === "string" && id !== "" ? "…" + id.slice(-8) : ""
  }

  // " · merged" for a card the open board has closed since; "" otherwise.
  function closedText(id) {
    var card = screen.cardOf(id)
    return card && Board.isClosedStatus(card.status) ? " · " + card.status : ""
  }

  // Opens a card from the "Now" box and brings its steps into view.
  function showCard(id) {
    if (screen.openCardId !== id) screen.app.runs.toggleCard(id)
    screen.app.nav.scrollOnCursor = true
    screen.app.nav.cursorIndex = screen.indexOfRow("card", id)
    Qt.callLater(function() { if (screen.openSlot) screen.revealRequested(screen.openSlot.parent) })
  }

  // A card's title without its code; the integrate step's own words.
  function titleOf(id) {
    return id === RunPage.INTEGRATE ? RunPage.INTEGRATE_TITLE : RunPage.plainTitle(screen.nameOf(id))
  }

  function colorOf(state) {
    return state === "escalated" || state === "dead" ? screen.theme.urgent
      : state === "done" ? screen.theme.accent
      : state === "running" ? screen.theme.levelStory
      : state === "parked" ? screen.theme.warn : screen.theme.dim
  }

  function isUrgent(status) {
    var s = Runs.glyphStateOf(status)
    return s === "escalated" || s === "dead"
  }

  // A card's mark: a full circle at work, an empty one still to come. Done and
  // paused have marks of their own here: the shared glyphs for them come from a
  // colour font, which would not take the theme's colours.
  function markOf(state) {
    return state === "running" ? "●" : state === "waiting" ? "○" : state === "done" ? "✓"
      : state === "parked" ? "\uF04C" : RunGlyphs.glyphOf(state)
  }

  // What stands at the right end of a card's row.
  function timeOf(card) {
    if (card.ms > 0) return RunPage.timeText(card.ms)
    return card.state !== "waiting" ? "" : screen.runState === "running" ? "waits" : "not started"
  }

  // "build, try 2 · stopped without a result · 30 min"
  function stepText(step) {
    var parts = [RunPage.stepWord(step.phase) + (!step.step && (step.of > 1 || step.attempt < 1)
      ? ", try " + (step.attempt > 0 ? step.attempt : "?") : "")]
    if (step.status !== "") parts.push(RunPage.tryWord(step.status))
    var time = step.ms > 0 ? RunPage.timeText(step.ms) : ""
    if (time !== "") parts.push(time)
    return parts.join(" · ")
  }

  function syntheticText(entry) {
    var glyph = RunGlyphs.glyphOf(Runs.glyphStateOf(entry.status))
    return (glyph !== "" ? glyph + " " : "") + entry.label + " " + (entry.status !== "" ? entry.status : "not started")
  }

  // A step row is selected by a step selection of its card and phase; an
  // attempt row by an attempt selection of its card, phase and number.
  function isSelected(cardId, phase, attempt, step) {
    var s = screen.selection
    if (!s || s.card_id !== cardId || s.phase !== phase) return false
    return step === true ? s.step === true : s.step !== true && s.attempt === attempt
  }

  function indexOfRow(section, id) {
    for (var i = 0; i < screen.rows.length; i++)
      if (screen.rows[i].section === section && screen.rows[i].id === id) return i
    return -1
  }

  // The last lines a step at work has written. An agent writes only when it
  // ends, which the line says rather than leaving the box looking stuck.
  function outputOf(entry) {
    if (!entry || entry.step === null || !screen.app.nowTextOf) return ""
    var lines = RunPage.usefulLines(screen.app.nowTextOf(entry.step), 2)
    if (lines.length > 0) return lines.join("\n")
    return entry.step.step ? "No output yet" : "No output yet: this step writes when it ends"
  }

  // The finished run's summary, one line each; [] for any other.
  function summary() {
    if (screen.runState !== "done") return []
    var out = []
    var again = RunPage.retries(screen.page, screen.titleOf)
    out.push(again.length === 0 ? "Every card went well on its first try." : "More than one try: " + again.join("; "))
    var branch = RunPage.branchToMerge(screen.run)
    if (branch !== "") out.push("Branch to merge: " + branch)
    return out
  }

  // The snapshot's label: its age (and "last 200 lines" when cut),
  // "loading…" before the first reply, "" otherwise or with no selection.
  function outputAge() {
    var store = screen.app.runs
    if (!screen.selection) return ""
    if (store.logsFetchedMs > 0) {
      var age = Runs.snapshotAgeText(store.logsFetchedMs, screen.nowMs)
      var line = age !== "" ? "snapshot " + age + " ago" : "snapshot"
      return store.logsTruncated ? line + " · last 200 lines" : line
    }
    return store.logsLoading ? "loading…" : ""
  }

  // "Output · build, try 2"; the open card's row above says whose it is.
  function outputHeading() {
    var s = screen.selection
    if (!s) return "Output"
    return "Output · " + RunPage.stepWord(s.phase)
      + (s.step === true ? "" : s.attempt > 0 ? ", try " + s.attempt : " (newest)")
  }

  // A string field of ro; "" without ro or when it is not a string.
  function roText(key) {
    var v = screen.ro ? screen.ro[key] : ""
    return typeof v === "string" ? v : ""
  }

  // The end statuses drawn urgent, with the escalated glyph.
  function endIsUrgent(end) {
    return end === "gate_failed" || end === "schema_invalid" || end === "harness_error"
  }

  // The pane's status line: live or waiting, ended with its status (or ro's
  // sentence for an end without one), the unsupported sentence before the
  // snapshot's label, or the snapshot's label. "" with no selection and for a
  // follow error, which runOutputError states.
  function statusLabel() {
    if (!screen.selection) return ""
    var f = screen.followStatus
    var running = RunGlyphs.glyphOf("running")
    if (f === "connecting" || (f === "following" && screen.ro.hasOutput !== true)) return running + " live · waiting for output"
    if (f === "following") return running + " live"
    if (f === "error") return ""
    if (f === "ended") {
      var end = screen.roText("endStatus")
      if (end === "") return screen.roText("followError")
      return (screen.endIsUrgent(end) ? RunGlyphs.glyphOf("escalated") + " " : "") + "ended · " + end
    }
    var age = screen.outputAge()
    if (f !== "unsupported") return age
    var sentence = screen.roText("followError")
    return sentence !== "" && age !== "" ? sentence + " · " + age : sentence + age
  }

  // The status line is drawn urgent: an ended attempt with an urgent status.
  function statusUrgent() {
    return !!screen.selection && screen.followStatus === "ended" && screen.endIsUrgent(screen.roText("endStatus"))
  }

  // The live list's rows: the source text's lines (an ended step's landed
  // snapshot, else ro's liveText; no trailing empty row), then the end line
  // once ro has ended with a status. [] with no selection or outside live mode.
  function liveRows() {
    if (!screen.selection || !screen.live) return []
    var store = screen.app.runs
    var ended = screen.followStatus === "ended"
    var source = ended && screen.selection.step === true && store.logsFetchedMs > 0
      ? store.logsText : screen.roText("liveText")
    var rows = typeof source === "string" && source !== "" ? source.split("\n") : []
    if (rows.length > 0 && rows[rows.length - 1] === "") rows.pop()
    var end = screen.roText("endStatus")
    if (ended && end !== "") rows.push("— ended: " + end + " —")
    return rows
  }

  // Safe reads by position: a Repeater may still bind a delegate once while
  // the page it came from shrinks under it.
  readonly property var noCard: ({ id: "", state: "waiting", parts: { plan: 0, build: 0, review: 0, test: 0 },
                                   ms: 0, tries: 1, steps: [], opens: null })
  function storyAt(i) { return screen.page.stories[i] || ({ id: "", other: false, state: "waiting", done: 0, cards: [] }) }
  function syntheticAt(k) { return screen.otherWork[k] || ({ id: "", label: "", status: "" }) }
  // The orchestrator's rows but Integrate, which is the cards' last row.
  readonly property var otherWork: screen.tree.synthetic.filter(function(e) {
    return e.id !== RunPage.INTEGRATE || screen.page.integrate === null
  })

  // A control button, by its UI name: pause and resume go straight to the
  // store, cancel and close only ask the owner (cancelRequested,
  // closeRequested). relaunch takes the stop block's path (relaunch); the
  // controls here never show it.
  function requestControl(action) {
    var id = ControlFacts.runIdOf(screen.run)
    if (id === "") return
    if (action === "cancel") screen.cancelRequested(id)
    else if (action === "close") screen.closeRequested(id)
    else if (action === "relaunch") screen.relaunch()
    else screen.app.runControl.control(action, id)
  }

  // The run is in the open project: both roots are non-empty and equal, the
  // open one with trailing "/" removed as runs are tagged.
  function belongsTo(run, openRoot) {
    if (typeof openRoot !== "string" || openRoot === "") return false
    if (!run || run.project === null || typeof run.project !== "object") return false
    var root = run.project.root
    return typeof root === "string" && root !== "" && root === Runs.withProject({}, openRoot, "").project.root
  }

  // unlit's note on the stopped run, {note, cardId}: from the report's card, else
  // from the milestone card; {null, ""} outside the open project or without
  // an extras store.
  function noteOf(run, report, inProject) {
    var none = { note: null, cardId: "" }
    var extras = screen.app.extras
    if (!inProject || !extras || !report || !run) return none
    if (report.cardId !== "") {
      var onCard = Runs.stopComment(extras.commentsFor(report.cardId), run.id)
      if (onCard !== null) return { note: onCard, cardId: report.cardId }
    }
    if (typeof run.milestone_id === "string" && run.milestone_id !== "") {
      var onMilestone = Runs.stopComment(extras.commentsFor(run.milestone_id), run.id)
      if (onMilestone !== null) return { note: onMilestone, cardId: run.milestone_id }
    }
    return none
  }

  // A dead run's last heartbeat age without "ago"; "" otherwise or unparseable.
  function heartbeatAgeOf(report) {
    if (!report || report.state !== "dead") return ""
    return Runs.snapshotAgeText(Date.parse(report.heartbeatAt), screen.nowMs)
  }

  // Relaunch shows for a run with a relaunch target that cannot be resumed,
  // or whose last resume unlit refused with a type relaunching answers.
  function offersRelaunch(run, report) {
    if (!report || report.relaunch === null || typeof report.relaunch !== "object") return false
    if (!Runs.controls(run).resume.enabled) return true
    var control = screen.app.runControl
    return control.lastControlErrorRunId === run.id && Runs.offersRelaunch({ type: control.lastControlErrorType })
  }

  // Opens the dispatch on the relaunch target's card; a card no longer on the
  // board opens nothing and flashes why.
  function relaunch() {
    var report = screen.stopReport
    if (!report || report.relaunch === null || typeof report.relaunch !== "object") return
    var card = screen.cardOf(report.relaunch.cardId)
    if (card === null) {
      screen.app.runControl.flash("The card to relaunch is no longer on the board")
      return
    }
    screen.app.runDispatch.relaunchOpenFor(card, screen.app.board.cardMap, report.relaunch)
  }

  UI.ListStatus {
    objectName: "runDetailMissing"
    theme: screen.theme
    width: parent.width
    empty: !screen.run
    emptyText: "This run is no longer in the snapshot"
  }

  Column {
    objectName: "runDetailBody"
    width: parent.width
    spacing: Style.space(10)
    visible: !!screen.run

    Row {
      width: parent.width
      spacing: Style.space(10)

      // Takes the width the others leave and elides, so they stay on the row.
      UI.ThemedText {
        objectName: "runDetailTitle"
        variant: "heading"
        theme: screen.theme
        width: Math.max(0, parent.width - detailState.width - detailsButton.width - parent.spacing * 2)
        text: Runs.runTitle(screen.run, screen.titles)
        elide: Text.ElideRight
      }

      UI.ThemedText {
        id: detailState
        objectName: "runDetailState"
        variant: "heading"
        theme: screen.theme
        text: (screen.markOf(screen.runState) !== "" ? screen.markOf(screen.runState) + " " : "") + RunPage.stateWord(screen.runState)
        color: screen.colorOf(screen.runState)
      }

      UI.ActionButton {
        id: detailsButton
        objectName: "runDetailsButton"
        theme: screen.theme
        text: screen.app.runs.detailsShown ? "Hide details" : "Details"
        tooltipText: screen.metaText(screen.run)
        onClicked: screen.app.runs.toggleDetails()
      }
    }

    UI.ThemedText {
      objectName: "runDetailMeta"
      variant: "caption"
      theme: screen.theme
      width: parent.width
      visible: screen.app.runs.detailsShown && text !== ""
      text: screen.metaText(screen.run)
      wrapMode: Text.WordWrap
    }

    // One piece per card, in the order of the rows below.
    Row {
      id: progress
      objectName: "runProgress"
      width: parent.width
      spacing: Style.space(3)
      visible: screen.page.total > 0

      Repeater {
        model: screen.page.cards.length
        delegate: Rectangle {
          required property int index
          readonly property var card: screen.page.cards[index] || screen.noCard
          readonly property string state: card.state
          objectName: "runProgress" + index
          width: Math.max(1, (progress.width - (screen.page.total - 1) * progress.spacing) / screen.page.total)
          height: Style.space(8)
          radius: Style.space(2)
          color: state === "waiting" || state === "cancelled" ? Qt.alpha(screen.theme.foreground, 0.15) : screen.colorOf(state)
          opacity: state === "running" ? pulse.level : 1
        }
      }
    }

    Item {
      width: parent.width
      height: progressText.height
      visible: screen.page.total > 0

      UI.ThemedText {
        id: progressText
        objectName: "runProgressText"
        variant: "small"
        theme: screen.theme
        text: RunPage.doneText(screen.page)
      }

      UI.ThemedText {
        objectName: "runClockText"
        variant: "small"
        theme: screen.theme
        anchors.right: parent.right
        width: Math.min(implicitWidth, parent.width - progressText.width - Style.space(12))
        text: RunPage.clockText(screen.run, screen.page, screen.nowMs, screen.app.runs.runEndedAt)
        color: screen.theme.dim
        elide: Text.ElideRight
      }
    }

    // What happens now, or what needs the user.
    Rectangle {
      id: nowBox
      objectName: "runNow"
      readonly property bool urgent: screen.nowEntries.some(function(e) { return e.urgent })
      width: parent.width
      height: nowColumn.height + Style.space(20)
      radius: Style.cornerRadius
      color: urgent ? Qt.alpha(screen.theme.urgent, 0.08) : "transparent"
      border.width: 1
      border.color: urgent ? screen.theme.urgent : screen.colorOf(screen.runState)

      Column {
        id: nowColumn
        x: Style.space(12)
        y: Style.space(10)
        width: parent.width - 2 * x
        spacing: Style.space(10)

        Repeater {
          model: screen.nowEntries.length
          delegate: NowEntry {}
        }

        Repeater {
          model: screen.summary()
          delegate: UI.ThemedText {
            required property string modelData
            required property int index
            objectName: "runSummary" + index
            theme: screen.theme
            width: nowColumn.width
            text: modelData
            wrapMode: Text.WordWrap
          }
        }

        UI.StopReasonBlock {
          objectName: "runDetailStop"
          width: parent.width
          theme: screen.theme
          folded: !screen.app.runs.detailsShown
          // Folded and with no button it has nothing to show, and no room to take.
          visible: hasReport && (!folded || stepsShown || openShown || relaunchOffered)
          stepsShown: stepsOf !== ""
          readonly property string stepsOf: screen.nowEntries.length > 0 && screen.nowEntries[0].urgent ? screen.nowEntries[0].cardId : ""
          onStepsRequested: screen.showCard(stepsOf)
          report: screen.stopReport
          note: screen.stopNote
          heartbeatAge: screen.heartbeatAgeOf(screen.stopReport)
          openCardId: screen.stopReport && screen.stopReport.cardId !== "" ? screen.stopReport.cardId : screen.stopNoteCardId
          openCardReason: screen.inOpenProject ? "" : "Open this run's project to open its card"
          relaunchOffered: screen.offersRelaunch(screen.run, screen.stopReport)
          relaunchReason: screen.inOpenProject ? "" : "Open this run's project to relaunch it"
          onOpenCardRequested: function(id) { if (screen.navigator) screen.navigator.openCard(id) }
          onRelaunchRequested: screen.relaunch()
        }
      }
    }

    UI.RunControls {
      objectName: "runDetailControls"
      width: parent.width
      theme: screen.theme
      run: screen.run
      pendingAction: ControlFacts.pendingOf(screen.app.runControl.pending, screen.run)
      waiting: ControlFacts.waitingOf(screen.app.runControl.stillWaiting, screen.run)
      waitingText: screen.app.runControl.stillWaitingText
      errorText: ControlFacts.errorOf(screen.app.runControl.lastControlError, screen.app.runControl.lastControlErrorRunId, screen.run)
      wholeRun: false
      showButtons: true
      // The stop block has this run's Relaunch, gated by offersRelaunch.
      relaunchShown: false
      onActionRequested: function(action) { screen.requestControl(action) }
    }

    // The key of the bars.
    Flow {
      objectName: "runBarKey"
      width: parent.width
      spacing: Style.space(16)
      visible: screen.page.scaleMs > 0

      Repeater {
        model: RunPage.PARTS
        delegate: Row {
          required property string modelData
          spacing: Style.space(6)
          Rectangle {
            width: Style.space(10); height: width; radius: Style.space(2)
            anchors.verticalCenter: parent.verticalCenter
            color: screen.partColor(parent.modelData)
          }
          UI.ThemedText { variant: "caption"; theme: screen.theme; text: parent.modelData }
        }
      }

      UI.ThemedText { variant: "caption"; theme: screen.theme; text: "longer bar = more time" }
    }

    Repeater {
      model: screen.page.stories.length
      delegate: StoryBlock {}
    }

    Loader {
      active: screen.page.integrate !== null
      visible: active
      width: parent.width
      sourceComponent: CardBlock { card: screen.page.integrate || screen.noCard; key: "Integrate" }
    }

    Repeater {
      model: screen.otherWork.length
      delegate: SyntheticRow {}
    }

    // Home of the tabs while no card is open.
    Item {
      id: pageSlot
      width: parent.width
      height: screen.openSlot === null ? tabs.height : 0
      visible: height > 0
    }

    // The tabs are one item that moves to the open card, so the output keeps
    // its scroll place while rows around it come and go.
    Column {
      id: tabs
      objectName: "runTabsArea"
      parent: screen.openSlot || pageSlot
      width: parent ? parent.width : 0
      spacing: Style.space(6)

      UI.ChipRow {
        objectName: "runTabs"
        width: parent.width
        theme: screen.theme
        chipPrefix: "runTab"
        active: screen.openCardId === "" && screen.app.runs.detailTab === "output" ? "" : screen.app.runs.detailTab
        // With no card open there is no output to offer, and Events again closes it.
        model: (screen.openCardId === "" ? [] : [{ id: "output", label: "Output" }])
          .concat([{ id: "events", label: "Events", count: screen.eventsHeld + screen.app.runs.eventsDropped }])
        onChosen: function(id) {
          screen.app.runs.setDetailTab(id === "events" && screen.openCardId === "" && screen.app.runs.detailTab === "events" ? "output" : id)
        }
      }

      Column {
        objectName: "runOutputPane"
        width: parent.width
        spacing: Style.space(4)
        visible: screen.app.runs.detailTab === "output" && screen.openCardId !== ""

        Row {
          width: parent.width
          spacing: Style.space(10)

          UI.ThemedText {
            id: outputHeading
            objectName: "runOutputHeading"
            theme: screen.theme
            text: screen.outputHeading()
          }

          UI.ThemedText {
            objectName: "runOutputAge"
            variant: "caption"
            theme: screen.theme
            // Wraps within the room the heading and Refresh leave, so Refresh stays on screen.
            width: Math.min(implicitWidth, Math.max(Style.space(80), parent.width - outputHeading.width - outputRefresh.width - 2 * parent.spacing))
            wrapMode: Text.WordWrap
            visible: text !== ""
            text: screen.statusLabel()
            color: screen.statusUrgent() ? screen.theme.urgent : screen.theme.dim
          }

          UI.ActionButton {
            id: outputRefresh
            objectName: "runOutputRefresh"
            theme: screen.theme
            visible: !!screen.selection && !screen.live
            text: "Refresh"
            tooltipText: "Fetch this attempt's output again"
            onClicked: screen.app.runs.refreshLogs()
          }
        }

        UI.ThemedText {
          objectName: "runOutputNone"
          variant: "dim"
          theme: screen.theme
          visible: !screen.selection
          text: "No attempt selected"
        }

        // The snapshot's fetch error, or in live mode the follow's error.
        UI.ThemedText {
          objectName: "runOutputError"
          variant: "caption"
          theme: screen.theme
          width: parent.width
          visible: text !== ""
          text: !screen.selection ? ""
            : !screen.live ? screen.app.runs.logsError
            : screen.followStatus === "error" ? screen.roText("followError") : ""
          color: screen.theme.urgent
          wrapMode: Text.WordWrap
        }

        // The snapshot's neutral note (a step that records no output), never urgent.
        UI.ThemedText {
          objectName: "runOutputNote"
          variant: "dim"
          theme: screen.theme
          width: parent.width
          visible: text !== ""
          text: !!screen.selection && !screen.live && typeof screen.app.runs.logsNote === "string" ? screen.app.runs.logsNote : ""
          wrapMode: Text.WordWrap
        }

        UI.ThemedText {
          objectName: "runOutputEmpty"
          variant: "dim"
          theme: screen.theme
          visible: !!screen.selection && !screen.live && screen.app.runs.logsFetchedMs > 0
            && screen.app.runs.logsText === "" && !screen.app.runs.logsNote && screen.app.runs.logsError === ""
          text: "This step wrote no output"
        }

        // The snapshot. Read-only by nature: a Text, in the theme's font, never an editor.
        UI.ThemedText {
          objectName: "runOutputText"
          variant: "small"
          theme: screen.theme
          width: parent.width
          visible: !!screen.selection && !screen.live && text !== ""
          text: screen.app.runs.logsText
          textFormat: Text.PlainText
          wrapMode: Text.WrapAnywhere
        }

        // Live mode's text, one row per line, following its bottom; outside
        // live mode it has no rows and takes no room.
        UI.TailScroll {
          objectName: "runOutputTail"
          width: parent.width
          theme: screen.theme
          model: screen.liveRows()
          listName: "runOutputList"
          jumpName: "runOutputJump"

          rowDelegate: UI.ThemedText {
            id: outputRow
            required property var modelData
            required property int index

            objectName: "runOutputRow" + outputRow.index
            width: outputRow.ListView.view ? outputRow.ListView.view.width : 0
            variant: "small"
            theme: screen.theme
            text: outputRow.modelData
            textFormat: Text.PlainText
            wrapMode: Text.WrapAnywhere
          }
        }
      }

      UI.EventsPane {
        width: parent.width
        visible: screen.app.runs.detailTab === "events"
        theme: screen.theme
        rows: screen.app.runs.events
        filter: screen.app.runs.eventsFilter
        dropped: screen.app.runs.eventsDropped
        status: screen.app.runs.eventsStatus
        errorMessage: screen.app.runs.eventsError
        onFilterRequested: function(f) { screen.app.runs.eventsFilter = f }
        onAttemptRequested: function(card, phase, attempt) {
          screen.app.runs.selectAttempt(card, phase, attempt)
          screen.app.runs.setDetailTab("output")
        }
      }
    }

    // Why the last run key was refused, while that flash lasts.
    UI.ThemedText {
      objectName: "runDetailFlash"
      variant: "caption"
      theme: screen.theme
      width: parent.width
      visible: text !== ""
      text: screen.app.runControl.flashText
      wrapMode: Text.WordWrap
    }
  }

  function partColor(part) {
    return part === "plan" ? screen.theme.stepPlan : part === "build" ? screen.theme.stepBuild
      : part === "review" ? screen.theme.stepReview : screen.theme.stepTest
  }

  // The one animation of the page: what is at work breathes.
  UI.Pulse { id: pulse; running: screen.visible && screen.runState === "running" }

  component NowEntry: Column {
    id: nowEntry
    required property int index
    readonly property var entry: screen.nowEntries[nowEntry.index]
      || ({ cardId: "", title: "", right: "", sentence: "", urgent: false, step: null })
    readonly property string output: screen.outputOf(nowEntry.entry)

    width: nowColumn.width
    spacing: Style.space(4)

    Item {
      width: parent.width
      height: nowTitle.height

      UI.ThemedText {
        id: nowTitle
        objectName: "runNowTitle" + nowEntry.index
        theme: screen.theme
        width: Math.max(0, Math.min(implicitWidth, parent.width - nowRight.width - Style.space(12)))
        text: (nowEntry.entry.cardId !== "" && !nowEntry.entry.urgent ? "Now: " : "") + nowEntry.entry.title
        font.bold: true
        elide: Text.ElideRight
      }

      UI.ThemedText {
        id: nowRight
        objectName: "runNowRight" + nowEntry.index
        theme: screen.theme
        anchors.right: parent.right
        text: nowEntry.entry.right
        color: nowEntry.entry.urgent ? screen.theme.urgent : screen.theme.levelStory
      }
    }

    UI.ThemedText {
      objectName: "runNowSentence" + nowEntry.index
      theme: screen.theme
      width: parent.width
      visible: text !== ""
      text: nowEntry.entry.sentence
      color: nowEntry.entry.urgent ? screen.theme.urgent : screen.theme.foreground
      wrapMode: Text.WordWrap
    }

    UI.ActionButton {
      objectName: "runNowShow" + nowEntry.index
      theme: screen.theme
      // A stopped run has it beside its other buttons, in the block below.
      visible: nowEntry.entry.urgent && nowEntry.entry.cardId !== "" && (screen.stopReport === null || nowEntry.index > 0)
      text: "Show its steps"
      onClicked: screen.showCard(nowEntry.entry.cardId)
    }

    UI.ThemedText {
      objectName: "runNowOutput" + nowEntry.index
      variant: "small"
      theme: screen.theme
      width: parent.width
      visible: text !== ""
      text: nowEntry.output
      textFormat: Text.PlainText
      color: screen.theme.dim
      elide: Text.ElideRight
    }
  }

  component StoryBlock: Column {
    id: storyBlock
    required property int index
    readonly property var story: screen.storyAt(storyBlock.index)

    width: screen.width
    topPadding: Style.space(6)

    Item {
      objectName: "runStory" + storyBlock.index
      width: parent.width
      height: storyTitle.height + Style.space(4)

      UI.ThemedText {
        id: storyTitle
        objectName: "runStoryTitle" + storyBlock.index
        variant: "small"
        theme: screen.theme
        width: Math.max(0, parent.width - storyCount.width - Style.space(22))
        text: storyBlock.story.other ? "Other" : screen.titleOf(storyBlock.story.id)
        color: storyBlock.story.state === "escalated" ? screen.theme.urgent : screen.theme.dim
        elide: Text.ElideRight
      }

      UI.ThemedText {
        id: storyCount
        objectName: "runStoryCount" + storyBlock.index
        variant: "small"
        theme: screen.theme
        anchors.right: parent.right
        anchors.rightMargin: Style.space(10)
        text: storyBlock.story.done + " of " + storyBlock.story.cards.length
        color: screen.theme.dim
      }
    }

    Repeater {
      model: storyBlock.story.cards.length
      delegate: CardBlock {
        required property int index
        card: storyBlock.story.cards[index] || screen.noCard
        key: storyBlock.index + "_" + index
      }
    }
  }

  // One card's row and, while it is the open one, its steps and the tabs.
  component CardBlock: Column {
    id: block
    property var card: screen.noCard
    property string key: ""
    readonly property bool expanded: block.card.id !== "" && screen.openCardId === block.card.id

    width: screen.width

    function takeTabs() {
      if (block.expanded) screen.openSlot = slot
      else if (screen.openSlot === slot) screen.openSlot = null
    }
    onExpandedChanged: block.takeTabs()
    Component.onCompleted: block.takeTabs()
    Component.onDestruction: if (screen.openSlot === slot) screen.openSlot = null

    UI.ListRow {
      objectName: "runSubtask" + block.key
      width: parent.width
      theme: screen.theme
      index: screen.indexOfRow("card", block.card.id)
      cursorIndex: screen.app.nav.cursorIndex
      scrollOnCursor: screen.app.nav.scrollOnCursor
      hoverCursorShape: block.card.opens !== null ? Qt.PointingHandCursor : Qt.ArrowCursor
      onHovered: function(index) { if (screen.navigator) screen.navigator.hoverCursor(index) }
      onRevealRequested: function(item) { screen.revealRequested(item) }
      onActivated: screen.app.runs.toggleCard(block.card.id)

      Item {
        id: line
        width: parent.width
        height: Math.max(cardTitle.height, mark.height)

        UI.ThemedText {
          id: mark
          objectName: "runCardMark" + block.key
          theme: screen.theme
          width: Style.space(20)
          text: screen.markOf(block.card.state)
          color: screen.colorOf(block.card.state)
          opacity: block.card.state === "running" ? pulse.level : 1
        }

        UI.ThemedText {
          id: cardTitle
          objectName: "runSubtaskLabel" + block.key
          theme: screen.theme
          anchors.left: mark.right
          width: Math.max(0, Math.min(implicitWidth, bar.x - x - Style.space(12) - (note.visible ? note.width + Style.space(8) : 0)))
          text: screen.titleOf(block.card.id)
          font.bold: block.expanded
          color: block.card.state === "escalated" ? screen.theme.urgent
            : block.card.state === "waiting" ? screen.theme.dim : screen.theme.foreground
          elide: Text.ElideRight
        }

        UI.ThemedText {
          id: note
          objectName: "runCardNote" + block.key
          variant: "caption"
          theme: screen.theme
          anchors.left: cardTitle.right
          anchors.leftMargin: Style.space(8)
          anchors.verticalCenter: cardTitle.verticalCenter
          visible: text !== ""
          text: block.card.state === "escalated" ? "needs you" : block.card.tries > 1 ? block.card.tries + " tries" : ""
          color: block.card.state === "escalated" ? screen.theme.urgent : screen.theme.warn
        }

        // The card's time in its four parts, on the run's one scale.
        Row {
          id: bar
          objectName: "runCardBar" + block.key
          readonly property real full: Math.min(Style.space(420), line.width * 0.3)
          x: line.width - time.width - Style.space(12) - full
          width: full
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(2)

          Repeater {
            model: RunPage.PARTS
            delegate: Rectangle {
              required property string modelData
              readonly property real ms: block.card.parts[modelData] || 0
              objectName: "runCardBar" + block.key + modelData
              visible: ms > 0
              width: screen.page.scaleMs > 0 ? Math.max(Style.space(2), (bar.full - 3 * bar.spacing) * ms / screen.page.scaleMs) : 0
              height: Style.space(10)
              radius: Style.space(2)
              color: screen.partColor(modelData)
              opacity: block.card.current && RunPage.partOf(block.card.current.phase) === modelData
                && block.card.state === "running" ? pulse.level : 1
            }
          }
        }

        UI.ThemedText {
          id: time
          objectName: "runCardTime" + block.key
          variant: "small"
          theme: screen.theme
          anchors.right: parent.right
          anchors.verticalCenter: cardTitle.verticalCenter
          width: Style.space(90)
          horizontalAlignment: Text.AlignRight
          text: screen.timeOf(block.card)
          color: screen.theme.dim
        }
      }
    }

    // The title as the board has it, code and all, then the id.
    UI.ThemedText {
      objectName: "runCardId" + block.key
      variant: "caption"
      theme: screen.theme
      x: Style.space(30)
      width: parent.width - x
      visible: block.expanded && block.card.id !== RunPage.INTEGRATE
      text: screen.nameOf(block.card.id) + " · " + block.card.id + screen.closedText(block.card.id)
      elide: Text.ElideRight
    }

    Repeater {
      model: block.expanded ? block.card.steps.length : 0
      delegate: StepRow { card: block.card; cardKey: block.key }
    }

    Item {
      id: slot
      x: Style.space(30)
      width: parent.width - x
      height: screen.openSlot === slot ? tabs.height + Style.space(8) : 0
      visible: height > 0
    }
  }

  component StepRow: UI.ListRow {
    id: stepRow
    // The step's place in its card; `index` is its place in the page's rows.
    required property int modelData
    property var card: screen.noCard
    property string cardKey: ""
    readonly property int at: stepRow.modelData
    readonly property var step: stepRow.card.steps[stepRow.at] || ({ card_id: "", phase: "", attempt: 0, step: false, status: "", ms: 0, of: 1 })
    readonly property bool opens: stepRow.step.step || stepRow.step.attempt > 0
    readonly property bool selected: screen.isSelected(stepRow.step.card_id, stepRow.step.phase, stepRow.step.attempt, stepRow.step.step)

    objectName: "runAttempt" + stepRow.cardKey + "_" + stepRow.at
    width: screen.width
    theme: screen.theme
    contentMargin: Style.space(30)
    index: screen.indexOfRow("step", RunPage.stepKey(stepRow.step))
    cursorIndex: screen.app.nav.cursorIndex
    scrollOnCursor: screen.app.nav.scrollOnCursor
    onHovered: function(index) { if (screen.navigator) screen.navigator.hoverCursor(index) }
    onRevealRequested: function(item) { screen.revealRequested(item) }
    hoverCursorShape: stepRow.opens ? Qt.PointingHandCursor : Qt.ArrowCursor
    onActivated: {
      if (!stepRow.opens) return
      screen.app.runs.selectAttempt(stepRow.step.card_id, stepRow.step.phase, stepRow.step.attempt, stepRow.step.step)
      screen.app.runs.setDetailTab("output")
    }

    UI.ThemedText {
      objectName: "runAttemptLabel" + stepRow.cardKey + "_" + stepRow.at
      theme: screen.theme
      width: parent.width
      text: (stepRow.selected ? "› " : "  ") + screen.stepText(stepRow.step)
      font.bold: stepRow.selected
      color: screen.isUrgent(stepRow.step.status) ? screen.theme.urgent : screen.theme.foreground
      elide: Text.ElideRight
    }
  }

  component SyntheticRow: UI.ThemedText {
    id: synthRow
    required property int index
    readonly property var entry: screen.syntheticAt(synthRow.index)

    objectName: "runSynthetic" + synthRow.index
    theme: screen.theme
    width: screen.width
    text: screen.syntheticText(synthRow.entry)
    color: screen.isUrgent(synthRow.entry.status) ? screen.theme.urgent : screen.theme.foreground
  }
}
