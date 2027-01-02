// tests/ui/screens/tst_runs_screen.qml
// ui/screens/RunsScreen.qml on its own: the rows it renders, the chips, the
// footer and banners, and the empty and missing states. A stub app: a REAL
// NavigationStore, plus plain objects carrying the RunStore properties and,
// apart, the RunControlStore and RunTitlesStore properties the screen reads (the real store's
// `watching` is a read-only alias that cannot be set from a test); the run
// list is filtered through the same domain functions the store uses. The
// navigator is a recorder.
import QtQuick
import QtTest
import "../../helpers/find.js" as H
import "../../../core/domain/runs.js" as Runs

TestCase {
  id: tc
  name: "RunsScreen"
  when: windowShown
  visible: true
  width: 500; height: 700

  readonly property int minute: 60000

  Component { id: hostC; Item { width: 500; height: 700 } }

  Component {
    id: runsC
    QtObject {
      id: rs
      property var runs: []
      property string runFilter: ""
      property string searchQuery: ""
      property string selectedRunId: ""
      property string amStatus: "ok"
      property string lastError: ""
      property bool stale: false
      property string watchWarning: ""
      property bool watching: true
      property string watchSchemaError: ""
      // The current watch's hello, with the real store's defaults (0 / "" =
      // no hello known).
      property int amSchema: 0
      property string amVersion: ""
      // The registry, the per-root snapshot errors and the project filter, as
      // the real store holds them; groups and filteredRuns derive exactly as
      // the store's do.
      property var projectRoots: [{ root: "/home/u/a", name: "alpha" }]
      property var projectErrors: ({})
      property string projectFilter: ""
      // The Finished chip's state and age rows, as the real store holds them.
      property string finishedState: ""
      property string finishedAge: "all"
      // Each runsByProject key is a registry root as the registry spells it.
      property var runsByProject: ({})
      // When not null, the chip counts a test forces; else the real store's.
      property var countsOverride: null
      readonly property var runFilterCounts: rs.countsOverride !== null ? rs.countsOverride
        : Runs.runFilterCounts(Runs.filterByProject(rs.runs, rs.projectFilter))
      readonly property var groups: {
        var now = Date.now()
        var state = rs.runFilter === "finished" ? rs.finishedState : ""
        var age = rs.runFilter === "finished" || rs.runFilter === "" ? rs.finishedAge : "all"
        var kept = Runs.filterFinished(Runs.filterRuns(rs.runs, rs.runFilter), state, age, now, -new Date(now).getTimezoneOffset())
        return Runs.groupByProject(Runs.filterByProject(Runs.searchRuns(kept, rs.searchQuery), rs.projectFilter))
      }
      readonly property var filteredRuns: Runs.displayOrder(rs.groups)
      function toggleRunFilter(id) { rs.runFilter = id === "all" || id === rs.runFilter ? "" : id }
      // The real store's toggles; every call is recorded as "state|<id>" or
      // "age|<id>".
      property var finishedCalls: []
      function toggleFinishedState(id) {
        rs.finishedCalls = rs.finishedCalls.concat(["state|" + id])
        var known = id === "done" || id === "escalated" || id === "cancelled"
        rs.finishedState = known && id !== rs.finishedState ? id : ""
      }
      function toggleFinishedAge(id) {
        rs.finishedCalls = rs.finishedCalls.concat(["age|" + id])
        var known = id === "today" || id === "week"
        rs.finishedAge = known && id !== rs.finishedAge ? id : "all"
      }
      // The open project's root ("" = none) and the project filter's toggle,
      // as the real store has them: toggleProjectFilter records its argument;
      // "", or the active root again, means All; a root no run has means All.
      // A `var`, not a `string`: a test assigns undefined and a number.
      property var project: ""
      property var projectToggles: []
      function toggleProjectFilter(root) {
        rs.projectToggles = rs.projectToggles.concat([root])
        var want = typeof root === "string" ? root.replace(/\/+$/, "") : ""
        var next = want === "" || want === rs.projectFilter ? "" : want
        rs.projectFilter = rs.hasRoot(next) ? next : ""
      }
      // Some run in `runs` has `root` as its project.root.
      function hasRoot(root) {
        if (root === "") return false
        for (var i = 0; i < rs.runs.length; i++) {
          var p = rs.runs[i] && rs.runs[i].project
          if (p && p.root === root) return true
        }
        return false
      }
      // The store's keepProjectFilter: a filter no run has any more is All.
      onRunsChanged: if (rs.projectFilter !== "" && !rs.hasRoot(rs.projectFilter)) rs.projectFilter = ""
    }
  }

  Component {
    id: controlC
    QtObject {
      id: rc
      property string flashText: ""
      // The control surface the rows read (S2 4.2). `control` only records.
      property var pending: ({})
      property var stillWaiting: ({})
      readonly property string stillWaitingText: "still waiting — the run may be between phases or dead"
      property string lastControlError: ""
      property string lastControlErrorRunId: ""
      property var controlCalls: []
      function control(action, id) {
        rc.controlCalls = rc.controlCalls.concat([action + "|" + id])
        return true
      }
      // The footer flash (S2 4.3). `flash` records and shows the text.
      property var flashes: []
      function flash(text) {
        rc.flashes = rc.flashes.concat([text])
        rc.flashText = text
      }
      // The Notify on escalation switch (S2 4.4). `setNotifyOnEscalation`
      // only records.
      property bool notifyOnEscalation: false
      property var notifyCalls: []
      function setNotifyOnEscalation(on) {
        rc.notifyCalls = rc.notifyCalls.concat([on])
        return true
      }
    }
  }

  // The run titles store's surface: the {root: {id: title}} maps, the
  // {root: status} statuses and refreshTitles(), which only counts.
  Component {
    id: titlesC
    QtObject {
      id: ts
      property var titlesByRoot: ({})
      property var titleStatus: ({})
      property int refreshCalls: 0
      function refreshTitles() { ts.refreshCalls += 1 }
    }
  }

  // The run history store's surface: {root: {runs, more, loading, error}}
  // and showOlder(root), which only records its argument.
  Component {
    id: historyC
    QtObject {
      id: hs
      property var historyByProject: ({})
      property var showOlderCalls: []
      function showOlder(root) { hs.showOlderCalls = hs.showOlderCalls.concat([root]) }
    }
  }

  // The dispatch surface Relaunch reaches: relaunchOpenFor only records.
  Component {
    id: dispatchC
    QtObject {
      id: rd
      property var relaunchCalls: []
      function relaunchOpenFor(card, cardMap, relaunch) {
        rd.relaunchCalls = rd.relaunchCalls.concat([{ card: card, cardMap: cardMap, relaunch: relaunch }])
        return true
      }
    }
  }

  Component {
    id: appC
    QtObject {
      property var nav: null
      property var runs: null
      property var runControl: null
      property var runTitles: null
      property var runHistory: null
      property var runDispatch: null
      // The open project's board: the card a relaunch opens on.
      property var board: ({ cardMap: { M1: { id: "M1", title: "Milestone one", status: "in_progress" } } })
      // The project registry, as ProjectStore holds it: alpha and beta. A test
      // that changes it assigns a whole new object, so bindings follow.
      property var projects: ({ selectedProject: { root_path: "/home/u/a", name: "alpha" },
                                projects: [{ root_path: "/home/u/a", name: "alpha" },
                                           { root_path: "/home/u/b", name: "beta" }] })
    }
  }

  Component {
    id: naviC
    QtObject {
      property string opened: ""
      property int hovered: -1
      // Every project chooseProject was given, in order.
      property var chosen: []
      function openRun(id) { opened = String(id) }
      function hoverCursor(index) { hovered = index }
      function chooseProject(p) { chosen = chosen.concat([p]) }
    }
  }

  function make(list) {
    var host = createTemporaryObject(hostC, tc)
    var navComp = Qt.createComponent("../../../core/stores/NavigationStore.qml")
    if (navComp.status !== Component.Ready) { fail(navComp.errorString()); return null }
    var nav = navComp.createObject(host)
    var runs = runsC.createObject(host)
    runs.searchQuery = Qt.binding(function() { return nav.searchQuery })
    var control = controlC.createObject(host)
    var titles = titlesC.createObject(host)
    var history = historyC.createObject(host)
    var dispatch = dispatchC.createObject(host)
    var app = appC.createObject(host, { nav: nav, runs: runs, runControl: control, runTitles: titles, runHistory: history,
                                        runDispatch: dispatch })
    var navi = naviC.createObject(host)
    var sC = Qt.createComponent("../../../ui/screens/RunsScreen.qml")
    if (sC.status !== Component.Ready) { fail(sC.errorString()); return null }
    var screen = sC.createObject(host, { width: 500, app: app, navigator: navi })
    nav.viewMode = "runs"
    runs.runs = list || []
    wait(20)
    return { app: app, runs: runs, control: control, titles: titles, history: history, dispatch: dispatch, nav: nav, navi: navi, screen: screen }
  }

  function ago(ms) { return new Date(Date.now() - ms).toISOString() }

  // Two clicks inside the double-click interval (400 ms) make the second one a
  // double-click, which a MouseArea does not report as `clicked`. Every click in
  // this file goes through here so a test may click more than once.
  function tap(item) {
    wait(450)
    mouseClick(item)
  }

  // A normalised run, as RunStore holds them. live === null means no lease.
  function run(id, status, live, opts) {
    var o = opts || {}
    return { id: id, repo_dir: "/home/u/a", milestone_id: o.milestone === undefined ? "" : o.milestone,
             status: status, started_at: o.started_at || "",
             lease: live === null ? null : { pid: 1, host: "h", heartbeat_at: o.heartbeat_at || "", accepting: true, live: live },
             rows: [], tree: o.tree || { stories: [], subtasks: [] } }
  }

  // 0 running, 1 escalated, 2 dead, 3 parked, 4 cancelled (nothing but an id), 5 done.
  // `r` as the store holds it: tagged with the registered project at `root`.
  function tagged(r, root, name) { return Runs.withProject(r, root, name) }

  // The item exists and is visible.
  function shown(s, name) {
    var item = H.find(s.screen, name)
    return !!item && item.visible
  }

  // An item's top edge in the screen's coordinates.
  function topOf(s, name) { return H.find(s.screen, name).mapToItem(s.screen, 0, 0).y }

  // `n` done runs of the project at `root` named `name`, ids
  // run-<tag>-done1000, run-<tag>-done1001, …
  function doneRuns(n, root, name, tag) {
    var out = []
    for (var i = 0; i < n; i++) out.push(tagged(run("run-" + tag + "-done" + (1000 + i), "done", null, {}), root, name))
    return out
  }

  // A history entry: no runs; `more`, `loading` and `error` from `o`, else
  // false, false and "".
  function page(o) {
    var p = o || {}
    return { runs: [], more: p.more === true, loading: p.loading === true, error: p.error || "" }
  }

  // An entries list as one string: h<g> a header, r<i> a run,
  // o<k>:<root> a Show older, e the filtered project's error.
  function shape(entries) {
    return entries.map(function(e) {
      return e.kind === "header" ? "h" + e.g : e.kind === "run" ? "r" + e.i
        : e.kind === "showOlder" ? "o" + e.k + ":" + e.root : "e"
    }).join(",")
  }

  // "r<from>,…,r<from + n - 1>".
  function runIds(from, n) {
    var out = []
    for (var i = 0; i < n; i++) out.push("r" + (from + i))
    return out.join(",")
  }

  // The project chip row's chip ids, in model order, joined by ",".
  function projectChipIds(s) {
    var model = H.find(s.screen, "runProjectChips").model
    var ids = []
    for (var i = 0; i < model.length; i++) ids.push(model[i].id)
    return ids.join(",")
  }

  // A project chip's text; null when there is no such chip.
  function projectChipText(s, id) {
    var chip = H.find(s.screen, "runProjectChip" + id)
    return chip ? chip.text : null
  }

  // Project A (/home/u/a, "alpha") with an escalated and a dead run, project
  // B (/home/u/b, "beta") with one live run. Display order: A (attention)
  // then B (live), so filteredRuns is escl0001, dead0002, live0003.
  function twoProjects() {
    return [tagged(run("run-a-escl0001", "escalated", null, {}), "/home/u/a", "alpha"),
            tagged(run("run-b-live0003", "started", true, { milestone: "zeta" }), "/home/u/b", "beta"),
            tagged(run("run-a-dead0002", "started", false, {}), "/home/u/a", "alpha")]
  }

  function sample() {
    return [
      run("run-20261004-live0001", "started", true, { milestone: "alpha", started_at: ago(5 * tc.minute), tree: { stories: [], subtasks: [
        { card_id: "t1", status: "done", phases: [{ name: "spec", status: "done" }] },
        { card_id: "t2", status: "started", phases: [{ name: "spec", status: "done" }, { name: "implement", status: "started" }] }] } }),
      run("run-20261004-escl0002", "escalated", null, { milestone: "beta", tree: { stories: [], subtasks: [
        { card_id: "t3", status: "escalated", phases: [{ name: "review", status: "failed", detail: "tests red after 3 attempts" }] }] } }),
      run("run-20261004-dead0003", "started", false, { milestone: "gamma", started_at: ago(180 * tc.minute),
                                                       heartbeat_at: ago(7 * tc.minute) }),
      run("run-20261004-park0004", "stopped", null, { milestone: "delta", started_at: ago(120 * tc.minute) }),
      run("run-20261004-canc0005", "cancelled", null, {}),
      run("run-20261004-done0006", "done", null, { milestone: "epsilon" })
    ]
  }

  // ---- rows

  // `n` real subtasks t0…t<n-1>, the first `done` of them done; when `phase`
  // is not "", it is started on the first subtask that is not done.
  function subtaskTree(n, done, phase) {
    var out = []
    for (var i = 0; i < n; i++) {
      var st = { card_id: "t" + i, status: i < done ? "done" : "todo", phases: [] }
      if (i === done && phase !== "") st.phases = [{ name: phase, status: "started" }]
      out.push(st)
    }
    return { stories: [], subtasks: out }
  }

  // filteredRuns' index of the run whose id is `id` (compared with ===); -1 when none.
  function rowIndexOf(s, id) {
    for (var i = 0; i < s.runs.filteredRuns.length; i++) {
      if (s.runs.filteredRuns[i] && s.runs.filteredRuns[i].id === id) return i
    }
    return -1
  }

  // Spec 1: the milestone's first 8, else the run id's last 8, else "".
  function test_the_row_id_is_the_milestone_prefix_else_the_run_ids_tail() {
    var odd = run("run-x-live0003", "started", true, {})
    odd.id = 42
    var s = make([run("run-x-live0001", "started", true, { milestone: "e795ad19-c81f-43ec-bdda-ef61ab5f860b" }),
                  run("run-20261004-live0002", "started", true, {}), odd]); if (!s) return
    compare(H.find(s.screen, "runRowId" + rowIndexOf(s, "run-x-live0001")).text, "e795ad19")
    compare(H.find(s.screen, "runRowId" + rowIndexOf(s, "run-20261004-live0002")).text, "live0002")
    var oddId = H.find(s.screen, "runRowId" + rowIndexOf(s, 42))
    compare(oddId.text, "")
    compare(oddId.visible, false)
    for (var i = 0; i < 3; i++)
      verify(String(H.find(s.screen, "runRowId" + i).text).indexOf("…") < 0, "no … in row " + i)
    compare(s.screen.rowIdOf(null), "")
    compare(s.screen.rowIdOf({ id: "abc", milestone_id: "" }), "abc", "a short id is all of it")
  }

  // Spec 2.
  function test_the_level_badge_names_milestone_story_and_subtask_runs() {
    var story = run("run-x-stor0002", "started", true, { milestone: "M1" })
    story.story_id = "s1"
    var task = run("run-x-task0003", "started", true, { milestone: "M1" })
    task.workflow = "task"
    task.card_id = "t1"
    var s = make([run("run-x-mile0001", "started", true, { milestone: "M1" }), story, task]); if (!s) return
    var want = { "run-x-mile0001": "MILESTONE", "run-x-stor0002": "STORY", "run-x-task0003": "SUBTASK" }
    for (var i = 0; i < 3; i++) {
      var badge = H.find(s.screen, "runRowLevel" + i)
      verify(badge, "row " + i)
      compare(badge.visible, true, "always shown")
      compare(H.find(badge, "runLevelBadgeText").text, want[s.runs.filteredRuns[i].id])
    }
  }

  // Spec 3. sample(): 0 running, 1 escalated, 2 dead, 3 parked, 4 cancelled, 5 done.
  function test_the_state_badge_shows_for_running_escalated_and_paused_only() {
    var s = make(sample()); if (!s) return
    var want = ["RUNNING", "NEEDS YOU", "", "PAUSED", "", ""]
    for (var i = 0; i < 6; i++) {
      var badge = H.find(s.screen, "runRowStateBadge" + i)
      verify(badge, "row " + i)
      compare(badge.visible, want[i] !== "", "row " + i)
      if (want[i] !== "") compare(H.find(badge, "runStateBadgeText").text, want[i])
    }
  }

  // Spec 4.
  function test_the_meta_reads_progress_then_phase_then_age_on_the_right() {
    var s = make([run("run-x-live0001", "started", true, { started_at: ago(120 * tc.minute), tree: subtaskTree(8, 3, "explore") }),
                  run("run-x-park0002", "stopped", null, { started_at: ago(5 * 1440 * tc.minute), tree: subtaskTree(11, 0, "") })]); if (!s) return
    var live = H.find(s.screen, "runRowMeta0")
    compare(live.text, "3/8 · explore · " + Runs.runAgeText(s.runs.filteredRuns[0], s.screen.nowMs))
    compare(live.text, "3/8 · explore · 2h")
    compare(String(live.color), String(s.screen.theme.dim))
    var parked = H.find(s.screen, "runRowMeta1")
    compare(parked.text, "0/11 · paused · " + Runs.runAgeText(s.runs.filteredRuns[1], s.screen.nowMs))
    compare(parked.text, "0/11 · paused · 5d")
    var line = H.find(s.screen, "runRowLine0")
    compare(Math.round(live.mapToItem(s.screen, 0, 0).x + live.width),
            Math.round(line.mapToItem(s.screen, 0, 0).x + line.width), "right-aligned on the first line")
    verify(Math.abs(live.mapToItem(s.screen, 0, 0).y - H.find(s.screen, "runRowTitle0").mapToItem(s.screen, 0, 0).y) < live.height,
           "on the title's line")
  }

  function test_the_sample_rows_meta() {
    var s = make(sample()); if (!s) return
    compare(H.find(s.screen, "runRowMeta0").text, "1/2 · implement · 5m")
    compare(H.find(s.screen, "runRowMeta1").text, "0/1", "escalated: no started phase, no start")
    compare(H.find(s.screen, "runRowMeta2").text, "stopped - lease lost 7m ago")
    verify(Qt.colorEqual(H.find(s.screen, "runRowMeta2").color, s.screen.theme.urgent), "the dead line is urgent")
    compare(H.find(s.screen, "runRowMeta3").text, "paused · 2h")
    compare(String(H.find(s.screen, "runRowMeta3").color), String(s.screen.theme.dim), "every other meta is dim")
    compare(H.find(s.screen, "runRowMeta4").visible, false, "no subtasks, no phase, no start: hidden")
    compare(H.find(s.screen, "runRowMeta5").visible, false)
  }

  // Spec 6.
  function test_the_old_row_parts_are_gone() {
    var s = make(sample().concat(twoProjects())); if (!s) return
    s.runs.project = "/home/u/a"
    var names = ["runRowGlyph", "runRowOpenProject", "runRowState", "runRowProgress", "runRowPhase", "runRowAge"]
    for (var i = 0; i < s.runs.filteredRuns.length; i++) {
      s.nav.cursorIndex = i
      wait(20)
      for (var n = 0; n < names.length; n++) compare(H.find(s.screen, names[n] + i), null, names[n] + i)
    }
  }

  // Review Focus: a long title leaves the badges and the meta on the row.
  function test_a_long_title_leaves_the_badges_and_the_meta_on_the_row() {
    var long = ""
    for (var i = 0; i < 40; i++) long += "a very long run title "
    var s = make([tagged(run("run-a-live0001", "started", true, { milestone: "zeta", started_at: ago(5 * tc.minute),
                                                                 tree: subtaskTree(8, 3, "explore") }), "/home/u/a", "alpha")]); if (!s) return
    s.titles.titlesByRoot = { "/home/u/a": { zeta: long } }
    wait(20)
    var title = H.find(s.screen, "runRowTitle0")
    compare(title.elide, Text.ElideRight)
    verify(title.width < title.implicitWidth, "the title is elided")
    var names = ["runRowId0", "runRowLevel0", "runRowStateBadge0", "runRowMeta0"]
    for (var n = 0; n < names.length; n++) {
      var item = H.find(s.screen, names[n])
      compare(item.visible, true, names[n])
      var right = item.mapToItem(s.screen, 0, 0).x + item.width
      verify(right <= s.screen.width, names[n] + " stays on the row: right edge " + right)
    }
    var state = H.find(s.screen, "runRowStateBadge0")
    verify(state.mapToItem(s.screen, 0, 0).x + state.width <= H.find(s.screen, "runRowMeta0").mapToItem(s.screen, 0, 0).x,
           "the badges never overlap the meta")
  }

  // ---- titles (4.1)

  // twoProjects(): row 2 is beta's run-b-live0003, milestone zeta.
  function test_a_row_reads_its_id_in_dim_then_its_title() {
    var s = make(twoProjects()); if (!s) return
    s.titles.titlesByRoot = { "/home/u/b": { zeta: "Ship zeta" } }
    wait(20)
    var title = H.find(s.screen, "runRowTitle2")
    var id = H.find(s.screen, "runRowId2")
    compare(title.text, "Ship zeta")
    compare(id.text, "zeta")
    compare(id.visible, true)
    compare(String(id.color), String(s.screen.theme.dim), "the id is dim")
    verify(id.x < title.x, "the id comes first")
    verify(title.x < H.find(s.screen, "runRowLevel2").x, "the level badge follows the title")
  }

  function test_the_open_and_another_project_title_from_their_own_maps() {
    var s = make([tagged(run("run-a-live0001", "started", true, { milestone: "m1" }), "/home/u/a", "alpha"),
                  tagged(run("run-b-live0002", "started", true, { milestone: "m1" }), "/home/u/b", "beta")]); if (!s) return
    s.runs.project = "/home/u/a"
    s.titles.titlesByRoot = { "/home/u/a": { m1: "Alpha M" }, "/home/u/b": { m1: "Beta M" } }
    wait(20)
    compare(H.find(s.screen, "runRowTitle0").text, "Alpha M", "the open project's run")
    compare(H.find(s.screen, "runRowId0").text, "m1")
    compare(H.find(s.screen, "runRowTitle1").text, "Beta M", "another project's run, from its own map")
    compare(H.find(s.screen, "runRowId1").text, "m1")
  }

  function test_without_a_map_the_row_falls_back() {
    var s = make(twoProjects()); if (!s) return
    compare(H.find(s.screen, "runRowTitle2").text, "milestone …zeta", "no map at all")
    s.titles.titlesByRoot = { "/home/u/a": { zeta: "Wrong project" } }
    compare(H.find(s.screen, "runRowTitle2").text, "milestone …zeta", "only another root's map")
    s.titles.titlesByRoot = { "/home/u/b": { zeta: "Ship zeta" } }
    compare(H.find(s.screen, "runRowTitle2").text, "Ship zeta", "a new titlesByRoot re-titles the row")
    var garbage = [{ "/home/u/b": {} }, null, "x", [], { "/home/u/b": null }, { "/home/u/b": "Ship zeta" }]
    for (var i = 0; i < garbage.length; i++) {
      s.titles.titlesByRoot = garbage[i]
      compare(H.find(s.screen, "runRowTitle2").text, "milestone …zeta", "garbage " + i)
      compare(H.find(s.screen, "runRowId2").text, "zeta", "garbage " + i + " keeps the id")
    }
    s.runs.runs = [run("run-x-none0009", "started", true, { milestone: "zeta" })]
    s.titles.titlesByRoot = { "": { zeta: "Never" } }
    wait(20)
    compare(H.find(s.screen, "runRowTitle0").text, "milestone …zeta", "a run with no project uses no map")
  }

  // Review Focus 1.
  function test_a_long_title_never_pushes_the_short_id_off_the_row() {
    var s = make(twoProjects()); if (!s) return
    var long = ""
    for (var i = 0; i < 40; i++) long += "a very long run title "
    s.titles.titlesByRoot = { "/home/u/b": { zeta: long } }
    wait(20)
    var title = H.find(s.screen, "runRowTitle2")
    var id = H.find(s.screen, "runRowId2")
    compare(title.elide, Text.ElideRight)
    verify(title.width < title.implicitWidth, "the title is elided")
    compare(id.text, "zeta")
    var right = id.mapToItem(s.screen, 0, 0).x + id.width
    verify(right <= s.screen.width, "the short id stays on the row: right edge " + right)
  }

  // twoProjects(): alpha's header is runGroup0, beta's runGroup1.
  function test_an_unreachable_project_header_says_titles_unavailable() {
    var s = make(twoProjects()); if (!s) return
    s.titles.titleStatus = { "/home/u/b": "unreachable", "/home/u/a": "ok" }
    wait(20)
    var beta = H.find(s.screen, "runGroupTitles1")
    verify(beta, "beta's header has the caption")
    compare(beta.visible, true)
    compare(beta.text, "titles unavailable")
    compare(String(beta.color), String(s.screen.theme.dim), "dim")
    verify(String(beta.color) !== String(s.screen.theme.urgent), "never urgent")
    verify(H.find(s.screen, "runGroupCounts1").x < beta.x, "after the counts")
    compare(H.find(s.screen, "runGroupName1").text, "beta")
    compare(H.find(s.screen, "runGroupTitles0").visible, false, "alpha's titles are ok")
    compare(H.find(s.screen, "runRowId2").text, "zeta", "beta's run keeps its id")
    s.titles.titleStatus = { "/home/u/b": "loading" }
    wait(20)
    compare(H.find(s.screen, "runGroupTitles1").visible, false, "loading")
    s.titles.titleStatus = { "/home/u/b": "unreachable" }
    s.runs.projectFilter = "/home/u/b"
    wait(20)
    compare(H.find(s.screen, "runGroup0"), null, "flat under a project filter")
    compare(H.find(s.screen, "runGroupTitles0"), null, "no caption under a project filter")
  }

  // Review Focus 2 and 4.
  function test_titles_unavailable_matches_the_root_by_its_key_and_ignores_garbage() {
    var s = make(twoProjects()); if (!s) return
    s.titles.titleStatus = { "/home/u/b/": "unreachable" }
    wait(20)
    compare(H.find(s.screen, "runGroupTitles1").visible, true, "a trailing / on the key")
    s.titles.titleStatus = { "/home/u/b//": "unreachable" }
    wait(20)
    compare(H.find(s.screen, "runGroupTitles1").visible, true, "several trailing /")
    var none = [{ "/home/u": "unreachable" }, {}, null, "x", 5, [], { "/home/u/b": 1 },
                { "/home/u/b": "Unreachable" }, { "/home/u/b": "ok" }]
    for (var i = 0; i < none.length; i++) {
      s.titles.titleStatus = none[i]
      wait(20)
      compare(H.find(s.screen, "runGroupTitles1").visible, false, "no caption for status " + i)
      compare(H.find(s.screen, "runGroupTitles0").visible, false, "nor on alpha for status " + i)
    }
  }

  // Review Focus 5.
  function test_an_error_only_header_also_says_titles_unavailable() {
    var s = make([tagged(run("run-a-live0001", "started", true, {}), "/home/u/a", "alpha")]); if (!s) return
    s.runs.projectRoots = [{ root: "/home/u/a", name: "alpha" }, { root: "/home/u/b", name: "beta" }]
    s.runs.projectErrors = { "/home/u/b": "UnlitFailed: boom" }
    s.titles.titleStatus = { "/home/u/b": "unreachable" }
    wait(20)
    compare(H.find(s.screen, "runGroupName1").text, "beta")
    compare(H.find(s.screen, "runGroupTitles1").visible, true)
    compare(H.find(s.screen, "runGroupError1").text, "UnlitFailed: boom", "the error still shows")
    compare(H.find(s.screen, "runGroupTitles0").visible, false)
  }

  // Review Focus 5.
  function test_a_long_project_name_leaves_room_for_the_caption() {
    var name = ""
    for (var i = 0; i < 30; i++) name += "longname"
    var s = make([tagged(run("run-b-live0003", "started", true, { milestone: "zeta" }), "/home/u/b", name)]); if (!s) return
    s.titles.titleStatus = { "/home/u/b": "unreachable" }
    wait(20)
    var nameText = H.find(s.screen, "runGroupName0")
    var caption = H.find(s.screen, "runGroupTitles0")
    compare(caption.visible, true)
    verify(nameText.width < nameText.implicitWidth, "the name elides")
    var right = caption.mapToItem(s.screen, 0, 0).x + caption.width
    verify(right <= s.screen.width, "the caption stays on the header: right edge " + right)
  }

  // Review Focus 3. The headers are rebuilt; the cursor and its run are not.
  function test_a_title_status_change_keeps_the_cursor_on_its_run() {
    var s = make(twoProjects()); if (!s) return
    s.nav.cursorIndex = 2
    wait(20)
    s.titles.titleStatus = { "/home/u/b": "unreachable" }
    wait(20)
    compare(s.nav.cursorIndex, 2)
    compare(s.runs.filteredRuns[2].id, "run-b-live0003")
    compare(H.find(s.screen, "runRow2").hasCursor, true)
    s.titles.titleStatus = {}
    wait(20)
    compare(s.nav.cursorIndex, 2)
    compare(H.find(s.screen, "runRow2").hasCursor, true)
  }

  function test_an_escalated_row_carries_its_reason_in_urgent_flush_left() {
    var s = make(sample()); if (!s) return
    var reason = H.find(s.screen, "runRowReason1")
    compare(reason.visible, true)
    compare(reason.text, "tests red after 3 attempts")
    verify(Qt.colorEqual(reason.color, s.screen.theme.urgent), "the colour of what needs the user")
    compare(reason.mapToItem(s.screen, 0, 0).x, H.find(s.screen, "runRowId1").mapToItem(s.screen, 0, 0).x, "flush left with the id")
    compare(H.find(s.screen, "runRowReason0").visible, false, "only escalated rows")
    compare(H.find(s.screen, "runRowReason2").visible, false, "not a dead row")
  }

  function test_dead_and_parked_rows_without_an_age() {
    var s = make([run("run-x-dead0001", "started", null, {}), run("run-x-park0002", "stopped", null, {}),
                  run("run-x-just0003", "started", false, { heartbeat_at: ago(10000) })]); if (!s) return
    compare(H.find(s.screen, "runRowMeta0").text, "stopped - lease lost")
    compare(H.find(s.screen, "runRowMeta1").text, "paused")
    compare(H.find(s.screen, "runRowMeta2").text, "stopped - lease lost just now", "never \"just now ago\"")
    compare(s.screen.stateText("parked", "2h"), "", "stateText names dead runs only")
    compare(s.screen.stateText("running", "2h"), "")
  }

  function test_clicking_a_row_asks_the_navigator_to_open_that_run() {
    var s = make(sample()); if (!s) return
    tap(H.find(s.screen, "runRow2"))
    compare(s.navi.opened, "run-20261004-dead0003")
  }

  function test_hovering_a_row_moves_the_cursor_through_the_navigator() {
    var s = make(sample()); if (!s) return
    var row = H.find(s.screen, "runRow1")
    mouseMove(row, row.width / 2, row.height / 2)
    compare(s.navi.hovered, 1)
  }

  function test_the_cursor_row_follows_the_navigation_store() {
    var s = make(sample()); if (!s) return
    s.nav.cursorIndex = 2
    compare(H.find(s.screen, "runRow2").hasCursor, true)
    compare(H.find(s.screen, "runRow0").hasCursor, false)
  }

  // ---- chips and search

  function test_the_chips_carry_the_counts() {
    var s = make(sample()); if (!s) return
    compare(H.find(s.screen, "runChipattention").text, "Needs attention 2")
    compare(H.find(s.screen, "runChiplive").text, "Live 1")
    compare(H.find(s.screen, "runChipparked").text, "Paused 1")
    compare(H.find(s.screen, "runChipfinished").text, "Finished 3")
    compare(H.find(s.screen, "runChipall").text, "All")
    compare(H.find(s.screen, "runChipall").active, true, "All is active with no filter")
  }

  function test_the_status_chips_are_in_order_and_count_from_run_filter_counts() {
    var s = make(sample()); if (!s) return
    var model = H.find(s.screen, "runChips").model
    compare(model.map(function(c) { return c.id }).join(","), "attention,live,parked,finished,all")
    s.runs.countsOverride = { attention: 7, live: 8, parked: 9, finished: 11, all: 50 }
    compare(H.find(s.screen, "runChipattention").text, "Needs attention 7")
    compare(H.find(s.screen, "runChiplive").text, "Live 8")
    compare(H.find(s.screen, "runChipparked").text, "Paused 9")
    compare(H.find(s.screen, "runChipfinished").text, "Finished 11", "the store's count, not the snapshot's 3")
    compare(H.find(s.screen, "runChipall").text, "All")
  }

  function test_the_finished_chip_filters_and_names_its_empty_list() {
    var s = make([run("run-x-live0001", "started", true, {}), run("run-x-dead0002", "started", false, {})]); if (!s) return
    tap(H.find(s.screen, "runChipfinished"))
    compare(s.runs.runFilter, "finished")
    compare(H.find(s.screen, "runChipfinished").active, true)
    compare(H.find(s.screen, "runRow0"), null)
    compare(H.find(s.screen, "runsMessage").text, "No Finished runs.")
    compare(s.screen.chipLabel("finished"), "Finished")
  }

  // ---- the Finished chip's rows (4.3)

  function test_the_state_row_shows_under_finished_and_the_age_row_under_finished_and_all() {
    var s = make(sample()); if (!s) return
    var cases = [["", false, true], ["attention", false, false], ["live", false, false],
                 ["parked", false, false], ["finished", true, true]]
    for (var c = 0; c < cases.length; c++) {
      s.runs.runFilter = cases[c][0]
      wait(20)
      compare(shown(s, "runStateChips"), cases[c][1], "the state row under '" + cases[c][0] + "'")
      compare(shown(s, "runAgeChips"), cases[c][2], "the age row under '" + cases[c][0] + "'")
      compare(H.find(s.screen, "runChipsFooter").visible, cases[c][2], "the slot under '" + cases[c][0] + "'")
    }
    s.runs.amStatus = "missing"
    wait(20)
    compare(shown(s, "runStateChips"), false, "unlit missing")
    compare(shown(s, "runAgeChips"), false, "unlit missing")
  }

  function test_the_state_row_reads_and_toggles_the_finished_state() {
    var s = make(sample()); if (!s) return
    s.runs.toggleRunFilter("finished")
    wait(20)
    var ids = ["all", "done", "escalated", "cancelled"]
    var labels = ["All finished", "Done", "Needs you", "Cancelled"]
    for (var i = 0; i < ids.length; i++) compare(H.find(s.screen, "runStateChip" + ids[i]).text, labels[i])
    compare(H.find(s.screen, "runStateChips").model.length, 4)
    compare(H.find(s.screen, "runStateChipall").active, true, "\"\" is All finished")
    s.runs.finishedState = "escalated"
    compare(H.find(s.screen, "runStateChipescalated").active, true)
    compare(H.find(s.screen, "runStateChipall").active, false)
    s.runs.finishedState = ""
    tap(H.find(s.screen, "runStateChipdone"))
    compare(s.runs.finishedCalls.join(","), "state|done")
    compare(s.runs.finishedState, "done")
    compare(H.find(s.screen, "runStateChipdone").active, true)
    tap(H.find(s.screen, "runStateChipall"))
    compare(s.runs.finishedCalls.join(","), "state|done,state|all", "the chip id goes to the store unchanged")
    compare(s.runs.finishedState, "")
  }

  function test_the_age_row_reads_and_toggles_the_finished_age() {
    var s = make(sample()); if (!s) return
    var ids = ["today", "week", "all"]
    var labels = ["Today", "7 days", "All time"]
    for (var i = 0; i < ids.length; i++) compare(H.find(s.screen, "runAgeChip" + ids[i]).text, labels[i])
    compare(H.find(s.screen, "runAgeChips").model.length, 3)
    compare(H.find(s.screen, "runAgeChipall").active, true, "All time by default")
    s.runs.finishedAge = "today"
    compare(H.find(s.screen, "runAgeChiptoday").active, true)
    compare(H.find(s.screen, "runAgeChipall").active, false)
    s.runs.finishedAge = "bogus"
    compare(H.find(s.screen, "runAgeChipall").active, true, "anything else is All time")
    s.runs.finishedAge = "all"
    tap(H.find(s.screen, "runAgeChipweek"))
    compare(s.runs.finishedCalls.join(","), "age|week")
    compare(s.runs.finishedAge, "week")
    compare(H.find(s.screen, "runAgeChipweek").active, true)
  }

  function test_the_finished_rows_sit_under_the_status_chips_and_above_the_list() {
    var s = make([run("run-x-live0001", "started", true, {})]); if (!s) return
    s.runs.toggleRunFilter("finished")
    // The rows are laid out a moment later, and later still on a busy machine.
    tryVerify(function() { return topOf(s, "runChips") < topOf(s, "runStateChips") }, 5000, "under the status chips")
    tryVerify(function() { return topOf(s, "runStateChips") < topOf(s, "runAgeChips") }, 5000, "the state row first")
    verify(topOf(s, "runAgeChips") < topOf(s, "runsMessage"), "above the status line")
    s.runs.toggleRunFilter("all")
    wait(20)
    verify(topOf(s, "runAgeChips") < topOf(s, "runRow0"), "above the first row")
  }

  // ---- Show older (4.3)

  function test_entries_place_show_older_after_each_eligible_projects_last_run() {
    var s = make([]); if (!s) return
    var a = doneRuns(10, "/home/u/a", "alpha", "a")
    var b = doneRuns(2, "/home/u/b", "beta", "b")
    var c = doneRuns(10, "/home/u/c", "gamma", "c")
    var loose = [run("run-x-done9999", "done", null, {})]
    var groups = Runs.groupByProject(a.concat(b, loose))
    var runs = Runs.displayOrder(groups)
    var roots = [{ root: "/home/u/a", name: "alpha" }, { root: "/home/u/b", name: "beta" }, { root: "/home/u/c", name: "gamma" }]
    var errors = { "/home/u/c": "UnlitFailed: c" }
    var byProject = { "/home/u/a": a, "/home/u/b/": b, "/home/u/c": c, "": doneRuns(10, "", "", "x") }
    var history = { "/home/u/b/": page({ more: true }) }
    compare(shape(s.screen.entriesOf(groups, runs, roots, errors, "", {}, byProject, history, true)),
            "h0," + runIds(0, 10) + ",o0:/home/u/a,h1," + runIds(10, 2) + ",o1:/home/u/b/,r12,h2",
            "grouped: after a group's last run, the registry's spelling; none for the \"\" group or an error-only header")
    compare(shape(s.screen.entriesOf(groups, runs, roots, errors, "", {}, byProject, history, false)),
            "h0," + runIds(0, 10) + ",h1," + runIds(10, 2) + ",r12,h2", "none when it may not show")
    compare(shape(s.screen.entriesOf(groups, runs, roots, errors, "", {}, null, null, true)),
            "h0," + runIds(0, 10) + ",h1," + runIds(10, 2) + ",r12,h2", "none without maps")
    var flatGroups = Runs.groupByProject(b)
    compare(shape(s.screen.entriesOf(flatGroups, Runs.displayOrder(flatGroups), roots, errors, "/home/u/b", {}, byProject, history, true)),
            "r0,r1,o0:/home/u/b/", "flat: after the last run")
    compare(shape(s.screen.entriesOf([], [], roots, errors, "/home/u/c", {}, byProject, history, true)),
            "e,o0:/home/u/c", "flat with no run passing the chips: the error line, then the button")
  }

  function test_ten_terminal_snapshot_runs_offer_show_older_and_nine_do_not() {
    var a = doneRuns(10, "/home/u/a", "alpha", "a")
    var b = doneRuns(9, "/home/u/b", "beta", "b")
    var bLive = [tagged(run("run-b-live0001", "started", true, {}), "/home/u/b", "beta"),
                 tagged(run("run-b-live0002", "started", true, {}), "/home/u/b", "beta"),
                 tagged(run("run-b-live0003", "started", true, {}), "/home/u/b", "beta")]
    var s = make(a.concat(b, bLive)); if (!s) return
    s.runs.runsByProject = { "/home/u/a": a, "/home/u/b": b.concat(bLive) }
    wait(20)
    var button = H.find(s.screen, "runsShowOlder0")
    verify(button, "alpha's button")
    compare(button.visible, true)
    compare(button.text, "Show older")
    compare(H.find(s.screen, "runsShowOlder1"), null, "beta: 9 terminal runs plus live ones")
    var parked = tagged(run("run-b-park0004", "stopped", null, {}), "/home/u/b", "beta")
    s.runs.runsByProject = { "/home/u/a": a, "/home/u/b": b.concat(bLive, [parked]) }
    wait(20)
    verify(H.find(s.screen, "runsShowOlder1"), "a parked run is terminal: beta now has 10")
  }

  function test_a_history_entry_decides_over_the_snapshot_rule() {
    var a = doneRuns(10, "/home/u/a", "alpha", "a")
    var b = doneRuns(2, "/home/u/b", "beta", "b")
    var s = make(a.concat(b)); if (!s) return
    s.runs.runsByProject = { "/home/u/a": a, "/home/u/b": b }
    s.history.historyByProject = { "/home/u/b": page({ more: true }) }
    wait(20)
    verify(H.find(s.screen, "runsShowOlder0"), "alpha by its snapshot")
    verify(H.find(s.screen, "runsShowOlder1"), "beta by its entry's more")
    verify(topOf(s, "runRow11") < topOf(s, "runsShowOlder1"), "beta's after beta's last run")
    s.history.historyByProject = { "/home/u/a": page({ more: false }), "/home/u/b": page({ more: true }) }
    wait(20)
    verify(H.find(s.screen, "runsShowOlder0"), "only beta's now")
    compare(H.find(s.screen, "runsShowOlder1"), null, "alpha is exhausted despite 10 terminal runs")
    verify(topOf(s, "runRow11") < topOf(s, "runsShowOlder0"), "the one left is beta's")
  }

  function test_grouped_buttons_sit_between_a_groups_last_run_and_the_next_header() {
    var a = doneRuns(10, "/home/u/a", "alpha", "a")
    var b = doneRuns(10, "/home/u/b", "beta", "b")
    var c = doneRuns(1, "/home/u/c", "gamma", "c")
    var s = make(a.concat(b, c)); if (!s) return
    s.runs.runsByProject = { "/home/u/a": a, "/home/u/b": b, "/home/u/c": c }
    wait(20)
    verify(topOf(s, "runRow9") < topOf(s, "runsShowOlder0"), "after alpha's last run")
    verify(topOf(s, "runsShowOlder0") < topOf(s, "runGroup1"), "before beta's header")
    verify(topOf(s, "runRow19") < topOf(s, "runsShowOlder1"), "after beta's last run")
    verify(topOf(s, "runsShowOlder1") < topOf(s, "runGroup2"), "before gamma's header")
    compare(H.find(s.screen, "runsShowOlder2"), null, "gamma is not eligible")
  }

  function test_flat_under_a_project_filter_one_button_also_with_no_row() {
    var a = doneRuns(10, "/home/u/a", "alpha", "a")
    var b = doneRuns(2, "/home/u/b", "beta", "b")
    var s = make(a.concat(b)); if (!s) return
    s.runs.runsByProject = { "/home/u/a": a, "/home/u/b": b }
    s.history.historyByProject = { "/home/u/b": page({ more: true }) }
    s.runs.projectFilter = "/home/u/b"
    wait(20)
    compare(H.find(s.screen, "runGroup0"), null, "flat")
    verify(H.find(s.screen, "runsShowOlder0"))
    compare(H.find(s.screen, "runsShowOlder1"), null, "one button, the filtered project's")
    verify(topOf(s, "runRow1") < topOf(s, "runsShowOlder0"), "after the last row")
    tap(H.find(s.screen, "runsShowOlder0"))
    compare(s.history.showOlderCalls.join(","), "/home/u/b")
    s.runs.toggleRunFilter("parked")
    wait(20)
    compare(H.find(s.screen, "runRow0"), null)
    compare(H.find(s.screen, "runsMessage").text, "No Paused runs.")
    verify(H.find(s.screen, "runsShowOlder0"), "still offered with no row")
    // The column lays itself out on a later frame, which a busy machine delays.
    tryVerify(function() { return topOf(s, "runsMessage") < topOf(s, "runsShowOlder0") }, 5000, "under the status line")
  }

  function test_show_older_passes_the_registry_spelling_and_a_doubled_root_gets_one_button() {
    var r = tagged(run("run-a-done0001", "done", null, {}), "/home/u/a", "alpha")
    var s = make([r]); if (!s) return
    s.runs.runsByProject = { "/home/u/a/": [r] }
    s.history.historyByProject = { "/home/u/a/": page({ more: true }) }
    wait(20)
    tap(H.find(s.screen, "runsShowOlder0"))
    compare(s.history.showOlderCalls.join(","), "/home/u/a/", "the key as the registry spells it")
    s.runs.runsByProject = { "/home/u/a": doneRuns(10, "/home/u/a", "alpha", "a"), "/home/u/a/": [r] }
    s.history.historyByProject = {}
    wait(20)
    verify(H.find(s.screen, "runsShowOlder0"))
    compare(H.find(s.screen, "runsShowOlder1"), null, "one button for the project")
    tap(H.find(s.screen, "runsShowOlder0"))
    compare(s.history.showOlderCalls.join(","), "/home/u/a/,/home/u/a", "the first own key that matches")
  }

  function test_show_older_is_hidden_under_live_with_am_missing_and_without_a_run_history() {
    var a = doneRuns(10, "/home/u/a", "alpha", "a")
    var live = tagged(run("run-a-live0001", "started", true, {}), "/home/u/a", "alpha")
    var s = make(a.concat([live])); if (!s) return
    s.runs.runsByProject = { "/home/u/a": a.concat([live]) }
    wait(20)
    verify(H.find(s.screen, "runsShowOlder0"))
    s.runs.toggleRunFilter("live")
    wait(20)
    verify(H.find(s.screen, "runRow0"), "alpha's live run is listed")
    compare(H.find(s.screen, "runsShowOlder0"), null, "nothing to page under Live")
    s.runs.toggleRunFilter("all")
    wait(20)
    verify(H.find(s.screen, "runsShowOlder0"), "back under All, with no new snapshot")
    s.runs.amStatus = "missing"
    wait(20)
    compare(H.find(s.screen, "runsShowOlder0"), null, "unlit missing")
    s.runs.amStatus = "ok"
    wait(20)
    verify(H.find(s.screen, "runsShowOlder0"))
    s.app.runHistory = null
    wait(20)
    compare(H.find(s.screen, "runsShowOlder0"), null, "no run history")
    verify(H.find(s.screen, "runRow0"), "the rows stay")
  }

  function test_show_older_takes_no_index_and_the_cursor_walks_runs_only() {
    var a = doneRuns(10, "/home/u/a", "alpha", "a")
    var b = doneRuns(10, "/home/u/b", "beta", "b")
    var s = make(a.concat(b)); if (!s) return
    s.runs.runsByProject = { "/home/u/a": a, "/home/u/b": b }
    wait(20)
    verify(H.find(s.screen, "runsShowOlder0"), "a button between the groups")
    for (var i = 0; i < 20; i++)
      compare(H.find(s.screen, "runRowId" + i).text, s.runs.filteredRuns[i].id.slice(-8), "row " + i)
    compare(H.find(s.screen, "runRow20"), null)
    s.nav.cursorIndex = 19
    for (var j = 0; j < 20; j++) compare(H.find(s.screen, "runRow" + j).hasCursor, j === 19, "row " + j)
    var runsOnly = shape(s.screen.entries).split(",").filter(function(x) { return x.charAt(0) === "r" }).join(",")
    compare(runsOnly, runIds(0, 20), "the same run indexes as without the buttons")
  }

  function test_show_older_is_not_a_row() {
    var a = [tagged(run("run-a-done0001", "done", null, {}), "/home/u/a", "alpha")]
    var b = [tagged(run("run-b-done0002", "done", null, {}), "/home/u/b", "beta")]
    var s = make(a.concat(b)); if (!s) return
    s.runs.runsByProject = { "/home/u/a": a, "/home/u/b": b }
    s.history.historyByProject = { "/home/u/a": page({ more: true }), "/home/u/b": page({ more: true }) }
    wait(20)
    var button = H.find(s.screen, "runsShowOlder0")
    verify(button)
    compare(button.hasCursor, undefined, "not a ListRow")
    mouseMove(H.find(s.screen, "runChips"), 1, 1)
    s.navi.hovered = -1
    mouseMove(button, button.width / 2, button.height / 2)
    compare(s.navi.hovered, -1, "hovering it moves no cursor")
    tap(button)
    compare(s.navi.opened, "", "it opens no run")
    compare(s.history.showOlderCalls.join(","), "/home/u/a", "it asks the history once")
  }

  // Review Focus 2.
  function test_garbage_history_and_snapshot_maps_fall_back_and_do_not_throw() {
    var a = doneRuns(10, "/home/u/a", "alpha", "a")
    var s = make(a); if (!s) return
    s.runs.runsByProject = { "/home/u/a": a }
    var cases = [[{ "/home/u/a": null }, true, "a null entry is no entry"],
                 [{ "/home/u/a": "x" }, true, "a string entry is no entry"],
                 [{ "/home/u/a": { loading: "yes", more: 1, error: 7 } }, false, "an entry with no true flag and no error"],
                 [null, true, "no history map"],
                 ["x", true, "a history map that is not an object"]]
    for (var c = 0; c < cases.length; c++) {
      s.history.historyByProject = cases[c][0]
      wait(20)
      compare(!!H.find(s.screen, "runsShowOlder0"), cases[c][1], cases[c][2])
    }
    s.history.historyByProject = {}
    s.runs.runsByProject = { "/home/u/a": "nope" }
    wait(20)
    compare(H.find(s.screen, "runsShowOlder0"), null, "a list that is not an array counts 0")
    s.runs.runsByProject = { "/home/u/a": [null, 3, "x", []].concat(a.slice(0, 9)) }
    wait(20)
    compare(H.find(s.screen, "runsShowOlder0"), null, "non-runs are not terminal: 9")
    s.runs.runsByProject = null
    wait(20)
    compare(H.find(s.screen, "runsShowOlder0"), null, "no snapshot map")
    verify(H.find(s.screen, "runRow0"), "the rows stay")
  }

  // Review Focus 5.
  function test_a_page_in_flight_reads_loading_and_takes_no_click() {
    var a = [tagged(run("run-a-done0001", "done", null, {}), "/home/u/a", "alpha")]
    var s = make(a); if (!s) return
    s.runs.runsByProject = { "/home/u/a": a }
    s.history.historyByProject = { "/home/u/a": page({ loading: true }) }
    wait(20)
    var button = H.find(s.screen, "runsShowOlder0")
    compare(button.text, "Loading older runs…")
    compare(button.enabled, false)
    compare(H.find(s.screen, "runsShowOlderError0").visible, false)
    tap(button)
    compare(s.history.showOlderCalls.length, 0, "a click while loading calls nothing")
    s.history.historyByProject = { "/home/u/a": page({ more: true }) }
    wait(20)
    compare(H.find(s.screen, "runsShowOlder0").text, "Show older", "the page landed with more")
    compare(H.find(s.screen, "runsShowOlder0").enabled, true)
    s.history.historyByProject = { "/home/u/a": page({ more: false }) }
    wait(20)
    compare(H.find(s.screen, "runsShowOlder0"), null, "exhausted")
  }

  // Review Focus 1.
  function test_a_failed_page_shows_its_sentence_in_urgent_and_stays_clickable() {
    var a = [tagged(run("run-a-done0001", "done", null, {}), "/home/u/a", "alpha")]
    var s = make(a); if (!s) return
    s.runs.runsByProject = { "/home/u/a": a }
    s.history.historyByProject = { "/home/u/a": page({ more: false, error: "unlit failed" }) }
    wait(20)
    var button = H.find(s.screen, "runsShowOlder0")
    verify(button, "a failed page keeps the button even with more false")
    compare(button.text, "Show older")
    compare(button.enabled, true)
    var line = H.find(s.screen, "runsShowOlderError0")
    compare(line.visible, true)
    compare(line.text, "unlit failed")
    verify(Qt.colorEqual(line.color, s.screen.theme.urgent), "drawn urgent")
    compare(line.wrapMode, Text.WordWrap)
    verify(topOf(s, "runsShowOlder0") < topOf(s, "runsShowOlderError0"), "under the button")
    verify(H.find(s.screen, "runRow0"), "the listed rows stay")
    tap(button)
    compare(s.history.showOlderCalls.join(","), "/home/u/a", "retry")
  }

  function test_each_chip_filters_its_rows_and_the_active_one_returns_to_all() {
    var s = make(sample()); if (!s) return
    tap(H.find(s.screen, "runChipattention"))
    compare(s.runs.runFilter, "attention")
    compare(H.find(s.screen, "runChipattention").active, true)
    compare(H.find(s.screen, "runRowId0").text, "beta")
    compare(H.find(s.screen, "runRowId1").text, "gamma")
    compare(H.find(s.screen, "runRow2"), null)
    tap(H.find(s.screen, "runChiplive"))
    compare(H.find(s.screen, "runRowId0").text, "alpha")
    compare(H.find(s.screen, "runRow1"), null)
    tap(H.find(s.screen, "runChipparked"))
    compare(H.find(s.screen, "runRowId0").text, "delta")
    compare(H.find(s.screen, "runRow1"), null)
    tap(H.find(s.screen, "runChipparked"))
    compare(s.runs.runFilter, "", "the active chip again means All")
    verify(H.find(s.screen, "runRow5"), "every run is back")
    tap(H.find(s.screen, "runChiplive"))
    tap(H.find(s.screen, "runChipall"))
    compare(s.runs.runFilter, "")
  }

  function test_the_chip_counts_ignore_the_search() {
    var s = make(sample()); if (!s) return
    s.nav.searchQuery = "gamma"
    compare(H.find(s.screen, "runChipattention").text, "Needs attention 2")
    compare(H.find(s.screen, "runRowId0").text, "gamma")
    compare(H.find(s.screen, "runRow1"), null)
  }

  function test_a_chip_and_the_search_compose_and_the_no_match_wordings_are_exact() {
    var s = make(sample()); if (!s) return
    s.runs.toggleRunFilter("live")
    s.nav.searchQuery = "beta"
    compare(H.find(s.screen, "runRow0"), null, "beta is not live")
    compare(H.find(s.screen, "runsMessage").text, "No runs match “beta”.")
    s.nav.searchQuery = ""
    s.runs.runs = [sample()[1]]
    compare(H.find(s.screen, "runsMessage").text, "No Live runs.")
    s.runs.toggleRunFilter("attention")
    s.runs.runs = [sample()[0]]
    compare(H.find(s.screen, "runsMessage").text, "No Needs attention runs.")
  }

  // ---- groups

  function test_each_project_gets_a_header_with_its_name_and_counts() {
    var s = make([tagged(run("run-a-live0001", "started", true, {}), "/home/u/a", "alpha"),
                  tagged(run("run-a-escl0002", "escalated", null, {}), "/home/u/a", "alpha"),
                  tagged(run("run-b-park0003", "stopped", null, {}), "/home/u/b", "beta"),
                  tagged(run("run-b-live0004", "started", true, {}), "/home/u/b", "beta")]); if (!s) return
    compare(shown(s, "runGroup0"), true)
    compare(shown(s, "runGroup1"), true)
    compare(H.find(s.screen, "runGroup2"), null)
    compare(H.find(s.screen, "runGroupName0").text, "alpha")
    compare(H.find(s.screen, "runGroupCounts0").text, "1 live · 1 needs attention")
    compare(H.find(s.screen, "runGroupCounts0").visible, true)
    compare(H.find(s.screen, "runGroupName1").text, "beta")
    compare(H.find(s.screen, "runGroupCounts1").text, "1 live · 1 paused")
    verify(topOf(s, "runGroup0") < topOf(s, "runRow0"), "alpha's header above alpha's first run")
    verify(topOf(s, "runRow1") < topOf(s, "runGroup1"), "beta's header after alpha's runs")
    verify(topOf(s, "runGroup1") < topOf(s, "runRow2"), "beta's header above beta's first run")
    compare(H.find(s.screen, "runGroupError0").visible, false, "no snapshot error")
  }

  function test_zero_counts_are_left_out_and_all_zero_hides_the_counts() {
    var s = make([tagged(run("run-g-done0001", "done", null, {}), "/home/u/g", "gamma"),
                  tagged(run("run-g-canc0002", "cancelled", null, {}), "/home/u/g", "gamma"),
                  tagged(run("run-d-park0003", "stopped", null, {}), "/home/u/d", "delta")]); if (!s) return
    compare(H.find(s.screen, "runGroupName0").text, "delta")
    compare(H.find(s.screen, "runGroupCounts0").text, "1 paused")
    compare(H.find(s.screen, "runGroupName1").text, "gamma")
    compare(H.find(s.screen, "runGroupCounts1").text, "")
    compare(H.find(s.screen, "runGroupCounts1").visible, false)
  }

  function test_groups_and_rows_follow_the_display_order() {
    var s = make([tagged(run("run-g-done0001", "done", null, {}), "/home/u/g", "gamma"),
                  tagged(run("run-A-live0002", "started", true, {}), "/home/u/A", "Alpha"),
                  tagged(run("run-b-dead0003", "started", false, {}), "/home/u/b", "beta"),
                  tagged(run("run-A-park0004", "stopped", null, {}), "/home/u/A", "Alpha")]); if (!s) return
    compare(H.find(s.screen, "runGroupName0").text, "beta", "attention first")
    compare(H.find(s.screen, "runGroupName1").text, "Alpha", "then live")
    compare(H.find(s.screen, "runGroupName2").text, "gamma", "then the rest")
    compare(s.runs.filteredRuns.map(function(r) { return r.id }).join(","),
            "run-b-dead0003,run-A-live0002,run-A-park0004,run-g-done0001")
    for (var i = 0; i < 4; i++)
      compare(H.find(s.screen, "runRowId" + i).text, s.runs.filteredRuns[i].id.slice(-8), "row " + i)
    compare(H.find(s.screen, "runRow4"), null)
    verify(topOf(s, "runRow0") < topOf(s, "runGroup1"))
    verify(topOf(s, "runGroup1") < topOf(s, "runRow1"))
    verify(topOf(s, "runRow2") < topOf(s, "runGroup2"))
    verify(topOf(s, "runGroup2") < topOf(s, "runRow3"))
  }

  function test_runs_without_a_project_get_no_header() {
    var s = make(sample()); if (!s) return
    compare(H.find(s.screen, "runGroup0"), null)
    verify(H.find(s.screen, "runRow0"), "the rows are there")
    compare(H.find(s.screen, "runRowId5").text, "epsilon")
  }

  function test_a_project_name_that_is_empty_shows_the_root() {
    var r = run("run-z-live0001", "started", true, {})
    r.project = { root: "/home/u/z", name: "" }
    var s = make([r]); if (!s) return
    compare(H.find(s.screen, "runGroupName0").text, "/home/u/z")
  }

  function test_the_cursor_on_the_first_run_past_a_header_marks_that_row() {
    var s = make(twoProjects()); if (!s) return
    s.nav.cursorIndex = 2
    compare(H.find(s.screen, "runRow2").hasCursor, true)
    compare(H.find(s.screen, "runRowId2").text, "zeta", "B's run")
    compare(H.find(s.screen, "runRow0").hasCursor, false)
    compare(H.find(s.screen, "runRow1").hasCursor, false)
    verify(H.find(s.screen, "runGroup1").hasCursor !== true, "a header never has the cursor")
  }

  function test_hovering_a_header_moves_no_cursor_and_a_row_past_it_reports_its_global_index() {
    var s = make(twoProjects()); if (!s) return
    // The pointer rests on the chips (not a row) first, so the move onto the
    // header is an entry: only that entry counts here.
    var chips = H.find(s.screen, "runChips")
    mouseMove(chips, 1, 1)
    s.navi.hovered = -1
    var header = H.find(s.screen, "runGroup1")
    mouseMove(header, header.width / 2, header.height / 2)
    compare(s.navi.hovered, -1)
    var row = H.find(s.screen, "runRow2")
    mouseMove(row, row.width / 2, row.height / 2)
    compare(s.navi.hovered, 2)
  }

  function test_clicking_the_first_run_past_a_header_opens_that_run() {
    var s = make(twoProjects()); if (!s) return
    tap(H.find(s.screen, "runGroup1"))
    compare(s.navi.opened, "", "a header opens nothing")
    tap(H.find(s.screen, "runRow2"))
    compare(s.navi.opened, "run-b-live0003")
  }

  function test_missing_am_shows_no_headers() {
    var s = make(twoProjects()); if (!s) return
    s.runs.amStatus = "missing"
    wait(20)
    compare(shown(s, "runGroup0"), false)
    compare(shown(s, "runsProjectError"), false)
    compare(H.find(s.screen, "runsMessage").text, "unlit is not installed or not on PATH")
  }

  // Review Focus 1.
  function test_the_counts_are_those_of_the_runs_listed_after_the_search() {
    var s = make(twoProjects()); if (!s) return
    compare(H.find(s.screen, "runGroupCounts0").text, "2 needs attention")
    s.nav.searchQuery = "escl"
    compare(H.find(s.screen, "runGroupName0").text, "alpha")
    compare(H.find(s.screen, "runGroupCounts0").text, "1 needs attention")
    compare(H.find(s.screen, "runGroup1"), null, "beta has nothing listed")
    s.nav.searchQuery = ""
    s.runs.toggleRunFilter("live")
    compare(H.find(s.screen, "runGroupName0").text, "beta", "the chip applies across groups")
    compare(H.find(s.screen, "runGroupCounts0").text, "1 live")
    compare(H.find(s.screen, "runGroup1"), null)
  }

  // Review Focus 2.
  function test_a_new_snapshot_reorders_headers_rows_and_the_cursor() {
    var s = make(twoProjects()); if (!s) return
    s.nav.cursorIndex = 0
    compare(H.find(s.screen, "runRowId0").text, "escl0001")
    s.runs.runs = [tagged(run("run-a-live0005", "started", true, {}), "/home/u/a", "alpha"),
                   tagged(run("run-b-escl0006", "escalated", null, {}), "/home/u/b", "beta")]
    compare(H.find(s.screen, "runGroupName0").text, "beta")
    compare(H.find(s.screen, "runGroupName1").text, "alpha")
    compare(H.find(s.screen, "runRowId0").text, "escl0006")
    compare(H.find(s.screen, "runRow0").hasCursor, true)
    compare(H.find(s.screen, "runRowId1").text, "live0005")
    compare(H.find(s.screen, "runRow1").hasCursor, false)
    compare(H.find(s.screen, "runRow2"), null)
  }

  // Review Focus 3.
  function test_stale_data_dims_rows_but_not_headers() {
    var s = make(twoProjects()); if (!s) return
    s.runs.stale = true
    compare(H.find(s.screen, "runRow0").opacity, 0.5)
    compare(H.find(s.screen, "runGroup0").opacity, 1)
  }

  // ---- snapshot errors

  function test_a_failed_group_shows_its_error_under_its_header() {
    var s = make(twoProjects()); if (!s) return
    s.runs.projectErrors = { "/home/u/b/": "UnlitTimeout: unlit status timed out." }
    wait(20)
    var line = H.find(s.screen, "runGroupError1")
    compare(line.visible, true)
    compare(line.text, "UnlitTimeout: unlit status timed out.")
    verify(Qt.colorEqual(line.color, s.screen.theme.urgent), "drawn urgent")
    compare(line.wrapMode, Text.WordWrap)
    compare(H.find(s.screen, "runGroupError0").visible, false, "alpha did not fail")
    verify(topOf(s, "runGroupName1") < topOf(s, "runGroupError1"), "under the name")
    verify(topOf(s, "runGroupError1") < topOf(s, "runRow2"), "above the group's first run")
  }

  function test_a_failed_project_with_nothing_listed_still_shows_its_error() {
    var s = make([tagged(run("run-a-live0001", "started", true, {}), "/home/u/a", "alpha")]); if (!s) return
    s.runs.projectRoots = [{ root: "/home/u/a", name: "alpha" }, { root: "/home/u/b", name: "beta" }]
    s.runs.projectErrors = { "/home/u/b": "UnlitFailed: boom", "/home/u/zzz": "UnlitFailed: not registered" }
    compare(H.find(s.screen, "runGroupName0").text, "alpha")
    compare(H.find(s.screen, "runGroupName1").text, "beta")
    compare(H.find(s.screen, "runGroupCounts1").visible, false, "no counts")
    compare(H.find(s.screen, "runGroupError1").text, "UnlitFailed: boom")
    compare(H.find(s.screen, "runGroupError1").visible, true)
    compare(H.find(s.screen, "runGroup2"), null, "an error for an unregistered root shows nothing")
    compare(s.runs.filteredRuns.length, 1, "the extra header adds no run")
    compare(H.find(s.screen, "runRow1"), null)
    s.runs.runs = [tagged(run("run-a-live0001", "started", true, {}), "/home/u/a", "alpha"),
                   tagged(run("run-b-live0002", "started", true, {}), "/home/u/b", "beta")]
    s.runs.toggleRunFilter("parked")
    compare(s.runs.filteredRuns.length, 0)
    compare(H.find(s.screen, "runsMessage").text, "No Paused runs.")
    compare(H.find(s.screen, "runGroupName0").text, "beta", "beta's runs are all filtered out; its error still shows")
    compare(H.find(s.screen, "runGroupError0").text, "UnlitFailed: boom")
    compare(H.find(s.screen, "runGroup1"), null, "alpha did not fail")
  }

  function test_a_project_filter_shows_a_flat_list_without_headers() {
    var s = make(twoProjects()); if (!s) return
    s.runs.projectFilter = "/home/u/b"
    compare(H.find(s.screen, "runGroup0"), null)
    compare(H.find(s.screen, "runRowId0").text, "zeta")
    compare(H.find(s.screen, "runRow1"), null)
    compare(shown(s, "runsProjectError"), false)
    s.runs.projectErrors = { "/home/u/b/": "UnlitTimeout: unlit status timed out." }
    wait(20)
    var line = H.find(s.screen, "runsProjectError")
    compare(line.visible, true)
    compare(line.text, "UnlitTimeout: unlit status timed out.")
    verify(Qt.colorEqual(line.color, s.screen.theme.urgent))
    compare(line.wrapMode, Text.WordWrap)
    verify(topOf(s, "runsProjectError") < topOf(s, "runRow0"), "above the first row")
    compare(H.find(s.screen, "runGroup0"), null, "still no header")
    s.runs.projectFilter = ""
    compare(shown(s, "runsProjectError"), false, "only under a project filter")
    compare(H.find(s.screen, "runGroupError1").text, "UnlitTimeout: unlit status timed out.")
    s.runs.amStatus = "missing"
    wait(20)
    compare(shown(s, "runGroup0"), false)
    compare(shown(s, "runGroup1"), false)
    s.runs.projectFilter = "/home/u/b"
    compare(shown(s, "runsProjectError"), false, "unlit missing hides it too")
  }

  // Review Focus 4.
  function test_malformed_errors_and_registry_entries_show_nothing_and_do_not_throw() {
    var s = make(twoProjects()); if (!s) return
    s.runs.projectRoots = [null, "x", { root: 7 }, { root: "/home/u/c", name: 3 }, { root: "/home/u/a", name: "alpha" }]
    s.runs.projectErrors = { "/home/u/b": null, "/home/u/a": 42, "/home/u/c": "UnlitFailed: c" }
    compare(H.find(s.screen, "runGroupError0").visible, false, "a non-string error is no error")
    compare(H.find(s.screen, "runGroupError1").visible, false)
    compare(H.find(s.screen, "runGroupName2").text, "/home/u/c", "a non-string name falls back to the root")
    compare(H.find(s.screen, "runGroupError2").text, "UnlitFailed: c")
    compare(H.find(s.screen, "runGroup3"), null)
    s.runs.projectErrors = null
    compare(H.find(s.screen, "runGroupError0").visible, false)
    compare(H.find(s.screen, "runGroup2"), null)
    s.runs.projectFilter = "/home/u/b"
    compare(shown(s, "runsProjectError"), false)
  }

  // Review Focus 5.
  function test_a_root_registered_twice_gets_one_failed_header() {
    var s = make([]); if (!s) return
    s.runs.projectRoots = [{ root: "/home/u/b", name: "beta" }, { root: "/home/u/b/", name: "beta again" }]
    s.runs.projectErrors = { "/home/u/b": "UnlitFailed: boom" }
    compare(H.find(s.screen, "runGroupName0").text, "beta", "the first registration's name")
    compare(H.find(s.screen, "runGroup1"), null)
    compare(H.find(s.screen, "runsMessage").text, "No runs yet.", "the status line still speaks about runs")
  }

  // ---- empty and missing

  function test_no_runs_says_so() {
    var s = make([]); if (!s) return
    var msg = H.find(s.screen, "runsMessage")
    compare(msg.text, "No runs yet.")
    compare(msg.visible, true)
  }

  function test_no_projects_registered_says_so_whatever_the_chip() {
    var s = make([]); if (!s) return
    s.runs.projectRoots = []
    var msg = H.find(s.screen, "runsMessage")
    compare(msg.text, "No projects registered.")
    compare(msg.visible, true)
    s.runs.toggleRunFilter("live")
    compare(msg.text, "No projects registered.", "a chip does not change it")
    s.nav.searchQuery = "beta"
    compare(msg.text, "No projects registered.", "nor does a search")
    s.runs.projectRoots = null
    compare(msg.text, "No projects registered.", "a registry that is not a list is empty")
    s.runs.projectRoots = [{ root: "/home/u/a", name: "alpha" }]
    compare(msg.text, "No runs match “beta”.", "a registered project brings the usual wording back")
    s.nav.searchQuery = ""
    compare(msg.text, "No Live runs.")
  }

  function test_missing_am_is_one_message_with_no_chips_or_rows() {
    var s = make(sample()); if (!s) return
    s.runs.stale = true
    s.runs.watchWarning = "CorruptJournal: bad"
    s.runs.lastError = "UnlitMissing: unlit is not installed."
    s.runs.amStatus = "missing"
    wait(20)
    var msg = H.find(s.screen, "runsMessage")
    compare(msg.text, "unlit is not installed or not on PATH")
    compare(msg.visible, true)
    compare(H.find(s.screen, "runChips").visible, false)
    compare(H.find(s.screen, "runRow0"), null, "no rows even before the store empties them")
    compare(H.find(s.screen, "runsFooter").visible, false)
    compare(H.find(s.screen, "runsSchemaBanner").visible, false)
    compare(H.find(s.screen, "runsStaleBanner").visible, false)
    compare(H.find(s.screen, "runsWarning").visible, false)
  }

  // ---- footer and banners

  function test_the_footer_says_whether_the_runs_are_watched() {
    var s = make(sample()); if (!s) return
    var footer = H.find(s.screen, "runsFooter")
    compare(footer.text, "unlit · watching")
    compare(footer.visible, true)
    s.runs.watching = false
    compare(footer.text, "unlit · not watching")
    compare(footer.visible, true)
  }

  function test_refresh_titles_calls_the_store() {
    var s = make(sample()); if (!s) return
    var button = H.find(s.screen, "runsRefreshTitles")
    verify(button, "the Refresh titles button")
    compare(button.visible, true)
    compare(button.text, "Refresh titles")
    tap(button)
    compare(s.titles.refreshCalls, 1)
    compare(s.navi.opened, "", "it opens no run")
    compare(s.nav.viewMode, "runs")
    compare(s.control.notifyCalls.length, 0, "it is not the notify switch")
    tap(button)
    compare(s.titles.refreshCalls, 2, "once per click")
    s.runs.amStatus = "missing"
    wait(20)
    compare(H.find(s.screen, "runsRefreshTitles").visible, false, "hidden while unlit is missing")
    compare(H.find(s.screen, "runsNotifyRow").visible, true, "the notify switch still shows")
  }

  function test_an_error_shows_the_last_error_in_the_footer_and_keeps_the_rows() {
    var s = make(sample()); if (!s) return
    s.runs.amStatus = "error"
    s.runs.lastError = "UnlitBadOutput: unlit status did not print JSON (exit 3)."
    compare(H.find(s.screen, "runsFooter").text, "UnlitBadOutput: unlit status did not print JSON (exit 3).")
    verify(H.find(s.screen, "runRow0"), "the last good runs stay")
  }

  function test_a_schema_mismatch_replaces_the_footer_with_a_banner() {
    var s = make(sample()); if (!s) return
    s.runs.amStatus = "schema"
    s.runs.watchSchemaError = "SchemaMismatch: schema 2"
    s.runs.lastError = "something else"
    var banner = H.find(s.screen, "runsSchemaBanner")
    compare(banner.visible, true)
    compare(banner.text, "SchemaMismatch: schema 2")
    compare(H.find(s.screen, "runsFooter").visible, false)
    verify(H.find(s.screen, "runRow0"), "the rows stay beside the banner")
    s.runs.watchSchemaError = ""
    compare(banner.text, "something else", "falls back to lastError")
    s.runs.amStatus = "ok"
    compare(banner.visible, false)
  }

  function test_stale_data_shows_a_banner_and_dims_the_rows() {
    var s = make(sample()); if (!s) return
    compare(H.find(s.screen, "runsStaleBanner").visible, false)
    compare(H.find(s.screen, "runRow0").opacity, 1)
    s.runs.stale = true
    compare(H.find(s.screen, "runsStaleBanner").visible, true)
    compare(H.find(s.screen, "runsStaleBanner").text, "Run data is out of date")
    compare(H.find(s.screen, "runRow0").opacity, 0.5)
  }

  function test_a_watch_warning_shows_one_line() {
    var s = make(sample()); if (!s) return
    var line = H.find(s.screen, "runsWarning")
    compare(line.visible, false)
    s.runs.watchWarning = "CorruptJournal: journal line 12 is not JSON"
    compare(line.visible, true)
    compare(line.text, "CorruptJournal: journal line 12 is not JSON")
  }

  // ---- the announced hello in the footer

  function test_the_footer_names_am_and_schema_1_from_the_hello() {
    var s = make(sample()); if (!s) return
    var footer = H.find(s.screen, "runsFooter")
    s.runs.amVersion = "0.1.0"
    s.runs.amSchema = 1
    compare(footer.text, "unlit 0.1.0 · schema 1 · watching")
    s.runs.watching = false
    compare(footer.text, "unlit 0.1.0 · schema 1 · not watching")
  }

  function test_the_footer_names_schema_2_from_the_hello() {
    var s = make(sample()); if (!s) return
    var footer = H.find(s.screen, "runsFooter")
    s.runs.amVersion = "0.2.0"
    s.runs.amSchema = 2
    compare(footer.text, "unlit 0.2.0 · schema 2 · watching")
  }

  function test_the_footer_without_a_hello_names_no_schema() {
    var s = make(sample()); if (!s) return
    var footer = H.find(s.screen, "runsFooter")
    compare(footer.text, "unlit · watching")
    s.runs.amSchema = 1
    s.runs.amVersion = "0.1.0"
    compare(footer.text, "unlit 0.1.0 · schema 1 · watching", "a hello arrives")
    s.runs.amSchema = 0
    s.runs.amVersion = ""
    compare(footer.text, "unlit · watching", "the hello is forgotten")
  }

  function test_the_footer_leaves_out_an_unknown_version() {
    var s = make(sample()); if (!s) return
    var footer = H.find(s.screen, "runsFooter")
    s.runs.amSchema = 2
    s.runs.amVersion = ""
    compare(footer.text, "unlit · schema 2 · watching")
  }

  function test_the_footer_shows_no_version_without_a_schema() {
    var s = make(sample()); if (!s) return
    var footer = H.find(s.screen, "runsFooter")
    s.runs.amVersion = "0.1.0"
    compare(footer.text, "unlit · watching")
    s.runs.watching = false
    compare(footer.text, "unlit · not watching")
  }

  function test_flash_and_error_still_win_over_the_announced_hello() {
    var s = make(sample()); if (!s) return
    var footer = H.find(s.screen, "runsFooter")
    s.runs.amSchema = 2
    s.runs.amVersion = "0.2.0"
    s.control.flashText = "The run has finished"
    compare(footer.text, "The run has finished", "the flash alone, with no unlit prefix")
    s.control.flashText = ""
    compare(footer.text, "unlit 0.2.0 · schema 2 · watching")
    s.runs.amStatus = "error"
    s.runs.lastError = "UnlitFailed: boom"
    compare(footer.text, "UnlitFailed: boom", "the error alone, with no unlit prefix")
    s.control.flashText = "The run is still running"
    compare(footer.text, "The run is still running", "the flash wins over the error line")
    s.control.flashText = ""
    compare(footer.text, "UnlitFailed: boom")
    s.runs.amStatus = "ok"
    compare(footer.text, "unlit 0.2.0 · schema 2 · watching")
  }

  function test_the_hello_does_not_unhide_the_footer() {
    var s = make(sample()); if (!s) return
    var footer = H.find(s.screen, "runsFooter")
    s.runs.amSchema = 1
    s.runs.amVersion = "0.1.0"
    compare(footer.visible, true)
    s.runs.amStatus = "missing"
    wait(20)
    compare(footer.visible, false, "unlit is missing")
    s.runs.amStatus = "schema"
    wait(20)
    compare(footer.visible, false, "the schema banner shows")
  }

  // Review Focus 1.
  function test_a_hello_that_arrives_under_the_error_line_shows_once_the_error_clears() {
    var s = make(sample()); if (!s) return
    var footer = H.find(s.screen, "runsFooter")
    s.runs.amStatus = "error"
    s.runs.lastError = "UnlitFailed: boom"
    s.runs.amSchema = 1
    s.runs.amVersion = "0.1.0"
    compare(footer.text, "UnlitFailed: boom")
    s.runs.amStatus = "ok"
    compare(footer.text, "unlit 0.1.0 · schema 1 · watching")
  }

  // Review Focus 2.
  function test_a_hello_forgotten_under_a_flash_is_not_shown_after_it() {
    var s = make(sample()); if (!s) return
    var footer = H.find(s.screen, "runsFooter")
    s.runs.amSchema = 2
    s.runs.amVersion = "0.2.0"
    s.control.flashText = "The run has finished"
    s.runs.amSchema = 0
    s.runs.amVersion = ""
    s.runs.watching = false
    compare(footer.text, "The run has finished")
    s.control.flashText = ""
    compare(footer.text, "unlit · not watching")
  }

  // Review Focus 3.
  function test_the_footer_comes_back_from_the_schema_banner_with_the_hello() {
    var s = make(sample()); if (!s) return
    var footer = H.find(s.screen, "runsFooter")
    s.runs.amSchema = 2
    s.runs.amVersion = "0.2.0"
    s.runs.amStatus = "schema"
    wait(20)
    compare(footer.visible, false)
    s.runs.amStatus = "ok"
    wait(20)
    compare(footer.visible, true)
    compare(footer.text, "unlit 0.2.0 · schema 2 · watching")
  }

  // Review Focus 4.
  function test_a_two_digit_schema_prints_as_a_plain_integer() {
    var s = make(sample()); if (!s) return
    var footer = H.find(s.screen, "runsFooter")
    s.runs.amSchema = 10
    s.runs.amVersion = "1.0.0"
    compare(footer.text, "unlit 1.0.0 · schema 10 · watching")
  }

  // Review Focus 5.
  function test_a_pre_release_version_prints_verbatim() {
    var s = make(sample()); if (!s) return
    var footer = H.find(s.screen, "runsFooter")
    s.runs.amSchema = 2
    s.runs.amVersion = "0.2.0-rc.1"
    compare(footer.text, "unlit 0.2.0-rc.1 · schema 2 · watching")
  }

  // ---- robustness and visibility

  function test_malformed_runs_render_without_throwing() {
    var s = make([{}, { id: 42, status: 7, lease: "x", rows: "y", tree: null, milestone_id: {} },
                  run("run-20261004-good0007", "done", null, {}),
                  { id: "run-x-objm0008", status: "stopped", milestone_id: {}, tree: "z" }]); if (!s) return
    compare(H.find(s.screen, "runRowId0").text, "")
    compare(H.find(s.screen, "runRowId0").visible, false)
    compare(H.find(H.find(s.screen, "runRowLevel0"), "runLevelBadgeText").text, "MILESTONE")
    compare(H.find(s.screen, "runRowStateBadge0").visible, false, "an unknown state has no state badge")
    compare(H.find(s.screen, "runRowMeta0").visible, false)
    compare(H.find(s.screen, "runRowId1").text, "")
    compare(H.find(s.screen, "runRowTitle1").text, "…")
    compare(H.find(s.screen, "runRowMeta1").visible, false)
    compare(H.find(s.screen, "runRowId2").text, "good0007")
    compare(H.find(s.screen, "runRowId3").text, "objm0008", "a non-string milestone id falls back to the run id")
    compare(H.find(s.screen, "runRowMeta3").text, "paused")
    compare(H.find(s.screen, "runChipall").text, "All")
  }

  function test_the_screen_is_hidden_outside_its_section() {
    var s = make(sample()); if (!s) return
    compare(s.screen.visible, true)
    s.nav.viewMode = "run"
    compare(s.screen.visible, false)
    s.nav.viewMode = "runs"
    s.app.projects = { selectedProject: null }
    compare(s.screen.visible, true, "no project: the Runs list still shows")
    compare(H.find(s.screen, "runsNotifyRow").visible, true, "and so does the notify switch")
    compare(H.find(s.screen, "runsNotifyCaption").visible, true, "and its caption")
  }

  // ---- run controls (S2 4.2)

  SignalSpy { id: cancelSpy; signalName: "cancelRequested" }

  // A part of row i's RunControls; search inside the row's controls, since
  // every row has a runControlPause.
  function ctl(s, i, name) { return H.find(H.find(s.screen, "runRowControls" + i), "runControl" + name) }

  // 13
  function test_a_rows_buttons_show_only_while_it_has_the_cursor() {
    var s = make(sample()); if (!s) return
    s.nav.cursorIndex = 0
    wait(20)
    compare(ctl(s, 0, "Pause").visible, true)
    compare(ctl(s, 0, "Cancel").visible, true)
    compare(ctl(s, 3, "Resume").visible, false, "the parked row has no cursor")
    s.nav.cursorIndex = 3
    wait(20)
    compare(ctl(s, 0, "Pause").visible, false)
    compare(ctl(s, 3, "Resume").visible, true)
    s.control.pending = { "run-20261004-live0001": "pause" }
    compare(ctl(s, 0, "Pause").visible, true, "a pending request keeps its button")
    compare(ctl(s, 0, "Pause").text, "Pause requested…")
    compare(ctl(s, 0, "Pause").enabled, false)
    s.nav.cursorIndex = 5
    wait(20)
    compare(H.find(s.screen, "runRowControls5").height, 0, "a done run shows nothing under the cursor")
  }

  // 14
  function test_pause_and_resume_go_to_the_store_and_do_not_open_the_run() {
    var s = make(sample()); if (!s) return
    s.nav.cursorIndex = 0
    wait(20)
    tap(ctl(s, 0, "Pause"))
    compare(s.control.controlCalls.join(","), "pause|run-20261004-live0001")
    compare(s.navi.opened, "", "the button is not the row")
    s.nav.cursorIndex = 3
    wait(20)
    tap(ctl(s, 3, "Resume"))
    compare(s.control.controlCalls.join(","), "pause|run-20261004-live0001,resume|run-20261004-park0004")
    compare(s.navi.opened, "")
  }

  // 15
  function test_cancel_asks_the_owner_and_never_the_store() {
    var s = make(sample()); if (!s) return
    cancelSpy.target = s.screen
    cancelSpy.clear()
    s.nav.cursorIndex = 0
    wait(20)
    tap(ctl(s, 0, "Cancel"))
    compare(cancelSpy.count, 1)
    compare(cancelSpy.signalArguments[0][0], "run-20261004-live0001")
    compare(s.control.controlCalls.length, 0)
    compare(s.navi.opened, "")
  }

  SignalSpy { id: closeSpy; signalName: "closeRequested" }

  // Spec 8: Close only asks the owner.
  function test_close_asks_the_owner_and_never_the_store() {
    var s = make(sample()); if (!s) return
    closeSpy.target = s.screen
    closeSpy.clear()
    s.nav.cursorIndex = 3
    wait(20)
    tap(ctl(s, 3, "Close"))
    compare(closeSpy.count, 1)
    compare(closeSpy.signalArguments[0][0], "run-20261004-park0004")
    compare(s.control.controlCalls.length, 0, "no control(close) and no control(reset)")
    compare(s.navi.opened, "", "the button is not the row")
  }

  // Spec 8.
  function test_request_control_routes_each_ui_action() {
    var s = make(sample()); if (!s) return
    closeSpy.target = s.screen
    closeSpy.clear()
    cancelSpy.target = s.screen
    cancelSpy.clear()
    var parked = s.runs.filteredRuns[3]
    s.screen.requestControl("cancel", parked)
    s.screen.requestControl("close", parked)
    s.screen.requestControl("pause", parked)
    s.screen.requestControl("resume", parked)
    s.screen.requestControl("relaunch", parked)
    compare(cancelSpy.count, 1)
    compare(cancelSpy.signalArguments[0][0], "run-20261004-park0004")
    compare(closeSpy.count, 1)
    compare(closeSpy.signalArguments[0][0], "run-20261004-park0004")
    compare(s.control.controlCalls.join(","), "pause|run-20261004-park0004,resume|run-20261004-park0004",
            "relaunch never reaches control()")
    s.screen.requestControl("close", null)
    s.screen.requestControl("close", { id: 7 })
    s.screen.requestControl("relaunch", { status: "escalated" })
    compare(closeSpy.count, 1, "no run id: nothing")
    compare(s.control.controlCalls.length, 2)
  }

  // An escalated milestone run of project A whose relaunch target is
  // `milestone` (M1, on the stub board, by default).
  function relaunchable(milestone) {
    var r = tagged(run("run-a-escl0009", "escalated", null, { milestone: milestone === undefined ? "M1" : milestone }),
                   "/home/u/a", "alpha")
    r.branch_prefix = "old-m1"
    r.base_branch = "release"
    return r
  }

  // Spec 9 + Review Focus 2 (a trailing / on the open root).
  function test_relaunch_opens_the_prefilled_dispatch_for_a_run_of_the_open_project() {
    var s = make([relaunchable()]); if (!s) return
    s.runs.project = "/home/u/a/"
    s.nav.cursorIndex = 0
    wait(20)
    compare(ctl(s, 0, "Relaunch").visible, true)
    tap(ctl(s, 0, "Relaunch"))
    compare(s.dispatch.relaunchCalls.length, 1)
    var call = s.dispatch.relaunchCalls[0]
    verify(call.card === s.app.board.cardMap.M1, "the board's own card")
    verify(call.cardMap === s.app.board.cardMap, "the board's card map")
    compare(JSON.stringify(call.relaunch), '{"level":"milestone","cardId":"M1","prefix":"old-m1","base":"release"}')
    compare(s.control.flashes.length, 0)
    compare(s.control.controlCalls.length, 0, "relaunch never reaches control()")
    compare(s.navi.opened, "", "the button is not the row")
  }

  // Spec 9 + Review Focus 2 (a prototype-key card id).
  function test_relaunch_refusals_flash_why_and_open_nothing() {
    var s = make([relaunchable("")]); if (!s) return
    s.runs.project = "/home/u/a"
    s.screen.relaunch(s.runs.filteredRuns[0])
    compare(s.control.flashText, "This run has nothing to relaunch")
    s.runs.runs = [relaunchable("M404")]
    s.screen.relaunch(s.runs.filteredRuns[0])
    compare(s.control.flashText, "The card to relaunch is no longer on the board")
    s.runs.runs = [relaunchable("constructor")]
    s.screen.relaunch(s.runs.filteredRuns[0])
    compare(s.control.flashText, "The card to relaunch is no longer on the board", "a prototype key is no card")
    s.runs.runs = [relaunchable()]
    s.runs.project = "/home/u/b"
    s.screen.relaunch(s.runs.filteredRuns[0])
    compare(s.control.flashText, "Open this run's project to relaunch it")
    s.runs.project = ""
    s.screen.relaunch(s.runs.filteredRuns[0])
    compare(s.control.flashText, "Open this run's project to relaunch it", "no project open")
    var orphan = relaunchable()
    delete orphan.project
    s.runs.runs = [orphan]
    s.runs.project = "/home/u/a"
    s.screen.relaunch(s.runs.filteredRuns[0])
    compare(s.control.flashText, "Open this run's project to relaunch it", "a run with no project")
    s.screen.relaunch(null)
    compare(s.control.flashText, "This run has nothing to relaunch")
    compare(s.control.flashes.length, 7)
    compare(s.dispatch.relaunchCalls.length, 0)
    compare(s.control.controlCalls.length, 0)
  }

  // 16
  function test_the_error_and_waiting_lines_show_under_their_own_run_only() {
    var s = make(sample()); if (!s) return
    s.nav.cursorIndex = -1
    s.control.lastControlError = "The run is not running"
    s.control.lastControlErrorRunId = "run-20261004-escl0002"
    wait(20)
    compare(ctl(s, 1, "Error").visible, true, "whether or not the row has the cursor")
    compare(ctl(s, 1, "Error").text, "The run is not running")
    compare(ctl(s, 0, "Error").visible, false)
    compare(ctl(s, 2, "Error").visible, false)
    s.control.pending = { "run-20261004-dead0003": "resume" }
    s.control.stillWaiting = { "run-20261004-dead0003": true }
    compare(ctl(s, 2, "Waiting").visible, true)
    compare(ctl(s, 2, "Waiting").text, "still waiting — the run may be between phases or dead")
    compare(ctl(s, 2, "Resume").text, "Resume requested…")
    compare(ctl(s, 0, "Waiting").visible, false)
  }

  // Review Focus 2.
  function test_a_run_id_like_constructor_is_not_pending() {
    var s = make([run("constructor", "started", true, {}), run("__proto__", "stopped", null, {})]); if (!s) return
    s.nav.cursorIndex = 0
    wait(20)
    compare(ctl(s, 0, "Pause").text, "Pause")
    compare(ctl(s, 0, "Pause").enabled, true)
    compare(ctl(s, 0, "Waiting").visible, false)
    compare(ctl(s, 0, "Error").visible, false)
    s.nav.cursorIndex = 1
    wait(20)
    compare(ctl(s, 1, "Resume").text, "Resume")
    compare(ctl(s, 1, "Resume").enabled, true)
  }

  // Row i's visible control buttons, left to right, by label.
  function shownButtons(s, i) {
    wait(20)
    var row = H.find(H.find(s.screen, "runRowControls" + i), "runControlButtons")
    var kids = []
    for (var k = 0; k < row.children.length; k++) {
      if (row.children[k].visible) kids.push(row.children[k])
    }
    kids.sort(function(a, b) { return a.x - b.x })
    return kids.map(function(b) { return b.text }).join(",")
  }

  // Spec 7.
  function test_the_buttons_follow_the_cursor_and_the_table() {
    var s = make(sample()); if (!s) return
    s.nav.cursorIndex = -1
    wait(20)
    for (var i = 0; i < 6; i++) compare(H.find(s.screen, "runRowControls" + i).height, 0, "row " + i + " without the cursor")
    var want = ["Cancel,Pause", "Close,Relaunch", "Close,Relaunch", "Close,Resume", "", ""]
    for (var j = 0; j < 6; j++) {
      s.nav.cursorIndex = j
      compare(shownButtons(s, j), want[j], "row " + j)
      for (var o = 0; o < 6; o++) {
        if (o !== j) compare(H.find(s.screen, "runRowControls" + o).height, 0, "row " + o + " while row " + j + " has the cursor")
      }
    }
  }

  // ---- the footer flash (S2 4.3)

  // 14
  function test_a_flash_takes_the_footer_and_then_gives_it_back() {
    var s = make(sample()); if (!s) return
    var footer = H.find(s.screen, "runsFooter")
    s.control.flashText = "The run has finished"
    compare(footer.text, "The run has finished")
    compare(footer.visible, true)
    s.control.flashText = ""
    compare(footer.text, "unlit · watching")
    s.runs.amStatus = "error"
    s.runs.lastError = "UnlitFailed: boom"
    s.control.flashText = "The run is still running"
    compare(footer.text, "The run is still running", "the flash wins over the error line")
    s.control.flashText = ""
    compare(footer.text, "UnlitFailed: boom")
    s.runs.amStatus = "schema"
    s.runs.watchSchemaError = "SchemaMismatch: schema 2"
    compare(footer.visible, false)
    s.control.flashText = "A request for this run is pending"
    compare(footer.visible, true, "a flash shows even beside the schema banner")
    compare(footer.text, "A request for this run is pending")
    s.control.flashText = ""
    compare(footer.visible, false)
  }

  // ---- the Desktop notifications switch (S2 4.4, alerts 3.1)

  // 25
  function test_the_notify_switch_reads_and_asks_the_store() {
    var s = make(sample()); if (!s) return
    var row = H.find(s.screen, "runsNotifyRow")
    var toggle = H.find(s.screen, "runsNotifyToggle")
    var caption = H.find(s.screen, "runsNotifyCaption")
    verify(row, "the switch row")
    verify(toggle, "the switch")
    verify(caption, "the switch's caption")
    compare(H.find(s.screen, "runsNotifyLabel").text, "Desktop notifications")
    compare(caption.text, "From the background, panel open or closed")
    compare(caption.visible, true)
    compare(toggle.checked, false)
    s.control.notifyOnEscalation = true
    compare(toggle.checked, true)
    s.control.notifyOnEscalation = false
    compare(toggle.checked, false)
    toggle.toggled()
    compare(s.control.notifyCalls.join(","), "true", "asked once, for the flipped value")
    compare(toggle.checked, false, "the store decides; this stub did not flip it")
    compare(row.visible, true)
    verify(row.y < H.find(s.screen, "runsFooter").y, "above the footer")
    s.runs.amStatus = "missing"
    wait(20)
    compare(row.visible, true, "the setting is the project's, not unlit's")
    compare(caption.visible, true, "and so is its caption")
  }

  // 3.1
  function test_the_notify_caption_sits_under_the_label() {
    var s = make(sample()); if (!s) return
    var toggle = H.find(s.screen, "runsNotifyToggle")
    var label = H.find(s.screen, "runsNotifyLabel")
    var caption = H.find(s.screen, "runsNotifyCaption")
    verify(label, "the switch's label")
    verify(caption, "the switch's caption")
    // The stub switch has no size, and a Row skips zero-size children.
    toggle.width = 30
    toggle.height = 16
    wait(20)
    var t = toggle.mapToItem(s.screen, 0, 0)
    var l = label.mapToItem(s.screen, 0, 0)
    var c = caption.mapToItem(s.screen, 0, 0)
    verify(c.y > l.y, "the caption is under the label")
    verify(l.x > t.x + toggle.width, "the label is right of the toggle")
    verify(c.x > t.x + toggle.width, "the caption is right of the toggle")
    var text = caption.text
    s.control.notifyOnEscalation = true
    compare(caption.text, text, "the caption does not follow the switch on")
    s.control.notifyOnEscalation = false
    compare(caption.text, text, "nor off")
  }

  // ---- project chips (4.3)

  // 1
  function test_project_chips_without_an_open_project() {
    var s = make(twoProjects()); if (!s) return
    compare(shown(s, "runProjectChips"), true)
    compare(projectChipText(s, "all"), "All projects")
    compare(projectChipText(s, "/home/u/a"), "alpha 2")
    compare(projectChipText(s, "/home/u/b"), "beta 1")
    compare(H.find(s.screen, "runProjectChipthis"), null)
    compare(projectChipIds(s), "all,/home/u/a,/home/u/b", "alpha (attention) before beta (live)")
    var a = H.find(s.screen, "runProjectChip/home/u/a")
    var b = H.find(s.screen, "runProjectChip/home/u/b")
    verify(a.mapToItem(s.screen, 0, 0).x < b.mapToItem(s.screen, 0, 0).x, "alpha is drawn left of beta")
  }

  // 2
  function test_an_open_project_adds_this_project_in_place_of_its_own_chip() {
    var s = make(twoProjects()); if (!s) return
    s.runs.project = "/home/u/a/"
    compare(projectChipText(s, "this"), "This project 2")
    compare(H.find(s.screen, "runProjectChip/home/u/a"), null, "alpha is listed once, as This project")
    compare(projectChipText(s, "/home/u/b"), "beta 1")
    compare(projectChipIds(s), "all,this,/home/u/b")
  }

  // 4
  function test_the_row_hides_with_one_project_and_none_open() {
    var all = twoProjects()
    var s = make([all[0], all[2]]); if (!s) return
    compare(shown(s, "runProjectChips"), false, "one project with runs, none open")
    s.runs.project = "/home/u/a"
    compare(shown(s, "runProjectChips"), true)
    compare(projectChipIds(s), "all,this")
    compare(projectChipText(s, "this"), "This project 2")
    s.runs.project = "/home/u/b"
    compare(projectChipIds(s), "all,this,/home/u/a", "the open project is not the one with runs")
    compare(projectChipText(s, "this"), "This project 0")
    s.runs.project = ""
    s.runs.runs = sample()
    compare(shown(s, "runProjectChips"), false, "runs with no project are no project")
    s.runs.runs = []
    compare(shown(s, "runProjectChips"), false, "no runs, none open")
    s.runs.project = "/home/u/c"
    compare(shown(s, "runProjectChips"), true)
    compare(projectChipIds(s), "all,this")
    compare(projectChipText(s, "this"), "This project 0")
  }

  // 11
  function test_the_project_chips_sit_above_the_status_chips() {
    var s = make(twoProjects()); if (!s) return
    s.runs.watchWarning = "CorruptJournal: bad"
    wait(20)
    verify(topOf(s, "runsWarning") < topOf(s, "runProjectChips"), "below the banners")
    verify(topOf(s, "runProjectChips") < topOf(s, "runChips"), "above the status chips")
  }

  // 12
  function test_missing_am_hides_the_project_chips() {
    var s = make(twoProjects()); if (!s) return
    s.runs.amStatus = "missing"
    wait(20)
    compare(shown(s, "runProjectChips"), false)
    s.runs.amStatus = "schema"
    wait(20)
    compare(shown(s, "runProjectChips"), true, "a schema mismatch keeps them, as it keeps the status chips")
    s.runs.amStatus = "error"
    s.runs.stale = true
    wait(20)
    compare(shown(s, "runProjectChips"), true, "an error or stale data keeps them")
  }

  // 13
  function test_project_chip_labels_fall_back_to_the_root_and_follow_group_order() {
    var nameless = run("run-n-park0004", "stopped", null, {})
    nameless.project = { root: "/home/u/n", name: "" }
    var s = make([tagged(run("run-g-done0001", "done", null, {}), "/home/u/g", "gamma"),
                  tagged(run("run-a-live0002", "started", true, {}), "/home/u/a", "Alpha"),
                  tagged(run("run-b-escl0003", "escalated", null, {}), "/home/u/b", "beta"),
                  nameless]); if (!s) return
    compare(projectChipIds(s), "all,/home/u/b,/home/u/a,/home/u/n,/home/u/g",
            "attention, live, then name case-blind with the empty name first")
    compare(projectChipText(s, "/home/u/b"), "beta 1")
    compare(projectChipText(s, "/home/u/a"), "Alpha 1")
    compare(projectChipText(s, "/home/u/n"), "/home/u/n 1")
    compare(projectChipText(s, "/home/u/g"), "gamma 1")
  }

  // 14
  function test_a_non_string_project_shows_no_this_chip_and_does_not_throw() {
    var s = make(twoProjects()); if (!s) return
    s.runs.project = undefined
    compare(H.find(s.screen, "runProjectChipthis"), null)
    compare(projectChipIds(s), "all,/home/u/a,/home/u/b")
    s.runs.project = 7
    compare(H.find(s.screen, "runProjectChipthis"), null)
    compare(projectChipIds(s), "all,/home/u/a,/home/u/b")
  }

  // Review Focus 1.
  function test_many_project_chips_wrap_and_keep_the_status_chips_below() {
    var names = ["first-long-project-name", "second-long-project-name", "third-long-project-name",
                 "fourth-long-project-name", "fifth-long-project-name", "sixth-long-project-name"]
    var list = []
    for (var i = 0; i < names.length; i++)
      list.push(tagged(run("run-p" + i + "-done000" + i, "done", null, {}), "/home/u/p" + i, names[i]))
    var s = make(list); if (!s) return
    var row = H.find(s.screen, "runProjectChips")
    var first = H.find(s.screen, "runProjectChip/home/u/p0")
    verify(row.height > first.height * 2, "the chips wrap onto more lines")
    verify(topOf(s, "runProjectChips") + row.height <= topOf(s, "runChips"), "the status chips stay below")
    compare(shown(s, "runChips"), true)
    for (var p = 0; p < names.length; p++) {
      var chip = H.find(s.screen, "runProjectChip/home/u/p" + p)
      verify(chip.mapToItem(s.screen, 0, 0).x + chip.width <= s.screen.width, "chip " + p + " stays inside the screen")
    }
  }

  // 3
  function test_all_projects_is_the_default() {
    var s = make(twoProjects()); if (!s) return
    s.runs.project = "/home/u/a"
    compare(s.runs.projectFilter, "")
    compare(H.find(s.screen, "runProjectChipall").active, true)
    compare(H.find(s.screen, "runProjectChipthis").active, false)
    compare(H.find(s.screen, "runProjectChip/home/u/b").active, false)
  }

  // 5
  function test_a_project_chip_filters_and_clicking_it_again_returns_to_all() {
    var s = make(twoProjects()); if (!s) return
    tap(H.find(s.screen, "runProjectChip/home/u/b"))
    compare(JSON.stringify(s.runs.projectToggles), "[\"/home/u/b\"]", "one call, with beta's root")
    compare(s.runs.projectFilter, "/home/u/b")
    compare(H.find(s.screen, "runProjectChip/home/u/b").active, true)
    compare(H.find(s.screen, "runProjectChipall").active, false)
    compare(H.find(s.screen, "runGroup0"), null, "flat")
    compare(H.find(s.screen, "runRowId0").text, "zeta")
    compare(H.find(s.screen, "runRow1"), null)
    tap(H.find(s.screen, "runProjectChip/home/u/b"))
    compare(s.runs.projectToggles.length, 2)
    compare(s.runs.projectFilter, "")
    compare(H.find(s.screen, "runProjectChipall").active, true)
    compare(H.find(s.screen, "runProjectChip/home/u/b").active, false)
    compare(H.find(s.screen, "runGroupName0").text, "alpha", "grouped again")
  }

  // 6
  function test_all_projects_and_this_project_ask_the_store() {
    var s = make(twoProjects()); if (!s) return
    s.runs.toggleProjectFilter("/home/u/b")
    s.runs.projectToggles = []
    tap(H.find(s.screen, "runProjectChipall"))
    compare(JSON.stringify(s.runs.projectToggles), "[\"\"]")
    compare(s.runs.projectFilter, "")
    s.runs.project = "/home/u/a"
    s.runs.projectToggles = []
    tap(H.find(s.screen, "runProjectChipthis"))
    compare(JSON.stringify(s.runs.projectToggles), "[\"/home/u/a\"]")
    compare(s.runs.projectFilter, "/home/u/a")
    compare(H.find(s.screen, "runProjectChipthis").active, true)
    compare(H.find(s.screen, "runProjectChipall").active, false)
    compare(H.find(s.screen, "runRowId0").text, "escl0001")
    compare(H.find(s.screen, "runRowId1").text, "dead0002")
    compare(H.find(s.screen, "runRow2"), null, "alpha's runs only")
    s.runs.project = "/home/u/a/"
    compare(H.find(s.screen, "runProjectChipthis").active, true, "a trailing / on the open project still matches")
  }

  // 7
  function test_this_project_with_no_runs_stays_on_all() {
    var s = make(twoProjects()); if (!s) return
    s.runs.project = "/home/u/c"
    compare(projectChipText(s, "this"), "This project 0")
    tap(H.find(s.screen, "runProjectChipthis"))
    compare(JSON.stringify(s.runs.projectToggles), "[\"/home/u/c\"]")
    compare(s.runs.projectFilter, "")
    compare(H.find(s.screen, "runProjectChipall").active, true)
    compare(H.find(s.screen, "runProjectChipthis").active, false)
    compare(H.find(s.screen, "runGroupName0").text, "alpha", "still grouped")
  }

  // 10
  function test_a_vanished_filtered_project_falls_back_to_all_projects() {
    var s = make(twoProjects()); if (!s) return
    tap(H.find(s.screen, "runProjectChip/home/u/b"))
    compare(s.runs.projectFilter, "/home/u/b")
    var all = twoProjects()
    s.runs.runs = [all[0], all[2]]
    compare(s.runs.projectFilter, "", "the store fell back")
    compare(H.find(s.screen, "runProjectChipall").active, true)
    compare(H.find(s.screen, "runProjectChip/home/u/b"), null, "beta's chip is gone")
    compare(H.find(s.screen, "runGroupName0").text, "alpha", "headers are back")
    compare(H.find(s.screen, "runChipattention").text, "Needs attention 2")
    compare(H.find(s.screen, "runChiplive").text, "Live 0")
  }

  // Review Focus 2.
  function test_a_new_snapshot_reorders_the_chips_and_the_active_one_stays_active() {
    var s = make(twoProjects()); if (!s) return
    tap(H.find(s.screen, "runProjectChip/home/u/b"))
    s.runs.runs = [tagged(run("run-a-done0001", "done", null, {}), "/home/u/a", "alpha"),
                   tagged(run("run-b-escl0003", "escalated", null, {}), "/home/u/b", "beta")]
    compare(projectChipIds(s), "all,/home/u/b,/home/u/a", "beta needs attention now")
    compare(s.runs.projectFilter, "/home/u/b")
    compare(H.find(s.screen, "runProjectChip/home/u/b").active, true)
    compare(H.find(s.screen, "runProjectChip/home/u/a").active, false)
    compare(H.find(s.screen, "runRowId0").text, "escl0003")
  }

  // Review Focus 4.
  function test_opening_the_filtered_project_moves_the_active_chip_to_this_project() {
    var s = make(twoProjects()); if (!s) return
    tap(H.find(s.screen, "runProjectChip/home/u/b"))
    s.runs.project = "/home/u/b"
    compare(s.runs.projectFilter, "/home/u/b", "a project switch does not touch the filter")
    compare(H.find(s.screen, "runProjectChip/home/u/b"), null, "beta is listed once, as This project")
    compare(H.find(s.screen, "runProjectChipthis").active, true)
    compare(projectChipText(s, "this"), "This project 1")
    compare(projectChipText(s, "/home/u/a"), "alpha 2")
    s.runs.project = ""
    compare(H.find(s.screen, "runProjectChip/home/u/b").active, true)
  }

  // 8
  function test_status_chip_counts_apply_within_the_project_filter() {
    var s = make(twoProjects()); if (!s) return
    compare(H.find(s.screen, "runChipattention").text, "Needs attention 2")
    compare(H.find(s.screen, "runChiplive").text, "Live 1")
    s.runs.toggleProjectFilter("/home/u/b")
    compare(H.find(s.screen, "runChipattention").text, "Needs attention 0")
    compare(H.find(s.screen, "runChiplive").text, "Live 1")
    compare(H.find(s.screen, "runChipparked").text, "Paused 0")
    s.runs.toggleProjectFilter("/home/u/a")
    compare(H.find(s.screen, "runChipattention").text, "Needs attention 2")
    compare(H.find(s.screen, "runChiplive").text, "Live 0")
  }

  // 9
  function test_a_status_chip_and_the_project_filter_compose_and_project_counts_stay_whole() {
    var s = make(twoProjects()); if (!s) return
    s.runs.toggleProjectFilter("/home/u/a")
    tap(H.find(s.screen, "runChiplive"))
    compare(H.find(s.screen, "runRow0"), null, "alpha has no live run")
    compare(H.find(s.screen, "runsMessage").text, "No Live runs.")
    s.runs.toggleProjectFilter("")
    tap(H.find(s.screen, "runChipattention"))
    compare(projectChipText(s, "/home/u/b"), "beta 1", "beta's chip keeps its full count")
    compare(projectChipText(s, "/home/u/a"), "alpha 2")
  }

  // Review Focus 3.
  function test_the_search_changes_neither_project_chips_nor_status_counts() {
    var s = make(twoProjects()); if (!s) return
    s.nav.searchQuery = "zeta"
    compare(H.find(s.screen, "runRowId0").text, "zeta")
    compare(H.find(s.screen, "runRow1"), null)
    compare(projectChipText(s, "/home/u/a"), "alpha 2", "alpha's runs are all searched out; its chip stays")
    compare(projectChipText(s, "/home/u/b"), "beta 1")
    s.runs.toggleProjectFilter("/home/u/a")
    compare(H.find(s.screen, "runChipattention").text, "Needs attention 2", "counts within the filter, not the search")
    compare(H.find(s.screen, "runRow0"), null)
  }

  // Review Focus 5.
  function test_runs_without_a_project_count_under_all_projects_only() {
    var s = make(sample().concat(twoProjects())); if (!s) return
    compare(projectChipIds(s), "all,/home/u/a,/home/u/b", "untagged runs get no chip")
    compare(H.find(s.screen, "runChipattention").text, "Needs attention 4")
    compare(H.find(s.screen, "runChiplive").text, "Live 2")
    compare(H.find(s.screen, "runChipparked").text, "Paused 1")
    s.runs.toggleProjectFilter("/home/u/a")
    compare(H.find(s.screen, "runChipattention").text, "Needs attention 2")
    compare(H.find(s.screen, "runChiplive").text, "Live 0")
    compare(H.find(s.screen, "runChipparked").text, "Paused 0")
  }
}
