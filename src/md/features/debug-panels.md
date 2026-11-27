# Tower's debug panels

The toolkit's debug window (gt:debug, its intent in `ext/gui_toolkit/src/md/features/debug-panel.md`) with Tower's own
state on it: Ctrl+Alt+Shift+D opens it in every build that has the devtools, the release included
(`tools/towertool`: `features = {.Devtools, ...}`). The code is `src/debug_panels.odin`.

## Why it was missing

A window gets the debug surface only with its first panel or `debug.attach`; `ui` reads the key only through that
surface's hook. Tower registered no panel and attached nothing, and `devtools.service` attaches only a window that a
tool drives (`TOOLKIT_DEVTOOLS=<port>`). So the key did nothing in 0.90.0.

## Decisions

### One call at the start

`debug_panels_start(app)` runs once in `main`, after `main_window_adopt`: it registers the panels on the main
window's State, which attaches the surface and its key. Under `when debug.ENABLED`: a build without the devtools
compiles none of it.

The views' windows of their own (a panel sent to a window) are the main window's views: their States are made by the
host and Tower has no hook on their making. The debug window itself goes to a window of its own as any view.

### Cheap panels

A panel runs only while its tab shows or a tool asks. It reads counters and values Tower keeps already; it makes no
pass over all the sessions or all the messages per frame. What needs a pass is kept by the version it was made at:

- the parts of the conversation shown: counted again when `Chat.changes` or `Chat.gen` moves;
- Auto's scores of the swarm: measured again when `Swarm_Kept.computed` moves (one layout per kind, as `swarm_auto`).

The plots need a history recorded while the window is closed: the main window's `after_frame` is wrapped once, and
the wrapper samples once a second (the events applied, the requests in flight), and notes when the updater's serial
moves (the last check). One comparison per frame otherwise.

### The panels

- **Connection**: the server or the agent (its URL or its command), the link's state, events/s and requests in flight
  as plots, the requests refused by the caps and the last one's kind, `Backend_Caps` read only.
  - *Drop the connection* puts the link in `Retrying` as a stream that ended does (`stream_down`): it shows what
    the interface does then. The socket itself stays; *Reconnect* (`server_connect` to the same server) reads all
    again. A real cut of the socket needs a stop per stream in `net.odin`: refused here, the connection's threads
    stop only with the connection.
- **Sessions**: loaded, running, waiting (the kept set of `sessions_waiting`), pinned; the session shown, *Copy id*;
  its messages and parts.
- **Swarm**: nodes, links, hidden, the level and the layout chosen (edited through their preferences), the layout made
  and, for Auto, each kind's zoom of the whole tree and whether it reads whole; times made; the last rebuild's time.
  *Rebuild* forgets what the model was made at and makes it again, timed; *Fit* fits the view at its next build.
- **Caches**: the picture cache (entries, bytes, budget, queue, decoding), the server's thumbnails in flight, the
  media list of the conversation shown.
- **Updates**: the channel, the manifest's URL, the state in words, the last change of state seen; *Check now*.
- **Feature flags**: the preferences worth flipping live, set through `pref_set` as the settings do (saved too: a
  tweak here is a real setting, not a debug value that comes back changed after a restart without the person
  knowing — the settings page shows it).

## Test

`src/debug_panels_test.odin`: on the bench's offscreen window, the key opens the window and closes it, each panel's
tab builds; on a bare App, each panel lists and its acts that have no side effect outside the App run.
