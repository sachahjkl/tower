package tower

import "base:runtime"
import "core:encoding/json"
import "core:testing"
import "gt:platform"
import session "gt:testkit/session"
import "gt:testkit/unwatched"

// The taskbar button (src/md/features/taskbar.md): a progress while a session runs; the count of sessions that wait for
// the person (sessions, not requests); attention once per new wait while the window is not focused, taken back when
// every wait is answered. Read from the offscreen window's button (platform.taskbar_state), which sends nothing.
@(test)
the_taskbar_says_what_runs_and_what_waits :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		parse :: proc(text: string) -> json.Value { v, _ := json.parse_string(text, allocator = context.temp_allocator); return v }
		state :: proc(app: ^App) -> platform.Taskbar_State { return platform.taskbar_state(app.win) }
		session.frames(s, 2)
		testing.expect_value(t, state(app).progress, platform.Taskbar_Progress.None)
		testing.expect_value(t, state(app).count, 0)

		set_busy(app, "s1", true)
		session.frames(s, 2)
		testing.expect_value(t, state(app).progress, platform.Taskbar_Progress.Indeterminate)

		// a wait while the window is elsewhere: counted, attention asked once
		platform.set_offscreen_active(app.win, false)
		session.frames(s, 1)
		permission_add(app, parse(`{"id":"p1","sessionID":"s1","action":"edit"}`))
		session.frames(s, 2)
		testing.expect_value(t, state(app).count, 1)
		testing.expect(t, state(app).attention, "attention asked")
		testing.expect_value(t, app.taskbar.asked, 1)
		// a second request of the same session: one session waits; the attention is on already
		permission_add(app, parse(`{"id":"p2","sessionID":"s1","action":"bash"}`))
		session.frames(s, 3)
		testing.expect_value(t, state(app).count, 1)
		testing.expect_value(t, app.taskbar.asked, 1)
		// a question of another session: two
		form_add(app, parse(`{"id":"f1","sessionID":"s2","title":"Which?","metadata":{"kind":"question"},"fields":[]}`))
		session.frames(s, 2)
		testing.expect_value(t, state(app).count, 2)

		// all answered: no count, no attention
		permission_remove(app, "p1")
		permission_remove(app, "p2")
		form_remove(app, "f1")
		session.frames(s, 2)
		testing.expect_value(t, state(app).count, 0)
		testing.expect(t, !state(app).attention, "attention taken back")
		// a new wait later asks again
		permission_add(app, parse(`{"id":"p3","sessionID":"s1","action":"edit"}`))
		session.frames(s, 2)
		testing.expect_value(t, app.taskbar.asked, 2)
		permission_remove(app, "p3")

		set_busy(app, "s1", false)
		session.frames(s, 2)
		testing.expect_value(t, state(app).progress, platform.Taskbar_Progress.None)
		platform.set_offscreen_active(app.win, true)
	})
}
