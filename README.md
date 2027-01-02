# Omarchy Project Manager

An [Omarchy](https://omarchy.org/) shell plugin for working across your
[`unlit`](https://github.com/paulomtts/unlit) projects, right from the bar. Pick a
project in the sidebar, then browse its kanban **Board**, its milestone
**Graph**, the
**Memories** Claude Code keeps for it, which you can read, edit, create and
delete, its unlit **Issues**, and the **Runs** the `unlit` orchestrator makes on every registered project (watched, and paused, resumed, cancelled or started from the panel). Cards and issues are read-only; the plugin's
writes are limited to a project's Claude memory
notes, the **New milestone** run (a coding agent writes cards to unlit on your
behalf) and removing a whole project from unlit (each described below, each with a
backup or snapshot).

The panel is a centered popup (about 80% of the screen), with a sidebar on the
left (project dropdown, section navigation, Delete project...) and, on the
right, a fixed toolbar above the scrolling content.

Formerly named brd-viewer (`paulomtts.brd-viewer`). Data written under the old
name stays where it is: the remembered project is read from the old location
until it is next saved, and existing snapshots and backups are left in their
`brd-viewer` folders.

## Features

- **Project dropdown** - the sidebar's top button shows the current project;
  click it or press **Ctrl+P** to open a searchable list of every project
  `unlit` has registered (`unlit projects`). Up/Down move, Enter or click selects.
- **Remembered project** - the panel reopens on the project you last viewed,
  also after a shell restart. It is stored in
  `~/.local/state/omarchy-project-manager/state.json` (`$XDG_STATE_HOME` is respected). If
  that project is no longer registered, the first one is shown.
- **Sections** - **Board** (**Ctrl+1**), **Graph** (**Ctrl+2**), **Memories** (**Ctrl+3**), **Issues** (**Ctrl+4**) and **Runs** (**Ctrl+5**), also
  reachable from the sidebar with the mouse, where each one carries its own
  icon. The digits follow the order the sidebar lists the sections in.
- **Board** - top-level cards in three status sections (Todo / In Progress /
  Done), each showing a done/total progress badge for its subtasks. A card
  reporting as blocked (derived status) appears in Todo, flagged in orange, and
  when open unlit issues are what block it the flag is followed by "N open
  issue(s)".
- **Graph** (Ctrl+2) - a pan/zoom canvas with one node per milestone (title,
  status colour, done/total progress, and a flag with the count when open unlit
  issues block it) and an arrow for each `blocked_by` link between
  milestones, laid out left to right. An arrow that skips columns runs through
  a lane of its own in each column it crosses, so it never passes behind
  another milestone (dragging a node draws its arrows straight again until the
  next organize). Where you pan and zoom, and where you drop a node, stays
  put through reloads and closing the panel (until Organize or Fit, which are
  yours to press). Arrow keys move the selection to
  the nearest node in that direction and the view follows; Enter, or the eye
  button on a node, opens the milestone's card, and Back returns to the graph.
  A click on a node focuses its branch: the node, everything it depends on,
  everything that depends on it and the arrows between them stay as they are,
  and all the rest fades. Click another node to move the focus; click the same
  node again, or the empty canvas, to end it (dragging and panning leave it
  alone, and it is not saved). Escape ends it too, before it closes the panel.
  The button at the bottom left, or a bare `r`, selects every node `unlit` is
  working on now: their branches stay and the rest fades, they pulse for a few
  seconds (not when motion is reduced), and they are brought into view when they
  are off screen or too small to read. It shows how many run, and is off when
  none does. What a run does to a node is its **colour**, with the word under
  the title: running (cyan), paused (yellow) and needs you or stopped (the
  urgent colour, which also keeps its `‼` or `✕`); any other node has its card's
  status colour. In **Story** a story takes the colour only while it is itself
  at work, held or in trouble. The canvas also
  has mouse pan/zoom, `+`/`-` and on-screen zoom/organize/fit buttons. On a
  touchpad, two fingers moving the SAME way pan the canvas and a pinch zooms it;
  Ctrl with either zooms about the pointer. (If a slide does not pan on your
  machine, start the shell with `OPM_DEBUG_WHEEL=1` and scroll over the graph:
  every wheel event it sees is logged as `[opm wheel] …` with its device, pixel
  and angle deltas, phase, modifiers and inverted flag, which is what a bug
  report about this needs.) Nodes can
  be dragged for a look around, but the graph never creates or removes links.
  A **Milestone | Story** switch in the toolbar picks the view (Milestone is
  the default; the choice is remembered for the session and survives a project
  switch). **Story** shows one node per story of *every* milestone at once,
  each milestone's stories inside a box labelled with its title (a milestone
  with no stories draws no box), and an arrow for each `blocked_by` link
  between two stories — one that crosses two milestones simply draws across
  their boxes. Behind them, a thicker, fainter curve joins the **boxes**
  themselves, so milestone-level dependency reads here as it does in the
  Milestone view: one box edge per pair, drawn when unlit says one milestone is
  blocked by the other *or* when any story in one is blocked by a story in the
  other. A story node keeps the title, status colour and open-issue flag,
  and replaces the done/total text with **pips**: one small circle per subtask
  in its status colour (todo / in progress / blocked / done, a subtask blocked
  by an open issue counted as blocked), the in-progress ones gently pulsing.
  More subtasks than fit collapse into a `+N`. Arrow keys, Enter, the eye,
  a click and Back work exactly as they do in the milestone view, on the story's
  own card; the focus follows story links, and a box with no story in the branch
  and the box edges it does not use fade too.
  A box is always exactly its own stories' bounding box: drag a story and its
  box grows, shrinks or moves to keep containing it, and no other milestone's
  box ever adopts it. Drag a box by its **label strip** to move the whole group
  — every story inside goes with it, the box edges follow, and the selection and
  arrow keys are unaffected. **Organize** lays each milestone's stories out
  inside its own box and then arranges the boxes by their dependency, so every
  story is back in its box and no two boxes overlap; **Fit** frames the boxes,
  not just the nodes. An arrangement lasts until you press Organize, exactly as a
  dragged node's position does in the Milestone view.
- **Memories** (Ctrl+3) - the project's Claude Code memory notes, from
  `~/.claude/projects/<slug>/memory/` (the slug is the project path with every
  non-alphanumeric character turned into `-`; if that folder is missing, a
  project whose session transcripts record this path is used). Each note shows
  its name, description and a type badge (User, Feedback, Project, Reference,
  Other) that you can click to filter; search matches name,
  description and file name. Open a note to read it, then **Edit** (Ctrl+E) to
  change its raw text (Ctrl+S saves, Escape leaves a clean editor and never
  discards unsaved changes), **Delete** (type `delete`), or **＋ New** (Ctrl+N)
  to create one. Every change goes through `core/backend/memories/memory-op.py`, which first copies the
  note and `MEMORY.md` to `~/.cache/omarchy-project-manager/memory-backups/`, replaces files
  atomically, and keeps the note's `- [Title](file.md) - hook` line in
  `MEMORY.md` in sync (name and description come from the note's frontmatter).
  **Tidy up** lets an AI read all the notes, the project's files and its board,
  and propose what to do: **merge** several notes, **correct** or **shorten** one,
  **remove** one, or answer a question only you can settle. Each proposal shows the
  text now and after, and the proof. Nothing is written until you accept proposals
  (one by one, or all; `a` accepts and `s` skips the highlighted one) and press
  **Write**; a question is never part of "all", and your answer goes into the note
  with its date. A note that changed since the AI read it is left alone. The old notes
  are copied to the same backup folder first, `MEMORY.md` and the links between notes
  are kept right, and **Put the old notes back** undoes it all (refused when one of
  those notes changed since). The AI cannot write: Claude is started with only its
  reading tools, in the project and a private copy of the notes. The notes do go to
  the AI's maker, as in any Claude Code session. What a run costs is shown once there
  was one: the numbers of your last run, never a guess.
  A project that was renamed since Claude Code stored its memory will show none,
  because Claude Code keys memory by path; nothing is lost on disk.
- **New milestone** - in the Board list, **＋ New milestone** opens a modal that
  builds one from a spec. Pick one of the project's Markdown documents (every
  `.md` file under `docs/`, at most 500; the Specs ones lead the list, going by
  a `tag: spec` line in the file's frontmatter or by the `docs/specs` and
  `docs/superpowers/specs` folders; search by title or path) and your default coding
  agent reads it and builds the milestone, story and subtask cards with `unlit`,
  unattended. The agent is whatever `omarchy-default-agent` reports; the
  dialog names it and says how it will run, and refuses to start when no
  default agent is set, it is not installed, or it has no supported
  unattended mode. Supported: `claude`, `codex`, `crush`, `copilot`, `pi`,
  `hermes`, `gemini`, `opencode`, `cursor-agent`, `grok`, `omp`, `muse`.
  **Only `claude` is restricted** (it runs with `--allowedTools` set to `Read`,
  `Glob`, `Grep` and one `Bash(unlit <command> *)` rule for each of `tree`, `list`,
  `show`, `next`, `add`, `update`, `block` and `unblock`, i.e. reading the project
  and running `unlit`'s board commands, never `unlit run`, `forget` or `purge`);
  every other agent runs with its own full auto-approval flags, which is
  stated in the dialog before you start.
  - While it runs, a toolbar indicator replaces the button with the elapsed
    time and a **Cancel** (which kills the agent's whole process group), and at
    the end it reports how many cards appeared, or why the run failed, plus the
    log path. The agent's output is written to
    `~/.local/state/omarchy-project-manager/agent-logs/<utc>-<project>.log`
    (`$XDG_STATE_HOME` is respected; the directory is `0700` and the file
    `0600`).
  - Limits: **one job at a time**, per shell - a second Start is refused with a
    note in the dialog, also when the run belongs to another project. The job
    is a child of the shell, so restarting the shell (or logging out) ends it;
    the cards already created stay. A run gives up after 30 minutes
    (`OPM_AGENT_TIMEOUT_SECONDS`). That shutdown kills the agent's whole
    process group - but if the shell itself is killed outright (`SIGKILL`, a
    crash) the agent is orphaned and keeps writing cards until it finishes or
    the time limit ends it; the log file is how you see what it did. The job keeps running when you switch
    project, but only its own project's Board shows it. Nothing the agent does
    is reviewed by the plugin - it writes cards to `unlit` on your behalf.
- **Archive finished** - in the Board list, **Archive finished (N)** appears
  when N milestones are done with: not archived yet, at least one card under
  them, every card at any depth done, merged, canceled or archived, and nothing
  in the milestone or its cards updated in the last 2 days. Click it to review
  the list (title, idle days, card count); **Archive all** then runs
  `unlit update <id> --status archived` on each milestone card only - its stories
  and subtasks are left alone. Cancel, Escape or a click on the backdrop writes
  nothing. A milestone that fails is named in the dialog, which stays open; the
  others stay archived. Like New milestone, this is a write the plugin does on
  your behalf, and only after that click.
- **Card detail** - kind and status badges (Milestone / Story / Subtask by
  depth; Todo / In progress / Done / Blocked), full description, a parent link
  and clickable blocked-by/children lists, resolving ids to titles. A blocker
  that is an unlit issue shows its title and `Issue · open` / `Issue · closed`
  (closed ones dimmed) and opens in the Issues section. A blocked card also
  carries an "N open issues" badge next to Blocked. Below everything, the card's
  unlit comments (author, relative time, body, oldest first), or "No comments."
  They are read-only: the panel never writes a comment. When unlit runs touch the card, a **RUNS** section lists them (newest first: state glyph, title from the run's own project's board, short id dimmed after it, phase, age); a click opens Run detail, and Back returns to the card.
- **Issues** (Ctrl+4) - unlit's issues, open first and then closed, each group
  newest-updated first. A row shows a status badge, the title, how many cards
  the issue blocks and how many comments it has. **Open**/**Closed** filter
  chips carry their counts; clicking the active one shows everything again, and
  the search box matches an issue's title, body and id. Enter or a click opens
  the issue: its status and close reason, its body as Markdown, the cards it
  blocks, its explicit references and what explicitly references it - each
  navigable when the target is a card of this board or another issue - and its
  comments. Only references written with unlit's `--ref` are listed: `unlit export`
  does not carry the ones a `[[wikilink]]` in a body creates. Read-only: the
  panel never opens, closes or comments on an issue.
- **Runs** (Ctrl+5) - the runs the `unlit` orchestrator has made on every project `unlit` has registered, reachable from the sidebar with or without a project open (Run detail too). The plugin asks `unlit` for each registered project's runs on its own (`unlit runs --repo-dir <project>`) and lists them grouped by project, each group under a header with the project's name and its live, paused and needs-attention counts; each project lists its non-terminal runs plus its 10 newest terminal ones, and runs of a repository `unlit` has not registered never appear. After each project's runs a **Show older** button fetches that project's next older page of up to 10 runs matching the current chips (never under **Live**); it shows while `unlit` is present and, for that project, its page is loading, failed or said there are more, or, with no page yet, its list holds 10 terminal runs. It reads `Loading older runs…` while the page is in flight; a failed page's reason shows under it in the urgent colour, the button stays clickable and the runs already loaded stay. Older runs are fetched only on that click, one `unlit runs` for the project plus one `unlit status` per run on the page, and never raise a toast; the loaded pages are dropped when the panel closes or when the statuses the chips ask for, or the age, change, and are kept when the project chip changes. A project that cannot be read (its folder is gone, `unlit` timed out or refused) shows why under its header and keeps the runs it had; the other projects are unaffected. A project whose board cannot be read for titles says `titles unavailable`, dimmed, in its header, and its runs keep their ids; nothing else says so (no toast, banner or error text), and that board is not asked again until **Refresh titles**, the next opening of the panel, or a change to the registered projects. With no project registered the list says `No projects registered.` A project chip row - **All projects**, **This project** while a project is open, and one chip per other project with runs, each with its run count - narrows the list to one project, shown flat; the chosen project survives a section or project switch, goes back to All projects when the panel closes, and is never saved. The panel watches the runs and can start a run on any registered project (see **Dispatch** below); a run of any registered project can also be paused, resumed, cancelled, closed or relaunched from the panel, which acts on the run's own repository whatever project is open. On the row under the cursor, only the buttons its state allows show: a running run **Cancel** and **Pause**, a paused one **Close** and **Resume**, an escalated or dead one **Close** and **Relaunch** (a run in Integrate drops Pause, Cancel and Close). No button is ever shown disabled, except that while a request is pending its button reads `<Word> requested…` until the run acts on it. **Close** asks first, in a dialog (`Close "<title>"?`, **Keep** / **Close**): the run is recorded as cancelled, nothing is deleted and no branch is touched; only the dialog's **Close** closes it, and **Keep** or Escape dismisses it. **Relaunch** on a row opens the dispatch dialog prefilled with the run's branch prefix and base, as Run detail's does; it needs the run's project open and its card still on the board, and says why otherwise. Run detail and a card's RUNS rows show the same buttons without **Relaunch** (Run detail keeps its own in its box). Each row shows the run's id dimmed (the first 8 characters of its milestone id, else the last 8 of the run id), its title -- the title of the run's milestone, story or card on that project's own board, else the kind and the id's last 8 characters (`milestone …<8>`) -- a badge naming its level (MILESTONE, STORY or SUBTASK), a RUNNING, PAUSED or NEEDS YOU badge for those three states, and on the right done/total subtasks, current phase (`paused` for a paused run) and age; a run whose process is gone says `stopped - lease lost <age> ago` there instead, and one that needs you says why on a second line. **Needs attention** (escalated or dead), **Live** (running), **Paused**, **Finished** (done, escalated or cancelled) and **All** chips carry their counts within the chosen project, clicking the active one shows All again, and the search box matches a run's id, title, current phase and state. Under **Finished** a state row offers **All finished**, **Done**, **Needs you** and **Cancelled**, and under **Finished** and **All** an age row offers **Today** (since local midnight), **7 days** (the last 7×24 hours) and **All time** (the default); neither row hides a run that is not finished, and closing the panel sets them back to All finished and All time. A run's age is its start time (`started_at`), since `unlit` records no end time; the age a row shows is likewise time since the start, except a dead run's, which is time since its last heartbeat. The footer reads `unlit <version> · schema <N> · watching` (or `not watching`), the version and schema shown once the watch's hello is known. Enter or a click opens **Run detail**, which answers three questions. *How far is it?* One bar has a piece per card (done, at work, still to come, needs you), with `6 of 12 cards done`, the time so far and, once two cards are done, about how long is left: the average time of the done cards times the cards that are not done. *What happens now?* A box names each card at work, its step (planning, building, reviewing, testing), for how long, and the last one or two useful lines it wrote; a test run writes as it goes, an agent only when its step ends. *Does anything need me?* When a card needs you the box turns to the urgent colour and says the card, the step and the reason in one sentence, with **Show its steps**; it also says when the run waits, is paused, cancelled or stopped, and for a finished run what took more than one try and the branch to merge. Below, the cards stand by story (`4 of 4`), one row each: a mark, the title without its code, `2 tries` when it took more than one, a bar in four parts (plan, build, review, test) as long as the time each took, all rows on one scale, and the total; joining all cards into one branch is the last row. A pause is not counted in a card's time. Up and Down walk the cards, Enter, Right or a click opens one (and closes it again): its full title and id, its steps and tries, and its output right under them; the arrows then walk its steps too. The steps `unlit` runs for its own books (`worktree`, `mark_in_progress`, `docs_commit`, `mark_done`) show only when they fail. **Details**, or a bare `i`, shows the run's and milestone's ids, the branch prefix, the base and the lease, and the whole reason of a stop. Cards are named by their title on the run's own project's board, else the last 8 characters of their id (`…<8>`). While that attempt or step is running, its output streams live (`● live`) and follows the bottom, with **Jump ↓** when scrolled up; it reads `● live · waiting for output` until the first text arrives -- agent harnesses and `verify` write their output when a step or command ends, so it arrives in bursts -- and ends with an `— ended: <status> —` line (the label reads `‼ ended · <status>` for a failed gate, an invalid schema or a harness error). Live output has no **Refresh**, and it runs only while the panel is open on Run detail. A finished attempt or step shows its `unlit logs` snapshot -- the last 200 lines of stdout, then the last 200 lines of stderr -- labelled `snapshot <age> ago` and `· last 200 lines` when it was cut; **Refresh** fetches it again, and a failed fetch says why and keeps the last text. `unlit logs --follow` streams stdout only, so a step's stderr is only in its snapshot, which the pane shows once a followed step ends. A step that writes no log says `This step records no output`. With an `unlit` whose `unlit logs` has no `--follow`, the pane says `This unlit cannot stream output (unlit logs --follow is missing)` and shows the snapshot, with **Refresh**. For an escalated, paused, dead or cancelled run, the box also has **Open card** and **Relaunch**, and under **Details** **Why it stopped**: a headline, the full detail, a dead run's last heartbeat, `unlit`'s own note from the card's comments and the paused cards. `unlit`'s note is shown only for runs of the open project; for another project, **Open card** and **Relaunch** are disabled until that project is opened. A run that stopped at a step opens with that card open, on the attempt that failed or the step's newest output; any other run opens on the overview. **Resume** of a milestone run with no saved verify commands opens a Resume dialog; its commands, or **run without any verification**, are saved for the project and reused by later resumes and dispatches. A cancelled run and an escalated card run cannot be resumed: **Relaunch** opens the dispatch dialog prefilled with the run's branch prefix and base, and nothing starts until **Start run**. Relaunch is also offered after `unlit` refuses a resume as not resumable or as checkpoint-mismatched. An open card has **Output** and **Events** tabs; a bare `e` (no modifier) toggles them, and every run selection starts on Output. With no card open, **Events** is at the end of the page. **Events** is the run's timeline, newest at the bottom: each row shows the time, a state glyph, a label (the title or a short card id, then the phase, or `phase.attempt` for an attempt), the status, an attempt's duration and a phase's detail. It holds at most 500 rows; the tab's count includes the events not held, shown as `… N earlier events` above the list. **All**, **Phases** and **Failures** chips filter the list. It updates live while the panel is open; the list scrolls on its own and follows new rows while it is at its bottom, and **Jump ↓** returns it there. Clicking an attempt row opens that attempt's output. Cost and tokens are not shown, because `unlit` no longer journals them, and subtasks of a project that is not open show a short card id. A failed fetch shows `Events unreadable.` with **Details**, and the pane keeps its rows. Run state is its own channel, never unlit's status, and every state has **one colour and one word everywhere**: running (cyan), paused (yellow), needs you (the theme's urgent colour; `unlit` calls it escalated), stopped (urgent too: the run's process is gone) and done (green, as a done card). The Graph's nodes, the **Board**'s cards, the Runs list, the run page, the toasts and the notifications all use them; the Board and the Graph show the state as the card's colour with the word under its title, and a sign only on what needs you (`‼`, `✕`). In the Story view a story's pips are ringed for the subtasks a run is working on now, and yellow for the ones a paused run holds. A merged, canceled or archived card keeps its own colour. The search finds a run by the word on screen and by `unlit`'s own (`needs you` and `escalated`, `paused` and `parked`). A finished run speaking for a card, or run data with no good snapshot for 30 s, is drawn dimmed, and merged, canceled and archived cards get no live mark. The toolbar's run indicator (the running, paused and needs-you runs, each a sign and a number in its state's colour, counted over every registered project; a click opens the Runs list on All projects with that chip) and the sidebar's Runs row, which shows `‼N` while N runs are escalated or dead, count every registered project, whatever the Runs list's filters. While the panel is open, a run of any registered project that newly escalates or dies gets a toast naming the run and its project, with **Open** and **Dismiss**. **Desktop notifications** (captioned "From the background, panel open or closed"), under the Runs list, is one switch for the whole viewer: with it on, a background service the shell runs once raises one desktop notification for each run of a registered project that escalates or dies, panel open or closed, on one monitor or several; the panel's toasts appear only while it is open. Alerts are not replayed: a run that escalates or dies while the shell is down or restarting is not notified. While a run is started, the service reads `unlit runs` for its project once a minute; otherwise it only follows `unlit`'s event stream. **Refresh titles**, beside the switch, reads every project's run titles again. Requirements and failure modes are under Install.
- **Dispatch** - the panel starts `unlit` runs at four levels: a subtask (`unlit run --card`), a story (`--story`), a milestone (`--milestone`) or the whole board (`--board`). Four entry points open the dispatch dialog, and none of them starts anything. A card's **▶ Dispatch** in card detail and a bare `d` on the board list's cursor card (while the search is empty) or on the open card open it on that card of the open project, at the form. The Runs toolbar's **▶ Start run**, shown on the Runs list with or without a project open, and a bare `d` on the Runs list (while the search is empty) open it at a project step: every registered project, the open one first and marked `open`, then by name. A project whose folder is gone or whose board could not be read is shown disabled with the reason and cannot be picked. Picking a project reads that project's own board and lists its targets: **Whole board**, then each milestone and story that can be dispatched and each `todo` subtask, in tree order, filterable by title or id, with `Reading the board…` while it loads; **Back**, or Backspace in the empty filter, returns to the project step. Picking a target opens the form, whose **Back** returns to the target step. **▶ Start run** is disabled, and the Runs `d` does nothing, while `unlit` is missing (`unlit is not installed or not on PATH`) or no project is registered (`No projects registered`); the card entry points are disabled while `unlit` is missing. A run started from Runs starts on the picked project, never the open one: the open project does not change, the prefix and the remembered settings are the picked project's, and the dialog stays open across a project switch. The dialog names the target (a story reads `Story "<title>" (milestone "<title>")`) and has Base, Prefix, Verify (or `run without any verification`) and Parallel. A milestone, a story or the whole board gets an `unlit` dry-run preview before **Start run**; a story's reads `N subtasks · rooted on <branch>`. A subtask has no preview, and its Start takes two clicks. A done, merged, canceled or archived card is refused with `The card is <status>`. A story whose blocker stories are not finished is refused by `unlit`, from the preview or from Start, and the dialog offers **Dispatch the milestone instead**; any other `unlit` refusal is shown verbatim. The prefix defaults to the branch prefix of the newest run of the target's milestone in the Runs list, else the last prefix used for that milestone from the panel, else the last prefix used at all, else a stem of the milestone's title, and it can be edited. After a successful start the panel shows the Runs list and opens the new run once `unlit` lists it, and it remembers the verify commands, the parallelism and the prefix for the project. Starting runs needs an `unlit` with `unlit run --story` (see Install).
- **Status colors** - done is green, in progress is blue, blocked is orange;
  todo follows the theme's dim color.
- **Live refresh** - while the panel is open, watches the selected project's `unlit` database file
  and re-fetches automatically when it changes on disk (e.g. an agent
  updates the board while the panel is open), plus a manual refresh
  button. While a run is working, its writes may not reach the database file
  until it ends (the database is in WAL mode), so each change to a run also
  re-fetches the board. The watch is debounced, so a burst of writes costs one refetch.
  A reload never empties the screen: the last good picture stays until the new
  data is in, then only what changed changes. The selected card or node, the
  focused branch, pan and zoom, dragged positions, the Milestone or Story view
  and the scroll position all stay; if the selected node is gone, the nearest one
  is selected. A reload that fails shows its error above the last good picture.
  Only a project's first load starts empty. (Nodes you never dragged are placed
  by the automatic layout, so they can still move when cards or links are added
  or removed.)
  With the panel closed, changes are not re-fetched; opening the panel reads
  the board again. The exception is a **New milestone** run for the selected
  project, whose board keeps refreshing so the cards it creates are counted.
- **Breadcrumbs** - the toolbar always leads with the trail to where you are:
  `Board`, or `Board › Milestone › Story › Subtask` inside a card (`Graph ›` …
  when the card was opened from the graph, `Issues ›` when it was opened from an
  issue), `Memories › <note>` and
  `Issues › <issue title>` and `Runs › …<last 8 characters of the run id>`. Click the section crumb to go back the way the old
  "Back" did, or an ancestor crumb to open that card; the last crumb is where
  you are.
- **Keyboard navigation** - Up/Down moves the highlight (the panel scrolls to
  keep it visible) through Board cards, memory notes, issues or runs and, inside a card
  or an issue, its links (a card's parent/blocked-by/children, an issue's
  blocked cards/references/referenced-by); Enter or Right-at-end opens the
  highlighted item. A card or issue without links scrolls with
  Up/Down. Tab switches bar panels. Left goes Back from a card, memory note,
  issue or run.
- **Escape** closes the project dropdown first; otherwise, from a card,
  memory note, issue or run, goes Back; from a section list, closes the panel. If you have
  typed a search, Escape clears it first. Going Back restores the list
  highlight and scroll position you left.
- **Delete a project** - click **Delete project...** in the sidebar footer,
  then type `delete` in the confirmation dialog (a modal over a dimmed backdrop; Escape or a click outside cancels) to confirm, as in the Claude Memory plugin. This runs
  `unlit forget`, which removes the project's board from unlit. Your project's
  files are not touched. **A snapshot is always saved first**, to
  `~/Snapshots/omarchy-project-manager/<name>-<timestamp>/` (override with
  `OMARCHY_PROJECT_MANAGER_SNAPSHOT_DIR`), and if a snapshot can't be saved the project is
  not removed. Each snapshot holds `export.json` (`unlit export`: the whole
  board - cards, issues, documents, comments, tags and refs) and a
  `RESTORE.txt` with the exact commands (`unlit init`, then
  `unlit import export.json`). If `unlit export` can't run (e.g. the project
  directory is gone), `export.json` holds that project's entry of
  `unlit export --all` instead.
- No card, issue or comment is ever created or edited from the panel (the
  New-milestone agent is the one exception, and it writes through `unlit` itself).

The plugin runs `unlit` (`unlit projects`, `unlit tree`, `unlit issue list` - an older
unlit without issues simply shows none - plus one `unlit export` with each board
refresh, for the issue bodies, comments and refs. An unlit too old for `export` simply
shows no comments and no issue details), plus small helpers in its
`core/backend/<domain>/` folders: `projects/resolve-db-path.py`,
`projects/viewer-state.py` (remembers the last project),
`documents/list-docs.py` (lists a project's documents for the New-milestone dialog),
`projects/snapshot-and-forget.py` (the delete flow), and the New-milestone
helper `milestones/run-setup-milestone.py` (the unattended agent run, plus
`--describe` for which agent the dialog will use), which builds its prompt from
`milestones/setup-milestone.md` and resolves the agent's argv through
`milestones/agents.py`. For the Runs dispatch, `boards/board-tree.py` runs `unlit tree` in a picked project's folder, and its `--probe` mode only checks that each project folder exists. For the run monitor it runs only `unlit` (`unlit runs --repo-dir R` for each registered project, `unlit status`, `unlit watch --all-projects --follow`, `unlit watch --all --follow --from-now`, `unlit logs`, `unlit logs --follow` for live output, and the one-shot `unlit watch RUN [--since SEQ]`, which never takes `--follow`), plus `unlit projects` and `notify-send` for the background alerts, through the helpers in `core/backend/runs/` (`runs/runs-snapshot-all.py`, `runs/runs-snapshot.py`, `runs/runs-watch.py`, `runs/runs-logs.py`, `runs/runs-logs-follow.py`, `runs/runs-events.py`, `runs/runs-alerts.py`, `runs/notify.py`, and `runs/runs-history.py` for the older runs **Show older** fetches), and never reads unlit's SQLite database. For run titles it runs `unlit tree`, read-only, in each other registered project's folder that has runs, through `boards/board-titles.py`. unlit finds its journals under its own data dir, so the `XDG_DATA_HOME` the shell passes on to it matters.

## Install

```bash
git clone https://github.com/paulomtts/omarchy-project-manager.git
cd omarchy-project-manager
./install.sh              # links the plugin, rescans, enables it
./install.sh --with-unlit   # ...and installs the unlit CLI first if it is missing
```

The plugin reads from `unlit` (the New-milestone agent, Archive finished and
Delete project are the only things that write), and the
two are separate projects, so installing `unlit` is optional: without `--with-unlit` (or `--no-unlit`) you are
asked when it is missing, and a non-interactive run skips it. `--with-unlit` uses
`uv tool install` (or `pipx`) on `git+https://github.com/paulomtts/unlit.git`, so
it needs access to that repository; if the install fails the plugin is still
installed. Set `UNLIT_SOURCE` to install `unlit` from somewhere else. Use
`--dry-run` to see what would happen. The installer links the checkout instead
of copying it, so `git pull` updates the plugin (then run
`omarchy-restart-shell`).

Requires `unlit` on `PATH` to show anything. See <https://github.com/paulomtts/unlit>.

The run monitor also needs `unlit` on `PATH`. It is optional: without it the Runs screen says "unlit is not installed or not on PATH" and no run marks appear anywhere. The run monitor needs an `unlit` whose `unlit runs` and `unlit status` carry `as_of_seq` and whose watch hello carries `head`. With an older `unlit` each project's snapshot fails with `SchemaMismatch`: its group on the Runs screen shows an error under its header saying the plugin needs the newer unlit (the footer says it too when no project could be read); a watch whose hello lacks `head` shows a schema-mismatch banner and the runs are polled every 5 s instead of watched. A corrupt journal shows a warning line and falls back to the same poll. If no good snapshot arrives for 30 s while the panel is open, the Runs screen says "Run data is out of date" and every run mark is dimmed. Desktop notifications come from a background service the shell runs whether or not the panel is open, and it needs `unlit` too: with `unlit` missing it retries every 300 s and notifies nothing; with an `unlit` whose watch hello schema is not 1 or 2, or a store it cannot read (a corrupt journal), it stops until the plugin reloads or the shell restarts. Each failure is one line in `journalctl --user -t omarchy-shell`. Starting runs from the panel needs an `unlit` whose `unlit run` supports `--story`: `unlit run --help` must list it. `unlit` is installed as a `uv` tool; unless it is an editable install, update it after pulling unlit by running `uv tool install --reinstall .` in a clean checkout of unlit. `tests/contract/test_unlit_run_shapes.py` fails when the installed `unlit` lacks `--story`. Live output in Run detail needs an `unlit` whose `unlit logs` supports `--follow` and `--since-offset`; with an older `unlit`, Run detail says `This unlit cannot stream output (unlit logs --follow is missing)` and shows the snapshot, whose **Refresh** works. The same contract test fails when `unlit logs --help` lists neither or only one of them.

## Keybinding (optional)

Add to `~/.config/hypr/bindings.lua` (Hyprland reloads it on save):

```lua
o.bind("CTRL + SUPER + J", "Omarchy Project Manager", "omarchy-shell shell toggle paulomtts.omarchy-project-manager")
```

`CTRL + SUPER + J` is free in a stock Omarchy setup (check yours with
`hyprctl binds`); pick another key if it clashes.

## Uninstall

```bash
omarchy plugin disable paulomtts.omarchy-project-manager
rm -rf ~/.config/omarchy/plugins/paulomtts.omarchy-project-manager
```

## Development

Layout (details and rules in `docs/architecture.md`):

```
manifest.json          entryPoints.barWidget -> ui/Panel.qml
                       entryPoints.service   -> core/stores/RunAlertsService.qml
install.sh             installer (the only source file at the root)
core/domain/           pure JavaScript rules and parsers
core/backend/<domain>/ Python helpers (one JSON line each) + common/
core/stores/           non-visual QML state and workflows (App composes them)
ui/                    Panel, Shortcuts, Navigator, screens/, components/, theme/
vendor/canvas/         vendored canvas plugin (see VENDORED.md)
tests/                 core/, ui/, architecture/, contract/, helpers/, stubs/
```

Data flow: `Panel` creates one `App`; stores run `unlit` and the helpers and
expose properties; screens and components bind to them. `ui/` may use `core/`,
never the reverse.

## Tests

```bash
bash tests/run.sh [filter]   # pytest, then every QML test (optional path filter)
./run-tests.sh               # thin delegate to tests/run.sh
python3 -m pytest tests/contract -q   # unlit's board and run JSON shapes, against the installed CLI
bash tests/live-check.sh     # restarts the real shell; needs the desktop session
```

`tests/contract` runs the installed `unlit` in a throwaway project with its own
`HOME`/`XDG_DATA_HOME`/`XDG_STATE_HOME`, so your real boards are never touched;
it fails when unlit's JSON drifts from what the plugin parses, and is skipped when
`unlit` is not installed. `tests/run.sh` already includes it.
`tests/contract/test_unlit_run_shapes.py` does the same for the run side: with its own `HOME`, `XDG_DATA_HOME` and `XDG_STATE_HOME`, it previews a story with `unlit run --dry-run` and, only when `UNLIT_CONTRACT_RUNS=1` is set (it starts real runs on a scratch board, with a stub agent), seeds a story run through `unlit` commands alone and pins the `unlit runs`, `unlit status` and `unlit watch` shapes the run helpers parse; it is skipped when `unlit` is not installed, and its story tests fail, rather than skip, when the installed `unlit` has no `unlit run --story`, or when git is missing. `tests/contract/test_unlit_fixtures.py` pins the committed `unlit` captures in `tests/fixtures/unlit/` and checks the installed `unlit`, in a scratch data dir, against them; it fails when that `unlit` lacks `as_of_seq` in `unlit runs` or `head` in its watch hello.

See `docs/architecture.md` and the specs in `docs/superpowers/specs/`
(board viewer, sidebar and documents, core/ui architecture) for the design.
