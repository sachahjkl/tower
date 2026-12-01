// Several connections live (md/infrastructure/connections.md): a world per connection, the shown one in the App, a parked one
// swapped in for each post of its connection.
package tower

import "core:mem/virtual"
import "gt:ui"

// Most live connections: each costs a stream thread and its workers (an agent: a process). Past it, the one shown least
// recently is disconnected.
LIVE_MAX :: 8

// The debounced reads that are a world's (the others are the window's: a shell's size, the drafts, the downloads).
WORLD_DUE :: bit_set[Due]{.Refresh, .Facts, .Children, .Context}

// The client state of one connection: what FEATURE_FORGET frees. The App holds the shown one in its own fields, of the same names;
// a background connection's is parked on it (Conn.world). A field that a forget resets belongs here, and in world_swap.
World :: struct {
	conn:         ^Conn,
	known:        Server_Known,
	panes:        [PANES_MAX]Chat_Pane,
	btw:          int,
	activity:     Activity,
	nav:          Nav,
	facts:        Server_Facts,
	stats:        Stats_View,
	mcp_events:   [dynamic]Mcp_Event,
	free_limit:   Free_Limit,
	// (App_Context's)
	forms:        [dynamic]^Form_Req,
	busy_seq:     map[string]Seq,
	waits_gone:   Gone_List,
	waits_unread: bool,
	slash:        [dynamic]Slash,
	have_slash:   bool,
	outgoing:     [dynamic]^Outgoing,
	changes:      Changes,
	integrations: Integrations,
	plugins:      Plugins,
	automations:  Automations,
	artifacts:    Artifacts,
	no_artifacts: bool,
	background:   map[string]bool,
	due:          [Due]ui.Deferred,   // (WORLD_DUE only)
	stream_seq:   Seq,
	effects:      [dynamic]Effect,
	reopen:       Nav_Place,
	waiting:      Waiting_Kept,
	home_lists:   Home_Lists,
	world_ver:    u64,
}

@(private = "file")
exchange :: proc(a, b: ^$T) { a^, b^ = b^, a^ }

// The App's world and w trade places: by value, so the App's slots (a pane, a Remote) are where every pointer to them points.
world_swap :: proc(app: ^App, w: ^World) {
	cx := &app.cx
	exchange(&app.conn, &w.conn); exchange(&app.known, &w.known); exchange(&app.panes, &w.panes); exchange(&app.btw, &w.btw)
	exchange(&app.activity, &w.activity); exchange(&app.nav, &w.nav); exchange(&app.facts, &w.facts); exchange(&app.stats, &w.stats)
	exchange(&app.mcp_events, &w.mcp_events); exchange(&app.free_limit, &w.free_limit)
	exchange(&cx.forms, &w.forms); exchange(&cx.busy_seq, &w.busy_seq); exchange(&cx.waits_gone, &w.waits_gone)
	exchange(&cx.waits_unread, &w.waits_unread); exchange(&cx.slash, &w.slash); exchange(&cx.have_slash, &w.have_slash)
	exchange(&cx.outgoing, &w.outgoing); exchange(&cx.changes, &w.changes); exchange(&cx.integrations, &w.integrations)
	exchange(&cx.plugins, &w.plugins); exchange(&cx.automations, &w.automations); exchange(&cx.artifacts, &w.artifacts)
	exchange(&cx.no_artifacts, &w.no_artifacts); exchange(&cx.background, &w.background)
	for k in WORLD_DUE { exchange(&cx.due[k], &w.due[k]) }
	exchange(&cx.stream_seq, &w.stream_seq); exchange(&cx.effects, &w.effects); exchange(&cx.reopen, &w.reopen)
	exchange(&cx.waiting, &w.waiting); exchange(&cx.home_lists, &w.home_lists); exchange(&cx.world_ver, &w.world_ver)
}

// Connection c's world in the App for one post (an event, an answer, a word of its link): true when c is live, the shown one or a
// parked one. A post of a connection that is not live is dropped by its caller. world_leave ends it.
world_enter :: proc(app: ^App, c: ^Conn) -> bool {
	if c == app.conn {   // (nil too: a test's App with no connection takes what it posts)
		if c != nil && app.visiting == c { app.visit_depth += 1 }   // (in a post of its own: its leave must not end the outer one)
		return true
	}
	if c == nil { return false }
	if c.world == nil || app.visiting != nil { return false }   // (not live: a server left)
	world_swap(app, c.world)
	app.visiting = c
	return true
}

// The post is over: a parked world goes back to its connection, with the marks its tab shows. What it asked of the interface
// (a toast, a notification) is dropped: it would act on the shown server.
world_leave :: proc(app: ^App, c: ^Conn) {
	if app.visiting == nil || app.visiting != c { return }
	if app.visit_depth > 0 { app.visit_depth -= 1; return }
	world_marks(app)
	effects_clear(app)
	world_swap(app, c.world)
	app.visiting = nil
}

