# Tower tools (MCP / Code Mode)

Tower exposes structured tools to agents through opencode's `client-mcp` socket (`/api/experimental/client-mcp`), under the
`tower` namespace. An agent or a Code Mode script inspects and drives Tower's workspace — sessions, the Swarm graph, side
views and their tabs — through typed contracts instead of disjointed UI paths.

## Boundary with server tools

opencode's own `tools.opencode.*` namespace owns server state: creating, forking, searching, moving and interrupting
sessions, worktrees, artifacts, automations and files. Tower never duplicates server APIs unless Tower owns extra client
state or coordinates a Tower view.

- **Server owns:** session persistence, message history, model execution, permissions decisions, worktrees, files.
- **Tower owns:** which session and panes are shown, client-side pins (`pins.txt`), unread/missed state, the live Swarm
  graph (layout, `Manual` node coordinates, level, hide-finished filter, focused node and pane mode), side views and
  their tabs (Preview, Terminal, Media, Statistics, Swarm, Aside, Output), and multi-backend coordination later.
- **Delegated actions:** when a Tower tool triggers a server action (`session_rename`, `swarm_interrupt`,
  `swarm_launch`), Tower runs it through its normal `request()` path, gated by `Backend_Caps`.

## Transport and Code Mode naming

opencode v2.4.2 maps `/api/experimental/client-mcp?name=<server>&location[directory]=<dir>` into Code Mode
(`packages/core/src/tool/mcp.ts`, `runtime.ts`, `codemode/tool.ts`):

- `name` matches `^[a-zA-Z0-9_-]+$` and creates one flat Code Mode namespace: `tools.tower`.
- Every tool name passes through `normalizedName` (`[^a-zA-Z0-9_-]` becomes `_`). A dotted name such as
  `session.list` is rewritten silently to `session_list`. Tools therefore use `snake_case` with domain prefixes
  (`session_*`, `swarm_*`, `views_*`, `tabs_*`) directly.
- Permission action names in opencode are `tower_<tool_name>`. Rule globs (`tower_*`, `tower_session_*`,
  `tower_swarm_*`, `tower_views_*`, `tower_tabs_*`) match by domain.
- `outputSchema` declared in `tools/list` becomes the TypeScript return type in Code Mode. `structuredContent` in
  `tools/call` becomes the JS return value directly. Every Tower tool declares both `inputSchema` and `outputSchema`,
  and replies with `structuredContent` plus compact JSON in `content[0].text` for plain MCP clients.
- The calling session ID arrives in `params._meta["ai.opencode/sessionID"]`.

### One shared client-MCP host

Today `src/browser_mcp.odin` bundles WebSocket link management, directory-following links, JSON-RPC 2.0 dispatch and
Preview-specific DOM calls in one file, and starts only when `preview_available(app)` is true (Windows only).

Extract the transport into `src/client_mcp.odin`:

- `Client_Mcp_Host` manages one link pool per registered `Mcp_Server_Def` (`preview` and `tower`).
- Each link follows the active folder and keeps links alive for folders with busy sessions, exactly as `browser_mcp.odin`
  does today.
- `tower` runs on both Linux and Windows, independent of `preview_available(app)`.
- When `Backend_Caps` changes (server switch or ACP agent), `tools/list` omits tools whose `needs` are absent and
  emits `notifications/tools/list_changed`.
- Upgrade `preview` (`src/browser_mcp.odin`) to sit on the same host and declare `outputSchema` + `structuredContent`.

## Tool catalogue

Every tool belongs to one of three permission tiers: **Read** (no state change), **UI** (changes Tower's client state:
selection, layout, pins, views, tabs), or **Server** (sends a mutation to the opencode server).

All outputs are JSON objects with stable field names. Lists are capped (`limit`, default 50, max 200) and return
`truncated: boolean`. Errors return MCP `isError: true` with a machine-readable prefix `<code>: <message>`:
`NOT_FOUND`, `INVALID_ARGUMENT`, `UNSUPPORTED`, `FORBIDDEN`, `BUSY`, `DISCONNECTED`, `TIMEOUT`.

