<p align="center"><img src="assets/logo_256.png" width="128" alt="Tower logo"></p>

<h1 align="center">Tower</h1>

<p align="center"><b>Coding agent client: <a href="https://opencode.ai">opencode</a>, Antigravity and other ACP agents</b></p>

<p align="center">
<a href="CHANGELOG.md"><img src="https://img.shields.io/badge/version-0.116.4-fab283" alt="version 0.116.4"></a>
<a href="https://tower.froment.software/"><img src="https://img.shields.io/badge/site-tower.froment.software-56b6c2" alt="site"></a>
</p>

![A conversation: the tool calls on their timeline, sub-agents at work, the agent's reasoning](docs/screenshots/subagents.webp)

One program, no runtime to install, written in [Formula](https://github.com/sachahjkl/formula) on [Trame](https://github.com/sachahjkl/trame),
with a small Rust library for diagrams, WebP and the Preview on Windows. It draws with Direct3D 12 on Windows and Vulkan on Linux. It talks to the opencode
server running on this computer (or any other), in opencode's dark palette with machined surfaces: bevelled and ridged buttons, sunken
wells, carved grooves, and lamps only where something is live.

    build.bat          ->  build\tower.exe     (Windows)
    ./build.sh         ->  build/tower         (Linux)

Prebuilt programs for Windows x64 and Linux x64 are attached to the [GitHub releases](https://github.com/sachahjkl/tower/releases);
the [site](https://tower.froment.software/) shows them. On NixOS, install the Nix package instead (`flake.nix` builds it
from the sources, with its menu entry and its icon); `nix profile upgrade tower` updates it:

    nix profile add git+https://github.com/sachahjkl/tower

**Mac (Apple Silicon, macOS 13 or later):** Download the DMG and its `.sha256` file from the [latest release](https://github.com/sachahjkl/tower/releases/latest).
In Terminal, run `shasum -a 256` followed by the DMG path. Compare the result with the hash in the `.sha256` file.
If the checksum matches, open the DMG and drag Tower to Applications.
For later stable releases, open Settings → Updates. Restart Tower when you are ready to use the new version.
The app has an ad hoc signature. Apple has not notarized it. macOS can block the first launch.
See [Mac profiles and connections](docs/darwin-development.md#profile-and-connection) for OpenCode and SSH setup.

## Screenshots

| | |
|---|---|
| ![A conversation: Markdown tables, the answer of an agent](docs/screenshots/conversation.webp) | ![Find in the conversation: the matches lit, the current one brighter](docs/screenshots/find.webp) |
| **The conversation**: Markdown, code, tokens per answer | **Find** (Ctrl+F): every match lit, Enter / F3 to the next one |
| ![The command palette, commands listed](docs/screenshots/palette.webp) | ![An edit shown as a diff](docs/screenshots/diff.webp) |
| **The palette** (Ctrl+K): commands, sessions, agents, models, switches | **A diff** for what edits a file: line numbers, what changed in a line |
| ![The tray under the composer, the todo list](docs/screenshots/activity.webp) | ![Settings: updates](docs/screenshots/updates.webp) |
| **What runs in the background** (Down from the composer, Ctrl+J) | **Updates**: signed, stable or beta |
| ![The conversation of a sub-agent: where it comes from, the way back](docs/screenshots/subagent-session.webp) | ![The model chooser, searched as one types](docs/screenshots/picker.webp) |
| **A sub-agent's own conversation**: the breadcrumb, Back | **The model picker**: search by name or provider, star favorites and select the reasoning effort |
| ![Session statistics](docs/screenshots/statistics.webp) | ![Settings: the themes, each in its own colours](docs/screenshots/settings.webp) |
| **Statistics** (Ctrl+I): check the space left before compaction and expand a category. [Light theme in French](docs/screenshots/statistics-light-fr.webp) | **Themes**: twenty-seven, dark and light or as the system, machined, edged or flat, and your own in themes.txt |
| ![Gruvbox, light](docs/screenshots/theme-gruvbox-light.webp) | ![Nord, flat](docs/screenshots/theme-nord-flat.webp) |
| **Gruvbox**, its light version | **Nord** in the flat style: plain surfaces, thin lines |
| ![Retro: a black that holds, colours that pop](docs/screenshots/theme-retro.webp) | ![The conversation](docs/screenshots/conversation.webp) |
| **Retro**: a black that holds, colours that pop | **OpenCode**, its own black and peach |
| ![An image in the viewer, zoomed in](docs/screenshots/viewer.webp) | ![On Linux](docs/screenshots/linux.webp) |
| **The image viewer**: zoom where the pointer is, drag to move | **On Linux** (Wayland, Vulkan): the same program |
| ![A command's output in the terminal view](docs/screenshots/terminal.webp) | ![@ in the composer, the files of the folder proposed](docs/screenshots/mention.webp) |
| **A command's output** (Inspect the output): Ghostty's emulation, as in the terminal (Ctrl+Shift+T) | **@** names a file or a sub-agent, as you type |
| ![The files of the session's folder, one of them read](docs/screenshots/files.webp) | ![Settings: the integrations of the server](docs/screenshots/connections.webp) |
| **The files of a session** (Ctrl+P): browse, search, read, mention | **Connections**: every integration of the server, several accounts of each |
| ![The swarm: a session's sub-agents as a graph, one of them open below](docs/screenshots/swarm.webp) | ![Images in the Files panel](docs/screenshots/media.webp) |
| **The swarm** (Ctrl+Shift+W): every sub-agent, what it does, what waits for you | **Images**: browse thumbnails in the Files panel |
| ![The mark editor open on a chart](docs/screenshots/draw.webp) | ![Pinned sessions at the top of the sidebar, a question of the agent](docs/screenshots/pinned.webp) |
| **Draw on an image** before you send it: arrows, boxes, text, blur, crop | **Pinned sessions** stay at the top; a question of the agent waits in the composer's place |
| ![Files and links from the conversation](docs/screenshots/session-assets.webp) | ![Edit a scheduled script](docs/screenshots/automation-edit.webp) |
| **Files**: [filter by link](docs/screenshots/session-links.webp) or return to an item's source message | **Edit an automation**: change its script, schedule and timeout |
| ![Start a scratch session from Home](docs/screenshots/scratch-session.webp) | ![Open full output from the tool menu](docs/screenshots/full-output.webp) |
| **New scratch session**: start without a project | **Open full output**: read the lines OpenCode left out |

## What it does

- **Built-in fonts**: Hanken Grotesk for the interface, Newsreader for the answers, and Rysana Mono for code and
  terminals. Choose other fonts in Settings > Appearance. Below 150 % text is smoothed per colour stripe of the screen's
  pixels, on Windows and on Linux, as the system says; Text smoothing chooses RGB, BGR or grey.
- **Sessions** grouped by project folder, with the project's logo; search; running ones lit; sub-agents nested under
  the session that launched them (the active ones counted and shown first).
- **The conversation, streamed live** from the server's event stream: Markdown (headings, lists, quotes, tables as
  aligned grids, code blocks with a copy button), reasoning, tool calls, tokens and cost.
  Switching sessions lands on the bottom at once. Scrolling up reads earlier messages by itself, a line
  showing the ones on their way if you get there first; Page Up and Page Down scroll it from anywhere, the arrows, Home and
  End when no field has the keyboard.
- **Conversation events.** Hover over a clock reminder to see the local time. Click it to inspect the original message.
  For other tagged events, hover to preview the details. Click to expand the full message and its attributes.
- **Code Mode** shows individual actions under `execute`. Open **Full view** for the recorded source or diff.
  **View file** opens the current file. If a write has only a path, **Turn diff** shows all changes to that file
  during the same turn. Click a linked mail sender or recipient to open its session.
- **Session files.** Open **Files** in the session toolbar to browse images, videos, audio files, documents and links.
  Tower includes attachments and web links from loaded messages. If OpenCode enables `session_asset`, its index also supplies files from earlier messages.
  Open an image in the gallery, download a file or return to its source message.
- **File actions.** Right-click a file in a tool call or a reply to copy its full path or name.
  Open a local file or its folder, or choose **Open in side panel** to read it beside the conversation.
  Right-click inside the reader for the same file actions. Press Ctrl+F to search the file.
  Markdown opens in the side panel with a choice of Preview or Source.
  Artifact links open through the conversation's server.
  If OpenCode saves truncated tool output, right-click the tool and select **Open full output**.
  For large files, the reader shows a preview. Select **Download** to save the complete file.
- **[Moshi visuals](https://getmoshi.app/docs/inline-visuals)**: click the title in a reply to open the interactive page.
  Tower reads up to 512 KiB from the session's computer and opens an isolated copy in Preview or your default browser.
  Right-click the title to copy the path or download the original HTML file.
- **Images**: those attached to prompts and those tools hand back (screenshots, images read) as thumbnails, opened in
  a viewer as large as the picture (resized by its edges, its size kept) that zooms where the pointer is and moves by a drag
  or the arrows, within limits, and copies the image (right click, Ctrl+C); Left and Right step through the session's
  pictures and videos; projects' logos in the sidebar, the title bar and the header. PNG, JPEG, WebP, GIF and BMP, decoded off the
  interface's thread.
- **Draw on images**: boxes, arrows, ink, text, blur and crop on an attached image or the viewer's picture (the
  toolkit's mark editor), the result attached to the prompt.
- **Sub-agents**: a card for each launch (its agent, state, live activity, duration, model, tokens, cost, prompt and
  result), the result line where it came back, a strip of the running ones above the composer, a header menu of all of
  them; drill down into one and back (breadcrumb, Alt+Left).
- **The composer**: click the agent name to choose Build, Plan or another available agent above the button.
  In the model picker, use Ctrl+F to star a model.
  Use Ctrl+Enter to switch between favorites and all models. Use Left and Right to select the reasoning effort.
  Use the sliders for speed and session approvals when available. Press Enter to apply the changes or Escape to cancel.
  Open Preview and Terminal beside the model button. Hover over Send to see its shortcut.
  Drag the top edge of the model menu to change how many models it shows. The bottom stays above the button.
  To attach images, PDFs and text files, use **+**, paste or drop them.
- **Slash commands**: type `/` to see Tower and server commands. Press Tab to complete a name.
  Press Enter to run a selected command that takes no arguments.
  Use `/fork` to branch from a running session without stopping it. Use `/timeline` to jump to a prompt.
  Use `/copy` to copy the last answer or `/terminal` to start a new terminal.
  Use `/clear` to start fresh with the same folder, agent, model and effort. The original conversation stays available.
  Use `/cd <folder>` to change the working folder. Press Tab to complete a folder name.
  Press Enter to use the typed path. Put the draft on the next line.
  Use `/editor` to edit the draft with `VISUAL` or `EDITOR`. Configure the editor to wait until the file closes.
  If the server has the session mail plugin, use `/mail` to search and read messages.
  Use `/highlights` to read the bundled OpenCode release notes.
  Use `/reload` to reload the selected server's configuration.
  On **This computer**, `/restart` restarts the local OpenCode service. This can stop open terminals.
- **Several servers**: Tower finds the local service. To add a remote server, use **Add a server…** or `--url`.
  Enter an HTTP address, `ssh user@host`, or `ssh://user@host:2222`.
  For a custom key, enter `ssh -i "~/.ssh/work key" -p 2222 user@host`.
  Tower uses the system OpenSSH client. Verify the host in a terminal first. Use a key or your SSH agent.
  The remote account needs OpenCode and a POSIX shell.
  The server menu below search connects to a server and lets you add or edit servers and agents.
  The status bar shows the connection state and the versions of OpenCode and Tower.
- **Find in the conversation** (Ctrl+F, or the magnifier above the prompt marks): every match counted, folded tool
  outputs and messages far up included, lit, and marked on the scroll bar; the current one opened and scrolled into view.
  Enter or F3 for the next, Shift+Enter or Shift+F3 for the previous, Escape to close. The scope "Prompts" searches your
  prompts alone.
- **Organize sessions.** Below search, select one server or **All servers**. Choose **Group by** to group sessions by project or server.
  Select **None** for one list. Use **Sort by** to show the most recent activity first, the oldest activity first, or titles in alphabetical order.
  **Open** keeps conversations you open, including after a restart. Select **×** to remove a conversation from Open.
  The conversation stays available in its usual group. Select a detached conversation to raise its window.
  Waiting, running and unread indicators stay on each row. The most recently updated sessions come first by default.
  **All servers** lists sessions from servers you have visited. Select a session to open it on its server.
  If the sidebar is narrow, open **More tools** for **Refresh list**. **New session** (Ctrl+N) stays visible longer.
  When connected, use **Refresh list** in the sidebar or palette to update only the list. F5 also reloads visible conversations.
  Minimised (or in a narrow window), the sidebar is a rail of the sessions' marks with their lamps; a card beside a mark says the rest.
  Drag a session out to open its own window. Use the title bar for session controls and Swarm.
  Click Swarm again to return to the conversation. Drag the title back to the list to reattach it.
- **What you missed** (the bell of the title bar, Ctrl+Shift+N): runs that ended, questions and permissions that wait, commands in
  the background, scheduled runs and sub-agents that ended, by session, kept across restarts. Each one has its report: the request,
  the agent's last answer, the files it touched, its todo list. One card at a time (← and → go through them), or a list whose rows
  unfold in place (→ or Space). Opening a session acknowledges its end; A acknowledges an entry, a wait goes with its answer, and a
  notification of the system goes with its entry. In the list, select several entries with Ctrl+click, Shift+click, Shift and the
  arrows, Ctrl+Space or Ctrl+A: A acknowledges all of them; Shift+A acknowledges the session, Ctrl+Shift+A everything.
- **The command palette** (Ctrl+K, Ctrl+Shift+P): commands, sessions, agents, models, the server's commands and the settings
  in one field, narrowed by `>` commands, `@` sessions, `#` models and agents, `:` settings. F1 lists the keys.
- **Tool calls by what they do**: a diff for what edits a file, the lines of a file, matches under their file, a command and its
  output, a checklist.
- **Full diff**: Tower reads and prepares the patch in the background. Click a line number. Use the arrow keys to move the selection.
  Switching between Stacked and Split keeps the selection and the first visible line.
- **What runs in the background**: a tray under the composer (Down, Ctrl+J) with the sub-agents, the shell commands and the whole
  todo list; Enter opens, Delete stops.
- **The Preview panel** opens browser tabs beside the conversation. It uses WebView2 on Windows and WebKit on macOS.
  Agents can use the `preview` MCP server in Tower.
- **Every dialog and panel where you want it**: the sidebar, the Preview, the Statistics, each shell, each command's output and
  every dialog float inside the window, open in a window of their own, or dock at the left, the right or the bottom of the
  conversation (their header's icons and menu, a drag, the command palette). Each opens again where you left it, at its size
  (`views.txt` beside the preferences). In the palette, choose **Save workspace…** to name the current layout.
  Choose **Restore workspace…** to rearrange open panels. If you disconnect a display, choose **Bring detached panels back**.
- **Updates** (Windows, Linux): channels `stable` and `beta`, signed manifests, nothing installed without you ([docs/updates.md](docs/updates.md)).
- **Back and Forward**, as in a browser: buttons in the title bar, Alt+Left and Alt+Right, the side buttons of the mouse. The view goes
  back to the very place it was read. The logo goes home.
- **What an agent asks**: its questions and any form of the server over the composer, one question at a time, in tabs, then a review.
  The sidebar lights a session that waits for you, a sub-agent's question comes up in its parent.
- **Permission requests** answered in place (once, always, reject).
- **A terminal** with Ghostty's emulation (libghostty-vt): each shell of the server a panel under the conversation, a floating window or a window of its own, wherever it runs, kept when the program closes.
- **Schedules** that wake a session, **artifacts** of a folder, **plugins** of the server. The server's experimental options are turned on by default, in its configuration, on this computer.
- **Connections**: the integrations of the server, connected with a key, a browser login or what is on the machine; several accounts of each.
- **Waiting messages** appear above the composer. You can edit or remove them there.
  To interrupt the current step and send the waiting messages in order, press Ctrl+Shift+Enter or click **Send all now**.
  Your draft stays in the composer.
- **`@` in the composer** names a file or a sub-agent. **Browse the files** of a session (Ctrl+P), search them, read them, mention one.
- **Go back to a prompt**, its files restored, after seeing which. What a session or a prompt changed, file by file.
- **Move a session** to another folder, **export** it to a file and **import** it, with or without its text.
- **Statistics of a session** (its token count in the header, Ctrl+I): tokens in, out, reasoning, cache reads and
  writes, cost, cache hits, measured context usage, time and pace, tool calls by
  tool (failures counted), models, its sub-agents, and the whole project's totals from the server.
  The gauge shows current usage against the model limit. If OpenCode reports a compaction threshold, the panel shows how many tokens remain before it.
  Expand a category to see its largest contributors. These estimates can differ from the measured total.
  In a narrow window, the right panel moves below the conversation. Press Tab to focus the chart.
  Use the arrow keys to inspect input tokens for the last 128 loaded steps. Widening the window keeps the selected step.
- **Settings** (Ctrl+,): the common settings of the toolkit's programs, searched, with an Advanced part, export and import:
  the theme (27 of them, most dark and light, as the system or always one; themes of your own in `themes.txt`) and the
  finish, the system's title bar or the program's, the fonts of the interface, the answers, code and the shells (built in,
  or any installed one, in a searched picker, applied at once), text rendering, size, zoom, density, rounding, animations,
  scrolling, keys and delays, where messages go; how the conversation shows; the send key; sub-agents in the sidebar;
  notifications when a session finishes or asks; the optional supporter licence. Select the trial status beside the version
  to register. To replace or remove a licence, open Settings → Licence. All features stay free after the trial.
  Settings also shows what the server lets you see
  or change: its shell, its MCP servers (connect, disconnect), the usage limits and budgets of an OpenCode workspace, the
  saved permissions (revoke), providers, models, agents, skills, commands, the configuration files.
- **Desktop integration** without administrator rights: Setup installs the running copy for the user, and opens by itself to offer an upgrade when a newer copy starts over an older install. On Windows: a
  Start menu shortcut with its AppUserModelID, a Settings > Apps entry, an uninstaller. On Linux: `~/.local/opt/FromentSoftware/Tower`, an
  entry in the applications menu and its icon. In the install folder a manifest (`tower_install.txt`) lists the
  version and the files placed: the uninstall removes exactly these. On NixOS, Setup advises the Nix package, and still makes a
  classic install on request: nix-build makes a profile of the libraries it needs, and the installed copy runs with it.
  A copy that runs from the Nix store is never offered an install or an update. The `setup` and `desktop` packages of
  trame do the work.

- **Edit an automation.** In the command palette, select **Automations of this session**.
  Select the pencil to change the schedule, prompt, script or shell command. Scripts and shell commands accept a timeout.
  Saving keeps the automation's ID and run history.

## The server

To start without a project, open **Home** (Ctrl+H) and select **New scratch session**.
OpenCode creates a persistent directory on the selected server. Files stay there when you close Tower.

Without arguments the client uses this computer's opencode server: where the background service runs
(`~/.local/state/opencode/service.json`, what `opencode service status` prints), else what `~/.config/opencode/service.json`
asks for; with its password (Basic authentication as `opencode`). Until it answers, the client looks again every few seconds. Others: the server menu below search (saved in
`servers.txt` beside the preferences), or

    tower --url=https://host[:port] --password=...

To connect through OpenSSH, verify the host key first. Use a key or an SSH agent.

    tower --url="ssh user@host"
    tower --url=ssh://user@host

Trame uses WinHTTP on Windows and Formula's HTTP and TLS libraries on Linux.
On macOS, Trame uses the system libcurl for HTTP and server events. It uses Network.framework for secure WebSockets.

## Command line

The installation commands `--install`, `--uninstall`, `--status` and `--setup` apply to Windows and Linux.

| | |
|---|---|
| `--url=...`, `--password=...` | another server |
| `--server=<name>` | a saved server at start |
| `--session=<id>` | open that session at start |
| `--search=<text>` | the sidebar's search, filled at start |
| `--install` | install this copy for the user, or repair the install, without a window (Windows: `%LOCALAPPDATA%\Programs\FromentSoftware\Tower`, Start menu, Settings > Apps; Linux: `~/.local/opt/FromentSoftware/Tower`, the applications menu, the icon) |
| `--uninstall` | remove it, without a window; the files of a copy that runs go when it ends |
| `--status` | prints what is installed (where, its version, the menu entry, the start with the session, the PATH); exit code 0 installed (a Nix package too), 2 needs repair, 1 not installed |
| `--setup` | open the install's dialog at start (Settings > Apps' Uninstall runs it); the settings' Installation page shows the same |
| `--add-server` | open the dialog that adds a server at start |
| `--find=<text>` | open the find bar (Ctrl+F) with that text |
| `--scale=<factor>` | the interface's scale whatever the screen's (`1`: 100 %; screenshots) |
| `--size=<w>x<h>` | the window's size in pixels (screenshots) |
| `--image=<file>` | open the image viewer on a file |
| `--font-dir=<folder>` | try faces from files, nothing installed (`towertool font_proposals`) |
| `--pref name=value` | set a preference for the run (names in Settings, e.g. `appearance.theme=Nord`) |
| `--settings[=page]` | open the settings at start (on that page: general, connections...) |
| `--frames=N` | Render N frames without showing a window. Report the first frame time if a frame was submitted. Use 0 to check startup and shutdown without drawing. N must be a non-negative integer. |

Preferences live in `%APPDATA%\FromentSoftware\Tower\prefs.txt` on Windows, `~/.config/FromentSoftware/Tower/prefs.txt` on Linux (only
what differs from the defaults), the servers in `servers.txt` beside them, what you missed in `notices.txt`, where the dialogs
and panels are in `views.txt`;
`TOWER_NO_SETUP=1` never offers Setup. `TRAME_DEVTOOLS=<port>` lets a script drive the window over the Chrome
DevTools Protocol on 127.0.0.1, and Chrome's own DevTools inspect it (trame's docs/devtools.md): for development only,
since a program on this computer can then type into a session.

## Building

    git clone --recursive https://github.com/sachahjkl/tower
    cd tower

Use the Formula revision in `flake.lock` (`nodes.formula.locked.rev`). The Linux development shell includes this compiler.

**Windows**: Install LLVM (`lld-link`), MSVC with the Windows SDK libraries and Rust (stable, `x86_64-pc-windows-msvc`).
Run `build.bat`. Formula embeds the icon, version and manifest directly.

**Linux with Nix**: `nix develop -c ./build.sh` (`flake.nix`: Formula, prebuilt `trame_native` and `libghostty-vt`, and the libraries the CI uses).

**Linux**: Install clang, lld and fontconfig's headers. Run `./build.sh`. At run time: Vulkan, libxkbcommon, fontconfig and
Wayland or X11; libxcb-cursor for the theme's cursors on X11, an emoji font for color emoji.

**macOS**: Follow the [Apple Silicon build instructions](docs/darwin-development.md#build-on-the-mac).

`build.bat` and `./build.sh` run `towertool build`. Use `towertool help` to list the commands.
On Linux the build reuses Trame's prebuilt native libraries; on Windows it builds `native/tower_native` (crates pinned by
`native/Cargo.lock`), then the program. The toolkit is the submodule
`ext/trame`; `TRAME=<folder>` builds against another copy, `OUT=<file>` writes the program elsewhere.

After changing native dependencies, run `./build/towertool notices` to update [THIRD-PARTY-NOTICES](THIRD-PARTY-NOTICES).
Run `./build/towertool notices --check` before packaging.
The Linux archive includes the file. The release publishes it beside the executables.

## Layout

| | |
|---|---|
| `src/main.fm` | window, loop, fonts, frame pacing (the toolkit's cadence model: a resize step is presented at once) |
| `src/net.fm`, `src/http.fm` | requests and their answers, the event stream (`ui.post`) |
| `src/conn.fm`, `src/work_pool.fm` | a connection: its transport, its pool of workers and timed queue, when it is freed |
| `src/servers.fm` | the servers: discovery, the saved ones, connections, the menu and the dialog |
| `src/model.fm` | sessions, messages, parts and projects; events applied as they stream |
| `src/views.fm` | the window's layout: its parts, the conversation the views go around, the application menu |
| `src/window_views.fm` | the views (trame's): every dialog and panel declared, where the user put each, their answers |
| `src/chrome.fm`, `src/sidebar_rows.fm`, `src/sidebar_rail.fm` | the title bar, the conversation's header, the status bar; the sidebar's rows and menus; its rail, minimised |
| `src/conversation.fm`, `src/message_parts.fm`, `src/text_wells.fm` | the conversation, its messages, the tool timeline and reasoning, text in wells |
| `src/composer.fm` | the dock and the composer |
| `src/markdown.fm` | Markdown, shown by the toolkit's `markdown` package: Tower's faces, colours, links and code blocks |
| `src/subagents.fm` | sub-agent cards, results, navigation, the running strip, the sidebar tree |
| `src/images.fm` | an image's bytes (base64, data URLs) for the toolkit's picture cache (`trame:pictures`), thumbnails, the viewer, logos |
| `src/media.fm`, `src/session_assets.fm`, `src/session_files_view.fm` | session files and links from the conversation and the server index |
| `src/draw_images.fm` | drawing on a picture (the toolkit's mark editor): its pixels decoded, its result encoded and attached |
| `src/settings.fm` | preferences (`trame:config`) and the settings dialog, with the server's pages |
| `src/stats.fm` | the statistics of a session and of its project |
| `src/style.fm` | the palette, the icons, the machined surfaces |
| `src/setup.fm`, `src/desktop*.fm`, `src/os_*.fm` | version, Setup (trame's `setup`: its Config, the user's answer); what each system is asked |
| `src/http.fm`, `src/ws_pump.fm` | the server's requests, event stream and sockets, over the toolkit's `trame:http` |
| `native/tower_native` | the Rust library: the toolkit's Mermaid and WebP crates and the Preview's WebView2 on Windows (`src/native_windows.fm` declares the bindings) |
| `src/bench_test.fm` | the heavy cases in the test's process (a long conversation, hundreds of sessions); timed with `--define TOWER_BENCH=true` ([docs/performance.md](docs/performance.md)) |
| `site/` | the GitHub Pages site |
| `tools/` | `towertool`, the project's machinery (`towertool help`): the build, the packages, the signed manifests, the pictures of the README and the site (`towertool shots`, over the DevTools protocol, from a build whose server is the demo's fixtures: `src/md/infrastructure/demo-data.md`), and what makes the site's pages (`towertool site build site _site`: its changelog, its classic pages, what a page says when it is shared, on the toolkit's `site` package; `towertool site check` in a real browser), the logo and the icon of `assets/` (`towertool logo`, the toolkit's paint package); the DevTools client is the toolkit's `cdp` package, and `doc_check` the toolkit's `trame doc_check --root . --extra ext/trame` |
| `assets/` | the logo and the exe's icon (the toolkit's build makes the exe's resource from `tower_project()`) |

## License

MIT, see [LICENSE](LICENSE). Hanken Grotesk, Newsreader and Rysana Mono use the SIL Open Font License.
See `assets/fonts/*-LICENSE.txt` and `ext/trame/src/font/data/RysanaMono-LICENSE.txt`. Lucide's icons use the ISC license.
See `ext/trame/src/lucide/LICENSE.txt`.
Tower is a client for opencode ([opencode.ai](https://opencode.ai)).
