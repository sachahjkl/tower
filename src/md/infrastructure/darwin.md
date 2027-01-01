# Darwin startup and consultation

Tower opens a Trame AppKit window and draws with Metal on Apple Silicon. Keep the normal server and transcript paths.
Do not treat the absence of a local integration as the absence of a remote OpenCode connection.
Build and verification commands are in [Darwin development](../../../docs/darwin-development.md).

Use one title bar for navigation and window controls. Apply the saved preference and command-line overrides before creating the window.
Switching styles after creation changes the first content rectangle. Leave window controls and their placement to Trame.
For detached conversations, Trame reserves the native buttons' width before the grip, title and session tools.
Tower draws these tools once. Check their position before and after a native resize in the input replay.

The release branch supplies the exact disk image for the stable tag. Pages always builds from master.
If the tag arrives first, the push to master publishes the new site.
If master arrives first, completion of the matching release triggers the download checks again.

The installed application must open without a profile or server, show its own window and exit on a normal quit request.
The disk image can travel without the download page. Let Trame copy `LICENSE` and `THIRD-PARTY-NOTICES`
into the application resources before signing. Installation must verify both files against the project.
Run Tower's version, frame, ACP and connected-window checks through Trame's `installed-document` hook.
The hook receives the private copy after Trame verifies the disk image, the app signature and the copied resources.
Check the installed bundle identifier and both version fields against the release source.
This keeps the check tied to the image that the workflow uploads. The staged application cannot qualify the image.
Record only that window, including the frame, on the isolated Mac runner.
Use the Metal device for offscreen checks too. Metal has no software adapter.

`--frames` uses an offscreen Metal texture. A hidden AppKit window cannot acquire a drawable.
Run the check on its own event queue, without creating an AppKit window.

Measure the AppKit presentation path separately on an isolated Mac runner. Keep its screen scale and native menu.
Drive Tower's own window queue so no input reaches another application. Alternate Back and Forward in the title bar:
both keep a hit target even with empty history. Check the visible transcript, each hover and each draft edit.
Run the window before the offscreen cases in a separate process and profile. Compare upload counts on the same basis:
first interaction, entire series, then the series without its first interaction. Rank interactions by elapsed time to submission.
Inject each action once. The host can process it before the drawable arrives. Follow the normal event loop until
one submission, including for setup, so a late setup frame cannot count as the next interaction. Cap each wait
at the earlier of the host wake and the remaining submission budget. A wake never starts a new budget.
Measure `first_return_ms` from injection to the first UI return. End `total_ms` when the submitting frame returns.
Count `turns` and report the sum and maximum of the frame calls as `work_ms` and `longest_turn_ms`.
These two durations exclude event waits. Accumulate build time across turns. Read draw and present times on submission.
The worker's `nextDrawable` call (`drawable_ms`) can overlap UI work. `request_to_render_ms` also includes scheduling
and delivery of the wake. Do not add these intervals to the elapsed time.
Keep each frame's upload allocation and Metal submission phases together so a spike can be traced to the same interaction.
Read Tower's saved frame times. Its post-frame callback clears the host times before the replay can sample them.
Print the samples in input order after both series. Logging between frames can change drawable availability.
Check the presentation handler before and after the replay. Distinguish callbacks without timestamps from missing callbacks.
Count drawable submissions and timestamped displays independently. Display callbacks can arrive after the sample.
Do not wait for callbacks. The wait changes the pacing under test.
Test the pinned renderer's feedback and timing counters in separate processes after the replay.
The benchmark needs working counters even when the runner cannot report a physical presentation time.
Run Trame's AppKit tests on the same runner after the replay. The two surfaces, resize and close checks
exercise acquisition while another window needs input. Running them first can hide a cold start in Tower.

