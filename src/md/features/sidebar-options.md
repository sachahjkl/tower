# Sidebar scope, grouping and order

Server scope answers where a session lives. Grouping and sorting answer how to find it.
Keep all three choices independent. A change to one choice preserves the other two, including when a session opens.

The selector below search chooses one server or All servers. All servers is a view over known non-hidden rosters.
It has no connection of its own. Opening a session uses its server and session ID together.
New sessions and server actions still target the active connection. The selector must identify that connection.
A disconnected roster stays available until its server is hidden or removed.

Open remembers conversations the person opened on each server. Changing the selection, closing a window,
disconnecting or restarting Tower keeps the list. The × removes only this membership. Opening the row again restores it.
Keep a server key and a session ID together in the queued local store. Reuse the local server key across port changes.
Selecting a detached conversation raises its window. Archiving takes priority. Deleting a conversation clears its membership.
Show each session once. Open comes first, then Pinned, then the remaining sessions, then Archived.
Waiting, running and unread states change the row indicator. They never create sections.

None lists the remaining sessions under Other sessions. Project and Server group those sessions by source.
Keep identical paths on different servers separate. Sort by last activity, newest or oldest first, or by title.
The first matching session determines group order. Most recent is the default.
Preserve the order under a moving pointer until it settles. A selection or window change updates Open immediately.

Use the same choices on the full sidebar for both scopes. The compact rail stays tied to the active connection.
Every root session uses the same two-line row, project badge and activity lamp. Grouping changes headers only.
In All servers, show the source server in the detail line unless the header already names it.
Keep tree navigation and folding on the list. Resolve each badge against its own server, even when two servers share an ID.
