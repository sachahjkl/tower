package tower

import "base:runtime"
import "core:fmt"
import "core:strings"
import "core:testing"
import session "gt:testkit/session"
import store "gt:store"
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

// Dragging a server tab reorders app.servers, keeps app.server and live connections on their servers without
// reconnecting, persists the order (including "This computer") in servers.txt, and lets a server moved to index 0 be removed.
@(test)
dragging_a_server_tab_reorders_and_saves :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		append(&app.servers, Server{name = strings.clone("Alpha"), url = strings.clone("http://alpha:4096")})
		append(&app.servers, Server{name = strings.clone("Beta"), url = strings.clone("http://beta:4096")})
		c_local := bench_conn(app)
		c_local.server = 0
		c_beta := bench_conn(app)
		c_beta.server = 2
		c_beta.waiting = true
		app.conn = c_local
		append(&app.live, c_local, c_beta)
		defer {
			for len(app.live) > 0 { conn_disconnect(app, app.live[0]) }
			bench_clear(app)
		}
		session.frames(s, 3)
		seq := app.connect_seq
		from := session.center(session.get(s, "srv_tab_2"))
		to := session.get(s, "srv_tab_0").rect.min + {4, 8}
		session.drag(s, from, to)
		session.wait_until(s, proc(s: ^session.Session) -> bool {
			return len(the_app.servers) == 3 && the_app.servers[0].name == "Beta"
		}, "Beta moved to index 0")
		testing.expect_value(t, app.servers[0].name, "Beta")
		testing.expect_value(t, app.servers[1].name, "This computer")
		testing.expect_value(t, app.servers[2].name, "Alpha")
		testing.expect_value(t, app.server, 1)
		testing.expect_value(t, c_local.server, 1)
		testing.expect_value(t, c_beta.server, 0)
		testing.expect_value(t, app.connect_seq, seq)
		// Wait for the save chore to post servers_saved into the in-memory store.
		session.wait_until(s, proc(s: ^session.Session) -> bool {
			return len(store.list(&the_app.stores.servers)) == 3
		}, "reordered list saved to store")
		// Reloading into a fresh App restores the exact order, with "This computer" at index 1.
		fresh := new(App)
		defer {
			for srv in fresh.servers { server_free(srv) }
			delete(fresh.servers)
			store.close(&fresh.stores.servers)
			free(fresh)
		}
		store.replace(&fresh.stores.servers, store.list(&app.stores.servers))
		servers_init(fresh)
		if testing.expect_value(t, len(fresh.servers), 3) {
			testing.expect_value(t, fresh.servers[0].name, "Beta")
			testing.expect(t, !fresh.servers[0].local)
			testing.expect_value(t, fresh.servers[1].name, "This computer")
			testing.expect(t, fresh.servers[1].local)
			testing.expect_value(t, fresh.servers[2].name, "Alpha")
		}
		// A non-local server moved to index 0 can still be removed.
		server_remove(app, 0)
		testing.expect_value(t, len(app.servers), 2)
		testing.expect_value(t, app.servers[0].name, "This computer")
		testing.expect_value(t, app.server, 0)
	})
}

// Server tabs never compress or elide their names: each keeps its full natural width, overflowing into < / > scrolling
// while keeping the servers menu button inside the sidebar row.
@(test)
server_tabs_keep_full_text_and_scroll_without_truncating :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		append(&app.servers, Server{name = "Antigravity SSH", command = "ssh host agy acp"})
		append(&app.servers, Server{name = "Workhorse Production", url = "http://workhorse:4096"})
		append(&app.servers, Server{name = "Very Long Remote Antigravity Server Name Over SSH", command = "ssh remote agy acp"})
		session.wait_until(s, proc(s: ^session.Session) -> bool {
			return session.find(s, "strip_right", within = session.find(s, "srv_tabs")) != nil
		}, "the strip's right arrow shows when full-width tabs overflow")
		tabs := session.get(s, "srv_tabs")
		menu := session.get(s, "srv_menu")
		testing.expectf(t, menu.rect.max.x <= tabs.rect.max.x + 1, "menu stays inside sidebar row (%v vs %v)", menu.rect, tabs.rect)
		find_label :: proc(b: ^ui.Box, want: string) -> ^ui.Box {
			if b == nil { return nil }
			if b.text == want { return b }
			for c := b.first; c != nil; c = c.next {
				if hit := find_label(c, want); hit != nil { return hit }
			}
			return nil
		}
		for srv, i in app.servers {
			tab := session.find(s, fmt.tprintf("srv_tab_%d", i))
			if !testing.expectf(t, tab != nil, "tab %d exists", i) { continue }
			lbl := find_label(tab, srv.name)
			if testing.expectf(t, lbl != nil, "tab %d keeps full untruncated label %q", i, srv.name) {
				testing.expect_value(t, lbl.text, srv.name)
				testing.expect(t, lbl.ellipsis == {}, "tab label is not ellipsized")
				testing.expect(t, !strings.contains(lbl.text, "…"), "tab label has no pre-elision")
			}
		}
	})
}

