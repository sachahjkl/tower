# Terminal opener

The session palette and sidebar expose the local terminal as an explicit user action. A server can supply the
session directory. It cannot invoke the action. The terminal view and its remote PTY are independent.

Check the path shape without touching the filesystem. Resolve neither relative paths nor URLs against Tower's
working directory. Copy a bounded directory path into a job. On the chores, verify that it names a directory
and hand it unchanged to Trame. On macOS, Trame sends a folder URL to Terminal.app. Opening a terminal never
turns the directory into shell code.

A refused submission or failed start reports the existing warning. The owner queue delivers the result or
disposes of it if the window closes. The job does not borrow session data or hold a view busy.
Shut the terminal admission gate before closing the reply queues. A queued job must check the gate before
it reads the directory and again before it calls the opener. Reply cleanup does not cancel external work.

If a task link cannot be allocated, cancel queued attachment offers before their next step. Do not start a diagram
copy, external editor or terminal handoff without a link. The media index still consumes ordered edits and
publishes snapshots. The next frame collects them even if the worker has no link to wake the window.
