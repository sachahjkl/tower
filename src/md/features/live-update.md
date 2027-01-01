# Updating a running Tower

## Apple Silicon

Only stable releases carry a tested disk image. Keep the stable channel in both the
preference choices and the updater so the signed channel and download URL agree.
Trame validates and replaces the whole bundle on its worker. An executable handoff
would leave the old bundle resources and signature behind. After installation, wait
for an explicit restart. Reopen the original bundle path from the shutdown worker
only after the profile owner has released the claim. This also applies to a private run
that did not publish a listener.

LaunchServices starts a new process at that path. Keep the saved server name, window
options and repeated preference overrides. Resolve the font folder before the working
directory changes. A temporary server URL and its password apply only to the original
run. Never send them through the launcher's argument list. Do not replay display
requests, attachments or startup checks. The new process uses its normal startup
preference to decide whether to reopen the last session.

Ship tags a release before it advances master. Wait for the Apple Silicon push run
on the release branch at the signed commit. At publication, verify that provenance
again and sign the tested disk image with Tower's existing product key. Keep the
disk image, checksum and signed pair out of both the rolling beta and earlier feeds.

## Windows and Linux

Before any upload, verify the existing signed manifests against Tower's public update key.
Require the release version, platform, channel and asset name to match the staged files.
Check the executable type, byte count and SHA-256 against each manifest.
Check Stable and Beta for a stable release, and only Beta for a beta release.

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
Refused shutdown also cancels a transfer that has not started. Downloads continue, but their
completion cannot launch the candidate. A committed transfer keeps its new owner.

Keep the Hex lease and heartbeat in the recording process. Only the user ends a recording.
The interface owns the wait condition: a finished HTTP request can still have a transcript
in the post queue. Release the barrier after applying it to the original draft, including
a draft parked behind an inbox edit. If the user discards the recording, ignore a racing
result and wait for the serial worker to acknowledge cancellation, even after lease release.
The replacement receives only the resulting draft and its dictation flag. Dictation
started inside an inbox edit belongs to that item. If the edit ends, recover the text
as an unsent draft in the same conversation. Never alter a different inbox item.

An external editor owns a possible draft change until the interface processes its reply.
Clear only the matching pane generation and server selection in the originating connection.
If the view changed, discard the reply without touching any newer edit.
Never ask an active ACP agent to stop for an update. Once shutdown has started, wait
for the last connection holder and the queued cleanup before capture.

The ACP service boundary keeps one engine and RPC peer per running agent. The engine
serves the synthetic request routes and publishes translated JSON without a window.
The configured entry, service instance and peer generation are separate identities.
Only the existing service and peer can restore a live agent. A candidate subscribes
before any mirror reads, receives current capabilities, and never starts or loads an
agent during restore. The current window retains write authority during preparation.
Freeze its writes reversibly before the update commits. Give the candidate write
authority after commit. Only a failure before commit can restore the original authority.
Apply these rules to both visible and parked agents.

Snapshot version 10 records the configured entry key, service identity, certificate,
observer credential and peer generation. The private service listens only on loopback.
Its certificate prevents another listener from receiving a credential after port reuse.
The installed executable can change while its service runs. Start a private copy for
mutable installations. Start a Nix store executable in place. A lease bounds service
life if neither window can renew it. Each service starts its agent in a separate process tree.

The observer subscribes before it reads the mirror. Its cursor applies only to its
service instance. The snapshot can precede a new permission, so the mirror supplies
permissions and forms that arrive before the subscription. The event journal supplies
changes after the subscription. A persistent stream wakes on new events and renews the
writer's lease every two seconds. Claim wakes the promoted observer. The stream sends
a lease frame before it starts another journal frame, without waiting for the next
heartbeat. The stream checks write authority again after sending the lease frame.
The send can yield to another request. A reconnect uses the current mirror and then
the new stream. It never retries an action. Refuse an overrun or a peer change during replacement.
Commit is irreversible. Resolve every service before publishing Seen. Retry only the
authority exchange. If a reply is lost, the writer-only reader lookup proves promotion
without rotating the credential twice. On rollback, thaw names the previous reader so
a late request cannot undo a later freeze. Require a different reader in both cases.
Only the interface installs the new credential and grants writes. A stream greeting
cannot grant authority. A disconnected observer waits for that decision, then resumes
the same service from its mirror. Never launch another agent to recover a stream.

After bounded attempts, keep the window and every confirmed connection. Mark each
unconfirmed connection unavailable. Refuse further requests, including close and
another transfer, even if its stream survived or reconnects after a failed thaw.
Stop renewing its lease. Show recovery instructions when the user returns to a
parked session. Only an explicit retry can start a replacement. The service holds
the entry lock until shutdown, so an early retry cannot start a second agent.

The single local worker preserves submission order. Send a marker through its queue
and back through the UI queue. A marker behind a save must also follow its result.
If applying that result starts more work, require another marker. Never inspect the
worker's locked counters or wait on its thread from a frame.

