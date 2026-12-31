import QtQml
import Quickshell
import Quickshell.Io

// One helper script (or one `unlit` command), latest run wins. Each run gets its own Process carrying the
// sequence number and guard it was launched with, so a late exit from an older
// run -- or from a run whose guard (e.g. the selected project) has since changed
// -- can never be mistaken for the current one. Parsing is the caller's job: the
// runner hands out the raw stdout and exit code.
Scope {
  id: runner

  property string script: ""            // absolute path
  property var program: ["python3", runner.script]   // what is run; the args of run() follow it
  property string workingDirectory: ""  // "" leaves the process its default
  property bool busy: false
  property string guard: ""             // a result is applied only if this still equals the guard at launch
  property int seq: 0
  property var current: null

  signal finished(string stdout, int exitCode, string launchedGuard)

  // args: string[]; stops the previous run.
  function run(args) {
    if (current) current.running = false
    seq += 1
    busy = true
    var proc = procC.createObject(runner, { launchSeq: seq, launchGuard: guard })
    proc.command = Array.prototype.slice.call(runner.program).concat(args || [])
    if (runner.workingDirectory !== "") proc.workingDirectory = runner.workingDirectory
    current = proc
    proc.running = true
  }

  function cancel() {
    seq += 1
    if (current) current.running = false
    busy = false
  }

  Component {
    id: procC

    Process {
      id: p
      property int launchSeq: 0
      property string launchGuard: ""
      property string outText: ""
      stdout: StdioCollector { waitForEnd: true; onStreamFinished: p.outText = String(text || "") }
      stderr: StdioCollector { waitForEnd: true }
      onExited: function(exitCode) {
        // The newest run always releases `busy` on its exit, even when its
        // result is dropped because the guard has since changed -- otherwise
        // the lock would never be cleared again. An exit that a newer run has
        // already superseded changes nothing: that newer run still holds it.
        if (p.launchSeq === runner.seq) {
          runner.busy = false
          if (p.launchGuard === runner.guard) runner.finished(p.outText, exitCode, p.launchGuard)
        }
        p.destroy()
      }
    }
  }
}
