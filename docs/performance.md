# Performance

What the program costs on its heavy cases, what changed, and what was measured and left.

## How it is measured

`src/bench_test.fm` makes the App as `main` does, on an offscreen window driven by the toolkit's `testkit/session` (its
input, its clock), with no server: 400 sessions in 12 project folders (a fifth of them sub-agents) and a conversation of 150
turns (a prompt; an answer with its reasoning, four tool calls and Markdown: headings, lists, code, a table, a quote). As a
test it checks what each case must do (the view at the bottom builds the last answer and not the first, the sidebar builds
the sessions it shows and the last one once scrolled to it, typing and streaming land, find reads every message and then builds what is near). With
`--define TOWER_BENCH=true` it runs 300 frames of each case on the GPU and prints the medians of the frame's steps
(`App.times`: the builds, the drawing into the draw lists, the submission).

On Windows, compile the benchmark object with the Formula revision in `flake.lock`:

    formula build --emit obj --target windows --test --release --collection trame=ext/trame/src --collection vendor=ext/trame/vendor --define TOWER_BENCH=true src -o build/bench.obj

Use the linker command from `towertool test --build-only`. Replace `test_src.obj` and `test_src.exe` with
`bench.obj` and `bench.exe`. Run `build\bench.exe`.

| case | what each frame does |
|---|---|
| idle | nothing: the conversation at its bottom |
| stream | the last answer grows by a delta (a new paragraph every 8) |
| type | a character typed in the composer |
| scroll | three notches of the wheel up the conversation |
| palette | the palette open, a character typed |
| pal_slips | the palette at rest on words typed with slips that find few (`frmae pacnig`), 300 models: the pointer moves a pixel |
| pal_all | the palette at rest on `@`: every session found |
| term_out | a command's output open in its grid, a line in colour coming at each frame |
| term_rest | the same grid at rest (a frame the program draws only when something moves) |
| find | the find bar open, its needle typed |
| search | the sidebar's search typed |

1600 x 1000, Windows 11, 16 logical cores, a machine busy with other work. A base and a new build are run alternately, 5
times each; the numbers are the median of the runs' medians, the range in brackets, milliseconds per frame. Samples come
from a sampler of the test's thread written for the occasion (1 ms, the stack walked with `RtlVirtualUnwind`, named with
DbgHelp afterwards), not kept.

Startup: `tower --frames=1` measures from startup in `main` to the return of the first frame that submits a GPU picture.
It counts submissions of the main view and exits with an error if it cannot produce the requested count.
The check does not wait for GPU completion or a physical display. On macOS, Metal draws to an offscreen texture.
Use `--frames=0` to run startup and shutdown without drawing. If no frame is submitted, the report omits the first frame time.
Invalid counts are usage errors before a window opens. For the startup comparison, use
`--url=http://127.0.0.1:1` and alternate 15 runs of each build.

With `--define TOWER_PROFILE=true` the bench also samples its own thread at 1 kHz (`src/profile_test.fm`): for each
case the functions samples fell in, those on the stack, and the five last frames of the commonest stacks. The GPU's time of
each step comes from `render.set_gpu_profile`.

    formula build --emit obj --target windows --test --release --collection trame=ext/trame/src --collection vendor=ext/trame/vendor --define TOWER_BENCH=true --define TOWER_PROFILE=true src -o build/bench.obj

Its movements go by the session's clock (16.7 ms a frame, the host's dt), not by the time a frame takes: a scroll travels as
far in 300 frames on a fast machine as on a slow one. With 300 frames a case, the wheel's case leaves the view near the middle
of the conversation, and the find's case starts from there. On Linux the sampler below is not built (it is Windows' API).

An offscreen window has no frame slots: the bench's frames go back to back. Slept through 16 ms between frames, the same work measures
about twice as long, its caches cold and the clock down: that is the machine, not the frame. On a real screen expect the higher number.

