# Updates

In Settings, open Updates. On Windows and Linux, select Stable or Beta. Select Check now to query the signed feed.
The command palette also has Check for updates. An installed copy can check automatically.
A copy that runs from an unpacked archive announces available versions. Nix manages copies in `/nix/store`.

## Apple Silicon

Tower follows Stable. The updater checks `update-macos-arm64-stable.json` and its `.sig`
before it downloads `tower-<version>-macos-arm64.dmg`. It verifies the disk image and
replaces the whole app. Finish local work before you restart. Restart opens the installed
app after Tower releases the profile. Tower never asks for administrator rights.
Restart keeps a saved server selection and window options. A temporary `--url` and
`--password` apply only to the original run.

## Switch versions during a conversation on Windows and Linux

When the download is ready, use the restart button in the status bar. The current window keeps the
session while the new version restores the draft, selection, layout and connections. The server keeps
generating the answer. Tower does not submit the prompt again. The new window takes over only after
it can display the session. If you disable system animations, Tower skips the reveal.

If a command awaits confirmation or a local task is running, Tower waits up to 30 seconds.
You can keep working. To cancel the switch, select Restart again. Tower keeps the task running.
If the wait expires, select Restart after the task finishes.

While the new version starts, any input in the current window or a detached window cancels
the switch. The window handles that input normally. Press Escape to cancel without sending
the key to the conversation or terminal. Moving the pointer without dragging does not cancel.

During dictation, finish or discard the recording in the current window. Tower waits for Hex
to finish and adds the transcript once to the original draft before switching versions.
If you discard the recording, Tower ignores any late transcript. Cancelling the switch or
reaching the 30-second limit leaves dictation running.
If you leave a queued message before dictation finishes, Tower recovers the transcript
in the original conversation draft. It does not change another queued message.

If you opened a draft in an external editor, save and close it. Tower processes the reply
before switching. The same 30-second limit and Restart cancellation apply.

A local ACP agent runs in a private Tower service. The new window attaches to the same
agent and restores pending permissions and forms. Tower keeps the active prompt in progress
without sending it again. If the new window cannot verify the agent or its session history,
Tower keeps the current window open. If the agent is closing, Tower waits for cleanup.

Once Tower commits the update, the new window stays open. Tower tries up to three
times to confirm control of each service. Only confirmed services accept new actions.
If a service does not confirm, Tower marks that agent unavailable. You can still use
the other sessions. The same restriction applies if the old window cannot regain
control after cancellation. Tower never starts another agent or repeats an action
to recover the connection. When you select an affected tab, Tower explains how to
continue. Wait one minute for the old service lease to expire. On the agent home
page, select **Try again** to start a new agent. If the previous service still
holds the entry lock, Tower refuses to start a second agent.

Tower restores command output in the main window or the detached session window that owned it.
If Tower cannot identify that window, it cancels the update. For a running command with a server ID,
it reads the remaining output from the saved position. If the event stream drops, Tower checks
the conversation again after reconnection. It does not send the command again.
Swarm keeps embedded output under the graph. It does not open a separate panel.

Copy uses the last 8 MiB of output. For live updates, Tower keeps up to 16 MiB per command
and 64 KiB of resize history (5,461 changes). The whole snapshot must fit in 32 MiB.
Tower rebuilds the terminal grids on a worker. Large grids or long scrollback can exhaust
the shared replay budget before the resize log fills. If output is missing or a limit is
exceeded, Tower keeps the current window open. Close the affected output before trying again.

For interactive terminals, Tower keeps up to 16 MiB of local output and 64 KiB of resize history per terminal.
Terminal and command grids share the same replay budget.
It restores the grid, scroll position, selection and zoom. The server only needs to provide output that arrived
after the saved position. Tower waits for the server to confirm that position before it switches.
It does not resend input or reply to terminal queries from the restored output.
If the local history is incomplete or the server cannot confirm the position, the current window stays open.

Tower keeps the Swarm selection, zoom and pan for each window. A hidden graph stays hidden.
In Manual mode, known nodes keep their positions. Tower places new nodes using the current layout.
If you are dragging the graph, finish the drag before restarting.

On Windows, Tower reopens the visible Preview page. It keeps the tab order, address edits and
navigation history for each session. Background tabs load and restore their scroll position when you use them.
For visible pages with script support, Tower confirms both scroll coordinates after reopening the saved address.
If Tower cannot read or confirm the position, the current window stays open.
Save edits inside web pages before updating. Reloading a page can discard unsent form data.
WebView2 handles clicks and some keyboard input inside the page without reporting them to Tower.
Use a Tower control outside the page to cancel the switch.

