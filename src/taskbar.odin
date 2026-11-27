// The window's button in the task bar: what runs and what waits for the person (src/md/features/taskbar.md).
package tower

import "core:fmt"
import "gt:platform"
import "gt:ui"
import i18n "gt:i18n"

// What the taskbar button says, made again when the marks change (marks_changed), not at each build.
Taskbar :: struct {
	marks:   u64,                 // App_Context.marks_ver it was made at, + 1 (0: never made)
	running: int,                 // sessions running
	waiting: int,                 // sessions waiting for the person
	waits:   map[string]bool,     // the permissions and forms seen waiting (keys owned)
	asked:   int,                 // the requests for attention made (tests)
}

// At each build of the main window: the kept values to the toolkit (its calls do nothing when nothing changed).
taskbar_follow :: proc(app: ^App) {
	tb := &app.taskbar
	if tb.marks != app.cx.marks_ver + 1 { taskbar_remake(app) }
	platform.taskbar_progress(app.win, tb.running > 0 ? .Indeterminate : .None)
	words := tb.waiting > 0 ? fmt.tprintf(i18n.tr(tb.waiting, "%d session is waiting for you", "%d sessions are waiting for you"), tb.waiting) : ""
	ui.taskbar_badge(app.win, tb.waiting, words)
}

// The counts again, and the attention asked when a wait is new.
@(private = "file")
taskbar_remake :: proc(app: ^App) {
	tb := &app.taskbar
	tb.marks = app.cx.marks_ver + 1
	tb.running = len(app.busy)
	tb.waiting = len(waits_sessions(app))
	seen := make(map[string]bool, allocator = context.temp_allocator)
	fresh := false
	note :: proc(tb: ^Taskbar, seen: ^map[string]bool, id: string, fresh: ^bool) {
		seen[id] = true
		if id not_in tb.waits { tb.waits[fmt.aprint(id)] = true; fresh^ = true }
	}
	for p in app.permissions { note(tb, &seen, p.id, &fresh) }
	for f in app.cx.forms { note(tb, &seen, f.id, &fresh) }
	// (answered, here or elsewhere: forgotten, so that the same id never asks twice while it waits)
	for id in tb.waits {
		if id not_in seen { delete_key(&tb.waits, id); delete(id) }
	}
	if fresh && platform.taskbar_attention(app.win, true) { tb.asked += 1 }
	if len(tb.waits) == 0 { platform.taskbar_attention(app.win, false) }
}

taskbar_free :: proc(app: ^App) {
	for id in app.taskbar.waits { delete(id) }
	delete(app.taskbar.waits)
	app.taskbar = {}
}
