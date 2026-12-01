package tower

// Several connections live (md/infrastructure/connections.md): a connection in the background follows its events and its answers,
// shows again with no request, goes at Disconnect, and the bound lets go of the one shown least recently. Each fails when a
// connection left is dropped, as it was before.

import "base:runtime"
import "core:slice"
import "core:testing"

// A bench App whose connection is live as server 0's.
@(private = "file")
live_bench :: proc() -> ^App {
	app := bench_new()
	app.conn.server = 0
	append(&app.live, app.conn)
	return app
}

// Another connection, for server `i`, shown: the one shown before goes to the background.
@(private = "file")
live_another :: proc(app: ^App, i: int) -> ^Conn {
	c := bench_conn(app)
	c.server = i
	world_new(app, c)
	app.link = .Online
	return c
}

@(test)
a_background_connection_follows_its_events_and_answers :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := live_bench()
	a := app.conn
	refresh_sessions(app)
	asked := bench_take(t, .Sessions)
	b := live_another(app, 1)
	testing.expect_value(t, app.conn, b)
	testing.expect_value(t, len(app.sessions), 0)
	// (a's list comes while b is shown: it is a's, b's stays empty)
	bench_answer(app, asked, 200, `{"data":[{"id":"s"}]}`)
	testing.expect_value(t, len(app.sessions), 0)
	event_take(app, event_read(a, `{"type":"permission.asked","data":{"request":{"id":"p","sessionID":"s"}}}`))
	testing.expect_value(t, len(app.permissions), 0)
	testing.expect(t, a.waiting, "a's tab shows its wait")
	testing.expect(t, app.visiting == nil, "the shown world is back in")
	bench_clear(app)
	world_show(app, a)
	testing.expect_value(t, app.conn, a)
	testing.expect_value(t, len(app.sessions), 1)
	testing.expect_value(t, len(app.permissions), 1)
	testing.expect_value(t, len(bench_sent), 0)   // (shown as it is: nothing read again)
	testing.expect(t, b.world != nil, "b stays live")
}

@(test)
a_connection_shown_again_reads_nothing :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := live_bench()
	a := app.conn
	sessions_load_text(app, `{"data":[{"id":"s"},{"id":"u"}]}`)
	b := live_another(app, 1)
	bench_clear(app)
	world_show(app, a)
	testing.expect_value(t, len(app.sessions), 2)
	testing.expect_value(t, bench_count(.Sessions), 0)
	testing.expect_value(t, len(bench_sent), 0)
	world_show(app, b)
	testing.expect_value(t, len(app.sessions), 0)
	testing.expect_value(t, len(bench_sent), 0)
}

@(test)
disconnect_frees_a_connection_and_its_world :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := live_bench()
	a := app.conn
	sessions_load_text(app, `{"data":[{"id":"s"}]}`)
	// (what a asked is answered: a request holds its connection until then)
	for _ in 0 ..< 50 {
		if len(bench_sent) == 0 { break }
		bench_lost(app, pop_front(&bench_sent))
	}
	b := live_another(app, 1)
	conn_disconnect(app, a)
	testing.expect(t, live_find(app, 0) == nil, "a is not live")
	testing.expect(t, !slice.contains(bench_conns[:], a), "a is freed")
	testing.expect_value(t, app.conn, b)
	// (the shown one: its tab stays, with nothing connected)
	conn_disconnect(app, b)
	testing.expect(t, app.conn == nil, "nothing shown is connected")
	testing.expect_value(t, app.link, Conn_State.Off)
	testing.expect_value(t, len(app.live), 0)
}

@(test)
the_bound_lets_go_of_the_least_recently_shown :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := live_bench()
	first := app.conn
	conns: [LIVE_MAX]^Conn
	conns[0] = first
	for i in 1 ..< LIVE_MAX { conns[i] = live_another(app, i) }
	testing.expect_value(t, len(app.live), LIVE_MAX)
	world_show(app, first)   // (the first is now the most recent: the second is the oldest)
	live_another(app, LIVE_MAX)
	testing.expect_value(t, len(app.live), LIVE_MAX)
	testing.expect(t, live_find(app, 0) != nil, "the one shown again stays")
	testing.expect(t, live_find(app, 1) == nil, "the least recently shown goes")
}

// A list of sessions as its answer gives it.
@(private = "file")
sessions_load_text :: proc(app: ^App, text: string) {
	refresh_sessions(app)
	for r, i in bench_sent {
		if r.kind != .Sessions { continue }
		ordered_remove(&bench_sent, i)
		bench_answer(app, r, 200, text)
		return
	}
}
