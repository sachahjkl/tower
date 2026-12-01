package tower

import "base:runtime"
import "core:fmt"
import "core:testing"
import session "gt:testkit/session"
import "gt:ui"
import "gt:testkit/unwatched"

// Two servers, an agent among them: their tabs fit the sidebar (the names cut if they must), no arrow.
@(test)
two_server_tabs_fit_the_sidebar :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		append(&app.servers, Server{name = "Antigravity", command = "agy acp"})
		session.frames(s, 4)
		tabs := session.find(s, "srv_tabs")
		if !testing.expect(t, tabs != nil && session.find(s, "srv_tab_1") != nil, "two tabs") { return }
		testing.expect(t, session.find(s, "strip_right", within = tabs) == nil && session.find(s, "strip_left", within = tabs) == nil, "no arrow: they fit")
		last := session.get(s, "srv_tab_1")
		testing.expectf(t, last.rect.max.x <= session.get(s, "srv_menu").rect.min.x, "the last tab before the menu: %v", last.rect)
		session.save_png(s, "server_tabs_two.png")
	})
}

// More servers than the sidebar's width: their tabs are the toolkit's strip, an arrow on the side that hides tabs (no
// scroll bar); a click on it brings the next tabs into view, and the other arrow comes.
@(test)
the_server_tabs_scroll_with_arrows :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		for i in 0 ..< 14 {
			append(&app.servers, Server{name = fmt.aprintf("Server %d of the bench", i), url = fmt.aprintf("http://10.0.0.%d:4096", i)})
		}
		session.wait_until(s, proc(s: ^session.Session) -> bool {
			return session.find(s, "strip_right", within = session.find(s, "srv_tabs")) != nil
		}, "the strip's arrow at the end")
		tabs := session.find(s, "srv_tabs")
		testing.expect(t, session.find(s, "strip_left", within = tabs) == nil, "none at the start: nothing hidden there")
		right := session.find(s, "strip_right", within = tabs)
		if !testing.expect(t, right != nil, "the arrow") { return }
		session.click_at(s, session.center(right))
		session.wait_idle(s)
		tabs = session.find(s, "srv_tabs")
		view := session.find(s, "strip_view", within = tabs)
		if !testing.expect(t, view != nil, "the strip's view") { return }
		testing.expectf(t, view.view_off.x > 0, "scrolled toward the end: %v", view.view_off.x)
		session.save_png(s, "server_strip_scrolled.png")
		left := session.find(s, "strip_left", within = tabs)
		testing.expectf(t, left != nil, "the arrow at the start now (offset %v, limit %v, view %v)", view.view_off.x, ui.view_limit(view, .X), view.rect)
	})
}

// Right-clicking a server tab opens that tab's menu without switching servers (ui.tabs_ex Tabs_Result.menu): its connection
// (Connect for one not live) and its entry.
@(test)
right_click_on_server_tab_opens_its_menu :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		append(&app.servers, Server{name = "Work", url = "http://work:4096"})
		session.frames(s, 3)
		seq := app.connect_seq
		session.click(s, "srv_tab_1", .Right)
		session.frames(s, 2)
		testing.expect(t, ui.menu_is_open(SERVER_TAB_MENU_KEY), "right click opens the tab's menu")
		testing.expect_value(t, app.tab_menu, 1)
		testing.expect(t, session.find_text(s, "Connect") != nil, "a tab not live: Connect")
		testing.expect(t, session.find_text(s, "Edit this server…") != nil, "its entry")
		testing.expect_value(t, app.connect_seq, seq)
	})
}