The short input replay uses the same synthetic Tower conversation on Metal and Vulkan. It needs no server or native
input. Inject one pointer move or edit per measured frame. Check the hover target or the focused draft after each frame
so a missed event cannot look fast. Use the offscreen application menu and exclude opening and closing it from the sample.
Keep the logical viewport fixed when changing scale. A build-only run keeps the graphics device but skips drawing and submission.
Run the menu-first order in a separate process to see if slow frames follow the first case or the pointer.
Repeat the pointer case after typing with the same targets, an empty draft, and the menu closed.
Restore the keyboard focus from before typing so the caret does not add work to the pointer case.
Keep the renderer warm within each process. If typing ends on an insertion, remove that character outside the samples.
Measure cold setup once per run: renderer initialization including pipelines, all of `bench_app` through the last message,
and scale plus `wait_idle`. Keep every setup frame out of the replay cases.
Report the three slowest frames with their original positions and phase times to show where each spike occurred.
In drawn cases, copy the frame statistics after the timer stops. Match the slow frame indices to draw calls, uploads,
and CPU time spent recording Metal commands. Report whether the previous command was pending and how often recording used the CPU rasterizer.
Find the longest recording even when its frame is outside the three slowest. Require a recording sample for every drawn Metal frame.
Report Metal upload allocation, copy, and heap times and buffer counts on the same three frames.
After each case, sum the counts and take the peak retained capacity and the maximum of each upload time.
Report these values for all frames and for the frames after the first measured input. Also report the first sample by itself.
The first input can expose a pause even after setup has warmed the renderer. The later samples show whether the cost recurs.
Count temporary buffers separately as a subset of allocations. Take the peak capacity across frames because each sample already covers all three slots.
Keep the upload times inside the existing buffer time and omit Metal diagnostics from build-only cases.
Use Trame's opt-in diagnostic for these samples so the replay does not add GPU synchronization or read back pixels.
Metal must draw the conversation's shapes and text. A screenshot alone can pass when the CPU redraws the entire
surface and Metal only copies it. Read back the first frame before the glyph atlas warms up. The first frame
can use the Slug shader even when all later text uses the atlas. Record both counts and reject a uniform image.
Check Trame's draw calls again on the loaded transcript. During an opt-in replay,
check each drawn frame and report the minimum and maximum after the timer stops. Keep timing out of the pass criteria.
The connected-view check runs offscreen on Darwin and Linux. It gives Tower a temporary profile and a password-free
IPv4 loopback server on an ephemeral port. The worker serves the existing synthetic session fixtures over HTTP and
holds the event stream open through the menu check. This exercises the real transport without starting OpenCode.
The installed-window check copies the verified installation into its own temporary Applications directory.
Launch Services opens the copy with the usual server and session options. The same loopback worker serves
a short transcript. It holds the event stream open through capture and normal quit.
A ready-window launch uses the capture's temporary directory for its profile before any store opens.
Only a current main frame with the selected session title and both message texts in the clip can report readiness.
An offline frame or a loading frame cannot supply the capture. The runner owns the profile, application and worker lifetimes.
The composer attaches dropped files. It accepts a copy and never asks Finder to remove the originals.

The application menu and the command palette use the same commands. Keep AppKit's standard window and editing items.
Give Trame the window's keymap outside the build. It omits AppKit shortcuts and keeps two-chord bindings as sequences.
Hide the menu button only after the window accepts the native menu. Offscreen sessions keep the button.
The main Host delivers each choice between complete builds. Apply queued navigation and commands from the input prefix
before checking the choice. Apply the accepted action before the input suffix. A change of session can invalidate an open menu.
An accepted quit retires the remaining choices. The main loop shuts down the Host after delivery returns.
Detached views keep their own input and AppKit's standard menu. They do not inherit commands that target the main session.
Drain second launches after the platform poll. A wake consumed by the poll must deliver its work in that frame.

Tower's profile lives in Trame's Application Support layout. OpenCode uses XDG paths for its own service files.
Hex uses the platform's application data layout. These paths belong to different programs.

The profile needs one writer until its stores close. Name Trame's native instance from the canonical profile path.
Start the listener before opening a window. Decode and validate launches on its worker. Post owned requests to the window
and apply them at a bounded rate. Bring the window forward even when a launch has no options.
When the main loop ends, stop accepting new launches before closing the display queue.
Keep the profile lock while the stores finish writing. The launch queue wakes the application, which outlives its windows.
The shutdown worker waits for the final handler within the process deadline. It then discards queued
launches and any unfinished attachment request.
Release the profile after the stores and log close. If a publisher can still reach the old host, keep ownership until exit.
Trame acknowledges receipt. A full queue or a launch already in progress when the window closes can prevent display.
Keep connection overrides and test launches private. They take the same profile name without publishing a listener.
Keep the saved server selection when Finder opens Tower without arguments. Explain how to start OpenCode when its local
service does not answer, and leave the other server tabs available.

Resolve local attachment paths and inspect the descriptor actually opened. If either check fails, refuse the read.
Keep document reads on existing workers. Let Trame own the pasteboard and Finder.
Encode copied images and diagrams on their workers. Trame's Darwin window pump receives the encoded PNG.
Trame still copies native pasteboard data and converts TIFF there. Moving that work requires a toolkit API that queues
owned clipboard buffers and decodes pasted image data off the window pump.

Keep the HTTP and event streams available even when a server cannot carry a WebSocket.
VT and client MCP need a WebSocket. Trame accepts secure connections and plain connections to the literal `127.0.0.1`.
Keep both capabilities for SSH addresses. The connection worker opens a tunnel and uses its local endpoint for each transport.
Do not create a remote PTY when the WebSocket client cannot attach to it.
Replace the origin check with a toolkit capability query when one exists.

Use the [WebKit adapter](webview-darwin.md) for Preview and the [terminal opener](../features/terminal-opener.md)
for an explicit request to open a local folder. A session on a server can name a directory that also exists on this Mac.
Only the user can request that local action.

Local ACP agents use the private authenticated IPv4 loopback bridge and the profile's cross-process leases.
The bridge starts the current signed executable directly. The child enters the service before AppKit startup.
See [local ACP ownership](../features/local-agents.md).
The local bridge does not add support for `--status` or `--quit`.
The app must not replace its executable, adopt an older install, or present the classic installer on Darwin.
