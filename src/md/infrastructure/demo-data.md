# Demo data: the pictures without a server

The pictures of the README and the site (`towertool shots`) come from a build of Tower that carries its own server: a
`Transport` (`src/demo.fm`) that answers every request from fixtures in memory. No opencode server, no session of a
person, no model run. A picture is the same from one run to the next.

## Decisions

- **Return the connected application.** Finish startup before returning the application by value.
  An earlier copy lacks the DevTools connection and the process handle needed for cleanup.
- **A build of its own: `-define:TOWER_DEMO=true`.** `towertool shots` builds `build/screenshots` with it. A release
  never carries the demo: the transport and the fixtures are compiled only when `TOWER_DEMO` or `ODIN_TEST` is set, so
  the tests check them and a release build has nothing of them.
- **The seam is the transport, as for an ACP agent** ([agents.md](agents.md)). `server_connect_now` makes the demo's
  connection in place of HTTP; everything above it (`answer`, `apply_event`, the views, the caps) is the program's own
  path. A picture shows what the program does with a server's answers, not a copy of the interface.
- **The fixtures are opencode v2's JSON, in files: `src/demo/*.json`, embedded by `#load`.** A fixture reads as the
  server's answer it stands for. A route says which file answers which method and path. A path with no route answers 404
  and counts in `Demo.unanswered`; the demo test reads that count.
- **The automation editor reads the same record as the schedules list.** The demo schema advertises the OpenCode 2.6.4
  edit route. The demo reads the selected record from the list fixture and wraps it as the single-item API response.
  The picture changes the script's timeout in the form and leaves the draft unsaved. The demo executes no script.
- **The test builders stay the tests'.** `bench_test.fm` makes volume (a hundred alike sessions) and `answers_test.fm`
  the least that shows one defect. A picture needs a story: a project, its code, its sub-agents. The sharing goes the
  other way: the demo test loads the demo's fixtures and checks that every request of the views the pictures open is
  answered.
- **The clock is fixed: `DEMO_NOW`.** `now_epoch_ms` returns it in the demo build, and the fixtures' times are set
  around it: "2m ago" stays "2m ago".
- **The state of the sessions is in the answers, not in a script of events.** A sub-agent running, a permission, a
  question and the busy marks are what `/api/session/active`, the children's messages, `/permission` and `/form` say.
  The demo marks the stream ready after it installs the connection. It needs no event queue or network handshake.
- **The test run shows OpenCode's cut note.** Keep the test summary in the preview so terminal inspection still has
  the result. The full-output picture stops at the context menu. The demo needs no retained file to show the action.
- **No disk of the person's.** The local server is not looked for (`service.json` is not read). The program's settings,
  views and `pins.txt`, and its state and cache (crash reports among them), go to a folder per picture that `towertool`
  gives and deletes after it: `/tmp/tower-demo/<picture>` (the system's temporary folder on Windows). The path is fixed
  because the settings page shows it; one folder per picture because a program that still closes holds its folder.
  Settings in memory would be a second path through the program's preferences, for nothing a picture shows.
- **Motion off** (`appearance.animations=off`). A frame is the same at any moment: no transition half done, and the run's
  word stands settled (`throbber`), not between two letters.
- **The demo's data is a story, written by hand**: two projects (`tidewatch`, `harbour-site`), a session that delegates
  to three sub-agents (one done, one running with a sub-agent of its own, one waiting on a permission), a session with
  an edit, a to-do list and a test run, one with a question, one with images, a file and links. The images are made
  for it (`src/demo/tide-chart*.png`). Nothing in it names a person, a machine or a private model.
- **The Assets picture uses the chart session.** The demo returns its asset index through the experimental
  session route. The demo transport serves the chart image from an embedded blob so the normal thumbnail
  reader can show it. The other entries show the file types in the index.
- **The pins are the demo's.** At the connection, the demo pins two sessions through the program's own store
  (`session_pin`), so the sidebar shows its Pinned section by the program's own path.
- **Statistics expands Files.** Wait for the worker's context breakdown before selecting the category.
  The two file names distinguish the expanded view from the initial summary.
- **The scratch session picture stops at Home.** Press Ctrl+H from the demo conversation and wait for
  **New scratch session**. The demo exposes the action. The picture does not activate it, so it needs no scratch
  directory or new session fixture.
- **What the demo does not feed is absent, by the caps** ([agents.md](agents.md), "Capabilities"). `DEMO_CAPS` leaves
  out what needs a socket (the terminals, the browser tools) and what has no picture (pairing). The terminal's picture
  shows a background command's output view: the same grid, fed by `/api/shell/:id/output`.

## Refused

- **Recording a real server's answers.** They hold a person's paths, models and text, and they change at each record.
- **A fake opencode server process** (HTTP on a port). More code than a transport, a port to find, and a second program
  to start and stop for each picture.
