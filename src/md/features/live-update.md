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

Tower uses a compact instrument panel around a reading surface. Keep the transcript's
prose faces and the user's colour scheme independent of the controls. Use the update
action's pointer position as the wave origin. A keyboard action can have no pointer,
so the reveal must work from an edge too. The host samples only the old window:
drawing the live transcript below it keeps incoming tokens visible during the wave.

The Restart action on an installed update takes a bounded snapshot and launches the
candidate with a private rendezvous ID. The old window keeps its last frame while the
candidate restores without input. A claim lock keeps ordinary starts from taking the
instance name during the exchange. If the exchange fails, the old window resumes input.
