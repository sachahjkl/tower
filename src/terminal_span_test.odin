package tower

// The frame's bottom zone goes under the content alone (gui_toolkit 0.365, View_Span.Content: src/md/features/views.md): the
// shells docked at the bottom stay under the session's column; the sidebar goes the window's full height.

import "base:runtime"
import "core:testing"
import "gt:ui"
import session "gt:testkit/session"
import "gt:testkit/unwatched"

@(test)
the_terminal_docked_at_the_bottom_stays_out_from_under_the_sidebar :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		vs := &app.program_views
		if !ui.view_is_open(vs, SIDEBAR_VIEW) { ui.view_open(vs, SIDEBAR_VIEW, app) }
		terminal_toggle(app)
		session.wait_box(s, "view_zone_Bottom")
		session.frames(s, 3)
		bottom := session.get(s, "view_zone_Bottom").rect
		side := session.get(s, "view_zone_Left").rect
		span, chosen := ui.views_space_span(vs, "", .Bottom)
		testing.expectf(t, span == .Content && !chosen, "the toolkit's default: under the content (%v, chosen %v)", span, chosen)
		testing.expectf(t, bottom.min.x >= side.max.x - 1, "the shells start at or right of the sidebar's edge: %v, the sidebar %v", bottom, side)
		testing.expectf(t, side.max.y >= bottom.max.y - 1, "the sidebar goes down beside them: %v, %v", side, bottom)
		session.save_png(s, "terminal-bottom.png")
		// the person's choice of it: a line of the settings' Window page
		settings_open_on(app, "window")
		session.wait_text(s, "Bottom panel")
		testing.expect(t, session.find(s, "set_panels.bottom") != nil, "the bottom panel's line on the Window page")
	})
}
