# Pinned sessions

A person pins the sessions they come back to. Pinned sessions lead the sidebar's list in a section "Pinned", whatever
their state, as in opencode 2.4.2's desktop. The server has no pins: the client keeps them.

## The model

- **A pin is a line of `pins.txt`**, in `config_dir()`, beside `drafts.json`: the key "<server> <session id>", an empty
  value. A `trame:store` Store (`app.stores.pins`): read once at the start with the other stores, before the window;
  written by its worker once the changes rest, through a temporary file renamed over it. The interface's thread never
  waits on the disk.
- **The server is its address**: `Server.url`, as the server is reached. This computer's server is the word `local`:
  its port can change at each start (`servers_rediscover`), and its sessions stay the same. A server without an address
  yet (`--url` before its read) has no pins: the commands that pin are disabled.
- **What a build reads is a set in memory** (`app.pins`): the pinned ids of the server connected. It is made again
  from the store when the server changes (`pins_of` compares the server's key), never per frame.
- **A pin is an input of the sidebar's sections.** A pin or an unpin calls `marks_changed`: the kept sections
  (`Side_Kept`) are made again once. It ends the hold under the pointer (`sidebar_hold_end`), as an archive does: the
  person's own act shows at once.
- **The section.** `sidebar_sections` takes the pinned root sessions out of the mode's dealing into a first section
  "Pinned", in both modes, in the list's order (by recency). Each row keeps its lamp. In Projects mode a pinned row says
  its project (`Side_Section.across`), as the Inbox's rows do: no project header names it.
- **The rail** reads the same sections (`sidebar_view`): the pinned marks come first, a groove after them.
- **Where a pin is made.** The session's right-click menu (Pin, Unpin), in the list and on the rail. The palette's
  command `session.pin` acts on the session shown, checked while it is pinned. In `@`, Alt+Enter pins or unpins the row
  (`Palette_Source.alternates`); a pinned row has the pin icon.
- **A deleted session drops its pin**: the event `session.deleted` (`pins_session_gone`), whoever deleted it.

## Decisions

- **Archived wins over pinned.** An archived session stays in Archived, folded: archiving says "out of the way", a
  stronger wish than the older pin. Its pin comes back with it when it is brought back.
- **Only a person brings a session back.** Since opencode 2.4.4 a prompt, a command, a skill or a shell sent to an archived
  session leaves it archived (2.4.2 brought it back). Tower follows the server's events `session.archived` and
  `session.unarchived`; it never unarchives on its own when it sends.
- **Root sessions only.** A sub-agent has no row of its own in the nested list: its pin would show nowhere. The menu
  and the command offer no pin for it.
- **Not a preference** (`config.Def`): a preference is one value of the program; pins are a set per server that grows
  with the sessions.
- **The pin time is not kept.** The section is in the list's order, as every other section. A stored time would be a
  second order to explain.
- **A session deleted while the program was closed keeps its line.** The list (`SESSIONS_LIMIT` sessions, the most
  recent) does not say that an older session is gone. The line costs some bytes and shows nothing.

## Limits

- A pinned session older than the list's `SESSIONS_LIMIT` most recent ones is not loaded, so it does not show. The
  roadmap has the work that reads such a session by its id.