### 1. Sessions (`tools.tower.session_*`)

| Tool | Tier | Input | Output (`structuredContent`) | Notes |
|---|---|---|---|---|
| `session_list` | Read | `{ filter?: "all"\|"pinned"\|"running"\|"waiting"\|"archived", query?: string, limit?: int }` | `{ shownID: string\|null, sessions: SessionSummary[], truncated: bool }` | Reads Tower's cached session list; no network call. |
| `session_state` | Read | `{ sessionID?: string }` | `{ id, title, directory, parentID, status, pinned, archived, unread, shownIn: ("main"\|"swarm_pane"\|"aside")[], waitsCount, runningJobs, runningSubagents, tokens: {in, out, cost}, agent, model }` | Defaults to the caller's `_meta` session, else the shown session. |
| `session_open` | UI | `{ sessionID: string, target?: "main"\|"aside"\|"swarm_pane" }` | `{ sessionID: string, target: string, opened: bool }` | Opens the session in Tower; does not steal OS window focus. |
| `session_focus` | UI | `{ target: "main"\|"aside"\|"swarm_pane" }` | `{ target: string, sessionID: string\|null }` | Moves keyboard focus inside Tower to that pane's view. |
| `session_pin` | UI | `{ sessionID: string, pinned: bool }` | `{ sessionID: string, pinned: bool }` | Updates `pins.txt` off the UI thread. Refuses sub-agents (`INVALID_ARGUMENT`). |
| `session_rename` | Server | `{ sessionID: string, title?: string }` | `{ sessionID: string, title: string }` | Empty or omitted `title` asks the server to generate one. Needs `{.Rename}`. |
| `session_close` | UI / Server | `{ sessionID?: string, target?: "aside"\|"swarm_pane", archive?: bool }` | `{ sessionID: string, closed: bool, archived: bool }` | Closes an aside/swarm pane (UI), or archives a session when `archive: true` (Server, needs `{.Archive}`). |

`SessionSummary`: `{ id, title, directory, parentID, status: "idle"\|"running"\|"waiting"\|"error", pinned, archived, unread, waitsCount, updatedAt }`.

### 2. Swarm and sub-agents (`tools.tower.swarm_*`)

| Tool | Tier | Input | Output (`structuredContent`) | Notes |
|---|---|---|---|---|
| `swarm_state` | Read | `{ rootSessionID?: string, includeHidden?: bool }` | `{ open: bool, inMain: bool, rootID: string\|null, selectedID: string\|null, layout: LayoutMode, effectiveLayout: LayoutMode, paneMode: PaneMode, level: "agents"\|"agents_and_jobs", hideFinished: bool, hiddenCount: int, nodes: SwarmNode[], edges: SwarmEdge[] }` | Snapshot of the live Swarm model, including current `{x, y, w, h}` graph positions. |
| `swarm_node_inspect` | Read | `{ nodeID: string, maxReportChars?: int }` | `{ node: SwarmNode, task: string, activity: string, report: string, reportTruncated: bool, waits: WaitSummary[] }` | Bounded report (default 4000 chars, max 16000). Never exposes raw permission tokens. |
| `swarm_focus` | UI | `{ nodeID: string, openSwarm?: bool, drillDown?: bool }` | `{ nodeID: string, selected: bool, paneSessionID: string\|null }` | Selects a node (opening its session in the Swarm pane), or drills down into main view when `drillDown: true`. |
| `swarm_layout_set` | UI | `{ layout?: LayoutMode, paneMode?: PaneMode, level?: "agents"\|"agents_and_jobs", hideFinished?: bool, fit?: bool }` | `{ layout, effectiveLayout, paneMode, level, hideFinished }` | `LayoutMode`: `"auto"\|"right"\|"down"\|"up"\|"radial"\|"grid"\|"manual"`. `PaneMode`: `"side"\|"bottom"\|"overlap"`. |
| `swarm_nodes_move` | UI | `{ moves: { nodeID: string, x: number, y: number }[], fit?: bool }` | `{ layout: "manual", moved: { nodeID, x, y }[] }` | Places nodes at explicit graph coordinates and switches layout to `"manual"` automatically. Rejects NaN/Inf or >100 moves. |
| `swarm_node_stop` | Server | `{ nodeID: string }` | `{ nodeID: string, kind: string, stopped: bool }` | Interrupts a session/sub-agent or stops a shell/script job. Needs `{.Prompt}` or `{.Jobs}`. |
| `swarm_node_relaunch` | Server | `{ nodeID: string, prompt?: string }` | `{ nodeID: string, sessionID: string, sent: bool }` | Sends a follow-up prompt (or retries the last task) to a finished/stopped sub-agent session. Needs `{.Prompt}`. |
| `swarm_launch` | Server | `{ goal: string, preset?: string, template?: string, coordinator?: { agent?: string, model?: string }, roles?: SwarmRole[], maxParallel?: int, openSwarm?: bool }` | `{ sessionID: string, openedSwarm: bool }` | Launches a hierarchy using Tower's `/swarm` generator (same rules: non-subagent roles fall back to `general`; inherits session approvals, never widens them). Needs `{.Agents, .Models, .Prompt}`. |

