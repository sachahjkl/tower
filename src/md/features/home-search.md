# Home search

Home searches root sessions by title on the current server. It excludes archived sessions, like Recent.
The sidebar and the start folders depend on the latest 200 sessions. A search page must never replace that list.

Each connection owns its field and results. Match loaded titles immediately. After 150 ms without an edit,
ask for the newest 50 matches across all folders. Keep the last server page visible until the next answer.
Prefer a loaded session over a duplicate from that page. Clearing the field restores the usual Home sections.
The context menu resolves its target from either source. Older results still support copying a title or folder.
An edit invalidates pending answers immediately, even when the person types the same title again.
Use the connection's world and a request number: the text alone cannot distinguish two searches for the same title.

An archive or deletion can affect a session outside the latest 200. Remove it from the search page directly.
If a request left before the change, replace it after the same pause so its answer cannot bring the row back.

ACP does not offer title search. Only show the field when the backend offers it.
An archive request replaces the row icon until the server answers, as in the sidebar.
