# Tower: intent

Tower shows the seven-day trial on the Licence page only when no support licence takes precedence.
All features stay free under the MIT licence after expiry. Only interactive sessions with a persistent profile
start the clock. Trame reads and updates it on workers so saving and closing remain independent of its status.

The design of Tower's parts, beside the code (https://srcmd.org). The code says how; these files say why: the
purpose, the decisions, what was refused.

- Before the first push, ship runs the full local check, including rendered tests and captures.
  A green remote build cannot replace it. Push and tag only the commit that passed the local check.
- Test selection belongs to the command line. A shell filter must never silently narrow a full release check.
- About navigation and sidebar commands can fail only with Formula optimization. The release check reruns their
  existing headless tests in an optimized executable. Keep the regular test build unoptimized for fast iteration.
- Require one passing test per release regression filter. Formula reports success even when a filter matches no tests.
  Prefix the optimized test summaries so the signed proof counts only the three full suites.
- CI builds the application tests on each target but only runs the update and tool tests. Software rendering
  dominates the Windows job. The full local check owns the application tests and their pixel assertions.
  Windows CI still starts the release executable to catch a broken manifest.
- A release must have a signed result for the exact commit. The Linux worker runs the update, tool
  and program suites in that order. Their expected totals live in `.github/test-totals`. The branch
  and its Git note travel in one push. Verify the note again on the tag so a direct tag cannot bypass it.
- The Linux release uses Debian 12 for its glibc baseline. Pin the official image digest on Google's mirror
  so Docker Hub throttling on shared runners cannot stop the build before checkout.
- A stationary sidebar needs only a few extra fixed-height rows for keyboard navigation.
  Keep the full margins during scrolling so the next layout can move toward its target.
  Selected sessions, detached sessions and expanded parents stay outside these ranges.
- Tests that do not read frame pixels can skip drawing while keeping Tower's normal frame builds.
  Pixel checks, screenshots and performance measurements use the renderer.
  Even a layout test needs a device for texture uploads. Report the renderer's startup error before the test uses it.
- The startup check reads Trame's final GPU submission count for the main window. CPU frames, transfers, abandoned
  frames and secondary views do not count. Give a CPU startup frame one immediate turn to hand off to the GPU.
  Bound each wait for a new picture. A hidden window cannot use physical display feedback to make progress.
  Report the first frame time only after a submission. Write the report on a worker and use the normal shutdown path.
- An omitted frame count opens the app as usual. Zero checks startup and shutdown without drawing.
  Validate the last frame count before startup. The option decoder reports validity without writing to the console.
- Each test app starts with empty transport lists. The test runner can reuse a thread while an earlier app
  still has unanswered requests.
  For a simulated connection delay, use a remote server fixture. Local discovery can replace the test transport.
- Open the notification log before the first frame. Tests open an in-memory log during setup.
- Submit dictation commands without waiting for the worker. If its queue fills, retry the commands in order.
- Submit requests without taking the connection pool's lock. A worker admits requests for a later deadline into the timed queue.
- Keep application chores in submission order. In particular, a password removal must follow the save that replaced it.
- Keep settings, pins and swarm templates available in memory. Persist each accepted edit in order on the store worker.
- The window pump applies notifications. A worker prepares the pixels for a diagram copy.
  Supply Trame's window writer directly. A wrapper cannot tell the editor when a write succeeds.
  Keep the selection until the window confirms publication. A stale reply cannot remove a newer selection.
  Use the test session for clipboard assertions so queued copies finish before the test reads the result.
- The interface publishes MCP replies with their socket serial. The link drains those replies in order and drops stale serials.
- Sample wall time before building a window. Its time labels and outgoing IDs share that sample. Generate the random part of each ID from a key seeded at startup.
- The terminal publishes typed bytes to a bounded outbox. The socket thread takes them in order. A lost connection drops pending input.
- Only Linux build inputs belong in the Tower package source. Git archives use CRLF for build.bat while
  Git flake inputs use LF. Including that file gives the same revision two different cache paths.
