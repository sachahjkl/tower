package tower

import "base:runtime"
import "core:testing"
import "gt:draw"
import "gt:ui"
import session "gt:testkit/session"
import "gt:testkit/unwatched"

// The main window as it is drawn: a picture to compare across a toolkit's version (build/<out>/<test>/main.png).
@(test)
the_main_window_shot :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		_, s := bench_app(t)
		session.wait_idle(s)
		session.save_png(s, "main.png")
	})
}

// The session shown in the sidebar is a selected row as the toolkit's are (.Chosen, under "nav selected"): the toolkit
// computes readable inks (ink, ink_weak) against the row's ground for every theme. OpenCode keeps Tower's own ground with
// AA inks; Old Head gives white on navy, and its title takes the white.
@(test)
the_session_shown_is_a_chosen_row :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		vs := &app.program_views
		if !ui.view_is_open(vs, SIDEBAR_VIEW) { ui.view_open(vs, SIDEBAR_VIEW, app) }
		session.wait_idle(s)
		item_of :: proc(s: ^session.Session, id: string) -> ^ui.Box { return session.get(s, "item", within = session.get(s, id)) }
		shown, other := item_of(s, "r_ses_bench"), item_of(s, "r_ses_1")
		testing.expect(t, .Chosen in shown.flags, "the session shown: .Chosen")
		testing.expect(t, .Chosen not_in other.flags, "another session: not .Chosen")
		testing.expect(t, session_ground() == chosen_ground(), "OpenCode gives no fill: Tower's own ground")
		testing.expectf(t, shown.ink.a > 0 && ui.contrast(shown.ink, session_ground()) >= READABLE_TEXT, "OpenCode's ink reads on its ground: %v (%.2f)", shown.ink, ui.contrast(shown.ink, session_ground()))
		testing.expectf(t, shown.ink_weak.a > 0 && ui.contrast(shown.ink_weak, session_ground()) >= READABLE_TEXT, "OpenCode's weak ink reads on its ground: %v (%.2f)", shown.ink_weak, ui.contrast(shown.ink_weak, session_ground()))
		testing.expectf(t, other.ink.a == 0, "another session: no ink")

		pref_set(app, "appearance.theme", "Old Head")
		defer pref_set(app, "appearance.theme", "OpenCode")
		session.wait_idle(s)
		shown = item_of(s, "r_ses_bench")
		white, navy := draw.hex(0xffffffff), draw.hex(0x000080ff)
		testing.expectf(t, shown.ink == white, "Old Head's ink on the session shown: %v", shown.ink)
		testing.expectf(t, session_ground() == navy, "Old Head's fill under it: %v", session_ground())
		title := session.get(s, "t", within = shown)
		testing.expectf(t, title.target_text == white, "its title in the ink: %v", title.target_text)
		testing.expectf(t, ui.contrast(shown.ink_weak, navy) >= READABLE_TEXT, "Old Head's weak ink reads on navy (%.2f)", ui.contrast(shown.ink_weak, navy))
		testing.expectf(t, item_of(s, "r_ses_1").ink.a == 0, "another session: no ink")
		session.save_png(s, "old-head.png")
	})
}
