package tower

import "base:runtime"
import "core:strings"
import "core:testing"
import prefs_page "gt:prefs_page"
import "gt:ui"
import session "gt:testkit/session"
import "gt:testkit/unwatched"

@(private = "file") about_seen_url: string

// About Tower opens the toolkit's About modal; Website routes through system_open, and What's new closes About and
// opens the settings Changelog page.
@(test)
about_modal_opens_and_jumps_to_whats_new :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		prev_hook := system_open_hook
		about_seen_url = ""
		system_open_hook = proc(target: string, kind: System_Open_Kind) {
			if kind == .Url {
				delete(about_seen_url, runtime.heap_allocator())
				about_seen_url = strings.clone(target, runtime.heap_allocator())
			}
		}
		defer {
			system_open_hook = prev_hook
			delete(about_seen_url, runtime.heap_allocator())
			about_seen_url = ""
		}

		command_run(app, command_find("app.about"))
		session.frames(s, 3)
		testing.expect(t, app.about_open, "About modal is open")
		testing.expect(t, overlay_open(app), "About counts as an overlay")
		testing.expect(t, session.find(s, "about_name") != nil, "program name shown")
		testing.expect(t, session.find(s, "about_whats_new") != nil, "What's new button shown")

		session.click(s, "about_website")
		session.frames(s, 2)
		testing.expect_value(t, about_seen_url, "https://tower.froment.software/")

		session.click(s, "about_whats_new")
		session.frames(s, 3)
		testing.expect(t, !app.about_open, "What's new closes About")
		testing.expect(t, ui.view_is_open(&app.program_views, SETTINGS_VIEW), "settings opened")
		testing.expect_value(t, app.settings.prefs.current, prefs_page.CHANGELOG_PAGE)
	})
}