- The Windows executable embeds the static WebView2 loader from the Microsoft SDK.
  The Rust wrapper's MIT licence covers the wrapper. Keep both Microsoft texts in the generated notices.
  When updating the wrapper, compare its x64 loader with the NuGet archive before choosing the SDK version.
- Use the same target project for the build and the Rust dependency graph in the third-party notices.
  Windows uses Tower's Rust library. Linux and Darwin use Trame's text, Mermaid and WebP parts.
  Each target uses a separate Cargo graph. Trame merges the results into one file for distribution.
  The Nix package installs that file too. The application cannot rely on its download page for the notices.
- The standalone Windows executable embeds the Agility SDK runtime. Keep Microsoft's original licence beside it.
  Verify the licence from the merged distribution before any upload. Give both Tower channels the same licence files.
- Windows checks and tags share the distribution library and its source stamp. Only the default branch can
  seed a cache for future tags. A successful release check covers the same commit when it reaches master.
  A cold cache still needs a distribution build on master, even when the tests already passed.
- Use Trame's native text backend for shaping on Windows, Linux and Darwin. The deferred DirectWrite path returns
  estimated advances and no glyphs on a cache miss. Each new token can erase the growing word for a frame.
  Replacing the estimates also moves controls, line breaks and the caret after the input frame.
  Windows keeps DirectWrite for font discovery and atlas rasterization. Tower links the text crate into
  its existing Windows Rust library so the executable links only one copy of the Rust standard library.
- Give each layout pass its own active build callback. A pass that restores a scroll anchor must not
  deliver new replies. Finish terminal updates only after that pass has built its views.
- Give each Trame builder its own positive block. The menu closes even if the selected server disappears.
  The card stack must close before Tower reads its action.
- The Trame revision selects the Formula compiler for Nix and CI. Tower supplies one program identity to Trame.
  Trame embeds it in the Windows executable, so the build needs no separate resource compiler.
- The interface is trame's. What the toolkit decides is in its own `src/md`; these files record only what this
  program decides on top of it.
- The release tool advances master after Tower's version and rolling beta channel have published. Deploy from that push.
  Keep the current site until Trame verifies all three stable downloads. A beta manifest cannot authorize a stable download.
  All three platforms use signed updates. Only Stable carries the Apple Silicon update.
  Require the DMG and its SHA-256 file to match the release metadata. Explain the first launch warning on the site.
  Keep the download links in the HTML. A desktop hint can add a shortcut, but every file must remain reachable
  without JavaScript. Let mobile and unknown browsers choose instead of guessing their operating system.
  Keep Apple's explanation next to the first-launch warning. The signature does not establish notarization.
  The site check must build the same metadata, screenshots and WebP files as the published site.
  Pass the release URL table to Trame so the browser check also verifies the repository and version.

## Mac installation

Keep the airport control tower in the Tower repository. The image contains the product name and installation text.
Trame supplies the Finder layout. Keep the artwork outside the signed application.

## File Index

- [infrastructure/darwin.md](infrastructure/darwin.md): AppKit startup, profile ownership and transport limits.
- [infrastructure/release.md](infrastructure/release.md): release source, publication boundary and retry policy.
- [infrastructure/webview-darwin.md](infrastructure/webview-darwin.md): WebKit navigation, tab ownership and input in Preview.
- [features/browser-capture.md](features/browser-capture.md): ownership of captured images until the browser tool replies.
- [features/launch-admission.md](features/launch-admission.md): how macOS selects the process that owns a profile.
- [features/local-agents.md](features/local-agents.md): which connection can control a local ACP service.
- [features/task-lifetimes.md](features/task-lifetimes.md): delivery and cleanup of replies when a window closes.
- [features/draft-persistence.md](features/draft-persistence.md): draft changes, the worker's image and the final write during live handoff.
- [features/terminal-opener.md](features/terminal-opener.md): when a session directory can open in a local terminal.

- [features/live-update.md](features/live-update.md): session ownership and recovery across a live update

