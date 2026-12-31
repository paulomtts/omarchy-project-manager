import QtQml
import Quickshell
import "../domain/documents.js" as Documents

// The project's Markdown documents (list-docs.py), which the New milestone
// dialog offers as specs. The project is handed to it by App -- it never
// reaches for another store.
Scope {
  id: store

  property string backendDir: ""      // <plugin>/core/backend/
  property var project: null          // set by App from ProjectStore.selectedProject

  property var docs: []
  property bool docsLoading: false
  property string docsError: ""

  readonly property alias lister: lister

  function fetchDocs() {
    if (!store.project) return
    store.docsLoading = true
    lister.run([store.project.root_path])
  }

  function applyDocsResult(text, exitCode) {
    var result = Documents.parseDocsResult(text, exitCode)
    store.docsLoading = false
    if (result.ok) store.docs = result.docs   // a failed listing keeps the last good one
    store.docsError = result.ok ? "" : result.error
  }

  // Everything the old project left behind, on a project change.
  function reset() {
    store.docs = []
    store.docsError = ""
    store.docsLoading = false
  }

  // The guard is the selected project's root: a listing launched for a project
  // the user has since left can never be applied.
  HelperRunner {
    id: lister
    script: store.backendDir + "documents/list-docs.py"
    guard: store.project ? store.project.root_path : ""
    onFinished: function(stdout, exitCode, launchedGuard) { store.applyDocsResult(stdout, exitCode) }
  }
}
