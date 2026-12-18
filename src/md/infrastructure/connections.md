# Several connections live

A tab of a server or an agent keeps its connection when another tab is shown. Its event stream (or its agent's process)
runs on, its client state follows what happens, and a click on its tab shows it at once, with no request. This is step 5
of [agents.md](agents.md) ("Order of work"), and the first half of the roadmap's "sessions of every server in one
list": the merged list is not built here.

## The facts it rests on

- **Every piece of per-server state is listed already.** `Feature` (`src/servers.fm`) names each feature that holds
  something of a server, and `FEATURE_FORGET` frees it. A new feature does not compile until it says what it forgets.
  That list is the boundary of a connection's state.
- **About 30 files read that state as `app.<field>`** (`app.sessions`, `app.permissions`, `app.cx.forms`,
  `main_pane(app)`). A request carries pointers into the App: its pane's slot, a `Remote` in a feature's struct.
- **A connection enters the interface's thread at a few places only**: an event (`event_take`), an answer (`answer`),
  a word of its link (stream up, stream down, an agent's sign-in or end), the experimental options' check. Each of them
  compared its connection with `app.conn` and dropped the rest.

## Decisions

- **A world is the client state of one connection** (`World`, `src/connections.fm`): `Server_Known`, the panes, Back
  and Forward, the activity tray, the settings' facts, the statistics, the MCP events, the free limit, and the parts of
  `App_Context` that the forgets reset (forms, busy marks, waits gone, slash commands, prompts on their way, changes,
  integrations, plugins, automations, artifacts, background jobs, the debounced reads, the stream's clock, the effects,
  the caches made from the sessions). It also holds its `Conn`.
- **The App holds the shown world inline; a background connection's world is parked on its `Conn`** (`Conn.world`).
  The 30 files keep reading `app.<field>`: no feature learns about connections.
- **Each entry of a connection is a swap boundary.** `world_enter` swaps the connection's parked world into the App,
  the post runs exactly as it runs for the shown connection, and `world_leave` swaps it back. A post of a connection
  that is not live is dropped, as before. The pointers that a request carries stay right: during the swap, the App's
  slots hold the world of the request's connection. `App.visiting` names the connection whose world is in for one post.
- **A switch moves the shown world.** The shown world first hides what only the screen has (`FEATURE_HIDE`), then it is
  parked on its connection, and the chosen one is swapped in. The caches' counters move (`sessions_ver`, `marks_ver`,
  `catalog_version`, the palette's server version): a cache outside the worlds is never taken for another world's. The
  conversation goes back to its place (`Scroll_Restore`, or its bottom). No request is made.
- **What only the screen has** is not part of a world: the Preview and the agents' browser tools, the shells, the
  commands' output views, the server's files dialog, and the dialogs that hold a server's ids (delete, rename,
  automations, artifacts, pair, statistics, the /btw panel, the palette's chooser). `FEATURE_HIDE` closes or forgets
  them when their world leaves the screen. Both tables are exhaustive over `Feature`: a new feature says both.
- **A pane's mark lives on its connection** (`Conn.marks`). A request's worker compares the mark of its own
  connection's pane: a swap does not make a background request look unwanted, nor a shown one.
- **A background connection's effects are dropped at `world_leave`.** A toast or a notification would act on the shown
  server (a click opens a session by id). Its tab shows instead what waits: `world_leave` keeps two marks on the
  connection, `waiting` (a permission or a form) and `running` (a busy session), and the tab draws an icon for them.
- **Its debounced reads still fire.** `worlds_tick` (after each frame) enters a parked world whose due read is ripe, so
  its session list follows its events while it is not shown.
- **The bound: `LIVE_MAX` (8) live connections.** A new one past it disconnects the one shown least recently. Each costs
  a stream thread and its workers (an agent: a process).
- **Disconnect** is in the tab's context menu. It stops the connection's threads and frees its world with its forgets
  (a parked world is entered first). The tab stays. A disconnected shown tab says "disconnected" (`Conn_State.Off`) and
  its menu offers Connect; a click on another tab and back connects it too.
- **A connection made again replaces its live one** (`server_connect(again = true)`): Try again, a server's or an
  agent's edit, this computer's server found on another port. The old world goes with the old connection.

## Refused

- **A pointer to the current world in every feature** (`app.world.sessions`). Every file changes, and each request
  then has to carry its world. The swap gives the same result at the boundaries only.
- **Dropping a background connection's events and reading everything again at the return** (the behaviour before).
  It is the reload this change removes.
- **A queue of a background connection's events, replayed at the return.** It is unbounded while an agent streams,
  and the tab cannot show a wait before the replay.
- **Background notifications.** They need a session identity that carries its server, which the merged list brings.

## Live replacement

The server owns each execution and PTY. Tower owns its connections, terminal
emulations, unsent input and local ACP processes. Closing an OpenCode connection
only stops Tower's threads and sockets. It does not stop the server, interrupt a
session or delete a PTY.

The candidate uses the saved server identity and verifies the resolved endpoint.
It opens its own event stream and waits for `server.connected`. It then reads the
active executions and the restored panes' session identities, messages, waits and
inboxes. Each read belongs to the event stream that was open when Tower issued it.
A disconnect invalidates the reads and the event cut. The next `server.connected`
starts verification again, within the original handoff deadline. A reply from an
earlier stream cannot change the model or satisfy verification. Errors in current
verification reads prevent takeover. A parked world synchronizes without changing
the shown server.

The event stream can deliver deltas that overlap a transcript page. Those deltas
have no offsets. For a resumed execution, refresh the page on delta activity
instead of appending ambiguous bytes. Resume ordinary delta handling at a new
execution boundary. Remember a bounded set of server event IDs per connection
across reopens. Accept events without an ID without guessing a duplicate.
After the first successful reads, wait for the interface to apply the events
already posted. Read a fresh transcript page for each pane with skipped deltas
at that cut. Later deltas schedule ordinary page refreshes and leave the cut
unchanged. Until takeover, the candidate sends no mutations.

A permission or form reported by both a list and a stream event is one wait.
An event can renew the wait's place in the stream order without creating a
second card or notification. A reply is a tombstone against a stale list.
During the relay, reconcile the What You Missed log without replaying system
notifications or transient toasts. Only the owner emits live notifications.

Reconnect each terminal by PTY ID and location, without creating a shell. Build
its emulation from the server's replay at cursor zero. Require a cursor marker
in a binary frame that confirms the replay covers both the full prefix and the previous client's
applied cursor. A successful socket upgrade alone does not confirm replay. The
candidate sends no terminal input, emulation replies or size changes until
takeover.
The interface verifies the marker against the bytes it has applied. If a
terminal post fails, reopen from the last cursor published to the interface.

Refuse live replacement while Tower owns an ACP process, unsent input, an
unsettled write or a client-side task without a transfer protocol. If a server,
session or terminal cannot be verified, keep the current process as the owner.
An idle client tool socket does not prevent takeover. Wait for accepted calls
and their responses. Once the old process grants takeover, it rejects new tool
calls without executing them. At commit, the replacement registers tools for the
same servers and directories.

## Subtle points

- **A swap costs a copy of the world.** `size_of(World)` is about 24 KB (four panes of 4 KB) on 2026-12-01. A post of a
  background connection swaps twice: tens of microseconds. An agent that streams a thousand deltas a second in the
  background costs a few percent of a core on the interface's thread. If that grows, the panes move behind a pointer
  first.
- **The swap never spans a build.** Posts run at `begin_build`, one at a time; `world_leave` is in the same post.
- **The counters stay global.** A world's own caches (the waiting set, the home lists) travel with it; a cache outside
  them keys on the counters, which a switch moves.
- **`stream_up` of a background connection** reads what its world shows, not the dialogs: those are the shown
  connection's (`App.visiting`).
- **A server removed or edited** disconnects its live connection; the indices of the others move with the list.
- **Reordering the tabs** (`Tabs_Options.reorder` on `server_tabs`) moves the entry in `app.servers`, moves `app.server`,
  every live `Conn.server`, and any open tab menu or edit dialog index with `ui.reorder_index_after`, and saves the new
  order to `servers.txt`. "This computer" is written as a `local` entry so its slot survives a restart; a file without
  one puts "This computer" first.
