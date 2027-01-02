import QtQuick
import qs.Commons

// Every key the panel reacts to, in one place: the Ctrl chords, the run keys
// (p / r / c), the dispatch key (d: a card's dispatch on the board list and
// a card, the Runs dispatch on the Runs list), the events key (e), the Escape
// chain, the arrows the key catcher reports, and the search field's own keys.
// The ORDER of the guards here is load bearing -- a modal must swallow the
// global shortcuts, and Escape must unwind the modals before it unwinds the
// navigation -- so nothing in this file may be reordered.
// The panel hands in `actions`: close(), scrollBy(px), switchPanel(direction),
// searchAtEnd() (is the caret at the end of the search text?) and
// openDispatch(target) (a card id: open the dispatch dialog on it).
QtObject {
  id: keys

  property var app: null
  property var navigator: null
  property var actions: null

  // Shortcuts that work wherever the caret is. Returns true when it handled the
  // key. Ignored while a modal is open (modalOpen) so a stray Ctrl+P cannot
  // move things underneath it. The digit chords follow the order the sidebar
  // lists its sections in (Board, Graph, Memories, Issues, Runs).
  function handleGlobalKey(event) {
    if (!(event.modifiers & Qt.ControlModifier) || keys.modalOpen()) return false
    if (event.key === Qt.Key_P) { keys.navigator.toggleDropdown(); return true }
    if (event.key === Qt.Key_1) { keys.navigator.showSection("board"); return true }
    if (event.key === Qt.Key_2) { keys.navigator.showSection("graph"); return true }
    if (event.key === Qt.Key_3) { keys.navigator.showSection("memories"); return true }
    if (event.key === Qt.Key_4) { keys.navigator.showSection("issues"); return true }
    if (event.key === Qt.Key_5) { keys.navigator.showSection("runs"); return true }
    if (event.key === Qt.Key_N && keys.app.nav.viewMode === "memories") { keys.app.memories.openNewMemory(); return true }
    if (event.key === Qt.Key_E && keys.app.nav.viewMode === "memory") { keys.app.memories.startMemoryEdit(); return true }
    return false
  }

  // Escape (and the key catcher's close gesture): innermost thing first. The
  // run toasts come right after the modals: they are not a modal, but an
  // Escape with toasts showing never goes Back or closes the panel. An open
  // dispatch -- any state but idle, or a Runs dispatch at any step -- closes
  // like the other modals; while its start is in flight closeDispatch()
  // refuses, so that Escape does nothing at all. The Close dialog closes
  // (closeKeep) right before the cancel confirmation, matching Panel's focus
  // order; the Resume dialog after the cancel confirmation and before the
  // toasts. On the Graph a focus or a selection ends before the panel closes.
  function closeRequested() {
    keys.app.deleter.deleteTarget ? keys.app.deleter.cancelDelete() : keys.app.board.archiveOpen ? keys.app.board.cancelArchive() : keys.app.memories.memoryDeleteOpen ? keys.app.memories.cancelMemoryDelete() : keys.app.memories.newMemoryOpen ? keys.app.memories.cancelNewMemory() : keys.app.tidy.startOpen ? keys.app.tidy.cancelStart() : keys.app.milestones.dialogOpen ? keys.app.milestones.cancelDialog() : (keys.app.runDispatch.dispatchState !== "idle" || keys.app.runDispatch.dispatchStep !== "") ? keys.app.runDispatch.closeDispatch() : keys.app.runControl.closeOpen ? keys.app.runControl.closeKeep() : keys.app.runControl.cancelOpen ? keys.app.runControl.closeCancel() : keys.app.runControl.resumeRunId !== "" ? keys.app.runControl.resumeClose() : keys.app.runAlerts.toasts.length > 0 ? keys.app.runAlerts.dismissAllToasts() : (keys.app.nav.dropdownOpen ? keys.navigator.closeDropdown() : ((keys.app.nav.viewMode === "entry" || keys.app.nav.viewMode === "memory" || keys.app.nav.viewMode === "tidy" || keys.app.nav.viewMode === "issue" || keys.app.nav.viewMode === "run") ? keys.navigator.goBack() : (keys.app.nav.viewMode === "graph" && keys.actions.clearGraphFocus && keys.actions.clearGraphFocus()) ? undefined : keys.actions.close()))
  }

  // A modal is open: the global shortcuts, the run keys and d do nothing under
  // it. A dispatch is one in any state but idle, and a Runs dispatch at any
  // step.
  function modalOpen() {
    return !!(keys.app.deleter.deleteTarget || keys.app.memories.memoryDeleteOpen || keys.app.memories.newMemoryOpen || keys.app.tidy.startOpen
              || keys.app.milestones.dialogOpen || keys.app.board.archiveOpen || keys.app.runControl.cancelOpen
              || keys.app.runControl.closeOpen
              || keys.app.runDispatch.dispatchState !== "idle" || keys.app.runDispatch.dispatchStep !== ""
              || keys.app.runControl.resumeRunId !== "")
  }

  // p / r / c with no modifier at all pause, resume or cancel a run, with or
  // without a project open: on Run detail the open run, on the Runs list the
  // cursor row -- there only while the search is empty, since the search field
  // has the focus and every letter types once it holds text (Shift+letter
  // always types). A refused key flashes why; c opens the cancel confirmation.
  // Returns true when it handled the key; with no target run the letter is
  // left alone.
  function handleRunKey(event) {
    if (event.modifiers !== Qt.NoModifier) return false
    var action = event.key === Qt.Key_P ? "pause" : event.key === Qt.Key_R ? "resume" : event.key === Qt.Key_C ? "cancel" : ""
    if (action === "") return false
    var mode = keys.app.nav.viewMode
    if (mode !== "runs" && mode !== "run") return false
    if (keys.modalOpen() || keys.app.nav.dropdownOpen) return false
    if (mode === "runs" && keys.app.nav.searchQuery !== "") return false
    var run = mode === "run" ? keys.app.runs.runById(keys.app.runs.selectedRunId) : keys.app.runs.filteredRuns[keys.app.nav.cursorIndex]
    var id = run && typeof run.id === "string" ? run.id : ""
    if (id === "") return false
    var reason = keys.app.runControl.refusalOf(action, id)
    if (reason !== "") keys.app.runControl.flash(reason)
    else if (action === "cancel") keys.app.runControl.openCancel(id)
    else keys.app.runControl.control(action, id)
    return true
  }

  // d with no modifier at all opens the dispatch dialog -- it never starts
  // anything. On the Runs list it opens the Runs dispatch at its project
  // step (dispatchOpenFromRuns), with or without a project open; it needs unlit
  // and a usable registered root. On the board list it opens the cursor
  // card's dispatch and on a card that card's (actions.openDispatch); those
  // need a project and unlit. On both lists only while the search is empty: the
  // search field has the focus and every letter types once it holds text
  // (Shift+D always types). Under a modal or the open dropdown, on Run
  // detail, or anywhere else, the letter is left alone.
  function handleDispatchKey(event) {
    if (event.modifiers !== Qt.NoModifier || event.key !== Qt.Key_D) return false
    var mode = keys.app.nav.viewMode
    if (mode === "runs") {
      if (keys.app.nav.searchQuery !== "" || keys.modalOpen() || keys.app.nav.dropdownOpen) return false
      if (keys.app.runs.amStatus === "missing" || keys.app.runs.usableRoots().length === 0) return false
      keys.app.runDispatch.dispatchOpenFromRuns()
      return true
    }
    if (!keys.app.projects.selectedProject || (mode !== "board" && mode !== "entry")) return false
    if (keys.app.runs.amStatus === "missing" || keys.modalOpen() || keys.app.nav.dropdownOpen) return false
    if (mode === "board" && keys.app.nav.searchQuery !== "") return false
    var card = mode === "entry" ? keys.app.board.cardMap[keys.app.board.selectedCardId]
                                : keys.app.board.boardCards[keys.app.nav.cursorIndex]
    var id = card && typeof card.id === "string" ? card.id : ""
    if (id === "") return false
    keys.actions.openDispatch(id)
    return true
  }

  // e with no modifier at all switches Run detail's bottom area between
  // Output and Events. Returns true when it did. Anywhere but Run detail,
  // under a modal or the open dropdown, the letter is left alone; Run detail
  // shows no search field, so no text field has the keys there.
  // i shows or hides the run's details the same way.
  function handleEventsKey(event) {
    if (event.modifiers !== Qt.NoModifier || (event.key !== Qt.Key_E && event.key !== Qt.Key_I)) return false
    if (keys.app.nav.viewMode !== "run" || keys.modalOpen() || keys.app.nav.dropdownOpen) return false
    if (event.key === Qt.Key_I) keys.app.runs.toggleDetails()
    else keys.app.runs.toggleDetailTab()
    return true
  }

  // r with no modifier at all selects the running nodes on the Graph, as its
  // button does; with none running it does nothing.
  function handleGraphKey(event) {
    if (event.modifiers !== Qt.NoModifier || event.key !== Qt.Key_R) return false
    if (keys.app.nav.viewMode !== "graph" || keys.modalOpen() || keys.app.nav.dropdownOpen) return false
    keys.actions.selectRunning()
    return true
  }

  // a accepts and s skips the proposal under the cursor on the Tidy up page; on
  // one already decided, or out of date, they do nothing. A question is answered
  // with its own buttons, so a leaves it alone.
  function handleTidyKey(event) {
    if (event.modifiers !== Qt.NoModifier || (event.key !== Qt.Key_A && event.key !== Qt.Key_S)) return false
    if (keys.app.nav.viewMode !== "tidy" || keys.modalOpen() || keys.app.nav.dropdownOpen) return false
    var p = keys.navigator.currentList()[keys.app.nav.cursorIndex]
    if (!p || keys.app.tidy.stateOf(p) !== "open") return false
    if (event.key === Qt.Key_A) keys.app.tidy.accept(p.id)
    else keys.app.tidy.skip(p.id)
    return true
  }

  function handleMove(dx, dy) {
    if (keys.app.nav.viewMode === "graph") {
      if (dx !== 0) keys.navigator.moveGraph(dx < 0 ? "left" : "right")
      else if (dy !== 0) keys.navigator.moveGraph(dy < 0 ? "up" : "down")
      return
    }
    if (dx < 0 && (keys.app.nav.viewMode === "entry" || keys.app.nav.viewMode === "memory" || keys.app.nav.viewMode === "tidy" || keys.app.nav.viewMode === "issue" || keys.app.nav.viewMode === "run")) { keys.navigator.goBack(); return }
    if (keys.app.nav.viewMode === "tidy") {
      // The proposals; the end page has none, so there the arrows scroll.
      if (dx > 0) keys.navigator.activateCursor()
      else if (dy !== 0 && keys.navigator.currentList().length > 0) keys.navigator.moveCursor(dy)
      else if (dy !== 0) keys.actions.scrollBy(dy * Style.space(56))
      return
    }
    if (keys.app.nav.viewMode === "run") {
      // The cards and the open card's steps; Right opens like Enter.
      if (dx > 0) keys.navigator.activateCursor()
      else if (dy !== 0) keys.navigator.moveCursor(dy)
      return
    }
    if (keys.app.nav.viewMode !== "entry" && keys.app.nav.viewMode !== "memory" && keys.app.nav.viewMode !== "issue") return
    if (dx > 0) { if (keys.app.nav.viewMode === "entry" || keys.app.nav.viewMode === "issue") keys.navigator.activateCursor(); return }
    if (dy === 0) return
    // Links are the cursor's targets; a card or an issue without any is just
    // text, so the arrows scroll it instead.
    if ((keys.app.nav.viewMode === "entry" && keys.app.board.detailLinkList.length > 0)
        || (keys.app.nav.viewMode === "issue" && keys.app.extras.detailLinkList.length > 0)) keys.navigator.moveCursor(dy)
    else keys.actions.scrollBy(dy * Style.space(56))
  }

  function handleActivate() {
    if (keys.app.nav.viewMode === "entry" || keys.app.nav.viewMode === "tidy" || keys.app.nav.viewMode === "issue" || keys.app.nav.viewMode === "run") keys.navigator.activateCursor()
    else if (keys.app.nav.viewMode === "graph") keys.navigator.activateGraphNode()
  }

  // The search field's keys. Its Escape does not go through closeRequested():
  // the run toasts go first, then a non-empty search, then the panel.
  function handleSearchKey(event) {
    if (event.key === Qt.Key_Escape) {
      if (keys.app.runAlerts.toasts.length > 0) keys.app.runAlerts.dismissAllToasts()
      else if (keys.app.nav.searchQuery !== "") { keys.app.nav.searchQuery = "" }
      else keys.actions.close()
      event.accepted = true
      return
    }
    if (event.key === Qt.Key_Right && keys.actions.searchAtEnd()) {
      keys.navigator.activateCursor(); event.accepted = true; return
    }
    if (event.key === Qt.Key_Down) { keys.navigator.moveCursor(1); event.accepted = true; return }
    if (event.key === Qt.Key_Up) { keys.navigator.moveCursor(-1); event.accepted = true; return }
    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
      keys.navigator.activateCursor(); event.accepted = true; return
    }
    if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
      keys.actions.switchPanel((event.modifiers & Qt.ShiftModifier) || event.key === Qt.Key_Backtab ? -1 : 1)
      event.accepted = true
      return
    }
  }
}