- [infrastructure/startup-io.md](infrastructure/startup-io.md): transfer loaded stores to the first window without reading files on its thread.

- [features/full-diff.md](features/full-diff.md): who owns a patch during loading and review.

- [features/home-search.md](features/home-search.md): title search beyond the recent sessions on one server.
- [features/scratch-sessions.md](features/scratch-sessions.md): create a session in a persistent directory without a project.
- [features/session-sync.md](features/session-sync.md): selections across clients and the transcript after a committed revert.
- [features/recent-conversations.md](features/recent-conversations.md): transcript ownership and eviction between pane visits.

- [features/selection-scroll.md](features/selection-scroll.md): a selection dragged to the conversation's edge scrolls
  it: a selecting drag lets go of the bottom; the messages are the selection's rows, a copy reads those not built.
- [features/context-menus.md](features/context-menus.md): right-click menus with `ui.menu_submenu`: primary acts stay
  flat; Copy and Export submenus group repeated variants; single and pair items stay flat.
- [features/views.md](features/views.md): the dialogs and the panels as views; the program's state as the truth of what
  is open; a dialog that opens with its answer, or fast when a key summons it; a shell's input in a window of its own;
  the Preview's page across windows; multi-tab side views on Underline tabs.
- [features/bars.md](features/bars.md): the composer's bar and the header's actions on the toolkit's tool bar: what
  stays and what folds into "…", by use (an item at its default folds first); the title keeps the room.
- [features/taskbar.md](features/taskbar.md): the window's taskbar button: a progress while sessions run, the count of
  sessions waiting for the person, attention once per new wait; computed when the marks change.
- [features/missed.md](features/missed.md): several entries of What you missed selected and acknowledged at once.
- [features/job-reports.md](features/job-reports.md): the harness's reports of ended background jobs, read as cards;
  2.4's `<background-result kind>` envelope; a generated video's card and its file.
- [features/background-subagents.md](features/background-subagents.md): sub-agents run in the background (opencode
  2.3.0): the child's state and its reports decide, never the call's quick return.
- [features/background-commands.md](features/background-commands.md): a shell call or a Code Mode script that holds the
  turn, pushed to the background; how a script's call maps to its `codemode` job.
- [features/remote-localhost.md](features/remote-localhost.md): a remote server's localhost in the browser panel is
  that server's machine: translated in `web_navigate`, said in the address bar.
- [features/provider-failures.md](features/provider-failures.md): why a run stopped and which Code Mode calls stopped with it.
- [features/free-limit.md](features/free-limit.md): the free limit reached: a panel in the composer's place until it
  resets, unless a provider is paid.
- [features/all-servers.md](features/all-servers.md): sessions across servers, including offline rosters.
- [features/server-switch.md](features/server-switch.md): a server switch without a blink: the status bar holds the
  old server's values until the new one says its own; the changes morph.
- [features/session-links.md](features/session-links.md): a session's id in a message is a link that opens it, with
  Back.
- [features/file-actions.md](features/file-actions.md): resolve file names and folders on the originating server.
- [features/tool-file-actions.md](features/tool-file-actions.md): retain file targets in tool calls and multi-file patches.
- [features/file-links.md](features/file-links.md): read, search and download session files in a dialog or side panel.
- [features/moshi.md](features/moshi.md): recognise a Moshi visual and open its isolated HTML page on request.
- [features/session-jump.md](features/session-jump.md): a session's id pasted in the palette, or an
  `opencode://session/<id>` link, opens it on whichever server has it: the list, the rosters, then a read on each live
  connection (opencode 2.4.4).
- [features/chat-panes.md](features/chat-panes.md): conversation panes, the main view one of them; /btw forks the
  session into a panel on the right with the same composer; its menus in its window of its own; one draft for a
  session in both panes.
- [features/conversation-loading.md](features/conversation-loading.md): the first read and the latest-page status over
  the saved transcript.
