// tests/core/stores/tst_documents_store.qml
// The documents listing the New milestone dialog offers specs from -- driven
// through App so the wiring to the project store is exercised too.
import QtQuick
import QtTest

TestCase {
  id: tc
  name: "StoresDocumentsStore"

  property var pA: ({ root_path: "/home/u/my proj", name: "alpha" })
  property var pB: ({ root_path: "/home/u/b", name: "beta" })
  property string docList: '{"ok": true, "docs": [' +
    '{"path": "README.md", "title": "Readme", "size": 100},' +
    '{"path": "docs/specs/Design Doc.md", "title": "Design", "size": 200},' +
    '{"path": "docs/huge.md", "title": "Huge", "size": 2000000}], "truncated": false}'
  function make() {
    var comp = Qt.createComponent("../../../core/stores/App.qml")
    if (comp.status !== Component.Ready) { fail(comp.errorString()); return null }
    var app = comp.createObject(tc, { backendDir: "/plugin/core/backend/" })
    app.projects.applyStoredState('{"last_project": null}', 0)
    app.projects.applyProjectsList([pA, pB])
    return app
  }
  function paths(list) { return list.map(function(d) { return d.path }).join(",") }

  function test_the_listing_runs_the_helper_for_the_selected_project() {
    var app = make(); if (!app) return
    verify(!app.docs.lister.current, "no listing until one is asked for")
    app.docs.fetchDocs()
    var proc = app.docs.lister.current
    verify(proc, "a listing process")
    compare(app.docs.docsLoading, true)
    compare(proc.command[0], "python3")
    verify(String(proc.command[1]).endsWith("list-docs.py"))
    compare(proc.command[2], "/home/u/my proj")
    compare(proc.running, true)
  }

  function test_the_result_fills_the_list() {
    var app = make(); if (!app) return
    app.docs.fetchDocs()
    app.docs.applyDocsResult(docList, 0)
    compare(app.docs.docsLoading, false)
    compare(paths(app.docs.docs), "README.md,docs/specs/Design Doc.md,docs/huge.md")
  }

  function test_a_normal_single_run_fills_the_list() {
    var app = make(); if (!app) return
    app.docs.fetchDocs()
    var proc = app.docs.lister.current
    compare(proc.command[2], "/home/u/my proj")
    proc.outText = docList
    proc.exited(0)
    compare(app.docs.docs.length, 3)
    compare(app.docs.docsLoading, false)
    compare(app.docs.docsError, "")
  }

  function test_a_stale_exit_before_the_newer_run_completes_is_ignored() {
    var app = make(); if (!app) return
    app.docs.fetchDocs()
    var first = app.docs.lister.current
    app.docs.fetchDocs()
    var second = app.docs.lister.current
    verify(first !== second, "each launch has its own process")
    compare(first.running, false)
    first.outText = ""
    first.exited(1)
    compare(app.docs.docsError, "")
    compare(app.docs.docsLoading, true)
    second.outText = docList
    second.exited(0)
    compare(app.docs.docs.length, 3)
  }

  function test_a_stale_exit_after_the_newer_run_finished_keeps_the_good_list() {
    var app = make(); if (!app) return
    app.docs.fetchDocs()
    var first = app.docs.lister.current
    app.docs.fetchDocs()
    var second = app.docs.lister.current
    second.outText = docList
    second.exited(0)
    compare(app.docs.docs.length, 3)
    first.outText = ""
    first.exited(1)
    compare(app.docs.docs.length, 3)
    compare(app.docs.docsError, "")
    compare(app.docs.docsLoading, false)
  }

  function test_a_late_exit_from_the_previous_project_is_ignored() {
    var app = make(); if (!app) return
    app.docs.fetchDocs()
    var first = app.docs.lister.current
    compare(first.command[2], "/home/u/my proj")
    app.projects.chooseProject(pB)
    app.docs.fetchDocs()
    var second = app.docs.lister.current
    compare(second.command[2], "/home/u/b")
    second.outText = docList
    second.exited(0)
    compare(app.docs.docs.length, 3)
    first.outText = '{"ok": false, "error": "old"}'
    first.exited(1)
    compare(app.docs.docs.length, 3)
    compare(app.docs.docsError, "")
  }

  function test_a_late_exit_after_leaving_the_project_before_any_refetch_is_ignored() {
    var app = make(); if (!app) return
    app.docs.fetchDocs()
    var first = app.docs.lister.current
    app.projects.chooseProject(pB)
    first.outText = docList
    first.exited(0)
    compare(app.docs.docs.length, 0)
  }

  function test_switching_project_clears_the_documents_state() {
    var app = make(); if (!app) return
    app.docs.fetchDocs()
    app.docs.applyDocsResult('{"ok": false, "error": "boom"}', 1)
    compare(app.docs.docsError, "boom")
    app.docs.fetchDocs()
    app.docs.applyDocsResult(docList, 0)
    app.projects.chooseProject(pB)
    compare(app.docs.docs.length, 0)
    compare(app.docs.docsError, "")
    compare(app.docs.docsLoading, false)
  }
}
