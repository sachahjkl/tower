# Pure-Formula Tower Port

Tower now ships a parallel pure-Formula implementation (`src_fm/`, `build.fm`, `tests_fm/`) built on `gui_toolkit/src_fm` and Formula's standard library. It compiles directly to a static ELF64 binary on Linux and a native PE32+ executable on Windows with zero Odin, C, Rust, or Zig dependencies.

## Purpose

The Odin Tower binary links `wgpu-native`, `libcurl`, `fontconfig`, and a Rust crate (`tower_native`). The pure-Formula port tests whether a full OpenCode desktop client can run on a single zero-dependency compiler and toolkit stack while keeping strict UI-thread non-blocking guarantees and sub-millisecond headless frame times.

## Design Decisions

- **Strict separation of transport/model (`src_fm/client.fm`), workspace UI (`src_fm/app.fm`), and entry point (`src_fm/main.fm`)**: All OpenCode protocol types, JSON tape decoding, incremental SSE parsing, and HTTP/1.1 socket I/O live in `client.fm` with zero UI imports. Tests exercise the client against a loopback mock server directly.
- **Flat arena-backed storage for 2,000+ messages**: `Workspace_Store` keeps sessions, messages, parts, and diff files in bounded flat arrays backed by an arena-owned string pool. Rebuilding derived UI slices (`session_tree`, `timeline_items`, `subagent_tree`, `palette_items`, cached Myers diff hunks, and parsed Markdown documents) happens only when data mutates, never per frame.
- **Zero blocking on the UI thread**: One-shot OpenCode HTTP requests (`GET /api/session`, `GET /api/session/:id/message`, `POST /api/session`, `POST /api/session/:id/prompt`, `POST /api/session/:id/abort`, `GET /api/session/:id/diff`), file browsing (`gt:ui.file_browser`), and config saves (`gt:config.save_async`) run on `gt:tasks.Task_Pool` with per-channel atomic serial cancellation. The long-lived SSE stream (`GET /api/event`) runs on its own worker thread with an atomic stop flag and posts parsed events through a bounded spin-locked ring buffer so it never starves request workers.
- **O(visible) virtualized timeline**: The conversation timeline uses `gt:ui.virtual_list` over the active session's pre-built item list. Visible rows render inline `gt:markdown` spans and `gt:syntax` token colors directly, while expanding a card opens full `gt:markdown.render_view` prose or syntax-highlighted tool input/output. Frame cost stays constant regardless of total message count.
- **Strictly headless test and benchmark mode**: `--frames=N`, `--seed=N`, and `--bench` open `gt:host` with `headless = true`. No X11 or Win32 window opens during automated tests or benchmarks.

## Refused Alternatives

- **One worker per SSE event on `gt:tasks`**: A persistent SSE socket blocks waiting for server frames and holds a `gt:tasks` worker slot indefinitely. Using a dedicated SSE thread with `socket.poll_readable` timeouts keeps request workers responsive and allows prompt shutdown.
- **Parsing Markdown or Myers diffs during `app_build`**: Running `gt:markdown.parse` or `gt:diff.diff_lines` inside the frame callback scales with document length and wastes CPU on unchanged frames. Parsing once on selection or data arrival keeps frame rendering pure and fast.
- **Stack-allocating `Tower_App` in `main`**: The workspace store, message arrays, and string arenas occupy several megabytes. Allocating `Tower_App` from `os.memory_allocate` (or a caller arena in tests) avoids stack overflow on worker and main threads.

## Subtle Points

- **Loopback hostname mapping**: Formula's `formula:net.parse_ip4` handles IPv4/IPv6 literals without libc `getaddrinfo`. `client.fm` maps `localhost` directly to `127.0.0.1` and supports explicit IPv4/IPv6 URLs; full DNS A-record resolution via `formula:net.dns_encode_query` remains optional future work.
- **Chunked SSE and partial TCP reads**: `Sse_Parser` maintains an internal line buffer and multi-line `data:` accumulator across arbitrary byte boundaries (`1`-byte chunks, `\r\n`, `\n`, and `:` heartbeat comments).
- **Dark machined palette**: Tower overrides `gt:ui`'s default `Dark` theme accent with OpenCode's warm peach (`#FAB283`) and draws semantic status lamps (Idle slate, Busy amber, Ready emerald, Error crimson) only on active or error states.
