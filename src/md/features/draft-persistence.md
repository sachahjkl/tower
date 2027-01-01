# Save drafts outside the frame

The interface owns the composers, parked drafts and the list of changed session keys.
After the typing debounce, publish only the current text and dictation origin for those keys.
An empty value removes the key. If two panes show a key, join their texts in pane order.
The publication copies into a worker-provisioned slot. It does not allocate on the heap,
lock, issue a system call or visit drafts for unchanged sessions.
If a server moves off screen before publication, resolve the changed key in its parked panes.
Only the shown world supplies the shared Home key.
The saver polls the slot, applies the changes to its own image and formats the complete JSON.

The startup worker seeds the image from the loaded file before it opens the writer.
Moving a draft to or from a composer does not change the stored representation.
An absent key and a draft with no text have the same stored value. Moving between them does not schedule a save.
Use the restored text as the composer's tracking baseline. This keeps startup quiet and detects a
deletion even if the composer leaves before its first tracked frame.
The candidate does not read the previous owner's drafts file. After it restores the transfer,
prepare a complete independent image before the first frame and open its writer on a startup worker.
Use the saved drafts of pending worlds until those worlds restore their panes.
The candidate's initial write waits for commit and profile ownership. A full replacement also removes
keys left only in the old file. Attachments and mentions stay in the interface and transfer snapshot.

If the slot is busy or too small, keep the keys and retry after a saver poll. Read their current values at retry.
Only after frames stop can the shutdown worker read the interface's drafts. If publication was refused, or
a composer changed since tracking last ran, replace the queued changes with the full authoritative JSON.
Wait for the last write and include its result in the voluntary restart decision.

Bind the preferences writer to the main window once, after startup loads preferences and before
the first save. Keep the wake target until the saver joins. Its wake gives the normal loop
a turn to retry a refused save and report a failure, even when the window has no focus.
A failed final preference or draft save prevents a voluntary restart.

If the commit arrives during shutdown, the candidate drains its image before releasing the profile.
A refused candidate leaves the old file intact. The outgoing process cannot submit after transfer.
Trame's suspended writers do not drain to disk after a successful transfer.