Tower uses a compact instrument panel around a reading surface. Keep the transcript's
prose faces and the user's colour scheme independent of the controls. Use the update
action's pointer position as the wave origin. A keyboard action can have no pointer,
so the reveal must work from an edge too. The host samples only the old window:
drawing the live transcript below it keeps incoming tokens visible during the wave.
The two builds can be visually identical. Use Nova for the committed handoff only:
a brief contraction, then a wide illuminated front. Input and generation stay live.
Keep the reduced-motion fade and immediate replacement independent of the full duration.

Trame records the candidate's version under the same lock as the durable handoff decision.
Use the same installation identity for early recovery. A failed transfer must leave the previous version
in the inventory. No later frame or shutdown callback can write that inventory out of order.
If the installation uses a local NixOS runtime, Trame adapts the verified file for ordinary restart.
Launching an adapted staged file would invalidate the signed-byte checks of live handoff.

The Restart action on a staged update takes a bounded snapshot and launches the
candidate with a private rendezvous ID. The old process continues to draw and handle input
while the candidate restores without input. The interface handles actions in the old windows
and invalidates the snapshot in the same frame. Escape only cancels. Passive
pointer movement and system focus changes do not invalidate the snapshot.

The candidate reads its user preferences from the profile. Before checking readiness, commit pending
Settings fields, including the focused field. Keep the view and its file choices open.
The readiness check includes work that the preference change starts. Capture the layout only after
the writer accepts that user layer. Before launch, verify the saved layer on the transfer worker.
Before cession, commit any new field edit and check the version again. If the file differs or an
edit changed the version, refuse cession. The old owner keeps the edits and saves them normally.
The candidate does not write the profile, start its updater or open its DevTools listener before commit.

The interface decides whether to cede at the end of a frame, after reading the detached
windows too. If an action cancelled the snapshot, the worker cannot get permission to cede.
Once the interface gives permission, the old process blocks input and service mutations.
Only then does its worker suspend store writes and release the instance name. A claim lock
keeps ordinary starts from taking the instance name during the exchange. A failed transfer
restores authority to the old process. A brief disconnect during the final grant keeps
verification pending within the worker's three-second bound. A late frame cannot approve a
verification that the worker timed out.

Reserve Trame's shutdown worker and watchdog before closing any admissions. Refusal leaves the windows,
workers and profile available for retry. The single 40-second deadline covers native withdrawal,
worker joins, window destruction, storage, profile release, restart and the startup-check report.
Withdraw all windows together, including detached views. Keep their states alive until their last
direct publisher stops. A publisher that cannot stop keeps the state and the profile claim.

Closing a receiving window stops new work, then joins the transfer worker through the shutdown pump.
Approval to continue verification does not grant writes. After the join, the durable commit and the
candidate's profile claim decide which shutdown path runs. A committed candidate adopts its confirmed
services for cleanup and resumes store writes without opening another frame. A refused candidate leaves
the profile files alone. The outgoing process never regains writes after commit.

Snapshot version 8 associates command output with the main window or a detached session ID.
Only one external session view and one detached pane can identify that owner. Refuse an
ambiguous or missing owner. A pane slot or window pointer cannot survive replacement.
Wait for the new window before opening its output. Restore placement and keyboard focus
there before takeover. Resume a running shell by ID and cursor without sending its command.

Swarm embeds the grid for a selected shell. Keep its serial and history without creating
a separate view. Keep unselected grids available by shell ID. Only a unique visible
selection can restore keyboard focus to an embedded grid.

Copy exposes the last 8 MiB. Keep up to 16 MiB of original bytes for VT replay, including
the prefix that Copy hides. Keep each resize in order, even at the same byte offset.
An intermediate width can change wrapping or evict scrollback. A final size alone loses that history.
Use 12 bytes per resize and at most 64 KiB per grid. Bound total replay work separately:
charge the larger dimensions and an allowance for scrollback at each step. Charge at least
32,768 cells per resize to limit small grids to 16,384 calls across the snapshot.
The 536,870,912-cell budget estimates work, not time. Reject missing bytes, invalid sizes and excess work before replay.
Rebuild command grids on a worker. Publish them together before opening views or resuming reads.

Snapshot version 9 uses the same replay budget for interactive PTYs. Capture output and grid changes
from the first attachment. Keep the viewport, selection and zoom with the grid.
The WebSocket cursor counts UTF-16 units. The journal and resize offsets count bytes.
An initial or reconnect marker that jumps over received output means the local history is incomplete.
Reject that history even if the visible grid still looks correct.

Rebuild the local prefix before opening the replacement socket. Ask for the tail at the cursor
the old grid applied. Keep the new grid private until the binary marker confirms the joined stream.
Suppress PTY input, terminal replies and server resize requests until takeover.

Keep preview tabs and Swarm selections for each owner.
A candidate with an earlier layout must refuse before it changes the session.
Restore a hidden selection without opening the graph or moving keyboard focus.
The WebView2 child owns input inside the page. Cancel on the key notifications it exposes.
Keep the child visible and leave its input delivery to WebView2.