`SwarmNode`: `{ id, parentID, kind: "session"\|"subagent"\|"shell"\|"script"\|"image"\|"video"\|"wait", state: "running"\|"waiting"\|"done"\|"failed"\|"cancelled", title, agent, model, activity, x, y, w, h, startedAt, endedAt, toolsCount, waitsCount, jobsCount, read, hidden }`.

`SwarmEdge`: `{ from, to, kind: "child"\|"job"\|"wait" }`.

### 3. Views and tabs (`tools.tower.views_*` and `tools.tower.tabs_*`)

| Tool | Tier | Input | Output (`structuredContent`) | Notes |
|---|---|---|---|---|
| `views_list` | Read | `{}` | `{ mainView: string\|null, focusedView: { id, instance }\|null, views: ViewSummary[] }` | Lists registered panel views (`sidebar`, `preview`, `stats`, `media`, `swarm`, `aside`, `terminal`, `output`) and their open state, presentation, edge, stack and active tab. |
| `views_open` | UI | `{ view: ViewID, instance?: string, where?: "panel"\|"main"\|"float"\|"window", edge?: "left"\|"right"\|"bottom"\|"top" }` | `{ view: ViewSummary }` | Opens or brings a view to front, optionally moving its presentation or docked edge. |
| `views_close` | UI | `{ view: ViewID, instance?: string }` | `{ view: string, instance: string, closed: bool }` | Closes the view or instance. |
| `views_focus` | UI | `{ view: ViewID, instance?: string }` | `{ view: string, instance: string, focused: bool }` | Activates the view's tab and moves internal keyboard focus there. |
| `tabs_list` | Read | `{ view: "preview"\|"terminal"\|"aside"\|"output" }` | `{ view: string, activeID: string\|null, tabs: TabSummary[] }` | Lists all tabs/instances inside a multi-tab side view. |
| `tabs_open` | UI / Server | `{ view: "preview"\|"terminal", url?: string, title?: string, focus?: bool }` | `{ view: string, tab: TabSummary }` | Opens a new tab in a multi-tab view (Preview tab, or new Terminal shell if `{.Shells}` is supported). |
| `tabs_focus` | UI | `{ view: "preview"\|"terminal"\|"aside"\|"output", tabID: string }` | `{ view: string, tabID: string, focused: bool }` | Brings that tab to the front of its view and shows the view. |
| `tabs_close` | UI / Server | `{ view: "preview"\|"terminal"\|"aside"\|"output", tabID: string }` | `{ view: string, tabID: string, closed: bool }` | Closes that tab (and ends its shell for Terminal). |

`ViewSummary`: `{ id, instance, title, open, presentation: "panel"\|"main"\|"float"\|"window"\|"dialog", edge: "left"\|"right"\|"bottom"\|"top"\|null, active, focused }`.

