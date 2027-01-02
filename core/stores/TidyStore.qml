import QtQml
import Quickshell
import Quickshell.Io
import "../domain/tidy.js" as Tidy

// Tidy up: an AI reads the project's memory notes and leaves a list of
// proposals (tidy-run.py); the owner decides, and only then are notes written
// (tidy-op.py). The list lives on disk, so closing the panel, or the shell
// starting again, loses neither it nor what was decided. One reading at a time
// per shell; it goes on when the user opens another project, and only its own
// project shows it. Which AI does it is the helpers' business: this store and
// the screen know it by the name they are told.
Scope {
  id: store

  property string backendDir: ""      // <plugin>/core/backend/
  property var project: null          // set by App from ProjectStore.selectedProject
  property bool shown: false          // the Memories section is on the screen; set by App
  readonly property string root: store.project ? store.project.root_path : ""

  // The start dialog
  property bool startOpen: false
  property var info: null             // the last --describe answer
  readonly property bool checking: describer.busy
  readonly property string refusal: Tidy.startRefusal(store.info)
  readonly property bool canStart: store.startOpen && store.info !== null && !store.checking
    && store.refusal === "" && !store.running

  // The reading
  property bool running: false
  property string runRoot: ""
  property string runLabel: ""
  property real startedAt: 0          // ms since the epoch
  property int tokens: 0
  property var runLast: null          // the numbers of the reading before this one
  property string runError: ""
  property var reader: null
  readonly property bool runVisible: store.running && store.runRoot === store.root
  readonly property string runErrorHere: store.runRoot === store.root ? store.runError : ""

  // The list
  property var list: null             // null: this project has none
  property var decisions: ({})
  property var opened: ({})           // proposal id -> true while its card is open
  property var picked: ({})           // question id -> the option being looked at (-1: own words)
  property var ownWords: ({})         // question id -> what the owner typed
  property string kind: ""            // the chip; "" for all
  property string error: ""
  property bool loadFailed: false     // `error` is of a load: the next good one ends it
  property bool reallyForget: false   // "Throw the list away" was pressed once
  property string op: ""
  readonly property bool busy: operator.busy && store.op !== "load"
  readonly property var all: store.list ? store.list.proposals : []
  readonly property var proposals: Tidy.ofKind(store.all, store.kind)
  readonly property var tally: Tidy.tally(store.all, store.decisions)
  readonly property string stage: !store.list ? "" : store.list.stage === "end" && !store.goOn ? "end" : "list"
  property bool goOn: false           // from the end page back to what is still open
  property var unsaved: []            // decisions that wait to be saved: [{ root, id, patch }]
  property var saving: null           // the one on its way
  property var withWrite: []          // those a writing took along; back if it is refused

  readonly property alias describer: describer
  readonly property alias operator: operator
  readonly property alias saver: saver

  // Notes were written or put back: the listing is another one now.
  signal notesChanged()
  // The list is gone: the page has nothing to show.
  signal closed()
  signal focusRequested()

  onRootChanged: store.reset()
  // The panel lives once per monitor, and another one may have changed the list.
  onShownChanged: if (store.shown) store.fetch()

  function reset() {
    describer.cancel()
    operator.cancel()
    // A writing that is left behind tells nothing any more: what it took along is saved
    // too. If it did write, the list is another one and this is refused, unseen.
    store.unsaved = store.withWrite.concat(store.unsaved)
    store.withWrite = []
    store.save()
    store.startOpen = false
    store.info = null
    store.show(null)
    store.error = ""
  }

  // ---- start and stop

  function openStart() {
    if (store.root === "" || store.running || store.startOpen) return
    store.startOpen = true
    store.info = null
    describer.run(["--describe", store.root])
    store.focusRequested()
  }
  function cancelStart() {
    store.startOpen = false
    store.focusRequested()
  }
  function start() {
    if (!store.canStart) return
    store.startOpen = false
    store.running = true
    store.runRoot = store.root
    store.runLabel = store.info.label
    store.runLast = store.info.last
    store.startedAt = Date.now()
    store.tokens = 0
    store.runError = ""
    var p = readerC.createObject(store, {})
    p.command = ["python3", store.backendDir + "memories/tidy-run.py", store.root]
    store.reader = p
    p.running = true
    store.focusRequested()
  }
  // Ends the reading here and now; its helper ends the AI and all it started.
  function stop() {
    if (!store.running) return
    var p = store.reader
    store.reader = null
    store.running = false
    store.runError = "Stopped. Nothing was changed."
    p.running = false
  }
  function readLine(p, line) {
    if (p !== store.reader) return
    var said = Tidy.parseRunLine(line)
    if (said === null) return
    if (said.ended) p.last = said
    else store.tokens = said.tokens
  }
  function readerExited(p) {
    if (p !== store.reader) return
    store.reader = null
    store.running = false
    store.runError = p.last === null ? "The reading ended without an answer." : p.last.error
    // Also after a failure: the panel of another monitor may have left a list.
    if (store.runRoot === store.root) store.fetch()
  }

  // ---- the list

  // Every command but load names the list on this screen, so an old screen changes
  // nothing. A reload keeps the error that caused it.
  function run(op, args) {
    store.op = op
    if (op !== "load") { store.error = ""; store.loadFailed = false }
    operator.run([op, store.root].concat(op === "load" ? [] : [store.list.id]).concat(args || []))
  }
  function fetch() {
    if (store.root !== "" && !store.busy) store.run("load")
  }
  function show(list) {
    // The same reading, perhaps after a writing: what is open and typed stays.
    var same = store.list !== null && list !== null && store.list.reading === list.reading
    if (!same) {
      // A new list opens its questions: nothing else can answer them.
      var open = {}
      if (list !== null) list.proposals.forEach(function(p) { if (p.kind === "ask") open[p.id] = true })
      store.opened = open
      store.picked = {}
      store.ownWords = {}
      store.goOn = false
    }
    if (!same || store.list.id !== list.id) store.kind = ""
    store.list = list
    store.decisions = list !== null ? list.decisions || {} : {}
    store.reallyForget = false
  }
  function applyOp(text, exitCode) {
    var result = Tidy.parseList(text, exitCode)
    if (!result.ok) {
      store.error = result.error
      store.loadFailed = store.op === "load"
      if (store.op === "write") {
        store.unsaved = store.withWrite.concat(store.unsaved)
        store.withWrite = []
        store.save()
      }
      // Refused perhaps because this screen was old: show what is there now.
      if (store.op !== "load") store.fetch()
      return
    }
    if (store.loadFailed) { store.error = ""; store.loadFailed = false }
    store.withWrite = []
    if (store.op !== "load") store.goOn = false
    // A decision made while this was on its way is newer than what it read.
    else if ((store.unsaved.length > 0 || store.saving !== null) && result.list !== null && store.list !== null && result.list.id === store.list.id) result.list.decisions = store.decisions
    store.show(result.list)
    if (store.op === "write" || store.op === "restore") store.notesChanged()
    if (result.list === null && store.op !== "load") store.closed()
  }

  function byId(id) {
    for (var i = 0; i < store.all.length; i++) if (store.all[i].id === id) return store.all[i]
    return null
  }
  function stateOf(p) { return Tidy.stateOf(p, store.decisions) }
  function toggle(id) {
    var next = Object.assign({}, store.opened)
    next[id] = !next[id]
    store.opened = next
  }
  function toggleKind(id) { store.kind = store.kind === id ? "" : id }

  // `patch`: only what changed, null to take a decision back. Another screen's
  // decisions on this list are left as they are.
  function decide(patch) {
    if (store.busy || store.list === null) return
    var next = Object.assign({}, store.decisions)
    Object.keys(patch).forEach(function(id) { if (patch[id] === null) delete next[id]; else next[id] = patch[id] })
    store.decisions = next
    store.error = ""
    store.loadFailed = false
    store.reallyForget = false
    store.unsaved = store.unsaved.concat([{ root: store.root, id: store.list.id, patch: patch }])
    store.save()
  }
  // One after the other: a helper that is replaced would take its decision along.
  function save() {
    if (store.saving !== null || store.unsaved.length === 0) return
    var one = store.unsaved[0]
    store.unsaved = store.unsaved.slice(1)
    store.saving = one
    saver.run(["decide", one.root, one.id, JSON.stringify(one.patch)])
  }
  function decideOne(id, decision) {
    var p = store.byId(id)
    if (p === null || p.outOfDate) return
    var patch = {}
    patch[id] = decision
    store.decide(patch)
  }
  function accept(id) {
    var p = store.byId(id)
    if (p !== null && p.kind !== "ask") store.decideOne(id, { "do": "accept" })
  }
  function skip(id) { store.decideOne(id, { "do": "skip" }) }
  function undecide(id) { store.decideOne(id, null) }
  function acceptAll() { store.decide(Tidy.acceptAll(store.all, store.decisions)) }

  // An answer that was given is what will be written, whatever was looked at since.
  function given(p) {
    var d = store.decisions[p.id]
    return d && d["do"] === "answer" ? d : null
  }
  function pickedOf(p) { return store.given(p) ? store.given(p).option : store.picked[p.id] !== undefined ? store.picked[p.id] : p.suggested >= 0 ? p.suggested : -2 }
  function pick(id, at) {
    var next = Object.assign({}, store.picked)
    next[id] = at
    store.picked = next
  }
  function setOwnWords(id, text) {
    var next = Object.assign({}, store.ownWords)
    next[id] = text
    store.ownWords = next
  }
  // The sentence this answer puts into the note; "" while there is no answer.
  function answerLine(p) {
    if (store.given(p)) return store.given(p).line
    var at = store.pickedOf(p)
    var words = at >= 0 && p.options[at] ? p.options[at].label : at === -1 ? String(store.ownWords[p.id] || "").trim() : ""
    return words === "" ? "" : Tidy.decisionLine(p.title, words, new Date())
  }
  function answer(id) {
    var p = store.byId(id)
    if (p === null || p.kind !== "ask") return
    var line = store.answerLine(p)
    if (line !== "") store.decideOne(id, { "do": "answer", "option": store.pickedOf(p), "line": line })
  }

  function write() {
    if (store.busy || store.tally.yes === 0) return
    // All decisions go along. One still on its way then names a list that is no more.
    store.withWrite = (store.saving !== null ? [store.saving] : []).concat(store.unsaved).filter(function(one) { return one.id === store.list.id })
    store.unsaved = store.unsaved.filter(function(one) { return one.id !== store.list.id })
    // A decision just taken back is still on disk: say so, or it would return.
    var all = {}
    store.withWrite.forEach(function(one) { Object.keys(one.patch).forEach(function(id) { all[id] = null }) })
    store.run("write", [JSON.stringify(Object.assign(all, store.decisions))])
  }
  function restore() { if (!store.busy && store.list !== null) store.run("restore") }
  function done() { if (!store.busy && store.list !== null) store.run("forget") }
  // The reading cost time and tokens, so throwing its list away takes two presses.
  // After a writing only the rest goes: the way back to the old notes stays.
  function forget() {
    if (!store.reallyForget) { store.reallyForget = true; return }
    if (!store.busy && store.list !== null) store.run("drop")
  }

  HelperRunner {
    id: describer
    script: store.backendDir + "memories/tidy-run.py"
    guard: store.root
    onFinished: function(stdout, exitCode, launchedGuard) { store.info = Tidy.parseDescribe(stdout, exitCode) }
  }
  HelperRunner {
    id: operator
    script: store.backendDir + "memories/tidy-op.py"
    guard: store.root
    onFinished: function(stdout, exitCode, launchedGuard) { store.applyOp(stdout, exitCode) }
  }
  // Keeps each decision as it is made, also of a project the user has just left.
  HelperRunner {
    id: saver
    script: store.backendDir + "memories/tidy-op.py"
    onFinished: function(stdout, exitCode, launchedGuard) {
      var one = store.saving
      store.saving = null
      if (exitCode !== 0 && one !== null && store.list !== null && one.id === store.list.id && !store.busy) {
        store.loadFailed = false
        store.error = Tidy.parseList(stdout, exitCode).error
        store.fetch()
      }
      store.save()
    }
  }
  Component {
    id: readerC
    Process {
      id: rp
      objectName: "tidyReader"
      property var last: null
      stdout: SplitParser { onRead: function(data) { store.readLine(rp, data) } }
      stderr: StdioCollector { waitForEnd: true }
      onExited: function(exitCode) {
        store.readerExited(rp)
        rp.destroy()
      }
    }
  }
}