The sampler is not free: under it `find` read 91 ms and `search` 7 ms where they take 41 and 2.6. Read its shares, not its times, and
take times with it off.

## Short input replay at 1× and 2×

`retina_input_replay_bench` runs one offscreen Tower window with the synthetic conversation and session list.
It needs no server, agent, or personal profile. It measures each case separately:

| Case | Input in each measured frame | Check after the frame |
|---|---|---|
| `pointer` | Move between the menu button and the Tower home link | The expected control takes hover |
| `menu_hover` | Move between Home, Refresh, and Settings in the open Tower menu | The expected menu row takes hover |
| `type_empty` | Insert `x` or press Backspace | The composer keeps focus and has the expected text and caret |
| `pointer_after_typing` | Repeat `pointer` after typing, with an empty composer and the menu closed | The expected control takes hover |

The default order is `pointer`, `menu_hover`, `type_empty`.
Set `TOWER_BENCH_MENU_FIRST=true` in a separate process to run `menu_hover`, `pointer`, `type_empty`, `pointer_after_typing`.
Compare the two orders to see whether slow frames follow the first case or the pointer.
The last pass measures the same pointer moves after the other cases have used the renderer. It restores the focus from before typing.

In the Apple Silicon workflow, select `input_replay` for a manual run.
It measures a [visible window](#visible-metal-window-on-the-mac-runner) first.
It then runs both offscreen orders at both scales, with and without drawing.
After the measurements, it runs Trame's AppKit tests on the same Mac.
For a local run, build the optimized replay with `./build/towertool test --build-input-replay`.
Use the development shell on Linux. On Apple Silicon, follow [Darwin development](darwin-development.md).

Set `VK_DRIVER_FILES` to the lavapipe ICD on Linux for a software-rendered run.
Use a new private profile for each run. Run this block from the repository root.
Repeat with `TOWER_BENCH_MENU_FIRST=true` in place of `false`:

```sh
(
  set -eu
  umask 077
  profile=$(mktemp -d "$PWD/build/replay-profile.XXXXXX")
  unset DISPLAY WAYLAND_SOCKET WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS FORMULA_TEST_TRAP SSH_AUTH_SOCK
  export HOME="$profile/home" TMPDIR="$profile/tmp" XDG_RUNTIME_DIR="$profile/run"
  export CFFIXED_USER_HOME="$HOME"
  export XDG_CONFIG_HOME="$profile/config" XDG_DATA_HOME="$profile/data"
  export XDG_CACHE_HOME="$profile/cache" XDG_STATE_HOME="$profile/state"
  mkdir -p "$HOME" "$TMPDIR" "$XDG_RUNTIME_DIR" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" \
    "$XDG_CACHE_HOME" "$XDG_STATE_HOME"
  export FORMULA_TEST_FILTER=retina_input_replay_bench
  export TOWER_BENCH_REPLAY_SCALE=2 TOWER_BENCH_DRAFT_DRAW=true
  export TOWER_BENCH_MENU_FIRST=false
  export TOWER_BENCH_DRAFT_FRAMES=40 TOWER_BENCH_TURNS=150 TOOLKIT_CPU_SHADOW=0
  ./build/input-replay > "$profile/replay.log" 2>&1 || { cat "$profile/replay.log"; exit 1; }
  cat "$profile/replay.log"
  grep -Fx 'PASS 1 FAIL 0 TOTAL 1' "$profile/replay.log"
)
```

| Variable | Default | What it changes |
|---|---:|---|
| `TOWER_BENCH_REPLAY_SCALE` | 1 | `1` for 1600 × 1000 pixels or `2` for 3200 × 2000 pixels. Both use a 1600 × 1000 logical viewport. |
| `TOWER_BENCH_DRAFT_DRAW` | true | Set to `false` to skip drawing and submission. A graphics device is still required. |
| `TOWER_BENCH_MENU_FIRST` | false | Set to `true` to run menu hover first and repeat the pointer case after typing. |
| `TOWER_BENCH_DRAFT_FRAMES` | 60 effective | Clamp the request to 40–60 input frames per case. |
| `TOWER_BENCH_TURNS` | 150 | Synthetic transcript length. |
| `TOOLKIT_CPU_SHADOW` | 0 | On Linux, set this to `1` to request a second drawing pass on the CPU. Check the header for its actual state. |

The header reports the adapter, physical size, scale, draw mode, and order option.
The `cold setup` line reports elapsed CPU time for renderer initialization (including pipelines), `bench_app`, and scale plus `wait_idle`.
The `bench_app` time includes renderer initialization and the wait for the last message to appear.
Setup frames are outside each case's samples.

Each case reports p50 and p95 in milliseconds.
Frame time covers `session.frame`, including `host.host_frame`. The other columns show build, draw, and submission.
Each case also reports the three slowest frames by total time. The frame number starts at 1 within each case.
The total, build, draw, and submission times on each of those lines come from the same frame.
For a drawn case, the same frame numbers identify the draw calls and `upload_bytes`.
On Metal, the upload count includes the bytes copied to new or modified sample textures.

On macOS, the replay build enables `TRAME_FRAME_TIMINGS`. Each slow frame also shows the CPU time spent recording Metal commands,
including any CPU rasterization, and the sampled times for command buffer creation, target allocation, buffer uploads, and texture resolution.
The phase times cover only parts of `record_ms`. They do not add up to the total and are already included in it.
The output includes target and texture counts and the number of CPU rasterizer runs.
`previous_pending` means the previous offscreen command had not completed when recording started.
The case summary counts frames with `previous_pending`, sums `cpu_runs`, and identifies the frame with the highest `record_ms`.
The existing lines use the same fields as [CI run 52836567437](https://github.com/sachahjkl/tower/actions/runs/52836567437).

The `Metal uploads` lines show `allocation_ms`, `copy_ms`, and `heap_ms` for the first measured frame and the three slowest frames.
These CPU times are parts of `buffer_ms`. Do not add them to it.
The lines also show `buffer_allocations`, `buffer_reuses`, `temporary_buffers`, and `retained_bytes` for each of those frames.
`buffer_allocations` includes `temporary_buffers`. `retained_bytes` is the total capacity of the three retained slots.
Each case reports totals for the three counts, peak retained bytes, and the maximum of each upload time.
The summary covers all 40 CI samples and, separately, samples 2–40. With another frame count, the same split applies.
The first sample follows the existing setup and input priming. Compare it with the later samples to see if upload costs recur.
Build-only cases omit the renderer diagnostics.

Linux reports draw calls and uploaded bytes without Metal phases.
These are elapsed CPU timings. They do not measure GPU execution or display time. The diagnostic adds no GPU synchronization or pixel readback.
The `gpu` column comes from the shared report. This replay does not enable GPU timing.
The draw call range counts GPU draws per frame. On Metal, every drawn frame must issue at least one draw call.
Builds per frame counts repeat builds inside the same call.
Setup, menu opening and dismissal, draft cleanup after an odd frame count, and checks stay outside the samples.
There are no timing thresholds. The run does not measure native input delivery, system menus, the compositor, or display scanout.
To distinguish build cost from drawing cost, compare draw on and off at the same scale on the same adapter.
Metal and lavapipe numbers do not isolate an operating system effect.

### Stationary sidebar

The sidebar builds up to three extra fixed-height rows on each side for keyboard navigation.
While scrolling, it keeps Trame's full margins around both the current position and the target.
Selected sessions, detached sessions and expanded parents keep their separate layout.

The table compares `bb8b83e` with this change on Linux with lavapipe and four renderer threads.
Each value is the median of three run medians in milliseconds. The run order was A/B, B/A, A/B.
Each run used 150 turns, 400 sessions, 60 frames per case, drawing enabled and scale 1.

| Case | Boxes before → after | Build before → after | Frame before → after |
|---|---:|---:|---:|
| `pointer` | 1319 → 1094 | 1.51 → 1.33 | 2.88 → 2.53 |
| `menu_hover` | 1413 → 1188 | 1.77 → 1.52 | 3.30 → 2.80 |
| `type_empty` | 1306 → 1081 | 1.55 → 1.32 | 4.08 → 4.02 |

Typing frame times overlapped across runs. The replay shows a reduction in build work, with no clear change in total typing time.

## Visible Metal window on the Mac runner

Use the optimized `--build-input-replay` executable with `FORMULA_TEST_FILTER=metal_window_input_replay_bench`.
The test requires `GITHUB_ACTIONS=true`, `RUNNER_OS=macOS` and `TOWER_BENCH_WINDOW=1`. Use a temporary profile.
Tower opens an AppKit window at the screen's scale with its native menu and the same 150 synthetic turns.
It checks that the last answer intersects the transcript viewport. It sends events only to this window's Trame queue.
Each of 40 moves must change the active button between Back and Forward. Another 40 frames alternate typing `x`
and pressing Backspace in the focused composer. Tower checks each draft and sends no prompt.

The first window frame excludes initialization and activation. Each series excludes setup and reports its first interaction,
the interactions at p50 and p95, and the three slowest. Tower sorts them by `total_ms`.
After both series finish, `window_hover sample` and `window_typing sample` list every interaction in input order.

Tower sends each input once. One interaction can take several turns of the event loop before Metal accepts the frame.
Each interaction has a ten-second timeout. Compare the following times on the same line. Some intervals overlap.

- `total_ms`: elapsed time from input injection until the turn that submits the frame returns.
- `first_return_ms`: time from input injection until the first turn returns.
- `work_ms`, `longest_turn_ms`, `turns`: total time inside `frame(app)`, longest call and number of calls.
  The event wait between calls contributes only to `total_ms`.
- `build_ms`: time spent building the interface across all turns.
- `request_to_render_ms`: time from the drawable request to the start of rendering.
- `drawable_ms`: time the worker spent in `nextDrawable`. The UI thread can process input during this call.
- `draw_ms`, `present_ms`: drawing and submission time on the UI thread for the committed frame.
- `record_ms`, `allocation_ms`: Metal command recording and upload buffer allocation.
- `intermediate_ms`: create the intermediate texture.
- `compose_ms`: encode the final image conversion and composition or copy.
- `commit_ms`: register the presentation callback, schedule presentation and commit the command buffer.

Tower reports upload counts with and without the first interaction. Peak retained bytes measure the upload slots.
The summary compares the window before its first frame and after the last edit. Counts include setup frames.
`handler_checked` records whether Trame tried to create the presentation handler. `handler_installed` reports whether it succeeded.
`presents` counts drawable submissions. `displayed` counts positive display timestamps received so far.
`without_time` counts callbacks without a positive timestamp. These callbacks leave display unconfirmed.
The test adds no GPU wait. Later callbacks can fall outside the summary.

## Typing into a long draft

Build the benchmark with `--define TOWER_BENCH=true`. Set `FORMULA_TEST_FILTER=composer_typing_bench` before running it.
The benchmark opens the same headless conversation as the other cases. It inserts and removes one character at the end of a draft.
Each frame starts with the same draft length, within one byte.
Set these environment variables to override the build defaults without rebuilding the benchmark.

| Variable | Default | What it changes |
|---|---:|---|
| `TOWER_BENCH_DRAFT_BYTES` | 4096 | Draft length in bytes |
| `TOWER_BENCH_DRAFT_FRAMES` | 300 | Frames to measure |
| `TOWER_BENCH_TURNS` | 150 | Turns in the transcript, with three rows per turn |
| `TOWER_BENCH_DRAFT_DRAW` | true | Set to `false` to measure the frame build without draw or submission |
| `TOWER_BENCH_DRAFT_SINGLE_PARAGRAPH` | false | Set to `true` to remove paragraph breaks at the same draft length |

On Linux with lavapipe, three rendered release runs of commit `4765333` at 1600 × 1000 gave these medians of build times.
The draft had paragraphs of about 220 bytes.

| Draft | Build (ms) | Range (ms) |
|---|---:|---:|
| 256 B | 5.68 | 3.41–5.96 |
| 4 KiB | 4.58 | 4.44–7.85 |
| 32 KiB | 19.20 | 16.00–30.45 |
| 128 KiB | 75.73 | 44.90–86.19 |

With drawing disabled, `ui.text_visual_lines` took 89% of 14,697 CPU samples from typing frames with a 32 KiB draft and 150 turns.
Sampling used gperftools at 1 kHz and counted stacks that reached `bench_frame`.
In Trame's `src/ui/text_edit.fm`, `text_edit` calculates all visual lines before reading the key.
It calculates them again after the edit, even when only the last paragraph changed.
The wrapper measures progressively wider candidate lines at successive break points.
`font.word_width`, `font.measure`, and `trame_line_breaks` account for 55%, 19%, and 7% of sampled self time.
The Windows build uses the same editor and wrapping code. The timings above are Linux measurements.

With 1,500 turns and a 256 B draft, `ui.__lazy_item_impl` took 29% of 3,025 samples from typing frames.
The conversation still visits every row to look up its height, even when it builds only the visible rows.
Trame's variable-height `vlist` already uses a height index. The conversation's lazy column also needs scroll anchors, selection and find.

For either draft size, Tower's draft tracking accounts for less than 0.5% of the samples.

### Windows: paragraph wrapping

Tower 0.110.0 ran offscreen on an RTX 4070 SUPER with Direct3D 12 and 15 conversation turns.
Each cell gives the median of three run medians and the median of their 95th percentiles, in milliseconds.
Each run alternated insertion and backspace for 300 frames. The test excludes desktop presentation and keyboard delivery.

| Draft | Trame 0.425.0 frame (median / p95) | Wrapping candidate on d5d754a0 (median / p95) |
|---|---:|---:|
| 256 bytes | 2.64 / 3.25 | 2.73 / 3.04 |
| 32 KiB in short paragraphs | 2.73 / 2.92 | 2.76 / 3.04 |
| 32 KiB in one paragraph | 44.92 / 46.33 | 8.61 / 9.15 |

With drawing disabled, the single paragraph took 43.79 ms to build before the change and 6.97 ms after it.
The old wrapper measured the remaining paragraph for every visual line. The candidate stops at the first break that exceeds the line width.

### Windows: waiting for a frame after text input

Tower 0.110.0 ran on an isolated Windows VM with WARP 1.0.22 and a 64 Hz display.
The benchmark posted key messages during idle periods and after window resizes.
Each run inserted 72 characters, growing the draft from 264 to 336 bytes.
An insertion and a deletion in one frame can leave the pixels unchanged, so this test used only insertions.

The table gives milliseconds from the Windows text event timestamp to the DXGI `Present_Start` event for the changed frame.
It excludes keyboard hardware and display scanout. Each cell gives the median, 95th percentile and maximum.

| Frame rate | Trame 0.426.1 | Trame `8f8eadca` |
|---|---:|---:|
| Default | 7.62 / 43.94 / 66.98 | 3.31 / 6.21 / 11.95 |
| Default, second run | 7.52 / 51.55 / 85.54 | 3.27 / 5.21 / 6.55 |
| 30 Hz | 7.42 / 36.40 / 50.73 | 3.24 / 3.63 / 9.70 |

All 221 batches changed the draft and reached DXGI in the same loop iteration.
The external Windows trace recorded all 406 presentations that Tower counted.

## Home search: 100,000 local results

Run `nix develop -c ./build/towertool test home_search_range_100000`.
The headless test filters 100,000 matching titles. It counts the clickable rows built in an 800 × 340 pixel view.
Each row is 34 pixels high. The test places 68 pixels of content above the results.

| First visible row (zero-based) | Scroll target | Rows built |
| ---: | ---: | ---: |
| 0 | 0 | 20 |
| 50,000 | 50,000 | 30 |
| 50,000 | 50,005 | 35 |
| 99,990 | 99,990 | 20 |
| 99,990 | 0 | 40 |
| 0 | 99,990 | 40 |

Home divides the current and target pixel bounds by the row height at the current zoom.
The calculation uses constant space and needs no height index.
Each range includes one screen above and below the view. Home builds overlapping rows once.
Without a scroll box, Home builds all local results.
The test checks the first and last visible rows at both positions, including a jump across the list.
It also checks that zoom changes the total height from 3,400,000 to 4,200,000 pixels without another search.
The separate server page contains at most 50 results.

## Where a frame goes (trame 0.80.0, the same since)

CPU per frame (build, draw, submission) in milliseconds, medians of 3 runs before and 4 after, sampler off, 1600 x 1000, RTX 4070
SUPER. The budget at 180 Hz is 5.5 ms.

| case | 0.78.0 | 0.80.0 | range after |
|---|---|---|---|
| idle | 1.65 | 1.30 | 1.29-1.35 |
| stream | 2.3 | 1.9 | 1.7-2.0 |
| type | 2.5 | 2.4 | 2.3-2.6 |
| scroll | 2.2 | 2.2 | 2.1-2.3 |
| palette | 2.2 | 2.2 | 1.9-2.5 |
| tray | 2.1 | 1.7 | 1.4-1.9 |
| menu | 2.2 | 1.8 | 1.5-2.0 |
| search | 2.6 | 2.3 | 2.2-2.6 |
| find | 41 | 2.2 | 1.9-2.6 |

Runs of one program differ by as much as 0.5 ms outside `idle`: a smaller difference is not one, and only `idle`, `stream` and `find`
moved beyond that. The GPU takes 0.2 to 1 ms and is not what limits a frame, nor is the layout.

What was found and done, by what it brought:

- **The palette at rest** (2026-11, Linux, offscreen, `-o:speed`): `pal_slips` 15.9 ms a frame, `pal_all` 7.7, `palette` 4.9.
  Each frame matched and ranked every item again (the search for slips allocated for each word of each item it did not
  find) and built every row it found, two hundred at most. The list is now made when what it lists changes (`palette_stamp`,
  `ui.rank`'s version), and only the rows in view are built (`ui.vlist`): 3.1, 3.1 and 3.0 ms.

- **Find** built every message at every frame, because the search reads what is built. It reads it once now, when the needle rests
  (`ui.find_sweep`: 80 to 110 ms, once, 80 ms after the last key), and stays lazy between; the indices are those of the sweep.
- **Truncated text** was measured rune by rune at every frame, each rune through the shaper and its ink box: `font::glyph` was 27 % of
  the samples at rest. Where a text is cut is kept now. `ui.draw_box_text` went from 38 to 12 % of a frame.
- **`render.pace_frame` makes the slot's wait**, which it worked out and dropped, and the app's own wait is gone. Input is not what it
  limits: `platform.wait_slot` reads it as it comes, and a key or a button ends the wait. It is the output that is chosen
  (`advanced.frame_rate`: the screen, a most, above the screen too, or uncapped; frames are made when there is something to draw). No gain on a 60 Hz screen, where the swap chain paces. It must come after
  the swap chain's wait: before, the two add up, 40 frames a second instead of 60 under a pointer at 1 kHz.

Tried and left:

- The registry behind `preview_available` and `SystemParametersInfo` behind `animations_on`, asked at every frame, are kept now, for
  nothing measurable: four alternate runs with and without, idle 1.87 and 1.86 ms. An earlier profile read 3.9 ms: the sampler then
  allocated with the thread stopped.
- A cache of shaped runs: with truncation gone, `font::shape_run` and `font::word_match` are 5 % of a frame at rest, 0.05 ms, less than
  a run's noise, for memory and another thing to invalidate.

The profile at rest is flat now, nothing over 5 %: `draw::glyph_run`, `ui::build_box`, then the driver. Small names are not to be
trusted: the linker folds identical procedures, `marshal_struct_fields` in these profiles is not JSON being written. `_extendhfsf2` (a
software half float) has no unwind data: its caller is not known.

The start: `app_init` and connecting take 4 ms; the wait is the device (about 300 ms on its thread here), and the first run of a new
program compiles its shaders (`render` 870 ms at that first frame, 5 ms after).

## What changed

1. **The sidebar is a lazy column** (`sessions_list`, `group_header`): a group's header and each session are items of the
   toolkit's lazy column, as the conversation's messages are; only those near the view are built, the others stand as their
   height. Every session was built and drawn at every frame, and the drawing of each truncated title measured it again glyph
   by glyph (`ui.draw_box_text` -> `truncate` -> `font.glyph`, a DirectWrite ink box per character: 42 % of the samples).

   | case | before | after |
   |---|---|---|
   | idle | 8.39 (8.31-8.49) | 1.55 (1.54-1.57) |
   | stream | 10.95 (10.49-11.26) | 2.44 (2.43-2.48) |
   | type | 11.07 (10.45-12.06) | 2.54 (2.51-2.59) |
   | scroll | 10.45 (10.22-10.93) | 2.44 (2.29-2.53) |
   | search | 10.37 (10.09-11.07) | 3.16 (2.65-3.25) |
   | find | 62.3 (58.9-64.8) | 57.6 (47.7-62.9) |

   The frame's temporary memory went from 7 MB to 2 MB: under the temporary allocator's first block (4 MB), so no block is
   mapped and freed at each frame any more (`memory_block_alloc` was 20 % of the samples before).
2. **The graphics device is made while the program starts** (`render.preload_device`, trame 0.63.0), and the fonts
   load before the renderer (`fonts_init`) so that they overlap it: the driver's load is 160 ms of a 200 ms start. First frame
   199.9 (194.1-212.5) -> 183.3 (178.2-192.9) ms.

From the toolkit's versions since 0.61.0, with nothing to do here: the caret of the composer wakes the loop at its flips only
(0.62.0: a focused composer drew each picture of the caret twice); runs of glyphs looked up once (`draw.glyph_run`, 0.64.0)
and the word cache's shared lock (0.64.0) count where threads draw or shape at once, which this program does not (one thread
builds and draws): nothing to measure here; menus are denser and scroll (0.69.0).

## Measured and not kept

- **Truncation from one shaping** (`ui/draw_ui.fm` `truncate` in the toolkit: the clusters of one `font.shape` of the text
  instead of a `font.glyph` per character): idle 1.56 -> 1.07, stream 2.44 -> 1.53, type 2.49 -> 1.66, scroll 2.36 -> 1.70,
  search 2.60 -> 1.86 ms (5 runs alternated). A change of the toolkit: it comes with a release of it.
- **A command's grid kept row by row** (2026-11, Linux, offscreen, `-o:speed`, trame 0.286.1; `term/widget.fm` in the
  toolkit): each row of the grid recorded once into a `draw.Picture` and replayed while the row and its look (the face, the
  cell, the selection's colour, the grid's place within a pixel) stay. The pictures are kept by the row's cells, not by its
  place: when the program prints a line, the emulation dirties every row, and each row finds the picture the row under it had
  (298 rows recorded in 300 frames of `term_out`, not 49 a frame). The grid's draw alone, median of 300 frames, 3 runs
  alternated: `term_rest` 0.21-0.22 -> 0.009-0.019 ms, `term_out` 0.66-0.72 -> 0.47-0.52 ms (what stays is the emulation's
  rows read again, all of them at each line). The upload per frame falls from 0.9 to 0.5 MB, the same as `idle`. The whole
  frame, 5 runs alternated on a busy machine: `term_rest` 6.10 (3.51-8.90) -> 3.79 (3.47-7.34), `term_out` 6.87 (4.85-9.96) ->
  5.59 (3.96-9.00) ms. A change of the toolkit: it comes with a release of it.

  The rest of what an open command view costs is not its glyphs: the dialog's blurred backdrop (a copy of 12 MB and two blur
  passes, 1.0 to 1.2 ms of the GPU, which an offscreen frame waits for in its render step) and the dialog's build (+0.3 ms).
