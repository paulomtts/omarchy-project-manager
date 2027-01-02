.pragma library

// An invented tidy-up list, as tidy-op.py prints it: one proposal of each kind.
function side(file, text, marks) { return { file: file, text: text, marks: marks || [] } }
function proposals() {
  return [
    { id: "p1", kind: "merge", title: "Two notes about a release", reason: "They overlap", files: ["steps.md", "day.md"],
      before: [side("steps.md", "Run the checks. In May it took an hour.", ["In May it took an hour."]), side("day.md", "On Tuesday.")],
      after: [side("steps.md", "Run the checks, on Tuesday.")], left_out: "The story of May", proof: ["steps.md says so"],
      links: 2, bytes: [5300, 1100], outOfDate: false },
    { id: "p2", kind: "correct", title: "The form has moved", reason: "", files: ["form.md"],
      before: [side("form.md", "In <old>.", ["<old>"])], after: [side("form.md", "In new.", ["new"])], left_out: "",
      proof: ["new is there"], links: 0, bytes: null, outOfDate: false },
    { id: "p3", kind: "remove", title: "Summer menu", reason: "Over", files: ["summer.md"], before: [side("summer.md", "Cakes")],
      after: [], left_out: "", proof: ["It says so"], links: 1, bytes: [500, 0], outOfDate: false },
    { id: "p4", kind: "shorten", title: "Test orders", reason: "Long", files: ["orders.md"], before: [side("orders.md", "Long")],
      after: [side("orders.md", "Short")], left_out: "", proof: ["It repeats"], links: 0, bytes: [3400, 600], outOfDate: true },
    { id: "p5", kind: "ask", title: "Still the same day?", reason: "", files: ["delivery.md"], before: [side("delivery.md", "Same day")],
      left_out: "", proof: [], links: 0, bytes: null, suggested: 1, outOfDate: false,
      options: [{ label: "Same day", after: [] }, { label: "Next day", after: [side("delivery.md", "Next day", ["Next day"])] }] }
  ]
}
function list(extra) {
  return Object.assign({ id: "r1-0", reading: "r1", stage: "list", label: "Claude", numbers: { notes: 24, bytes: 62000, seconds: 310, tokens: 52000 },
    unusable: 0, decisions: {}, proposals: proposals(), ifAll: { notes: 24, bytes: 62000, notesAfter: 15, bytesAfter: 29000 } }, extra || {})
}
function report(extra) {
  return Object.assign({ written: 3, total: 5, notesBefore: 24, notesAfter: 22, bytesBefore: 62000, bytesAfter: 31000,
    indexBefore: 3900, indexAfter: 2400, backup: "/home/u/.cache/b/1", check: { missing: [], stray: [], dead: [], different: [] },
    left: [{ id: "p4", kind: "shorten", title: "Test orders", why: "outOfDate" }, { id: "p5", kind: "ask", title: "Still the same day?", why: "open" }] }, extra || {})
}
function answer(list) { return JSON.stringify({ ok: true, list: list }) }
