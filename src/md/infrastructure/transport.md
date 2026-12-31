# The server's transport

Every call to the server goes through the toolkit's `trame:http` (`src/http.fm`): the requests, the event stream
(`/api/event`) and the two WebSockets (a shell's `/api/pty/.../connect`, the browser tools' `client-mcp`).
Trame uses WinHTTP on Windows and Formula's HTTP and TLS libraries on Linux. On macOS, Trame uses system libcurl for
HTTP and SSE and Network.framework for WSS. The toolkit's design is in its `src/md/features/streams.md`.

## Decisions

- **SSH identifies a remote server.** Keep the address the user entered as its identity across reconnects and restarts.
  A temporary loopback port must never give the remote machine access to local file actions.
  Accept an SSH URL or an OpenSSH command with connection options. Parse arguments without a local shell.
  The system client owns keys, the agent, host verification and SSH configuration. Tower never prompts for an SSH password.
- **Reuse the remote service.** Follow OpenCode Desktop's discovery and forwarding model.
  A worker contacts the remote user's OpenCode service over SSH. Keep its registered port, including nonstandard ports.
  OpenCode can report `0.0.0.0` when it listens on every IPv4 interface. This includes the remote loopback interface.
  Accept that bind address, `127.0.0.1` and `localhost`. Always forward between `127.0.0.1` on each machine.
  The registration cannot change the forward's destination host or expose a local listener to the network.
  Keep service authentication in memory. Never include the registration in logs, server settings or process arguments.
  Exercise both address forms through the server dialog. Reopen the saved list and check the selected server.
  A stopped SSH connection must refuse requests, events and WebSockets before any direct connection attempt.
  The connection owns the tunnel. All its HTTP, event and socket traffic uses the same forward.
  A parked tab keeps its connection. Closing the connection stops only its own SSH client.
  Never replace a failed SSH route with a direct connection.

- **This computer's server is found where opencode writes it, on every system.** opencode (2.3.0,
  `@opencode/util` `global-roots.ts`) keeps the XDG layout on Windows too: `$XDG_STATE_HOME`, else
  `%USERPROFILE%\.local\state`, then `opencode\service.json`; the same for the configuration. `opencode_dir` follows that
  rule. The toolkit's standard folders (`%APPDATA%`, `%LOCALAPPDATA%`) are not the server's: a service started with
  `XDG_STATE_HOME` set was not found.
- **Lifecycle commands follow the selected connection.** Reload rebuilds all locations on that server through
  `POST /api/location/reload`, without following redirects. Restart uses the OpenCode CLI for the discovered local
  service only. The worker first checks that the CLI reports the same address. It uses no default-port fallback.
- **No HTTP of its own.** Tower had a Rust copy (ureq, tungstenite, rustls). It was removed: the native library keeps only
  what the toolkit has no Formula equivalent for (the toolkit's Rust crates, the WebView2 on Windows).
- **The credentials are computed once.** `Http` holds the base address and the `Authorization` header (Basic, user
  `opencode`), built when a server is chosen. Threads read it and never change it.
- **Select socket features from the configured address.** On macOS, offer remote shells and client MCP over WSS for
  HTTPS addresses. For plain HTTP, offer those features only at `127.0.0.1`, the plain socket address Trame accepts.
  Leave HTTP and SSE available when the address has no socket transport. Restore client MCP links only for connections
  with a socket transport. Do not probe a socket on the interface thread.
- **Use the configured origin for the WebSocket handshake.** Build the handshake URL from the server address and an
  absolute path. Use WSS for HTTPS even when TLS or the upgrade fails. Let Trame verify the peer and refuse redirects
  on Darwin. The HTTP proxy and any redirects remain the HTTP client's responsibility.
- **A request is bounded as a whole: `REQUEST_TIMEOUT`, 3 minutes.** The old client bounded the wait for the answer
  (60 s) and the body (120 s) apart; 3 minutes covers the sum. A body is bounded by `REQUEST_MAX_BYTES` (256 MiB: a
  long session's export).
- **The connection is bounded apart: `CONNECT_TIMEOUT`, 5 s**, for a request, the event stream and a socket, as the old
  client did. A server that does not answer is said down after it, not after the whole limit (3 minutes for a request,
  the 95 s silence for the stream).
- **The answers come compressed** (`Request.compressed`: gzip or deflate, decoded by `trame:http`). A session's messages
  are JSON, several times smaller packed: a remote server over a slow link costs that much less. The event stream is
  not compressed: a server's compressor can hold a small event until its buffer fills, and an event must come when it
  happens. A socket's handshake has no body.
- **The event stream is bounded by its silence: `STREAM_SILENCE`, 95 s.** A machine that slept leaves the socket open.
  The server's heartbeats restart the clock; several can be missed.
- **The stream is up at its first event.** The server opens every stream with `server.connected`. `stream_run` posts
  `stream_up` before it posts that event. A stream that answers 200 and ends before any event is down. `trame:http`'s
  `events` gives no "opened" signal; the protocol's first event is that signal.
- **A stop ends the stream within a second.** `Conn.stop` is the stream's `tk_http.Stop`. Before, a stop was seen only
  at the next event.
- **A socket's thread reads with short waits and sends between them (`ws_pump`).** `ws_recv` waits `TERM_READ_MS` or
  `BROWSER_READ_MS`; what the interface queued goes out after each wait. `trame:http` allows a send from any thread, but
  the interface's thread never touches a socket: a send can block.

## Refused

- **A send from the interface's thread.** A send blocks on a full or dead connection.
