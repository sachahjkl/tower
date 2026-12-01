package tower

// The All servers inbox (md/features/all-servers.md): the rows of every live connection merged by activity with their server's
// name, a click on another server's row shows that server and opens the session, a disconnected server's rows stay in place
// marked offline, and come back with its next list.

import "base:runtime"
import "core:encoding/json"
import "core:fmt"
import "core:strings"
import "core:testing"
import session "gt:testkit/session"
import "gt:testkit/unwatched"

// A bench App with two servers, A shown and live.
@(private = "file")
two_servers :: proc() -> ^App {
	app := bench_new()
	append(&app.servers, Server{name = strings.clone("A")}, Server{name = strings.clone("B")})
	app.conn.server = 0
	append(&app.live, app.conn)
	return app
}

// The world in the App lists `text` as its sessions.
@(private = "file")
listed :: proc(t: ^testing.T, app: ^App, text: string) {
	refresh_sessions(app)
	bench_answer(app, bench_take(t, .Sessions), 200, text)
	bench_clear(app)
}

@(private = "file")
shown_b :: proc(app: ^App) -> ^Conn {
	c := bench_conn(app)
	c.server = 1
	world_new(app, c)
	app.server = 1   // (as server_connect_now: the shown server's index)
	app.link = .Online
	return c
}

// The rows as the list shows them: (server, id), in order.
@(private = "file")
all_order :: proc(app: ^App) -> []Session_Ref {
	rows, sections := all_view(app, "")
	out := make([dynamic]Session_Ref, context.temp_allocator)
	for sec in sections {
		for i in sec.items {
			r := &app.rosters[rows[i].roster]
			append(&out, Session_Ref{r.server, r.rows[rows[i].row].id})
		}
	}
	return out[:]
}

@(test)
the_rows_of_two_servers_merge_by_activity :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := two_servers()
	listed(t, app, `{"data":[{"id":"a1","time":{"updated":300}},{"id":"a2","time":{"updated":100}}]}`)
	shown_b(app)
	listed(t, app, `{"data":[{"id":"b1","time":{"updated":200}}]}`)
	rosters_follow(app)
	order := all_order(app)
	want := []Session_Ref{{"A", "a1"}, {"B", "b1"}, {"A", "a2"}}
	if !testing.expect_value(t, len(order), len(want)) { return }
	for w, i in want { testing.expect_value(t, order[i], w) }
	// (the list is kept: a frame with nothing new makes nothing)
	made := app.sidebar.all.computed
	rosters_follow(app)
	all_view(app, "")
	testing.expect_value(t, app.sidebar.all.computed, made)
}

@(test)
a_row_of_another_server_shows_it_and_opens_the_session :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := two_servers()
	a := app.conn
	listed(t, app, `{"data":[{"id":"a1","time":{"updated":300}},{"id":"a2","time":{"updated":100}}]}`)
	shown_b(app)
	listed(t, app, `{"data":[{"id":"b1","time":{"updated":200}}]}`)
	session_ref_open(app, {"A", "a2"})
	nav_apply(app)
	testing.expect_value(t, app.conn, a)
	testing.expect_value(t, app.server, 0)
	testing.expect_value(t, main_pane(app).chat.id, "a2")
}

@(test)
a_disconnected_servers_rows_stay_offline_and_come_back :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := two_servers()
	a := app.conn
	listed(t, app, `{"data":[{"id":"a1","title":"one","time":{"updated":300}}]}`)
	shown_b(app)
	listed(t, app, `{"data":[{"id":"b1","time":{"updated":200}}]}`)
	rosters_follow(app)
	before := len(all_order(app))
	conn_disconnect(app, a)
	rosters_follow(app)
	testing.expect_value(t, len(all_order(app)), before)
	ra := roster_find(app, "A")
	if !testing.expect(t, ra != nil && ra.offline, "A's rows stay, offline") { return }
	testing.expect(t, !roster_find(app, "B").offline, "B is online")
	// (A again: a new connection, its next list)
	c := bench_conn(app)
	c.server = 0
	world_new(app, c)
	app.server = 0
	app.link = .Online
	listed(t, app, `{"data":[{"id":"a1","title":"one again","time":{"updated":400}}]}`)
	rosters_follow(app)
	ra = roster_find(app, "A")
	testing.expect(t, !ra.offline, "A is online again")
	testing.expect_value(t, ra.rows[0].title, "one again")
}