- [features/detail-levels.md](features/detail-levels.md): conversation detail levels (Compact, Standard, Full) and
  collapsible tool call groups on the timeline: cached per message, error and running state on the header, revealed by
  find.
- [features/find.md](features/find.md): find in the conversation is the toolkit's, one per view; Tower gives the
  messages' whole text (folded parts included), their stamp, the reveal of a fold, the scopes All and Prompts (which
  replaced Jump to message).
- [features/queue-first.md](features/queue-first.md): send waiting messages now with Ctrl+Shift+Enter or put a new prompt first with Alt+Enter.
- [features/escape-stop.md](features/escape-stop.md): Escape stops a run in two presses; the banner in the composer.
- [features/artifacts.md](features/artifacts.md): open a published page from its message or inspect the files.
- [features/automations.md](features/automations.md): a session's automations (opencode 2.4, in place of the schedules):
  a prompt or a command at a time, every interval, on a cron; the last run's exit code and output in its row.
- [features/model-speeds.md](features/model-speeds.md): a model's service tiers as speeds beside the variant (opencode
  2.4.1, `experimental.model_speeds`); the pickers list the model once.
- [features/take-back.md](features/take-back.md): a stop before the model wrote or called anything takes the prompt
  back into the empty composer, images included (opencode 2.4.2): interrupt, wait, revert without files, commit.
