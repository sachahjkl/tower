package tower

import "base:runtime"
import "core:testing"
import "gt:ui"
import session "gt:testkit/session"
import "gt:testkit/unwatched"

// Two sessions pinned, one from its row's menu: the list starts with the section Pinned and their rows, each with its lamp
// and its project; the rail starts with their marks (src/md/features/pinned-sessions.md). Saves pins.png.
@(test)
pinned_sessions_lead_the_list_and_the_rail :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		vs := &app.program_views
		if !ui.view_is_open(vs, SIDEBAR_VIEW) { ui.view_open(vs, SIDEBAR_VIEW, app) }
		app.busy["ses_7"] = true   // (it runs: pinned, its lamp stays)
		marks_changed(app)
		session.wait_idle(s)
		session.click(s, "r_ses_3", .Right)
		session.click_text(s, "Pin")
		session_pin(app, "ses_7", true)
		session.wait_idle(s)
		testing.expect(t, session_pinned(app, "ses_3"), "pinned from its menu")
		header := session.find_text(s, "PINNED")
		if !testing.expect(t, header != nil, "the section Pinned") { return }
		first, second := session.get(s, "r_ses_3"), session.get(s, "r_ses_7")
		testing.expectf(t, header.rect.max.y <= first.rect.min.y && first.rect.max.y <= second.rect.min.y, "Pinned, then its rows: %v %v %v", header.rect, first.rect, second.rect)
		for name in ([]string{"r_" + BENCH_CHAT_ID, "r_ses_1", "r_ses_2"}) {
			if b := session.find(s, name); b != nil { testing.expectf(t, b.rect.min.y >= second.rect.max.y, "%s after the pinned rows", name) }
		}
		session.save_png(s, "pins.png")

		session.click(s, "view_fold")
		session.wait_box(s, "sidebar_rail")
		session.wait_idle(s)
		marks: [2]string
		for i in 0 ..< 2 { if b := session.find(s, "rail_mark", i); b != nil && b.a11y != nil { marks[i] = b.a11y.name } }
		testing.expect_value(t, marks, [2]string{find_session(app, "ses_3").title, find_session(app, "ses_7").title})
	})
}