// In the window, as the person sees it: two servers merged, one row running and one waiting, then the second server
// disconnected (all-servers.png, all-servers-offline.png in the test's output folder).
@(test)
the_all_servers_inbox_as_shown :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		append(&app.servers, Server{name = strings.clone("Work laptop"), url = strings.clone("http://work:4096")})
		a := conn_make(app, {}, BENCH_TRANSPORT, 0)
		a.server = 0
		app.conn = a
		append(&app.live, a)
		set_busy(app, app.sessions[1].id, true)
		event_take(app, event_read(a, fmt.tprintf(`{{"type":"permission.asked","data":{{"request":{{"id":"p","sessionID":"%s"}}}}}}`, app.sessions[2].id)))
		top := app.sessions[0].updated
		b := conn_make(app, {}, BENCH_TRANSPORT, 0)
		b.server = 1
		world_new(app, b)
		app.server, app.link = 1, .Online
		listed_text := fmt.tprintf(`{{"data":[{{"id":"w1","title":"Fix the release pipeline","location":{{"directory":"/srv/release"}},"time":{{"updated":%f}}}},{{"id":"w2","title":"Profile the build cache","location":{{"directory":"/srv/cache"}},"time":{{"updated":%f}}}}]}}`, top - 1, top - 1e9)
		v, _ := json.parse_string(listed_text, allocator = context.temp_allocator)
		sessions_load(app, v)
		world_show(app, a)
		app.server = 0
		app.prefs.sidebar_mode = .Servers
		session.frames(s, 4)
		session.save_png(s, "all-servers.png")
		w := roster_find(app, "Work laptop")
		if !testing.expect(t, w != nil && len(w.rows) == 2, "the second server's rows") { return }
		id := fmt.tprintf("ar_%x", w.rows[0].key)
		box := session.find(s, id)
		if !testing.expect(t, box != nil, "its row") { return }
		rect := box.rect
		conn_disconnect(app, b)
		session.frames(s, 4)
		session.save_png(s, "all-servers-offline.png")
		testing.expect(t, roster_find(app, "Work laptop").offline, "offline")
		box = session.find(s, id)
		if testing.expect(t, box != nil, "the row stays") { testing.expect_value(t, box.rect.max.y - box.rect.min.y, rect.max.y - rect.min.y) }
	})
}

// In the window: the rows keep their number, their place and their height when their server is disconnected.
@(test)
offline_rows_keep_their_place_and_height :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		app.conn = conn_make(app, {}, BENCH_TRANSPORT, 0)
		app.conn.server = 0
		append(&app.live, app.conn)
		app.prefs.sidebar_mode = .Servers
		session.frames(s, 3)
		r := roster_find(app, "This computer")
		if !testing.expect(t, r != nil && len(r.rows) > 0, "this computer's roster") { return }
		id := fmt.tprintf("ar_%x", r.rows[0].key)
		box := session.find(s, id)
		if !testing.expect(t, box != nil, "its first row") { return }
		rect, count := box.rect, len(app.sidebar.all.rows)
		conn_disconnect(app, app.conn)
		session.frames(s, 3)
		testing.expect(t, roster_find(app, "This computer").offline, "offline")
		testing.expect_value(t, len(app.sidebar.all.rows), count)
		box = session.find(s, id)
		if !testing.expect(t, box != nil, "the row stays") { return }
		testing.expect_value(t, box.rect, rect)
	})
}
