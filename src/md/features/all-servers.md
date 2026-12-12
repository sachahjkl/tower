# All servers: sessions by server and project

All servers follows the tab order. Each server has its own projects, identified by full directory.
Each project lists its sessions, newest first. The first occurrence of a directory sets its position.
This preserves the order of the server's list without a second sort.

## Decisions

- **Wait for archive confirmation.** The row stays visible with a progress indicator until the server confirms
  the change by event or reply. The connection and session identify one pending change. Failure leaves the row
  available for another attempt.

- **Two full-width controls.** Search comes first. The selector below it shows the current mode and icon
  on one line, even in narrow panels. The same preference drives the menu and palette.
- **Prepare the query once.** Cache lowercase fields with their roster. Matching a row needs no allocation.

- **Fold each level independently.** A server name and a full path identify a project. Two machines can have
  the same checkout path. Closing a server preserves its project folds. Search uses separate folds so that a
  result under a closed branch appears without changing the normal view.
- **A session's identity across servers is the pair (server name, session id)** (`Session_Ref`). A session id is unique
  on its server only (ACP: per agent entry). The name is the key because the servers' dialog keeps names unique and
  every server has one (an agent and this computer's server too); an index moves when a server is removed.
- **A roster per server** (`Roster`, `src/rosters.fm`): the light rows of its sessions (id, title, folder, last
  activity, outcome), not sub-agents, not archived. It lives in the App, not in a world, so it survives a
  Disconnect and a world freed by the bound. It is in memory only: a restart starts with none, and a server's roster
  comes with its first list.
- **A roster follows one world.** A new list or an archive change replaces its rows and project index.
  Only visible rows read activity from the live world. This also accounts for a newly selected session without
  waiting for a server event. Activity cannot change membership or order. While disconnected, a roster
  keeps its last snapshot and releases its connection pointer. A new connection can reuse an address and version.
- **Offline is a mark, not an absence.** A roster whose server has no live connection, or whose link is not up, is
  offline. Its header says so once. Its sessions stay in place with dim labels and no live activity.
- **Trame's tree** handles keyboard navigation, sticky parents and the visible rows. The cached outline changes
  only with the rosters, tab order, search or open branches. A session click always uses the server in its roster.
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