A local agent or an incomplete terminal or command history can prevent a live update.
If the new version cannot start or restore the session, keep using the current window.
Check for updates again to download a fresh copy.

## Channels

| Channel | Reads | Gets |
|---|---|---|
| `stable` | `releases/latest/download/` | releases `vX.Y.Z` |
| `beta` | `releases/download/channel-beta/` (a rolling pre-release) | betas `vX.Y.Z-beta.N`, and every release |

On Windows and Linux, each channel publishes `update-<platform>-<channel>.json` (`windows-x64`, `linux-x64`), its `.sig` and the program: on Linux the
program alone, `tower-<version>-linux-x64`, beside the archive. Existing Opencode Native copies can still update through the
[published bridge](../src/md/features/rename-to-tower.md). Subsequent updates come from Tower. The check (`update.check_release` with
this program's `PRODUCT`, `src/update/product.fm`) refuses, in this order: a signature that is not the built-in key's (the
product's signing context + the manifest's bytes, Ed25519; the manifest is read only once it is signed), another channel (it is in what is signed: a beta's
manifest served to stable is refused), another platform, a version that is not strictly newer, a file name that is not the
release's. After the download: the length, then the SHA-256 of the signed manifest. `update.base_url`, a folder that holds
every channel's files, moves where they are read from, not what is trusted.

Windows downloads include `LICENSE`, `THIRD-PARTY-NOTICES` and `LICENSE-Agility-SDK.txt` beside the executable.
These files accompany both Tower channels. The publisher checks the Agility SDK licence
against its pinned SHA-256 before uploading any release files.

For a live update, Tower verifies the download beside the current executable. The candidate starts from
that separate file. Tower keeps a backup until the transfer commits. If the owner stops unexpectedly,
the next launch checks the recorded decision before it opens the profile. An ambiguous decision leaves
both copies in place for recovery.

A standalone copy without an instance owner uses the regular installer. Nix packages use the Nix update path.
If a local installation needs its NixOS runtime, Tower prepares the verified executable for a normal restart.
The updater records the installed version after replacement or a confirmed live update.
If Tower cannot save your preferences or drafts at shutdown, it closes without starting a replacement.
After a committed live update, the new process owns the profile and saves its own changes.

## Check a live update under Wayland

Use two builds with different versions, `TRAME_DEVTOOLS=true` and `LIVE_UPDATE_TEST=true`.
Sign the second build for a loopback feed with a test key trusted by the first build.
Run a separate OpenCode service. Start a long answer and a terminal command in the same project.
Use the session ID, title and terminal ID from that service. The transcript argument is an exact search string.

```sh
./build/towertool live-update "$initial" "$candidate" \
  --url "$service" --service-file "$registration" --feed "$feed" \
  --session "$session" --title "$title" --transcript "$text" \
  --pty "$terminal" --pty-dir "$project" --motion full
```

The command uses a private headless Sway session. It needs `grim` for screenshots and FFmpeg for video.
It rejects the first candidate on purpose. It checks the original file and selected draft before trying again.
On success it checks the installed hash, replacement window, transcript, running agent, terminal PID and draft selection.
Repeat with `--motion off` to check that neither transfer saves an image.
The test builds log the IDs of streamed text events. Compare their union with a concurrent subscription to
`/api/event`. During reconnection both processes can receive the same event. Each must apply it only once.

## Release check

`towertool check` reruns two headless UI tests with Formula's release optimization before it builds the release.
The tests cover navigation from About to What's new and sidebar commands at wide and narrow widths.
Use `towertool test --release-regressions` to run these two tests on their own.
The signed proof totals count the update, tool and regular application suites.

`towertool ship` signs an annotated version tag with the local Git signing key. GitHub must report the tag signature as
valid. The signed test result still applies to the exact commit. A manual workflow run from a branch only packages
unsigned files. A tag push publishes the version once. An existing release or draft blocks another publication.

## The key

Ed25519, its own pair. Public half: `PRODUCT.public_key` in `src/update/product.fm`. Private half: `secrets/production.yaml` (SOPS, age: `.sops.yaml`)
and the repository's secret `UPDATE_SIGNING_KEY`, which the release workflow signs with. Changing the key orphans every copy
already out: they would refuse what the new key signs.

The commands are the toolkit's (`toolbox.update_command`), as in every program:

    towertool update keygen <file outside the repository>
    towertool update pubkey                                          (key: $UPDATE_SIGNING_KEY)
    towertool update manifest <exe> <version> <channel> <out.json>   (key: $UPDATE_SIGNING_KEY)
    towertool update verify <file.json> <channel>
