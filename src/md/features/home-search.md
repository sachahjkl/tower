# Home search

Home searches root sessions by title on the current server. It excludes archived sessions, like Recent.
A full page of recent activity can contain only subagents. In that case, and whenever a full page contains
children, the session worker also reads the latest 200 root sessions, including archives. Merge by ID before
publishing one sorted snapshot. Swarm still needs recent children. A title search must never replace that list.

Each connection owns its field and results. Start matching loaded titles on a worker immediately. After 150 ms without an edit,
ask for the newest 50 matches across all folders. Keep the last server page visible until the next answer.
Prefer a loaded session over a duplicate from that page. Clearing the field restores the usual Home sections.
The context menu resolves its target from either source. Older results still support copying a title or folder.
An edit invalidates pending answers immediately, even when the person types the same title again.
Use the connection's world and a request number: the text alone cannot distinguish two searches for the same title.

Share local reads only within one connection, session revision, marks revision and query.
Two accounts can use the same URL. Their live connections never share a title snapshot.
Use a connection number that never repeats within the window. Workers never borrow a Conn.
The session request worker sorts the list and builds the title snapshot and index together.
Only the interface edits session rows. Workers read immutable title bytes and the visibility flags from the snapshot.
An archive or rename publishes a single replacement row until the next refresh. Each job captures the current replacements.
The list and its readers hold references to the session arena. A refresh releases only the list's reference.
Home retains the shared result before Trame releases it. Dispatch and delivery never walk the session list or the matches.
All local rows have the same height. Convert pixel bounds directly to row numbers at the current zoom.
An index of equal heights wastes memory and worker time. The filter keeps only the matching indices.
Home keeps one scrollbar. A separate column gives the local results an origin below the field and the status line.
Clip the current and target bands to the list. Build their overlap once and skip any gap between them.
Include partially visible rows. Without a scroll box, build the full list.
Spacers preserve the skipped height. The server page follows the local column and has at most 50 rows.
Leaving Home cancels the subscription and invalidates outstanding server answers.
Keep server requests on the connection pool: its transport can complete after the worker returns.

An archive or deletion can affect a session outside the latest 200. Remove it from the search page directly.
If a request left before the change, replace it after the same pause so its answer cannot bring the row back.

ACP does not offer title search. Only show the field when the backend offers it.
An archive request replaces the row icon until the server answers, as in the sidebar.
