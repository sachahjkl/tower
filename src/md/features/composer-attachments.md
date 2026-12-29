# Composer attachments

The attachment list packs rows together and starts a new line when the next row does not fit.
Only the name can give up width. Keep the file size and remove button at their natural widths.
Let Trame fit the name to the space left by the current layout, including after a resize.

Hovering a shortened name shows the full name in a wrapped tooltip, including names with no spaces.
Limit the tooltip to the window width because Trame's default limit grows with the font size.
Place the tooltip outside the name rows when there is room, so the file sizes and remove buttons stay visible.
Truncation affects only the label. The attachment keeps its original name for sending.

The main window enables its drop target during startup, including offscreen startup.
A modal overlay refuses the drop. The drop position selects the composer in the main window.
Use the event's offer identifier to take a completed file drop. A drop or leave can share a poll with the next enter.
An earlier offer must not read or change the replacement.
On Darwin, accept only file offers with Copy at hover and at delivery. Finder open requests use the launch path.

Keep the transferred paths in their original allocation. Read one file at a time on the attachment workers.
Each pane takes its offers in delivery order. Keep later offers behind the pane's active attachment job.
Keep the composer held until the last file finishes. If the destination changes, discard the result and the unread paths.
Do not redirect a drop to another pane or to a saved draft. A drop captures its window, connection and pane when delivered.
Trame packs Darwin file paths, so discarding an offer does not require visiting each path on the interface thread.