- [features/permission-always.md](features/permission-always.md): "Always" on a permission only when its `save` list is not
  empty (opencode 2.4.4's `experimental.permission.save` policy); an ACP agent's `allow_always` as that list.
- [features/sidebar-options.md](features/sidebar-options.md): how server scope, grouping and sorting interact.
- [features/sidebar-rail.md](features/sidebar-rail.md): the sidebar minimised to a rail of the sessions' marks, their
  details in a rich tooltip; the toolkit's minimise of a side zone, no fold of Tower's own.
- [features/pinned-sessions.md](features/pinned-sessions.md): pinned sessions lead the sidebar in a section of their
  own: kept by the client in `pins.txt`, per server; what wins over a pin; where a pin is made.
- [features/single-instance.md](features/single-instance.md): one window per person: a second start hands its
  command line to the window that runs; `--quit` ends it as Quit does; the starts that stay on their own.
- [features/images.md](features/images.md): the images and logos over the toolkit's picture cache; which bytes an
  image is; base64 decoded at a miss only.
- [features/composer-attachments.md](features/composer-attachments.md): how attachment names give room to their size
  and remove button.
- [features/logo.md](features/logo.md): the logo drawn by the tool in the suite's machined family; Tower's three
  designs (A shipped; B and C kept in the tool for the record) and why.
- [features/rename-to-tower.md](features/rename-to-tower.md): what moved, where the frozen update feed lives and how Tower adopts older installs.
- [features/session-files.md](features/session-files.md): merge transcript files and links with OpenCode's asset
  index by occurrence, with source jumps and a shared viewer.
- [features/swarm.md](features/swarm.md): the tree of a session's sub-agents, jobs and waits as a live graph; its own
  small model (the seam a backend-neutral agent model will feed), made on a change; a stable layout; hover, drill-down, acts.
- [features/swarm-fixtures.md](features/swarm-fixtures.md): disk fixtures and blocking checks for pins and swarm persistence.
- [features/swarm-launch.md](features/swarm-launch.md): `/swarm` launches a hierarchy of agents: the form, what
  opencode's `subagent` tool allows, the generated instruction, the launch as a new session, the templates per server.
- [features/draw-on-images.md](features/draw-on-images.md): draw on a picture before asking (the toolkit's mark
  editor): from the composer's attachment, the viewer, the palette; where the result goes; decode and encode off the
  interface's thread.
- [features/diagrams.md](features/diagrams.md): Mermaid diagrams: the layouts on the interface's thread and off it;
  the viewer's four directions, remembered per diagram for the program's run; why not a preference.
- [features/palette.md](features/palette.md): the toolkit's palette with Tower's sources; the shared prefixes; what was
  lost and why.
- [features/hidden-servers.md](features/hidden-servers.md): Hide removes a server from the selector, All servers and
  notifications. The chevron menu restores it.
- [features/server-passwords.md](features/server-passwords.md): the servers' passwords sealed with `trame:secrets`; the
  field kept per server, the one forget after the seals, a password in clear where no store answers.
- [features/spacing.md](features/spacing.md): the toolkit's spacing scale in the cards, lists and wells; what keeps
  its own size and why.
- [features/setup.md](features/setup.md): trame:setup's screen with Tower's content (identity, logo, vendor); no note,
  no screen of its own.
- [features/supporter-licences.md](features/supporter-licences.md): checkout, licence delivery and offline registration.
- [features/keys.md](features/keys.md): the commands' keys through the toolkit's keymap: a person's key replaces a
  command's own; the keys read elsewhere, shown here.
- [features/folders.md](features/folders.md): the program's folders and its install in its vendor's
  (FromentSoftware/Tower), the earlier identity's folders moved once; the title a person reads.
- [features/colours.md](features/colours.md): the views draw with the theme chosen, by role and hue; OpenCode is one
  theme definition; the entries the toolkit's palette lacks.
- [features/mcp-events.md](features/mcp-events.md): MCP events (opencode 2.3.0, experimental): the stream's on the
  MCP servers page under their server; a session's wake-up as a note with its data.
- [features/freeform-tools.md](features/freeform-tools.md): a tool input of one long text shows as text, streamed through
  an explicit decoder of the input's JSON fragments.
- [features/statistics-context.md](features/statistics-context.md): measured context usage, compaction and the largest contributors.
- [features/step-speed.md](features/step-speed.md): a step's latency and writing speed from `time.firstToken`, per model
  in the Statistics panel and at the end of an answer.
- [features/remote-download.md](features/remote-download.md): a file of the server's computer downloaded here: in
  one streamed request on a worker, through a temp that takes the target's name at the end; its progress in a
  notification of the system, else the status bar's pill; the file browser's row action.
- [features/file-source.md](features/file-source.md): local and server file pickers for attachments, project icons and session import.
- [features/server-thumbnails.md](features/server-thumbnails.md): the cards of the file browser show the server's
  pictures: fetched and reduced on two workers of their own, bounded in bytes; the toolkit's cache keyed by the server.
- [features/debug-panels.md](features/debug-panels.md): Ctrl+Alt+Shift+D: the toolkit's debug window on the main window,
  with Tower's panels (connection, sessions, swarm, caches, updates, feature flags); cheap, kept by version.
- [api/tower-tools.md](api/tower-tools.md): structured MCP / Code Mode tools under `tools.tower.*` (sessions, Swarm,
  views and tabs), shared `client-mcp` WebSocket host, typed contracts, security invariants and phased plan.
- [features/remote-shells.md](features/remote-shells.md): the server's shells on the toolkit's emulation (`trame:vt`,
  Feature.Vt): what stays Tower's (the socket, the size at every rest); why not `terminal.Group` yet; why the toolbox strips
  Rust's builtins on Windows.
- [infrastructure/agents.md](infrastructure/agents.md): opencode first, other agents through ACP: opencode v2's wire as
  the model's language, an ACP connection as a translating transport; capabilities that make a view absent, never
  degraded; the swarm across backends; what is lost, the order of work, the fake agent of the tests.
- [infrastructure/connections.md](infrastructure/connections.md): several connections live, one tab each: a world per
  connection, the shown one in the App, a parked one swapped in for each post of its connection; what only the screen
  has; the bound, Disconnect.
- [infrastructure/demo-data.md](infrastructure/demo-data.md): the pictures' build (`TOWER_DEMO`): a transport that
  answers from fixtures in memory, a fixed clock, the state in the answers; no server, no disk of the person's.
- [infrastructure/transport.md](infrastructure/transport.md): requests, the event stream and the sockets over the
  toolkit's trame:http; the limits, the stream up at its first event, why sockets send from their own thread.
