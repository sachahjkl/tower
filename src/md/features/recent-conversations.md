# Recent conversations

Opening a recent conversation shows the messages already read, then asks the server for its latest page.
The inactive transcript lives only in memory. A connection and session ID identify it. A new connection
starts without entries from the old connection, even if its address is the same.

The app owns one least-recently-used list across its live connections. Only the last pane to leave a
session can put its transcript in the list. Taking an entry removes it. Either limit at zero empties
the list; lower limits evict older entries at once. Charge reserved arena chunks and owned heap
allocations, including unused capacity, rather than estimating from message lengths.

The pane moves the transcript and its allocation owner together. Allocator handles continue to point
to the same arenas when a pane moves between a live world and its parked world. The pane advances its
own request generation. Drafts, queues and UI state stay with their existing owners.
An entry remembers a message ID and pixel offset or the intention to follow the bottom.
It has no view boxes or texture handles.

The stream and page loader still own reconciliation. A hit does not suppress the latest-page read.
An obsolete request cannot target the restored pane. Deletion, committed revert and connection
forgetting discard entries. Events that remove pieces of an inactive transcript also invalidate it.

Read each page into temporary row storage. On acceptance, keep the prefix in place and use the
transcript's existing row capacity for the new suffix. Keep the cursor when it is unchanged.
Session descriptions and options use separate arenas because each read replaces those values.
