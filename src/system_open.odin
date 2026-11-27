// What Tower opens with the person's own programs (a page, a file, a folder in the file manager, a terminal in a folder):
// one door. It never starts anything on the interface's thread (a start waits on the system: base.blocking), and a test
// replaces it, so that a test never starts a program, a terminal or a browser on the person's desktop.
package tower

import "core:strings"
import "base:runtime"
import "gt:desktop"
import "gt:ui"
import i18n "gt:i18n"

System_Open_Kind :: enum u8 { Url, Path, Reveal, Terminal }

// A test's: what would be opened, instead of the system (the tests' harness sets it: bench_new, bench_app). nil: the system.
system_open_hook: proc(target: string, kind: System_Open_Kind)
// Set by the tests' harness too: a start that reaches the system all the same is refused and counted, never made.
system_open_forbidden: bool
system_open_refused: int

// Opens `target` with the person's program for `kind`, on the chores (ui.open; the terminal: system_terminal_start).
system_open :: proc(target: string, kind := System_Open_Kind.Path) {
	if system_open_hook != nil { system_open_hook(target, kind); return }
	if system_open_forbidden { system_open_refused += 1; return }
	switch kind {
	case .Url:      ui.open(target, .Url)
	case .Path:     ui.open(target, .Path)
	case .Reveal:   ui.open(target, .Reveal)
	case .Terminal: system_terminal_start(target)
	}
}

// The same door for the toolkit's kinds (the media's).
system_open_kind_of :: proc(k: ui.Open_Kind) -> System_Open_Kind {
	switch k {
	case .Url:    return .Url
	case .Path:   return .Path
	case .Reveal: return .Reveal
	}
	return .Path
}

@(private = "file")
Terminal_Start :: struct { dir: string, ok: bool }

// The system's terminal in `dir` (desktop.open_terminal), started on the chores; a refusal said back on the interface's thread.
@(private = "file")
system_terminal_start :: proc(dir: string) {
	if dir == "" { ui.announce(&the_app.announcer, .Warn, i18n.tr("No terminal could be started in that folder")); return }
	j := new(Terminal_Start, runtime.heap_allocator())
	j.dir = strings.clone(dir, runtime.heap_allocator())
	ui.task(built_state(the_app), proc(d: rawptr) {
		j := (^Terminal_Start)(d)
		j.ok = desktop.open_terminal(j.dir)
	}, proc(d: rawptr, _: u64) {
		j := (^Terminal_Start)(d)
		if !j.ok { ui.announce(&the_app.announcer, .Warn, i18n.tr("No terminal could be started in that folder")) }
		delete(j.dir, runtime.heap_allocator())
		free(j, runtime.heap_allocator())
	}, j, proc(d: rawptr) {
		j := (^Terminal_Start)(d)
		delete(j.dir, runtime.heap_allocator())
		free(j, runtime.heap_allocator())
	})
}
