# The server's shells

The Terminal panel shows the shells of the opencode server (its PTYs), wherever the server runs
(`src/terminal.odin`). The bytes come over the server's websocket; the emulation, the grid and the selection are the
toolkit's. A local terminal is the toolkit's `gt:terminal` (its src/md/features/local-terminal.md); Tower has none yet.

## What is the toolkit's, what is Tower's

- **The emulation is `gt:vt`** (libghostty-vt), declared by `toolbox.Feature.Vt`. The toolkit pins Ghostty and Zig,
  publishes the library prebuilt (`gt-vt-<os>-x64`, the Nix package `.#vt`), and its `build_native` puts it in the
  toolkit's `build/native`. Tower builds no Zig and keeps no binding: its own copy (`vt.odin`, `vt_gen.odin`, the
  `towertool vt` command, the Zig build) went when the toolkit took it (gui_toolkit 0.378.0).
- **The grid's source is `vt.source`, with one procedure of Tower's: `resize`.** The emulation's own calls the program
  only when the size changed. Tower tells the server the size at every rest, a size the emulation already has
  included: a shell found again or a server back must be told the size of a grid that did not move. `term_size_send`
  then decides: one request at a time, only to a shell attached, never the size the server has.
- **The socket, the reconnect and the size request stay Tower's.** A remote shell has no child and no pseudo-terminal
  here: `gt:terminal`'s `Terminal` (a child on `gt:pty`, its threads) does not fit it.

## Refused

- **`terminal.Group` for the events, for now.** It holds `^terminal.Terminal`s, local children only; Tower's shells and
  the commands' outputs (`output_view.odin`) are grids of their own. Tower's `term_events` also does what the group
  does not: a grid under a floating window or a scrim gets no pointer (`ui.pointer_on_at`); Ctrl+Shift+T comes through to
  hide the shells; a press inside a shell shown as a dialog survives the dialog; the main window's overlays count as
  covering. The group can take Tower's grids once it holds a `term.View` with these rules, in the toolkit.
- **A strip of Tower's own (Windows).** The builtins of Rust's `compiler_builtins` and Zig's `compiler_rt` are weak
  externals in COFF: radlink (Error 024) and link.exe (LNK1227) refuse them, even with `/FORCE:MULTIPLE`. Tower found it
  and stripped them from `tower_native.lib` itself; since gui_toolkit 0.380.1 the toolbox does it (`vt_dedup`, from
  `Link.rust_libs`) for every program with Feature.Vt and a Rust library.