// The names of the servers that servers.txt holds, in its order, as the next start reads them (temp memory).
@(private = "file")
servers_reloaded :: proc(app: ^App) -> []string {
	fresh := new(App)
	defer {
		for srv in fresh.servers { server_free(srv) }
		delete(fresh.servers)
		store.close(&fresh.stores.servers)
		free(fresh)
	}
	store.replace(&fresh.stores.servers, store.list(&app.stores.servers))
	servers_init(fresh)
	names := make([]string, len(fresh.servers), context.temp_allocator)
	for srv, i in fresh.servers { names[i] = strings.clone(srv.name, context.temp_allocator) }
	return names
}

// The keyboard path of the reorder (Ctrl+Shift+Right / Left on the focused tab): the same move as a drag, saved, and the
// shown server and the live connections still on their servers.
@(test)
ctrl_shift_arrows_move_a_server_tab_and_save :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		append(&app.servers, Server{name = strings.clone("Alpha"), url = strings.clone("http://alpha:4096")})
		append(&app.servers, Server{name = strings.clone("Beta"), url = strings.clone("http://beta:4096")})
		c_local := bench_conn(app)
		c_local.server = 0
		c_beta := bench_conn(app)
		c_beta.server = 2
		app.conn = c_local
		append(&app.live, c_local, c_beta)
		defer {
			for len(app.live) > 0 { conn_disconnect(app, app.live[0]) }
			bench_clear(app)
		}
		session.frames(s, 3)
		seq := app.connect_seq
		session.click(s, "srv_tab_0")   // (the tab shown: the keyboard goes to it, nothing connects)
		session.frames(s, 2)
		session.key(s, .Right, {.Ctrl, .Shift})
		session.wait_until(s, proc(s: ^session.Session) -> bool { return the_app.servers[1].name == "This computer" }, "moved one place right")
		testing.expect_value(t, app.servers[0].name, "Alpha")
		testing.expect_value(t, app.servers[2].name, "Beta")
		testing.expect_value(t, app.server, 1)
		testing.expect_value(t, c_local.server, 1)
		testing.expect_value(t, c_beta.server, 2)
		testing.expect_value(t, app.connect_seq, seq)
		session.wait_until(s, proc(s: ^session.Session) -> bool {
			l := store.list(&the_app.stores.servers)
			return len(l) == 3 && l[0].key == "Alpha"
		}, "the new order saved")
		names := servers_reloaded(app)
		if testing.expect_value(t, len(names), 3) {
			testing.expect_value(t, names[0], "Alpha")
			testing.expect_value(t, names[1], "This computer")
			testing.expect_value(t, names[2], "Beta")
		}
		// back: the focus followed the tab, Ctrl+Shift+Left moves it to its place again
		session.key(s, .Left, {.Ctrl, .Shift})
		session.wait_until(s, proc(s: ^session.Session) -> bool { return the_app.servers[0].name == "This computer" }, "moved back")
		testing.expect_value(t, app.servers[1].name, "Alpha")
		testing.expect_value(t, app.server, 0)
		testing.expect_value(t, c_local.server, 0)
		testing.expect_value(t, c_beta.server, 2)
		session.wait_until(s, proc(s: ^session.Session) -> bool {
			l := store.list(&the_app.stores.servers)
			return len(l) == 3 && l[0].key == "This computer"
		}, "the order saved again")
		names = servers_reloaded(app)
		if testing.expect_value(t, len(names), 3) {
			testing.expect_value(t, names[0], "This computer")
			testing.expect_value(t, names[1], "Alpha")
		}
	})
}
