# Task lifetimes

Reserve required replies before admitting work. A full frame queue can defer a result, but cannot lose it.
If admission fails, clear the wait immediately. After Quit, dispose of undeliverable results on a worker.
Resolve the original connection, pane and generation before applying a result.

The browser keeps captures cancellable until it drains the native events for the frame. The encoding worker
owns the PNG and the reserved reply. Navigation and Quit invalidate the call before the worker can publish an image.

Quit closes admission and disables frame callbacks in every window before waiting for producers.
The main thread runs Trame's native shutdown pump on Linux, Windows and macOS. It does not build frames.
Join the live update worker and settle the transfer before stopping the updater.
Keep the updater and profile available while the worker can still commit or roll back.
Close native windows on the interface thread. Closing a detached view alone leaves process admission open.
Detach DevTools from the live main window state after the last build. Its exclusive shutdown worker
then joins its threads and closes its sockets before stopping Trame's chores. If the window never initializes,
detach without a state. A queued or refused launch follows the same shutdown path as a ready server.
Detach Setup from preferences and the renderer after the last build, before any view teardown. A worker finishes
Setup on the same object. Detach Trame persistence from the interface, then wait for final writes on a worker.
Every shutdown worker uses the time left on the same exit deadline. If an admitted worker exceeds the
deadline, Trame ends the process with status 124. A failed drain does not release the profile or launch a replacement.
Retire the main host on the interface thread. Use the same deadline to wait for its remaining jobs on a worker.
Close native web views before releasing their panels. Keep the panel windows until the interface workers stop,
so the view teardown can save their layout.

Keep the profile claim until the writes and direct publishers finish. A closed queue rejects new posts but does
not join a producer. When a producer's last post is refused, record that it can no longer publish.
If a final post is not accounted for, hide the main window and retain its queue, logger and
profile claim until exit. Release the claim before starting a replacement.
If the last preferences or draft save fails, finish closing and cancel the requested restart.
An outgoing process that ceded the profile discards its pending writes and exits.
