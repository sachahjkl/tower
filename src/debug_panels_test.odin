package tower

// Tower's debug panels (src/md/features/debug-panels.md): the key opens the toolkit's debug window on the main window,
// each panel builds there, and each lists, sets and presses on a bare App (no window).

import "base:runtime"
import "core:strings"
import "core:testing"
import "gt:config"
import "gt:debug"
import session "gt:testkit/session"

@(test)
debug_key_opens_the_window_and_each_panel_builds :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app, s := bench_app(t)
	debug_panels_start(app)
	testing.expect(t, !debug.shown(&app.state), "closed at the start")
	session.key(s, .D, {.Ctrl, .Alt, .Shift})
	session.frames(s, 2)
	testing.expect(t, debug.shown(&app.state), "Ctrl+Alt+Shift+D opens the debug window")
	testing.expect(t, session.find_text(s, debug.VIEW_PANEL) != nil, "the toolkit's View tab")
	for name in DEBUG_PANEL_NAMES {
		testing.expectf(t, debug.show_panel(&app.state, name), "the panel %s", name)
		session.frames(s, 2)
		testing.expectf(t, session.find_text(s, name) != nil, "the tab %s", name)
	}
	session.key(s, .D, {.Ctrl, .Alt, .Shift})
	session.frames(s, 2)
	testing.expect(t, !debug.shown(&app.state), "the key again closes it")
}

@(test)
debug_panels_list_set_and_press :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := bench_new()
	debug_panels_start(app)
	sb := strings.builder_make(context.temp_allocator)
	debug.list(&app.state, &sb)
	listed := strings.to_string(sb)
	for name in DEBUG_PANEL_NAMES { testing.expectf(t, strings.contains(listed, name), "%s is listed", name) }
	testing.expect(t, strings.contains(listed, "Connection/Capabilities/Sessions"), "the caps, each by name")
	testing.expect(t, strings.contains(listed, "Swarm/Auto/right"), "Auto's scores")

	testing.expect_value(t, debug.set(&app.state, "Feature flags/advanced.fps", "true"), "")
	testing.expect(t, config.bool_of(&app.cfg_prefs, "advanced.fps"), "a flag set is the preference")
	testing.expect(t, app.prefs.show_fps, "... and applied")
	testing.expect_value(t, debug.set(&app.state, "Swarm/layout", "Grid"), "")
	testing.expect_value(t, app.prefs.swarm_layout, Swarm_Layout.Grid)

	testing.expect_value(t, debug.press(&app.state, "Swarm/Fit"), "")
	testing.expect(t, app.swarm.fit_due, "Fit fits at the next build")
	testing.expect_value(t, debug.press(&app.state, "Connection/Drop the connection"), "")
	testing.expect_value(t, app.link, Conn_State.Retrying)
}
