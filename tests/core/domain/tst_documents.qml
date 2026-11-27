// tests/core/domain/tst_documents.qml
import QtQuick
import QtTest
import "../../../core/domain/documents.js" as Documents

TestCase {
  name: "DomainDocuments"

  function test_parse_docs_result_success() {
    var r = Documents.parseDocsResult('{"ok": true, "docs": [{"path": "README.md", "title": "T", "size": 1}], "truncated": true}\n', 0)
    compare(r.ok, true)
    compare(r.docs.length, 1)
    compare(r.truncated, true)
    compare(r.error, "")
  }

  function test_parse_docs_result_failures_carry_a_message() {
    var h = Documents.parseDocsResult('{"ok": false, "error": "nope"}', 1)
    compare(h.ok, false); compare(h.error, "nope"); compare(h.docs.length, 0)
    var g = Documents.parseDocsResult("garbage", 0)
    compare(g.ok, false); compare(g.error, "Could not list documents.")
    compare(Documents.parseDocsResult("", 1).ok, false)
    compare(Documents.parseDocsResult(undefined, 0).ok, false)
    compare(Documents.parseDocsResult('{"ok": true, "docs": []}', 1).ok, false)
  }

  function test_parse_docs_result_defaults() {
    var r = Documents.parseDocsResult('{"ok": true}', 0)
    compare(r.ok, true); compare(r.docs.length, 0); compare(r.truncated, false)
  }

  // ---- document categories -------------------------------------------------

  function test_doc_categories_are_fixed_and_ordered() {
    compare(Documents.DOC_CATEGORIES.map(function(c) { return c.id }).join(","), "architecture,specs,standards,audits,other")
    compare(Documents.DOC_CATEGORIES.map(function(c) { return c.label }).join(","), "Architecture,Specs,Standards,Audits,Other")
    compare(Documents.docCategoryLabel("specs"), "Specs")
    compare(Documents.docCategoryLabel("nope"), "")
  }

  function test_doc_category_colors() {
    compare(Documents.docCategoryColor("architecture", "#111111"), "#b39ddb")
    compare(Documents.docCategoryColor("specs", "#111111"), "#5fa8d3")
    compare(Documents.docCategoryColor("audits", "#111111"), "#e2c15a")
    compare(Documents.docCategoryColor("weird", "#111111"), "#111111")
    compare(Documents.docCategoryColor(undefined, "#111111"), "#111111")
  }

  function test_standards_and_other_are_categories() {
    compare(Documents.docCategoryLabel("standards"), "Standards")
    compare(Documents.docCategoryLabel("other"), "Other")
    compare(Documents.docCategoryColor("standards", "#111111"), "#4db6ac")
    compare(Documents.docCategoryColor("other", "#111111"), "#111111")
  }

  function test_strip_frontmatter_hides_a_leading_yaml_block() {
    compare(Documents.stripFrontmatter("---\ntag: spec\n---\n# Title\nbody"), "# Title\nbody")
    compare(Documents.stripFrontmatter("---\r\ntag: spec\r\n---\r\nbody"), "body")
    compare(Documents.stripFrontmatter("# Title\n---\nnot front\n---\n"), "# Title\n---\nnot front\n---\n")
    compare(Documents.stripFrontmatter("---\ntag: spec\nnever closed"), "---\ntag: spec\nnever closed")
    compare(Documents.stripFrontmatter(""), "")
    compare(Documents.stripFrontmatter(undefined), "")
  }
}
