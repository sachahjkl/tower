# Agents: opencode first, others through ACP

Tower follows opencode at full fidelity. It also runs other coding agents (Gemini CLI, Google Antigravity, Claude Code
and Codex through their adapters) through the Agent Client Protocol (ACP), with fewer features, and coordinates them
all in one swarm. This file records how a second kind of backend enters a program built on opencode's API, and what
is refused.

Designed on 2026-11-27; the person's answers on 2026-11-27: an agent is a tab like a server; the swarm across backends
waits for several connections live at once; a sign-in shows the agent's command and waits; ACP v2 comes later, as an
option; no remote agent over SSH in the first version; the first agent is Google Antigravity (`agy acp`). Steps 2 and 3
of "Order of work" are built, and the parts of step 4 that Antigravity and Claude Code offer ("As built" says how).

## The facts it rests on

- **ACP is JSON-RPC 2.0 over the agent's standard streams.** The client starts the agent as a child process; one
  message per line, no embedded newline; stderr is logging; nothing else on stdout
  (`docs/protocol/v1/transports.mdx`, agentclientprotocol/agent-client-protocol). One connection serves several
  sessions: every update carries its `sessionId`.
- **Two versions.** v1 is stable (schema-v1.35.0, 2026-11-23). v2 has been in Preview since 2026-11-20 ("not frozen";
  `docs/announcements/acp-v2-preview.mdx`): a client asks for it in `initialize`; a v1 agent answers `protocolVersion:
  1`. On this computer, `agy acp` (1.5.18) and `opencode acp` (2.4.2) both answered 1 to a request for 2. The Claude
  and Codex adapters serve both versions (their READMEs).
- **v1 methods** (`schema/v1/meta.json`). Client to agent: `initialize`, `authenticate`, `logout`, `session/new`,
  `session/load` (replays the history as updates), `session/resume`, `session/list`, `session/close`,
  `session/delete`, `session/prompt` (its answer is the end of the turn, with a `stopReason`), `session/cancel` (a
  notification), `session/set_mode`, `session/set_config_option`, `$/cancel_request`. Agent to client:
  `session/update` (notification), `session/request_permission`, `elicitation/create` and `complete`, and, only if the
  client advertised them, `fs/read_text_file`, `fs/write_text_file`, `terminal/*`. The unstable `session/set_model`
  was removed on 2026-06-01: a model is a config option of category `model`.
- **v1 updates**: `user_message_chunk`, `agent_message_chunk`, `agent_thought_chunk` (with a `messageId` since
  2026-06), `tool_call` and `tool_call_update` (`kind`, `title`, optional `name`, `status`, `content`, `locations`,
  `rawInput`, `rawOutput`; a content is text, a diff `{path, oldText, newText}` or a terminal), `plan`,
  `plan_update` and `plan_removed`, `available_commands_update`, `config_option_update`, `current_mode_update`,
  `session_info_update`, `usage_update` (the context's `used` and `size`, an optional cumulative `cost`; tokens per
  turn are only a Draft), `notice`, `compaction_update`, `subagent_update` with `session_message` (the client opts in
  with the `subagents` capability).
- **v2 is closer to opencode than v1.** The prompt's answer acknowledges the insertion (`messageId`); the turn's
  progress and end are `state_update` (`running`, `idle` with a stop reason, `requires_action`, `unknown`) with a
  `background` list of what runs on; messages and tool calls are upserts by id; child sessions are baseline.
  **v2 removes `fs/*`, `terminal/*`, `session/load` and `session/set_mode`** (`docs/protocol/v2/migration.mdx`): a
  client gives tools to the agent through MCP servers.
- **The client's file system and terminals are optional in v1.** "If `readTextFile` or `writeTextFile` is `false` or
  not present, the Agent MUST NOT attempt to call the corresponding filesystem method"; the same for `terminal`
  (`docs/protocol/v1/file-system.mdx`, `terminals.mdx`). An agent then uses its own tools.
- **On a cancel, the v1 client answers every pending permission request with `cancelled`**
  (`docs/protocol/v1/prompt-turn.mdx`). The agent then ends the prompt with the stop reason `cancelled`.
- **No remote transport yet.** "Streamable HTTP & WebSocket Transport" is a Draft RFD, not part of v2 core; so are
  proxy chains and MCP-over-ACP (`docs/docs.json`, group Draft).
