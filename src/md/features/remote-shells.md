# The server's shells

The Terminal panel shows the shells of the opencode server (its PTYs), wherever the server runs
(`src/terminal.fm`). The bytes come over the server's websocket; the emulation, the grid and the selection are the
toolkit's. A local terminal is the toolkit's `trame:terminal` (its src/md/features/local-terminal.md); Tower has none yet.

## What is the toolkit's, what is Tower's

- **The emulation is `trame:vt`** (libghostty-vt), declared by `toolbox.Feature.Vt`. The toolkit pins Ghostty and Zig,
  publishes the library prebuilt (`gt-vt-<os>-x64`, the Nix package `.#vt`), and its `build_native` puts it in the
  application's `build/native`. Windows tests also load WARP from the application's build folder.
  Keep the toolkit source read-only. Tower builds no Zig and keeps no binding: its own copy (`vt.fm`, `vt_gen.fm`, the
  `towertool vt` command, the Zig build) went when the toolkit took it (trame 0.378.0).
- **The grid's source is `vt.source`, with one procedure of Tower's: `resize`.** The emulation's own calls the program
  only when the size changed. Tower tells the server the size at every rest, a size the emulation already has
  included: a shell found again or a server back must be told the size of a grid that did not move. `term_size_send`
  then decides: one request at a time, only to a shell attached, never the size the server has.
- **The input routing is `term.Group`.** Tower registers both server shells and command outputs (`output_view.fm`) in
  one `term.Group` (`Terminals.group`). The toolkit routes keys and pointer events per window, checks `ui.pointer_on_at`
  so floating panels and scrims block grids underneath, and drops focus and presses on unbuilt grids. Tower supplies the
  hooks for `Ctrl+Shift+T` (`pass_key`), main-window overlays (`is_covered`), dialog-hosted shells
  (`keeps_press_when_covered`), clipboard copy (`on_copy`), focus history (`on_focus`), and the context menu (`on_menu`).
- **The socket, the reconnect and the size request stay Tower's.** A remote shell has no child and no pseudo-terminal
  here: `trame:terminal`'s `Terminal` (a child on `trame:pty`, its threads) does not fit it.
- **Code and terminals share one embedded font.** Use Trame's Rysana Mono data and derive bold from its weight axis.
  Keep the code and terminal font preferences independent. Disable Rysana Mono's contextual alternates in terminals.
  They can make punctuation look different when a color change splits a text run.
- **The terminal font shares the settings font picker.** Trame owns its layout and search, so the control aligns
  with the other font settings. Tower lists monospace families first.
- **A live update uses the local journal.** The server can discard output that the client already put in its grid.
  The replacement uses the server only for the tail. See [live-update.md](live-update.md) for the handoff.

## Refused

- **A strip of Tower's own (Windows).** The builtins of Rust's `compiler_builtins` and Zig's `compiler_rt` are weak
  externals in COFF: radlink (Error 024) and link.exe (LNK1227) refuse them, even with `/FORCE:MULTIPLE`. Tower found it
  and stripped them from `tower_native.lib` itself; since trame 0.380.1 the toolbox does it (`vt_dedup`, from
  `Link.rust_libs`) for every program with Feature.Vt and a Rust library.
