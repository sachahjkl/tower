# One window per person, and --quit

Tower keeps its state in one folder per person (`config_dir`): the preferences, the stores, the drafts, the
views. Two windows on that folder write over each other. A second start (the desktop file, a shortcut, a script with
`--session`) therefore does not open a second window: it hands what it asks to the window that runs, which shows it and
comes to the front, and the second start ends. An installer's `--quit` asks that window to end as Quit does. Both are the
toolkit's (`trame:instance`, `setup.Setup_Options.running` and `quit`; trame's `src/md/features/quit.md`).

## Decisions

- **The name is the person's folder.** `instance.key("tower", config_dir())`; a debug build has its own channel
  (`tower.dev`), so a development window never takes a release start.
- **Any copy of the person's hands over (identity "").** An update in place keeps the file's path, but a Nix store copy
  changes it at each version: with the path as identity, the new version's start opens a second window on the same
  folder. Refused for that reason.
- **The message is the command line.** The second start sends the options that say what to show, one word each,
  separated by a NUL byte (a value can hold a new line, never a NUL), after its launcher's activation token (first word,
  marked by the byte 0x01). The owner reads them with `cli_read`: one parser for both. Paths (`--image`, `--attach`,
  `--diff`) are made absolute first: the owner runs in another folder.
- **What is handed over**: `--session`, `--search`, `--find`, `--settings`, `--add-server`, `--image`, `--attach`,
  `--diff`, `--setup`. The owner does with them what a start does (`cli_show`), except that a session opens as a new root
  (`open_root`): the start of the window has passed. A start with none of them (the desktop file) brings the window to the
  front.
- **A start that changes the run itself stays on its own**: `--url`, `--password`, `--server`, `--pref`, `--scale`,
  `--size`, `--frames`, `--font-dir` and the tools' hidden options, or `TRAME_DEVTOOLS` set. Such a start neither hands
  over nor takes the name: a tool's window (shots, a check) never takes the person's starts, and a window on another
  server is the person's explicit choice, as before this work. Refused: handing `--url` to the window that runs (it
  switches the person's server without asking).
- **Served on a thread of its own** (`instance.serve_start`): the loop sleeps until its window has an event. The handler
  copies the message and posts it to the interface's thread (`ui.post`).
- **`MESSAGE_QUIT` runs the command `app.quit`**, the one Alt+F4 and the menu's Quit run: the loop ends, the drafts, the
  preferences and the stores are written. `MESSAGE_PING` does nothing: the answer alone tells `--status` that a copy runs.

## Subtle points

- On Darwin, release and debug builds share ownership when they share the profile folder. Explicit run overrides
  and hidden checks need an unused profile. Tower never forwards their connection options.
- On Darwin, use Trame's length-prefixed launch message. Validate the display options and absolute paths on the
  instance worker before the window receives them. A folder passed through `--attach` keeps its path in the prompt.

- The name is taken before the log starts and before the window opens: a start that hands over writes nothing and shows
  nothing. It is served only once `app_init` made the posts' queue; a second start that comes before waits (`wait_ms`).
- After shutdown admission, close the instance listener to new requests. Wait for the last handler on
  the shutdown worker before checking for remaining publishers. The one process deadline bounds the wait.
  The server retains the instance name until the stores and log close.
- Restart once after releasing the instance name. Prefer the installed copy, then Tower's explicit
  restart, then the host restart. The executable path survives a Windows rename and outlives the frame.
- A refused shutdown cancels restart and transfer requests that have not started.
  It discards queued restart commands and installation launch events, even if a detached view sent them.
  A later Quit has no restart to replay.
- For a [live update](live-update.md), the candidate uses a private rendezvous. It claims the
  instance name only after the old owner grants it. A separate lock excludes ordinary starts during the exchange.
- If the owner does not answer (`Unresponsive`), the second start reports the failure and exits.
  A second writer cannot safely take over an unresponsive owner's profile.