- **How each agent starts** (the registry, `cdn.agentclientprotocol.com/registry/v1/latest/registry.json`, read
  2026-11-27, and each project's docs):

  | Agent | Command | Notes |
  |---|---|---|
  | Gemini CLI | `gemini --acp` | npm `@google/gemini-cli`; uses the client's file system when offered (`docs/cli/acp-mode.md`); its model through `unstable_setSessionModel` |
  | Google Antigravity | `agy acp` (the CLI), or the registry's `agy_acp_server` binary | v1; `loadSession`, `list`, `resume`, `close`; sign-in with Google, Gemini Enterprise, an API key or Agent Platform; `agy acp --login` signs in from a terminal; `--process-per-session`, `--dangerously-skip-permissions` |
  | Claude Code | `claude-agent-acp` (npm `@agentclientprotocol/claude-agent-acp`, or a standalone binary that carries its own `claude`) | v1 and v2; sub-agents, plans, display terminals, elicitation, MCP-over-ACP; `CLAUDE_CODE_EXECUTABLE` picks an installed `claude` |
  | Codex | `codex-acp` (npm `@agentclientprotocol/codex-acp`) | v1 and v2; models, effort, sandbox and approvals as config options; sub-agents; background terminals |
  | opencode | `opencode acp` (`packages/cli/src/acp` of anomalyco/opencode) | an ACP face over opencode's own server client (`client.ts` classifies its HTTP errors): a copy, with less, of what Tower reads natively |
  | Others | GitHub Copilot `copilot --acp`, Cursor `cursor-agent acp`, Qwen Code, Goose, Kiro, Mistral Vibe | `docs/get-started/agents.mdx` lists about fifty |

- **Windows.** `CreateProcess` does not run a `.cmd` or a `.bat`: "you must start the command interpreter; set
  lpApplicationName to cmd.exe and set lpCommandLine to … /c plus the name of the batch file" (Microsoft Learn,
  CreateProcessW). npm installs its programs as `.cmd` shims (`gemini`, `codex-acp`, `npx`); the registry names
  `cursor-agent.cmd`. Quoting arguments for `cmd.exe` is a known hole (Rust's CVE-2024-24576, "BatBadBut").

## Decisions

### One model, and its language is opencode's

- **The model is today's: `Session_Info`, `Message`, `Part`, the busy marks, `Permission`, the forms, `Sub_Live`.**
  It is already shaped for a tree of sessions, streamed parts, tools, waits and jobs. ACP's concepts are a subset of
  it: a session, a message by id, a tool call by id with a status, a permission, a form (elicitation), a child
  session, a plan, usage. Nothing ACP has needs a field that opencode lacks.
- **A backend speaks opencode v2's wire: the events of `/api/event` and the answers of the REST calls Tower makes.**
  An ACP connection is a `Conn` whose `Transport` translates. Its reader turns ACP updates into opencode events
  (`session.text.delta`, `session.tool.called`, `permission.asked`…) and posts them as the event stream does; its
  `call` answers the `Req_Kind`s it can (the session list from `session/list`, a prompt as `session/prompt`, a
  permission's reply as the JSON-RPC answer). `apply_event`, `pane_event`, the views, What you missed and the taskbar
  stay as they are. The seam exists: `Transport` already replaces HTTP in `answers_test.fm`.
- **opencode stays native.** Its connection is HTTP as today; no request of it goes through a translation. `opencode
  acp` is never offered as an agent: it is a second opencode, with less, beside the real one.

### Capabilities, read by the views

- **Each connection declares a `Backend_Caps` bit set** (`src/backend.fm`): the sessions' list, history, prompt,
  stop, permissions, questions (forms), models, agents (modes), effort (variants), speeds, slash commands, sub-agents,
  usage, todos (plans), files (`/api/fs`), shells and PTYs, jobs, automations, revert, fork, take back, queue (inbox),
  export and import, integrations, MCP servers, artifacts, plugins, goal, statistics, project logos. opencode: all of
  them, as the server's version allows. ACP: what `initialize`, the config options and the first updates show.
- **A view, a button, a menu entry or a palette command that its connection cannot feed is absent.** It is never shown
  disabled, never shown empty, never asks and fails. The check is at the entry of the build of that control
  (`caps_has(app, .Fork)`), not inside the request. The probes Tower has today ("a server without them says nothing",
  `no_artifacts`) become caps of the opencode connection: one mechanism.
- **opencode is never degraded by this.** Its caps are full; a check costs one bit test. No view takes a "neutral"
  shape that opencode then fills less well.

### The ACP backend

- **An agent is a server entry of another kind.** `servers.txt` keeps, for the kind `agent`: its name, its command
  and arguments, its environment (a key in it sealed with `trame:secrets`, as `server-passwords.md` does), the folder its
  new sessions start in. Presets for Gemini CLI, Antigravity, Claude Code and Codex are proposed when their command is
  found on the PATH. Its tab, its link state and its status bar are a server's.
- **One process per agent entry, many sessions on it.** It starts when its connection is wanted (its tab, a session of
  it shown, a swarm node of it running) and stops when nothing holds the connection, as `Conn.holders` decides today.
  A stop closes its stdin (v2's shutdown rule), waits `AGENT_STOP_BOUND`, then kills its process tree.
- **Restart.** The end of its stdout is the link down: the connection is offline, the process starts again after
  `STREAM_RETRY_S`, `initialize` again, then `session/load` of the sessions shown. Three crashes in a run suspend the
  entry, as trame:plugins' `CRASHES_TO_SUSPEND`; the person starts it again from its tab.
- **v1 first.** Every agent that matters serves v1; Gemini CLI, Antigravity and opencode serve only v1 today; v2 is
  not frozen. The translator is written so that v2 is a second decoder into the same events: v2's `state_update`,
  upserts and `background` list map more directly than v1's.
- **The mirror.** ACP has no read of a session's messages, only a replay (`session/load`). The connection keeps, per
  session loaded, its messages in opencode's JSON shape, built from the same updates it posts. A page asked
  (`.Messages`, `.Older`) is answered from it; a session not loaded is loaded first. The mirror is the agent's history
  as Tower saw it in this run. It is not written to disk: the agent owns its history.
- **Pending waits survive a mirror read.** A permission or form keeps the JSON sent in its creation event.
  The read returns that same JSON, including the resources and the Always choice. A reply is valid only for
  the session that owns the pending ID. A reply sent to another session leaves the wait pending.
- **What maps** (v1 to opencode events):

  | ACP | Tower |
  |---|---|
  | `session/new`, `session/list`, `session_info_update` | `session.created`, the sessions' list, `session.updated` (`cwd` is the `directory`) |
  | `session/prompt` sent, its answer | `session.execution.started`; at the answer `succeeded`, `interrupted` (`cancelled`) or `failed` (an error, `refusal`); `max_tokens` is a success with a note |
  | the prompt's own text | a user message that the connection adds, under the agent's `messageId` when it gives one |
  | `agent_message_chunk`, `agent_thought_chunk` | `session.step.started` at a new `messageId`, `session.text.delta`, `session.reasoning.delta`; `ended` when another kind starts or the turn ends |
  | `tool_call`, `tool_call_update` | `session.tool.input.started`, `called` (the input is `rawInput`; the name is `name`, else `kind`; the subject is `title`; `locations[0]` is the path), `progress`, `success` or `failed`; a diff content becomes the edit's `oldString` and `newString` |
  | `plan`, `plan_update` | a `todowrite` call: the tray's todo list and the activity read it as they do today |
  | `usage_update` | `session.usage.updated` (the cost); the context window for Statistics |
  | `request_permission` | `permission.asked` (id `acp:<rpc id>`); the reply `once`, `always` or `reject` picks the option of that kind |
  | `elicitation/create` (form, url) | `form.created`; the reply or its cancel answers the request |
  | config options `mode`, `model`, `thought_level`, `speed`; the `modes` and `models` objects | the agents, the models, the variants, the speeds; a choice is `session/set_config_option`, else `session/set_mode` or `session/set_model` |
  | `available_commands_update` | the slash commands |
  | `subagent_update`, a child's updates, `session_message` | a child session (`parent`), its live line (`child_event`), a synthetic report |
  | `notice`, `compaction_update` | a toast in the session, a compaction message |

- **What is lost**, and so absent for an agent: revert and take back, fork (an unstable method), the inbox and its
  reorder (v1 has one prompt at a time: Tower keeps the queue itself and sends at the end of the turn), shells, PTYs
  and background jobs, automations, the server's files (`/api/fs`), export and import, integrations, the MCP servers
  page, artifacts, plugins, goal, tokens per step and the step speeds, project logos, archive and rename (Drafts).
- **Tower serves no `fs/*` and no `terminal/*`.** It advertises neither. The agents then read, write and run with their
  own tools, and the permissions they ask cover them. v2 removes both methods: a service written now goes
  with v2, and it makes Tower an editor that holds unsaved buffers, which it is not. Its permission UI is the
  one service an agent needs from it.
- **Authentication.** At `initialize` the agent lists its methods. A method of type `agent` is `authenticate` (the
  agent opens the browser). An `env_var` method is a field of the entry, sealed. A `terminal` method (`agy acp
  --login`, `opencode acp --login`) runs the agent's command in a terminal. Tower shows that command, with Copy, and a
  Try again button; it does not run it (the toolkit has no local PTY). An agent whose session/new fails with ACP's
  `auth_required` (-32000) gets the same card.
- **Threads.** Per agent process, two threads, none of them the interface's, as trame:plugins' channel: a sender that
  starts the process and writes the queued messages to its stdin (a write can block on a full pipe); a reader that
  reads its stdout line by line, settles the JSON-RPC requests in flight (`Transport.call` returns `done = false`, the
  reader calls `request_finish`), translates the updates, posts them and fills the mirror. stderr goes to a bounded
  ring for the entry's log. The pool's workers never wait on the agent.

### Coordination: one swarm across backends

- **One graph of nodes; a node knows its backend.** A node is `(connection, session id)`: its parent, its title, its
  agent and model, its state (running, waiting for the person, idle, failed, unknown), its live activity, cost,
  tokens, its last change. These are already `Session_Info`, the busy marks, the waits and `Sub_Live`, per connection.
  The Swarm view reads them through the swarm model; an ACP connection feeds the same fields, so the swarm model has no
  ACP code.
- **First version: launch, watch, compare.** One task sent to N targets (an agent entry or opencode, a model, a
  folder): N sessions, each prompted. The swarm shows them live; a click drills into a session, as today. When they
  end, a comparison: each node's report is its last answer, the files it touched (opencode: the session's diff; ACP:
  the paths of its diffs and `locations`), its time and its cost, side by side. The person picks one; Tower does not
  merge.
- **Later: delegation.** An agent hands work to another through MCP tools that Tower serves (`swarm_launch`,
  `swarm_status`, `swarm_report`), as it serves `preview` to opencode today (`browser_mcp.fm`). An opencode session
  then asks Gemini or Codex for a second opinion, and the result comes back as a report. This waits for several
  connections live at once and for an MCP transport that each agent accepts (opencode's ACP advertises `http`;
  MCP-over-ACP is a Draft).

### Windows and remote

- **A `.cmd` command runs through `cmd.exe /d /s /c`**, its arguments quoted for `cmd.exe`; an argument that cannot
  be quoted safely (`%`, `!`, a line break) refuses the start with its reason, as Rust's fix of CVE-2024-24576 does.
  The process starts with no console window (`CREATE_NO_WINDOW`) and in a job object that kills its tree when Tower
  ends: `npx` starts `node`, which outlives a kill of `npx` alone. On Linux, the process group is killed, and the
  child gets `PR_SET_PDEATHSIG`. A trailing `\r` on a line is tolerated.
- **A remote agent is an SSH command, later.** The first version runs agents on this computer only. ACP has no remote transport. The command `ssh -T host agy acp` carries stdio
  as is: its paths, its folder and its sign-in are that machine's. Windows has OpenSSH's client since Windows 10. When
  the Draft remote transport (HTTP/2 SSE and WebSocket) lands, it is another `Transport` over trame:http.


## As built (steps 2 and 3)

- **The caps live on the connection** (`Conn.caps`): `conn_make` takes them, HTTP and the tests' bench get
  `BACKEND_ALL`, an agent `AGENT_CAPS`. `caps_has(app, cap)` reads the connected one. Without a connection, all.
- **Every `Req_Kind` names the cap it needs** (`REQ_CAP` in `src/backend.fm`: an exhaustive table, a new kind does
  not compile until it says). `request` refuses a kind outside the connection's caps: nothing is sent, the reading
  settles as failed, `App_Context.refused` counts it, and a debug log says the kind. The views gate first; this is the
  net under them, and the count is what the test reads.
- **A command names the caps it needs** (`Command.needs`). `command_enabled` checks them, so neither its key nor a
  menu acts. The palette and the keys' sheet get a table of the commands offered only (`Palette.offered` maps it to
  `COMMANDS`): the toolkit's palette greys a disabled command, it has no absent one (a toolkit request below).
- **`.Action` carries many paths** (rename, delete, compact, interrupt). Its cap is `.Sessions`; the agent's transport
  answers the paths it knows (`/interrupt`) and refuses the others with 501, counted in `Acp.unsupported`. The test
  reads that count too.
- **trame:rpc drains on a worker of the agent, never on the interface's thread.** Its wake queues a drain on the agent's
  own one-thread pool (`Acp.pool`): one drain at a time, in order. A drain translates under `Acp.lock`, finishes the
  requests that waited for an answer (`request_finish`), and posts the events it made as the event stream does
  (`event_read`, `on_event`). `Transport.call` (on the connection's workers) takes the same lock: the mirror and the
  pending permissions are read there.
- **The close order**: `closing` is set under the lock, so a wake queues nothing more; the pool stops (the running drain
  ends); then `rpc.destroy` (the tree is killed). A wake that comes between finds `closing`.
- **The link**: `initialize` answered is the stream up (`stream_up`, which asks only what the caps allow); an
  `Ended` is the stream down, its standard error kept for the home page. No automatic restart in this step: the home
  page's Try again connects again (a restart loop and the crash count come with the rest of ACP v1).
- **A turn**: the prompt's request is answered at once (200); the connection posts the user's message
  (`session.inbox.enqueued`, delivery steer), `session.execution.started`, then the translated updates; the
  `session/prompt` answer ends it (`succeeded`, `interrupted` for `cancelled`, `failed` for an error). Stop is
  `session/cancel` and the pending permissions answered `cancelled`. Follow-up prompts are sent while an earlier
  `session/prompt` is still open (for example when `agy acp` holds the prompt call open while background timers or
  sub-agents run, and resolves the earlier call upon receiving the next prompt): `Acp_Session.prompts_in_flight` tracks
  open `session/prompt` calls so the turn ends only when the last in-flight prompt resolves, and a replay via
  `session/load` clears stale mirror messages first so crash restarts never duplicate history.
- **Agent entries in `servers.txt`**: the value is `agent<TAB>command line<TAB>folder`; a server's is
  `url<TAB>field`. A URL never starts with `agent` followed by a tab, so one file holds both. The command line is split
  on spaces, quotes kept together.
- **Presets** are checked on the PATH on a chore (`process.resolve_command`); the dialog says "not found" beside the
  ones the chore did not find.

## As built (step 4, what Antigravity offers)

`agy acp` 1.5.18 announces `promptCapabilities` (`image`, `embeddedContext`), and its sessions give their modes, models
and commands. This part reads them for any ACP agent; each item is absent while the agent does not announce it.

- **The caps of an agent grow with what it announces.** `AGENT_CAPS` is the floor. `initialize` adds `.Attachments`
  when `image` or `embeddedContext` is true. A session's `modes`, or a config option of category `mode`, adds
  `.Agents`; its `models`, or an option of category `model`, adds `.Models`; an `available_commands_update` adds
  `.Commands`. `.Mentions` is there from the start: a `resource_link` is baseline in v1. The drain posts the growth
  to the interface's thread before the events that need it. Caps do not shrink during a run: a view built on a cap
  does not lose it halfway.
- **One catalogue per connection: the last one announced.** ACP gives modes, models and commands per session; Tower's
  pickers read one list per connection. The connection keeps the last lists that a session gave and answers
  `/api/agent`, `/api/model` and `/api/command` from them. A change posts `agent.updated`, `model.updated` or
  `command.updated`, and Tower reads the list again, as it does for opencode. Each session keeps its own current
  values; its JSON, its page and its `step.started` say them, and `current_mode_update`, `config_option_update` and a
  choice answered post `session.agent.selected` and `session.model.selected`.
- **What each is in Tower.** A mode is an agent (mode `primary`). A model is a model whose provider is the agent
  entry's name. The values of the option of category `thought_level` are the variants of every model: ACP sets the
  level per session, not per model. Variants show only when the agent also gives models. Options of other categories
  (`speed`, `model_config`, booleans) have no control yet.
- **A choice is the agent's method for it.** `session/set_config_option` when the agent gave the setting as a config
  option, else `session/set_mode` or `session/set_model`. The schema removed `models` and `session/set_model` on
  2026-06-01; Antigravity still sends `models`, so both are read. The request is answered at the agent's answer: a new
  session's first prompt goes after its mode and model are set. A value the agent does not offer changes nothing and is
  answered 200. A new session does not send a preference that the loaded list does not hold (an opencode agent's name).
- **A slash command is a prompt.** `/name text` goes as the prompt text `/name text` (ACP v1 runs commands from the
  prompt).
- **Files with a prompt.** An image is an `image` block (the base64 of its data URL) when `image` is announced; another
  file is a `resource` with a `blob` when `embeddedContext` is. A file that the agent cannot take refuses the prompt
  with its reason, and the prompt returns to the composer. A file named with `@` is a `resource_link` to its `file://`
  URI. The `@` list is read from this computer's disk, on the connection's worker and outside the connection's lock:
  the agent runs here, so its folders are this machine's. The walk is bounded and skips hidden folders and
  `node_modules`.

## As built (step 4, what Claude Code offers)

`claude-agent-acp` 0.113.0 (npm `@agentclientprotocol/claude-agent-acp`) answered `initialize` and `session/new` here
with no sign-in: `image` and `embeddedContext`, five modes and a `mode` config option, a `model` option, a
`thought_level` option whose first value is `default`, a `speed` and a `model_config` option, and its commands. The
first part reads all of these. This part adds what the adapter sends only to a client that asks for it.

- **A level named `default` is the composer's own "default".** It is not listed among the variants, and the
  composer's "default" sets it.
- **The preset finds the adapter through `npx`.** The chore looks for `claude-agent-acp` on the PATH; if only `npx`
  is there, the preset's command is `npx -y @agentclientprotocol/claude-agent-acp`. The sign-in command stays `claude`.
- **Tower advertises `subagents`, `elicitation.form` and `_meta.terminal_output`.** The adapter then sends the RFD
  form of sub-agents, its questions as forms, and a command's raw output. Each is gated by what comes: the caps
  `.Children` and `.Questions` grow at the first child and the first form.
- **A child session is a sub-agent.** A `subagent_update` on a parent names a child: the connection adds it with the
  parent as its `parentID`, its `title` (else its `description`), and the parent's folder unless `cwd` says another.
  Its `state` is its run: `running` starts it, `idle` ends it with its `stopReason`. The child's own updates come
  under its id and fill its mirror as a session's do. `/api/session?parentID=` lists the children. A child takes no
  prompt from Tower (the adapter refuses it); Stop is `session/cancel` on the child, which the adapter grants.
- **The task a parent sends is the child's card.** A client that advertises `subagents` gets no `Agent` tool call
  from the adapter (seen on 2026-11-30 with 0.113.0): the parent receives `subagent_update`, then the
  `session_message` it sends to the child. That message makes a tool call `subagent` in the parent, its id the
  message's id, its input `agent` (the child's `description`, which the adapter fills with the agent type, such as
  `Explore`), `description` (the child's title), `prompt` (the message) and `sessionID`: the keys by which Tower
  draws a sub-agent card and drills into the child.
- **The child's reply is the card's result.** A `session_message` from a child to its parent (id `<task>:reply`) ends
  the card with its text, without the adapter's `<tools-used-before-summary>` block. It is never a user message of
  the parent. A child that ends cancelled or failed ends its card as failed.
- **A call that names a child is its card too.** An agent that does send a tool call whose content holds a
  `session` reference gets the same keys on that call (`agent` from the `subagent_type` of its raw input).
- **A message to a child is its first user message.** A `session_message` whose recipient is the session is a user
  message of its mirror; `session_message_chunk` adds to it, in a child only.
- **An update adds to the call's input.** A `tool_call_update` without `rawInput` keeps the input the call had: the
  adapter sends `rawInput` in pieces (`{}`, then `command`, then `description`), and a last update may carry only
  the result.
- **An elicitation is a form.** `elicitation/create` in mode `form` becomes `form.created`; each property of
  `requestedSchema` is a field (`enum` and `oneOf` give a choice, an `array` of `anyOf` a multiple choice,
  `number`, `integer`, `boolean` their own kinds). The JSON reader keeps no key order, so fields go in the order of
  their keys: the adapter names them `question_0`, `question_0_custom`, `question_1`. The answer is
  `{action: accept, content}`, a dismissal `decline`, a Stop `cancel`. A URL elicitation is declined: Tower does
  not advertise it.
- **Claude's tool names are Tower's.** `_meta.claudeCode.toolName` names a call before ACP's `name` (the adapter
  sends `name: "Bash"`, capitalised) when it is one of Tower's tools (`Bash`, `Edit`, `Write`, `Read`, `Grep`, `Glob`, `WebFetch`, `WebSearch`): the views for
  those tools read its input, whose keys (`file_path`, `old_string`) they know.
- **A command's output is its terminal's.** `_meta.terminal_output` replaces the call's output and
  `terminal_output_delta` adds to it; the `terminal` content itself shows nothing. Tower has no live output for a
  call: the output shows at the call's end.
- **What is left:** nothing in ACP v1 core; the remaining items below are now built ("As built (step 4, rest of ACP and v2 preview)").

## As built (step 4, rest of ACP and v2 preview)

- **Notices and compaction.** A `notice` update posts `session.notice` (`level`, `title`, `message`), which `apply_event`
  turns into an `Effect_Session_Toast` (`.Bad` for `error`, `.Warn` for `warning`, `.Info` otherwise). A turn ending
  with `max_tokens` posts a warning notice too. A `compaction_update` (status `completed`, or no status) closes any open
  answer, appends a compaction message to the session mirror, and posts `session.compaction.ended` so the conversation
  shows the compaction divider immediately. `plan_update` updates the todo list as `plan` does, and `plan_removed`
  clears it.
- **Speed and other config options.** A select config option of category `speed` (`Acp_Setting.Speed`) is exposed through
  `GET /api/model` as `experimental.speed` tiers (`<base>::speed=<id>`) for every non-standard value, so Tower's existing
  speed button and menu (`src/speeds.fm`) drive `session/set_config_option` with no second speed control. Any other
  `select` or `boolean` config option (`model_config`, sandbox, custom agent settings) is kept per session, served in
  `GET /api/session/:id` (`options`) and `session.options.updated`, and shown in a compact composer toolbar menu
  (`Options`, absent when a session has none) that sends `POST /api/session/:id/option` -> `session/set_config_option`.
- **Background tasks.** Background tasks reported via `background_task_update` / `task_update`, `_meta` background
  markers (`_meta.background_task`, `_meta.claudeCode.backgroundTask`, or a background terminal), or ACP v2
  `state_update.background` are tracked in `Acp.jobs`, grow `.Jobs`, emit `shell.created` / `shell.exited` /
  `experimental.job.updated`, and answer `GET /api/shell`, `GET /api/shell/:id`, `GET /api/shell/:id/output`, and
  `GET /api/experimental/job`, so the Activity tray and sidebar badge show them live.
- **Crash restart and suspension.** When an agent process exits unexpectedly (not stopped intentionally and not waiting
  for sign-in), `Acp` increments its crash count. Below `ACP_CRASHES_TO_SUSPEND` (3), the connection enters `.Retrying`,
  marks sessions for replay if `loadSession` is supported, and schedules a restart on `Acp.pool` after `STREAM_RETRY_S`
  (`Acp.retry_ms` override for tests); when the fresh process answers `initialize`, `conn_stream_up` refreshes the
  session list and reloads the open conversation. At the third crash, the entry is suspended (`Agent_Ended`,
  `Acp.suspended = true`) until the person starts it again with Try again. Stopping the connection while a restart is
  pending cancels the restart and releases the connection hold once.
- **ACP v2 (preview option).** The `advanced.acp_v2` preference (off by default) asks for `protocolVersion: 2` in
  `initialize`. The agent's returned `protocolVersion` selects v2 decoding: `session/prompt` replies without a
  `stopReason` acknowledge insertion while `state_update` (`running`, `requires_action`, `idle` with `stopReason`, and
  `background`) drives turn lifecycle and background tasks. A v1 agent answering `protocolVersion: 1` runs in v1 mode
  unchanged.

## Refused

- **A backend interface under the model** (`Backend.list_sessions`, `.prompt`…, with opencode behind it like the
  rest). Thirty files make opencode requests by path today; each opencode feature then needs an entry, or goes
  around it. Churn with no gain for opencode, the first backend.
- **A neutral model that opencode maps into.** It loses what only opencode says (inbox, jobs, reports, revert) or grows
  until it is opencode's. opencode's shape is the model; ACP maps into it.
- **Degraded views for an agent** (a Files dialog that says "not available", a disabled Fork). A control that cannot
  work is noise. Absent is honest.
- **opencode through `opencode acp`.** A copy, with less, of the native connection.
- **The client's `fs/*` and `terminal/*` services.** Optional in v1, removed in v2; the agents work without them.
- **v2 first.** Not frozen, and three of the five agents above do not serve it.
- **A remote agent through the opencode server.** The server does not host ACP agents; Tower then invents a protocol.
- **One process per session** by default. An agent multiplexes its sessions; a process each costs a runtime each
  (Node for Gemini CLI). `agy --process-per-session` is the agent's own choice, an argument of the entry.

## Subtle points

- **v1 has no "running" event.** A turn runs while its `session/prompt` is unanswered. The connection posts `started`
  when it sends the prompt, and the end at its answer. A child's state comes only through the parent's
  `subagent_update`.
- **A cancel answers the pending permissions with `cancelled` before the agent ends the turn.** The permission leaves
  Tower's UI and What you missed at the cancel, not at the turn's end.
- **The ids are the agent's.** A session id is unique per agent entry, not across entries: the swarm's key is the
  pair. A permission's id is the JSON-RPC id, unique per process run: a restart drops the waits of the run before.
- **A replay is history.** `session/load` replays updates for a session. The connection marks it loading and posts no
  `execution.started`, no notification and nothing to What you missed until the load's answer.
- **The working folder is absolute and the agent machine's.** For an SSH agent, Tower does not check it locally.
- **An agent's tools are its own.** Tower names a tool from `name` (stable since 2026-09), else from `kind` and
  `title`. The tool views that expect opencode's inputs (edit, write, read, shell) show an agent's call only when its
  input carries the same keys; else the generic view of keys and values shows it.

## Order of work

Each step ships alone; the first two change nothing for opencode.

1. **Toolkit: a JSON-RPC peer over a child's standard streams** (see Toolkit requests). Its test runs the test
   program again as the peer.
2. **Caps.** `src/backend.fm` and `caps_has`; the opencode connection sets them all; the views that ACP cannot feed
   check them; the probes (`no_artifacts`…) become caps. No visible change.
3. **The smallest agent end to end.** An agent entry in the servers' dialog and `servers.txt`; the ACP transport for
   `initialize`, `session/new`, `session/list`, `session/load`, `session/prompt`, `session/cancel`; text, thought,
   tool calls, plans, usage; permissions. Gemini CLI or Antigravity in the main view. Files: `src/acp_peer.fm`,
   `src/acp_translate.fm` (ACP to events, and the mirror), `src/acp_transport.fm` (a `Req_Kind` to JSON-RPC or to
   the mirror).
4. **The rest of ACP v1.** Config options (models, modes, effort, speed), slash commands, elicitation, sub-agents,
   notices, compaction, authentication, the presets for Claude Code and Codex.
5. **Several connections live.** Built: [connections.md](connections.md) says how (a world per connection, swapped
   in for each post of its connection). The merged list of the roadmap's "sessions of every server" is left.
6. **The swarm across backends.** Launch N, watch, compare reports.
7. **Later.** v2 negotiation (a setting while v2 is Preview), SSH presets, delegation through Tower's MCP tools,
   install from the ACP registry.

## Tests

- **A fake ACP agent.** The test program started again with `--fake-acp-agent=<script>` (trame:plugins' `CHILD_ARG`
  pattern; no second binary): it answers `initialize` with the caps that the script names and plays the script's
  updates, permissions and stop reasons. Tests drive Tower against it through the real process, pipes and threads.
- **The test that breaks the design on day one: no request that an agent cannot answer.** With an agent connection,
  build every view, panel, menu and palette source (testkit); the fake transport fails the test on any `Req_Kind`
  outside the agent's caps. A view that a backend cannot feed and that is not absent fails here.
- **Two sessions interleaved.** Updates of two sessions interleave while a third is loaded: each mirror gets only its
  own, and the replay posts no run.
- **Cancel with a permission pending.** The reply is `cancelled`, the wait leaves the UI, the turn ends `interrupted`.
- **A crash mid-turn.** The link goes down, the process starts again, the session shown is loaded again, and the third
  crash suspends the entry.

## Toolkit requests

- **`trame:rpc` (name to decide): a JSON-RPC 2.0 peer over a child process's standard streams.** The start (through
  `trame:process`'s one lock), sender and reader threads, line frames (a trailing `\r` tolerated, a bound on a line), ids
  and their answers, the peer's own requests and notifications handed to a callback on the reader thread,
  `$/cancel_request`, stderr to a bounded ring, a bounded stop then a kill of the tree, and the restart count. Generic:
  an LSP client, an MCP stdio client and Tower's ACP all need it; trame:plugins' channel has the same shape with its own
  frames.
- **`trame:process`: a batch file on Windows**, run through `cmd.exe` with safe quoting or refused; a start with no
  console window; a job object (Windows) and a process group with a parent-death signal (Linux), so that a tree ends
  with its parent.
- **A local PTY** for the agents' sign-in in a terminal, beside `trame:term`'s widget. The first version does not need it.
- **The palette: an absent command.** `ui.palette_commands` greys a disabled command; a command that a backend cannot
  feed must not be listed at all. Tower compacts its table today (`Palette.offered`); a `hidden` flag per row in the
  toolkit removes that copy.
- trame:rpc and `process.tree_start` (v0.365.0) answer the first two requests above.
