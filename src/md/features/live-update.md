# Updating a running Tower

The ordinary second launch forwards its command line and exits. A replacement needs a
private rendezvous with the current owner. It must not take over a shared store or cause
the original client to quit until it has restored the view and synchronized the session.
Use stable server, project, session and message identifiers rather than tab indexes or pointers.

The server owns a running generation and its PTYs. Preserve these services across the
handoff. Reconnect to their existing identities, reconcile the transcript with the server
and resume events without sending the original prompt, permission answers or shell
commands again. A new request for an old prompt is never recovery. If a resource cannot
be carried safely, keep the current process alive and explain the refusal.

Treat drafts, attachments, selections, focus, scroll anchors and pane layout as client state.
Only one process writes them at a time. Never let a candidate that failed to restore
overwrite them at shutdown. The outgoing window remains the fallback until readiness.
The visual transition starts only when the incoming frame represents the restored session.

A request can precede the last write acknowledgement or local task completion. Keep the
owner interactive for up to 30 seconds. Let its normal completion handlers publish results.
Recheck at most four times per second while waiting. A second request cancels the wait.
Capture only after all such work settles. Check again before ceding authority. Never copy
a worker, restart a download or resend a command. A timeout cancels only the switch.

The single local worker preserves submission order. Send a marker through its queue
and back through the UI queue. A marker behind a save must also follow its result.
If applying that result starts more work, require another marker. Never inspect the
worker's locked counters or wait on its thread from a frame.

Tower uses a compact instrument panel around a reading surface. Keep the transcript's
prose faces and the user's colour scheme independent of the controls. Use the update
action's pointer position as the wave origin. A keyboard action can have no pointer,
so the reveal must work from an edge too. The host samples only the old window:
drawing the live transcript below it keeps incoming tokens visible during the wave.

The Restart action on an installed update takes a bounded snapshot and launches the
candidate with a private rendezvous ID. The old window keeps its last frame while the
candidate restores without input. A claim lock keeps ordinary starts from taking the
instance name during the exchange. If the exchange fails, the old window resumes input.
A brief disconnect during the final grant keeps verification pending within the worker's
three-second bound. A late frame cannot overwrite the worker's timeout result.

Snapshot version 7 associates command output with the main window or a detached session ID.
Only one external session view and one detached pane can identify that owner. Refuse an
ambiguous or missing owner. A pane slot or window pointer cannot survive replacement.
Wait for the new window before opening its output. Restore placement and keyboard focus
there before takeover. Resume a running shell by ID and cursor without sending its command.

Swarm embeds the grid for a selected shell. Keep its serial and history without creating
a separate view. Keep unselected grids available by shell ID. Only a unique visible
selection can restore keyboard focus to an embedded grid.

Keep preview tabs and Swarm selections for each owner.
A candidate with an earlier layout must refuse before it changes the session.
Restore a hidden selection without opening the graph or moving keyboard focus.
