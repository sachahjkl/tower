package tower

// The door to the person's programs (system_open.odin) in the tests: replaced, so that a test never starts a program, a
// terminal or a browser on the person's desktop; and the guard that runs every command through it.

import "base:runtime"
import "core:strings"
import "core:testing"
import base "gt:base"
import "gt:ui"
import session "gt:testkit/session"
import "gt:testkit/unwatched"

// What the tests' door saw (this thread's: a test reads its own).
@(thread_local) bench_opened: [dynamic]string
@(thread_local) bench_opened_kinds: [dynamic]System_Open_Kind

// The door of every test (bench_new, bench_app): what would be opened is noted, nothing is started; a start that misses the
// door is refused and counted (system_open_forbidden).
bench_system_doors :: proc() {
	for s in bench_opened { delete(s, runtime.heap_allocator()) }
	clear(&bench_opened)
	clear(&bench_opened_kinds)
	system_open_forbidden = true
	system_open_refused = 0
	system_open_hook = bench_system_open
}

bench_system_open :: proc(target: string, kind: System_Open_Kind) {
	append(&bench_opened, strings.clone(target, runtime.heap_allocator()))
	append(&bench_opened_kinds, kind)
}

// Every command of the palette, run in the window with the door replaced (as the agent's test runs them): the terminal in
// the session's folder and every other opening reach the door, never the system; nothing waits on the system on the
// interface's thread. (Before the door, "Open a terminal in the session's folder" started the person's terminal from the test,
// with platform.launch_detached on the interface's thread.)
@(test)
no_command_starts_a_program_from_a_test :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		testing.expect(t, system_open_hook != nil && system_open_forbidden, "the harness replaced the door")
		blocked := base.blocking_count_here()
		// (app.setup: the toolkit's install page starts its folders' watcher on the interface's thread, gui_toolkit
		// setup/dialog.odin:227 desktop.watch_start, then desktop/watch_linux.odin:66-72 user_dir and known_folder_path; the
		// testkit fails a test for it. A toolkit request: started on the chores)
		skip := []string{"app.quit", "app.restart", "app.update_install", "app.update_restart", "session.new", "nav.home", "app.setup"}
		ran := 0
		commands: for &c in COMMANDS {
			for id in skip { if c.id == id { continue commands } }
			if !command_enabled(app, &c) { continue }
			c.run(app)
			commands_apply(app)
			session.frames(s, 2)
			for name in DOOR_DIALOGS { ui.view_close(&app.program_views, name) }
			ui.palette_close(&app.palette.pal)
			ui.shortcuts_sheet_close(&app.palette.sheet)
			session.frames(s, 1)
			ran += 1
		}
		testing.expectf(t, ran > 20, "the commands ran: %d", ran)
		terminal := false
		for k in bench_opened_kinds { if k == .Terminal { terminal = true } }
		testing.expect(t, terminal, "the terminal in the session's folder went to the door")
		testing.expect_value(t, system_open_refused, 0)   // (nothing went round it to the system)
		testing.expect_value(t, base.blocking_count_here() - blocked, 0)
		session.frames(s, 2)
	})
}

@(private = "file")
DOOR_DIALOGS := [?]string{SETTINGS_VIEW, STATS_VIEW, MEDIA_VIEW, SWARM_VIEW, CHANGES_VIEW, AUTOMATIONS_VIEW, ARTIFACTS_VIEW, SERVER_VIEW, AGENT_VIEW, PAIR_VIEW, MISSED_VIEW, DELETE_VIEW, RENAME_VIEW}