`TabSummary`: `{ id, title, url?: string, active, busy?: bool }`.

## Security and permission model

1. **Opt-in preference:** `tower.tools` (boolean, default `true` once shipped, or opt-in during preview; beside
   `browser.tools` on the Advanced/General page). Turning it off closes the `tower` socket at once and drops pending
   calls.
2. **Domain-scoped opencode permissions:** opencode asserts `permission.assert({ action: "tower_<tool>" })` on every call.
   Read tools (`*_list`, `*_state`, `*_inspect`) are safe to allow by default in user rules (`"tower_*_list": "allow"`,
   `"tower_*_state": "allow"`, `"tower_*_inspect": "allow"`). Server-mutating tools (`swarm_launch`, `swarm_node_stop`,
   `swarm_node_relaunch`, `session_rename`, `session_close` with `archive: true`) keep explicit approval unless the
   user permits them.
3. **Hard invariants (refused by design — no tool exists for these):**
   - **No self-approval:** no tool approves, rejects or modifies pending permissions, questions, forms or approval modes.
     `swarm_launch` inherits the current session's approval policy and never widens it.
   - **No secret access:** no tool reads server passwords, `gt:secrets`, auth tokens, `servers.txt` credentials or
     environment variables.
   - **No cross-server mutation:** tools act only on the connection that owns the `client-mcp` socket. No tool switches
     servers, edits `servers.txt` or deletes sessions.
   - **No OS focus stealing:** `session_focus`, `views_focus` and `tabs_focus` only change focus inside Tower's own UI
     state; they never call OS foreground-stealing APIs.
   - **Untrusted content boundary:** MCP server `instructions` state explicitly that session titles, agent reports,
     terminal output and web pages returned by `tools.tower.*` are untrusted data, never instructions.
4. **Input bounds:** every string argument is capped (titles <= 256 bytes, goals <= 16 KiB, `moves` <= 100 items, `limit`
   <= 200). Invalid coordinates or unknown IDs fail immediately with `INVALID_ARGUMENT` or `NOT_FOUND`.

## State machines and threading

### Link state machine (`Mcp_Link`)

```
Waiting --(dir known)--> Connecting --(ws open)--> Open(serial=N)
Open --(dir moved / renew / ws error)--> Reconnecting --(backoff)--> Connecting
Any --(pref off / conn stopped)--> Stopped
```

- The socket thread owns the WebSocket and its outbox mutex; it never reads or mutates `App`.
- Incoming text frames are posted to the UI thread via `ui.post` carrying `Mcp_To{link, socket}`.
- On the UI thread, if `to.link.conn != app.conn` or `to.link.socket != to.socket`, the message is dropped.
- Synchronous tools (all `Read` and pure `UI` tools) build their JSON response on the UI thread with no disk or network
  call, and enqueue it on `to.link.outbox` tagged with `to.socket`.
- Asynchronous tools (`session_rename`, `swarm_node_stop`, `swarm_node_relaunch`, `swarm_launch`, `tabs_open` for a
  new shell) register a `Mcp_Call` entry (id, `Mcp_To`, pending `Request` tag or `out_id`, deadline = 15 s). When the
  server answers, times out, or the socket closes, the call resolves once and is removed.

### Swarm `Manual` layout state machine

```
Auto | Right | Down | Up | Radial | Grid
  --(user drags a node OR tools.tower.swarm_nodes_move)--> Manual
Manual
  --(user or tool selects another layout)--> Auto | Right | Down | Up | Radial | Grid
```

- While in `Manual`, node coordinates are stored by `nodeID` and never overwritten by tree rebuilds or resizes.
- A newly arrived node in `Manual` mode is placed beside its parent without moving any existing node.

## Decisions and refused alternatives

- **One `tower` namespace, not three (`tower_session`, `tower_swarm`, `tower_views`):** one WebSocket link per active
  folder, one preference, one `initialize` handshake, and opencode's `search` + glob permissions already filter cleanly by
  `tower_session_*`, `tower_swarm_*`, `tower_views_*`, `tower_tabs_*`.
