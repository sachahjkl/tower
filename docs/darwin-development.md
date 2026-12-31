# Tower on macOS

Tower uses Trame's AppKit window and Metal renderer on Apple Silicon with macOS 13 or later.
The [Apple Silicon workflow](../.github/workflows/darwin.yml) builds and tests the disk image.
The [latest release](https://github.com/sachahjkl/tower/releases/latest) provides the versioned DMG and its SHA-256 checksum. See [installation](../README.md) for first launch.

## Build on the Mac

Use the Formula revision in `flake.lock`, Xcode Command Line Tools, and the Rust and Zig tools required by Trame.
Set the deployment target for native dependencies as well as the final link.

```sh
export MACOSX_DEPLOYMENT_TARGET=13.0
mkdir -p build
formula build --target darwin --os-minimum "$MACOSX_DEPLOYMENT_TARGET" --emit obj \
  --collection trame=ext/trame/src --collection vendor=ext/trame/vendor tools/towertool -o build/towertool.o
clang -arch arm64 -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" build/towertool.o \
  -framework AppKit -framework CoreFoundation -framework CoreGraphics -framework CoreServices \
  -framework Network -framework QuartzCore -lobjc -o build/towertool
./build/towertool build debug
./build/tower --version
```

The build command verifies the application's version before it returns success. Trame selects the application frameworks
and builds the native text, Mermaid, WebP and VT archives for arm64. Use `towertool test --build-only` to compile the
application tests. The Linux and Windows screenshot, live review and distribution commands are absent on macOS.

Run `./build/tower --frames=2 --size=960x640` with an unused profile to check startup and Metal rendering.
The check submits two pictures to an offscreen texture. It does not open an AppKit window or measure display time.

## Profile and connection

- Tower puts navigation in the title bar. To use a separate title bar, select **The system's title bar** in Settings.
- Use the macOS menu bar to start a session, add a server, switch panels or open Settings.
  Press **⌘,** for Settings or **⌘K** for the command palette.
- Tower keeps its preferences, server list and other profile files in `~/Library/Application Support/FromentSoftware/Tower`.
  Trame places the state in its `state` subfolder and the cache in `~/Library/Caches/FromentSoftware/Tower`.
- Use an isolated `HOME` and XDG directories for development tests. One Tower process at a time can open a given profile.
  A second launch of the same profile forwards display options and brings the existing window forward.
  Use a separate profile for a run with connection overrides or hidden checks. `--status` and `--quit` are unavailable.
- Select a saved server, or pass `--url` for the server to consult. Local discovery uses OpenCode's XDG state and
  configuration paths, with the defaults `~/.local/state/opencode` and `~/.config/opencode`.
- For SSH, verify the host key in Terminal first. Use a key or your SSH agent.
  In **Add a server…**, enter `ssh user@host` or `ssh://user@host`. Tower uses OpenSSH without a password prompt.
  The remote account needs OpenCode and a POSIX shell. Tower starts the service if necessary.
- The server terminal and client MCP tools need a WebSocket. Use HTTPS, SSH or HTTP on `127.0.0.1`.
  For other HTTP addresses, including `localhost`, Tower still loads sessions, files and server events.
- Preview uses WebKit. Each tab has a separate, temporary data store. Confirm a page's request to open a new tab.
  To open a local folder in Terminal.app, choose **Open a terminal here** in the sidebar.
  The server terminal runs on the selected server.
- Trame owns local file dialogs, Finder actions and the pasteboard. Hex discovery reads its local API registration from
  `~/Library/Application Support/hex/local-api.json` when dictation is enabled.
- Add a local ACP agent from the command palette. Its private service uses the current Tower executable and listens
  only on IPv4 loopback. Install the agent separately.

## Integration limits

- Tower stores saved server passwords in plain text in the profile's `servers.txt` file.
  This build has no Keychain integration. Use SSH to connect without saving a password.
- Tower has no classic installer, older-install adoption, built-in restart, or executable replacement on macOS.
  Quit and relaunch the binary manually.
- The app bundle can send system notifications if macOS already permits them. Tower does not request permission.
  In-app notices remain available. Tower does not show progress, badges or attention requests in the Dock.

## Check the local ACP bridge

Use an Apple Silicon runner and a Formula build with the Darwin HTTP scheduler and ARM64 context switch.
Set `HOME`, `TMPDIR` and the XDG directories to an isolated temporary tree.
Run the linked arm64 application tests with `FORMULA_TEST_FILTER=acp_service_`. Require a positive pass count.
The tests start a real private service and a fixture agent over its standard streams. They require no window or account.
Repeat with `TOWER_ACP_TEST_APPLICATION` set to the absolute path of the signed release executable inside its bundle.
This run starts that executable as the private service and keeps using the test binary as the fixture agent.
Run `connected_view_over_loopback` separately. That offscreen test requires the Trame native archives and a Metal device.