// What the tab of the connection in the App shows while it is not shown: a wait, a run. A change moves every window.
world_marks :: proc(app: ^App) {
	c := app.conn
	if c == nil { return }
	waiting := len(app.permissions) > 0 || len(app.cx.forms) > 0
	running := false
	for _, busy in app.busy { if busy { running = true; break } }
	if waiting != c.waiting || running != c.running { app.cx.shared_moved = true }
	c.waiting, c.running = waiting, running
}

// The caches made outside the worlds (the sidebar, the palette, the pickers) are made again: their counters move.
@(private = "file")
world_counters :: proc(app: ^App) {
	app.cx.sessions_ver += 1
	app.cx.marks_ver += 1
	app.cx.catalog_version += 1
	app.palette.server.version += 1
}

// The shown world leaves the screen: what only the screen has goes (FEATURE_HIDE), the rest is parked on its connection. The App's
// world is then empty, for world_fresh or world_unpark. No connection shown: nothing to park (what is there was forgotten).
@(private = "file")
world_park :: proc(app: ^App) -> bool {
	c := app.conn
	if c == nil { return false }
	world_hide(app)
	world_marks(app)
	w := new(World)
	world_swap(app, w)
	c.world = w
	return true
}

// A world for a connection just made: nothing read, the home page, its draft.
@(private = "file")
world_fresh :: proc(app: ^App) {
	app.link = .Connecting
	for &pane in app.panes { pane.zone.memory = &app.session_zooms }
	pane := main_pane(app)
	chat_reset(&pane.chat)
	pane.chat.loaded = true
	draft_enter(app, pane)
	world_counters(app)
}

// Parked connection c is shown: its world comes back as it was, up to date, with no request. The conversation goes back to where
// it was read.
world_show :: proc(app: ^App, c: ^Conn) {
	assert(c.world != nil && app.visiting == nil)
	world_park(app)
	w := c.world
	world_swap(app, w)
	free(w)   // (the App's empty world, owning nothing)
	c.world = nil
	world_counters(app)
	pane := main_pane(app)
	if pane.chat.id != "" {
		if !chat_following(pane) && pane.chat.view_msg != "" {
			chat_scroll_event(pane, Scroll_Restore{pane.chat.view_msg, pane.chat.view_dy})
		} else {
			chat_scroll_event(pane, Scroll_Signal.Restore_End)
		}
	}
	live_shown(app, c)
}

// A connection just made becomes the shown one: the shown world is parked, the App gets an empty one.
world_new :: proc(app: ^App, c: ^Conn) {
	if world_park(app) { world_fresh(app) }
	app.conn = c
	app.link = .Connecting
	append(&app.live, c)
	live_shown(app, c)
	live_bound(app)
}

@(private = "file")
live_shown :: proc(app: ^App, c: ^Conn) {
	app.shown_seq += 1
	c.shown_seq = app.shown_seq
	c.waiting, c.running = false, false
}

// The live connection of server i (nil: none).
live_find :: proc(app: ^App, i: int) -> ^Conn {
	for c in app.live { if c.server == i { return c } }
	return nil
}

// Past LIVE_MAX, the connection shown least recently goes.
@(private = "file")
live_bound :: proc(app: ^App) {
	for len(app.live) > LIVE_MAX {
		oldest: ^Conn
		for c in app.live { if c != app.conn && (oldest == nil || c.shown_seq < oldest.shown_seq) { oldest = c } }
		if oldest == nil { return }
		conn_disconnect(app, oldest)
	}
}

// Connection c stops, and its world goes with its forgets; its tab stays. The shown one leaves the App with no connection (Off).
conn_disconnect :: proc(app: ^App, c: ^Conn) {
	for x, i in app.live { if x == c { ordered_remove(&app.live, i); break } }
	conn_stop(c)
	if c == app.conn {
		server_forget(app)   // (app.conn is still c: what must be undone there is asked of it)
		app.conn = nil
		app.link = .Off
	} else if c.world != nil && world_enter(app, c) {
		world_forget(app)
		effects_clear(app)
		world_swap(app, c.world)
		app.visiting = nil
		world_free(c.world)
		c.world = nil
	}
	conn_release(app, c)
}

// What a parked world still owns once forgotten: the panes' own memory.
@(private = "file")
world_free :: proc(w: ^World) {
	for &pane in w.panes {
		c := &pane.chat
		chat_reset(c)
		virtual.arena_destroy(&c.arena)
		ui.text_edit_destroy(&pane.composer.area)
		delete(pane.composer.attachments)
		ui.zoom_zone_destroy(&pane.zone)
	}
	free(w)
}

// The debounced reads of the parked worlds (a session list after its events): due as the shown one's are (deferred_tick). The
// soonest one left, in ms (0: none).
worlds_tick :: proc(app: ^App) -> (soonest: int) {
	now := ui.now_ms()
	for c in app.live {
		for k in WORLD_DUE {
			if c.world == nil { break }
			d := c.world.due[k]
			if d.due_ms == 0 { continue }
			if d.due_ms > now {
				ms := ui.deferred_in_ms(&d)
				soonest = soonest == 0 ? ms : min(soonest, ms)
				continue
			}
			if !world_enter(app, c) { continue }
			due_tick(app, k)
			world_leave(app, c)
		}
	}
	return
}
