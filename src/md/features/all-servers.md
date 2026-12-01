# All servers: one inbox

The sidebar's third mode, **All servers**, lists the sessions of every server in one inbox. It deals them as the Inbox
does (what waits for you, what finished unseen, what runs, the rest), the latest first in each section. Each row names
its server. It is the second half of the roadmap's "sessions of every server in one list"; the first half, several
connections live, is [connections.md](../infrastructure/connections.md).

## Decisions

- **A third mode of the sidebar's one control** (`Sidebar_Mode.Servers`, `sidebar.mode = "servers"`). The control
  already says *how* the sidebar deals the sessions; "which servers" is one more way to deal them. A setting of Inbox
  would add a second control for one choice, and Projects across servers would mix folders of different machines.
- **A session's identity across servers is the pair (server name, session id)** (`Session_Ref`). A session id is unique
  on its server only (ACP: per agent entry). The name is the key because the servers' dialog keeps names unique and
  every server has one (an agent and this computer's server too); an index moves when a server is removed.
- **A roster per server** (`Roster`, `src/rosters.odin`): the light rows of its sessions (id, title, folder, last
  activity, lamp, outcome), not sub-agents, not archived. It lives in the App, not in a world, so it survives a
  Disconnect and a world freed by the bound. It is in memory only: a restart starts with none, and a server's roster
  comes with its first list.
- **A roster is made again when its world changes**, never per frame. Each world counts its changes of sessions and
  marks (`world_ver`, bumped by `sessions_changed` and `marks_changed`). After each frame, `rosters_follow` makes the
  roster of each world whose count moved: the shown one in place, a parked one with its world entered. A world whose
  list is not loaded (just connected, or forgotten at Disconnect) keeps the roster it had.
- **Offline is a mark, not an absence.** A roster whose server has no live connection, or whose link is not up, is
  offline: its rows stay where they are, the same height, with a dimmed title and "offline" in their second line, and
  no lamp (a run it showed is not known any more). `rosters_follow` reads each roster's link after each frame (one check
  per server). When the server answers again, its list makes the roster again and the mark goes.
- **The merged list is kept** (`All_Kept` in `Sidebar`): made again when a roster changes (`App.rosters_ver`) or the
  search changes. A frame draws it from the cache, through the lazy column, as the other modes do.
- **A click on a row of another server shows that server, then opens the session.** A live server: `world_show`, then
  `open_root` at once. A server not live: `App.open_next` names the session; the new world takes it as its
  `cx.reopen`, and `sessions_load` opens it when the list comes (the mechanism of a server found on another port).
- **The search reads the server's name too**, beside the title and the folder.

## Refused

- **A Session_Info per row of every server in one array.** The views, the menus and the requests read
  `app.sessions` as the shown server's; a merged array would make every one of them ask which server.
- **Keeping the whole world of a disconnected server.** Its messages and caches are the heavy part; the inbox needs
  rows.
- **Hiding an offline server's rows.** The list would jump at each link change, and the person loses what was waiting.

## Next

- **Notifications and What you missed for a background connection.** The pair (server, id) is the identity they
  need: an `Effect` and a missed entry then carry the server's name, and their click goes through the same open as a
  row. Today `world_leave` drops the effects of a background world, and What you missed follows the shown world only.
- **The session menu on a row of another server.** It acts through `app.conn`; it needs the server shown first.
- **The hold under the pointer** (`Side_Hold`) for this mode: rows can move under a pointer about to click.