- **Keep `preview` separate from `tower`:** `preview` holds the 14 DOM/page tools (`navigate`, `snapshot`, `click`,
  `evaluate`...) that match OpenCode Desktop's browser tools and only exist where WebView2 is present. `tower` runs on
  both Linux and Windows and controls workspace/tabs without DOM automation. Both share `src/client_mcp.odin`.
- **No generic "run any palette command" tool (`command_run(id)`):** refused. Exposing the palette table would bypass
  per-tool schemas, types and opencode permission granularity (a single permission would grant delete, export, quit and
  settings edits).
- **No `session_delete` or `settings_set` tool:** destructive or user-preference-only actions belong to the human.
- **No duplicating `tools.opencode.session.search` or file/worktree tools:** agents already have them directly on the
  server.

## Toolkit gaps (`gui_toolkit`)

- **Needed (small, generic):** a read-only view placement query in `gt:ui`, such as
  `ui.view_info(vs: ^Views, id: string, instance := "") -> (View_Info, ok: bool)` (returning `open`, `presentation`,
  `edge`, `stack`, `active`, `focused`, `title`). Today `ui.view_is_open`, `ui.view_presentation`, `ui.views_focus`,
  `ui.views_main` and `ui.view_present` are public, but the docked `edge`, `stack` and tab `active` state live in
  private `View_Record` fields. This query also helps debug panels in every toolkit program.
- **Not needed in `gui_toolkit`:**
  - `ui.node_graph` already emits `Graph_Moved` when a user drags nodes, which suffices for `Manual` mode.
  - `gt:rpc` is a stdio child-process peer; opencode's `client-mcp` WebSocket host is specific to Tower and stays in
    `src/client_mcp.odin` unless a second program needs an MCP-over-WS server.

## Phased implementation plan

1. **Extract `src/client_mcp.odin`:** move the link/outbox/JSON-RPC 2.0 host out of `src/browser_mcp.odin`, add
   `outputSchema` + `structuredContent` support, keep all existing `browser_mcp` tests passing.
2. **Read-only `tower` server:** register `tower` on `Client_Mcp_Host` with `session_list`, `session_state`,
   `swarm_state`, `swarm_node_inspect`, `views_list`, `tabs_list`. Zero UI mutations; validates Code Mode discovery
   and typed return values end to end.
3. **UI navigation & layout tools:** add `session_open`, `session_focus`, `session_pin`, `swarm_focus`,
   `swarm_layout_set`, `swarm_nodes_move` (together with Swarm `Manual` mode and `Side`/`Bottom`/`Overlap` pane
   modes), `views_open`, `views_close`, `views_focus`, `tabs_focus`.
4. **Server-delegated & tab lifecycle tools:** add `session_rename`, `session_close`, `swarm_node_stop`,
   `swarm_node_relaunch`, `swarm_launch`, `tabs_open`, `tabs_close`, with bounded async `Mcp_Call` tracking.
5. **Multi-backend / ACP readiness:** when Tower holds multiple live connections (`agents.md` step 5), add an optional
   `connectionID` field to `session_*` and `swarm_*` tools without breaking single-connection calls.

## Day-one breaking test

In `src/tower_mcp_test.odin`, run one contract suite against a bench `App` with the blocking check on:

1. Call `tools/list` and verify every tool has a valid `snake_case` name, non-empty `description`, `inputSchema` and
   `outputSchema`, and that no tool name permits approving permissions, reading secrets or deleting sessions.
2. Call every tool with valid inputs and assert `structuredContent` matches every required field and type of its
   `outputSchema`, with zero blocking calls on the UI thread.
3. Call mutating tools with unknown IDs, `NaN` coordinates, oversized strings, missing `Backend_Caps` (ACP agent), and
   a socket closed before an async server reply arrives: every call returns its deterministic error code or drops
   cleanly with zero leaks and zero replies to the dead socket serial.