- **Find** built every message while its bar was open (the toolkit's find read the text the layout placed): 45 to 60 ms a
  frame on 150 turns, two thirds of it building. It counts the messages from their text now (the toolkit's find over the lazy
  column's rows, `FIND_BYTES_PER_FRAME` a frame), and builds the match's message alone (src/md/features/find.md).

## Dialog backdrop at 125%

The dialog uses a 7.5 pixel blur at this scale. The standard threshold of 8 pixels selected two full-size Gaussian passes.
Tower now defaults to 6 pixels for the switch to Dual Kawase. The blur radius stays the same.

The Nix release build of Tower `6ee2ec5` used Trame `1dbd493f` and an isolated profile for each run.
Sway ran a virtual 1920 × 1030 output at 60 Hz with 16 lavapipe workers. Tower opened Rendering settings over
a disconnected window. The table uses 40 consecutive intervals from Wayland presentation feedback after five presentations.

| Blur limit (px), in run order | Median (ms) | p95 (ms) |
| ---: | ---: | ---: |
| 8 | 128.56 | 152.76 |
| 6 | 55.94 | 80.33 |
| 6 | 51.79 | 71.77 |
| 8 | 151.33 | 219.38 |

On the exposed sidebar (230 × 790 at 20, 90), each pair differed by 0.10 channel levels on average and at most 4 of 255.
Repeated captures at each limit matched. The reduced blur still exceeded 16.67 ms on this software renderer.
These intervals include the compositor. They do not measure Radeon performance.

### Connection lamps behind a dialog

A second test kept the blur limit at 6. The disconnected server made two halos pulse behind the dialog.
Each halo changed the cache key for the whole window. The sidebar and status lamps were the only two
changing spans among 67 before the blur. With Settings alone, 19 cache requests produced 19 keys and no hits.
Keeping the lamps steady produced two keys during startup, one store and 16 consecutive hits.
The connection state still controls both colors. The test in `src/jitter_test.fm` checks the cache miss
and changed lamp pixel when the server connects.

Compare Tower `eee00d3` with the lamp change on Trame `15b79292`. Use the same virtual output and renderer as above.
Type ten repeating letters in the Rendering search field with wtype at 7 ms per character.
Measure 40 intervals after the first five presentations during input. Keep the probes out of the optimized binaries.

| Run order | Median (ms) | p95 (ms) | Over 16.67 ms |
| --- | ---: | ---: | ---: |
| Before | 35.16 | 36.11 | 40/40 |
| After | 16.01 | 16.04 | 0/40 |
| After | 16.04 | 16.05 | 0/40 |
| Before | 35.26 | 35.99 | 40/40 |

These intervals count displayed frames. During each corrected sample, Wayland discarded 17 additional submissions
before display, compared with zero before the change. The input rate exceeded the output rate.
With no input, the search caret blinked about every 530 ms. Those idle intervals are not animation frames.
The first blur and a change behind the dialog still require work. This test covers a reconnecting server, not a streaming conversation.
