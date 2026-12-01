package tower

// Tower's panels on the toolkit's debug window (src/md/features/debug-panels.md): Ctrl+Alt+Shift+D in every build with
// the devtools. A panel runs only while its tab shows or a tool asks; what needs a pass over the data is kept by the
// version it was made at, and the plots are sampled once a second by the main window's after_frame.

import "core:fmt"
import "core:strings"
import "core:sync"
import "core:time"
import "gt:config"
import "gt:debug"
import host "gt:host"
import "gt:timefmt"
import "gt:ui"
import update "gt:update"

// The panels, in the order of their tabs (the test builds each).
DEBUG_PANEL_NAMES :: [?]string{"Connection", "Sessions", "Swarm", "Caches", "Updates", "Feature flags"}

// The preferences worth flipping live: their names are their labels, so a tool sets "Feature flags/advanced.fps".
@(private = "file")
DEBUG_FLAGS :: [?]string{
	"advanced.experimental", "advanced.fps", "browser.tools", "conversation.prompt_rail", "conversation.expand_tools",
	"conversation.follow", "swarm.hide_finished",
}

// The samples the plots show: a minute, one a second.
@(private = "file")
DEBUG_SAMPLES :: 60
@(private = "file")
DEBUG_SAMPLE_EVERY :: time.Second

// Auto's view of one layout kind: the zoom that shows the whole tree, and whether it reads at that zoom.
@(private = "file")
Debug_Score :: struct { zoom: f32, whole: bool }

@(private = "file")
DEBUG_SCORED :: [4]Swarm_Layout{.Right, .Down, .Radial, .Grid}

// What the panels keep between their runs. One App per interface thread, as the_app.
@(private = "file")
Debug_Kept :: struct {
	after_next:    proc(h: ^host.Host),   // the main window's after_frame before the wrap
	sample_at:     time.Tick,
	events_seen:   u64,
	events_rate:   ui.Value_History(DEBUG_SAMPLES),
	in_flight:     ui.Value_History(DEBUG_SAMPLES),
	update_serial: int,
	update_at:     f64,                   // epoch ms of the updater's last change of state seen (0: none)
	parts:         int,                   // the parts of the conversation shown, at parts_changes and parts_gen
	parts_changes, parts_gen: u64,
	parts_made:    bool,
	scores:        [len(DEBUG_SCORED)]Debug_Score,   // at scores_of (Swarm_Kept.computed)
	scores_of:     int,
	rebuild_ms:    f64,                   // the last Rebuild's time (0: none yet)
}

@(thread_local, private = "file")
kept: Debug_Kept

// Once, after main_window_adopt: the panels on the main window, which gives it the debug surface and its key.
debug_panels_start :: proc(app: ^App) {
	when debug.ENABLED {
		kept = {scores_of = -1}
		s := &app.state
		debug.panel(s, "Connection", debug_connection, app)
		debug.panel(s, "Sessions", debug_sessions, app)
		debug.panel(s, "Swarm", debug_swarm, app)
		debug.panel(s, "Caches", debug_caches, app)
		debug.panel(s, "Updates", debug_updates, app)
		debug.panel(s, "Feature flags", debug_flags, app)
		kept.after_next = app.window.after_frame
		app.window.after_frame = debug_after_frame
		kept.sample_at = time.tick_now()
		kept.events_seen = app.cx.events_run
	}
}

// (a plot needs its history while nobody looks: one comparison a frame, a sample a second)
@(private = "file")
debug_after_frame :: proc(h: ^host.Host) {
	app := (^App)(h.user)
	if app.updates.serial != kept.update_serial {
		kept.update_serial = app.updates.serial
		kept.update_at = now_epoch_ms()
	}
	if since := time.tick_since(kept.sample_at); since >= DEBUG_SAMPLE_EVERY {
		s := time.duration_seconds(since)
		ui.value_history_push(&kept.events_rate, f32(f64(app.cx.events_run - kept.events_seen) / s))
		ui.value_history_push(&kept.in_flight, f32(sync.atomic_load(&app.pending)))
		kept.events_seen = app.cx.events_run
		kept.sample_at = time.tick_now()
	}
	if kept.after_next != nil { kept.after_next(h) }
}

@(private = "file")
debug_connection :: proc(app: ^App) {
	if app.server >= 0 && app.server < len(app.servers) {
		sv := app.servers[app.server]
		debug.watch("name", sv.name)
		if sv.command != "" {
			debug.watch("kind", "ACP agent")
			debug.watch("command", sv.command)
		} else {
			debug.watch("kind", sv.local ? "opencode server (this computer)" : "opencode server")
			debug.watch("url", sv.url)
		}
	} else {
		debug.note("No server chosen.")
	}
	debug.watch("link", app.link)
	debug.watch("server version", app.server_version)
	debug.plot("events/s", &kept.events_rate)
	debug.plot("requests in flight", &kept.in_flight)
	debug.watch("events applied", app.cx.events_run)
	debug.watch("refused by caps", app.cx.refused)
	if app.cx.refused > 0 { debug.watch("last refused", app.cx.refused_last) }
	if debug.section("Capabilities", open = false) {
		if app.conn == nil {
			debug.note("No connection: nothing is hidden.")
		} else {
			for cap in Backend_Cap { debug.value(fmt.tprint(cap), cap in app.conn.caps) }
		}
	}
	if debug.act("Drop the connection") { stream_down(app, 0) }
	if debug.act("Reconnect") { server_connect(app, app.server, again = true) }
}

@(private = "file")
debug_sessions :: proc(app: ^App) {
	debug.watch("loaded", len(app.sessions))
	debug.watch("running", len(app.busy))
	debug.watch("waiting", len(sessions_waiting(app)))
	debug.watch("pinned", len(app.pins.ids))
	c := &main_pane(app).chat
	debug.watch("shown", c.id == "" ? "(home)" : c.id)
	if debug.act("Copy id") && c.id != "" { clip_set(c.id) }
	// (the parts are counted again only when the conversation changed)
	if !kept.parts_made || kept.parts_changes != c.changes || kept.parts_gen != c.gen {
		kept.parts = 0
		for &m in c.messages { kept.parts += len(m.parts) }
		kept.parts_changes, kept.parts_gen, kept.parts_made = c.changes, c.gen, true
	}
	debug.watch("messages", len(c.messages))
	debug.watch("parts", kept.parts)
}

@(private = "file")
debug_swarm :: proc(app: ^App) {
	sv := &app.swarm
	k := &sv.kept
	debug.watch("open", sv.open)
	debug.watch("nodes", len(k.nodes))
	debug.watch("links", len(k.links))
	debug.watch("hidden", k.hidden)
	level := app.prefs.swarm_level
	if debug.choice("level", &level) { pref_set(app, "swarm.level", SWARM_LEVEL_WORDS[level]) }
	layout := app.prefs.swarm_layout
	if debug.choice("layout", &layout) { pref_set(app, "swarm.layout", SWARM_LAYOUT_WORDS[layout]) }
	debug.watch("layout made", k.layout)
	// (Auto's reasons: each kind's zoom of the whole tree; the first that reads whole wins, in this order)
	if debug.section("Auto") {
		debug_scores(k)
		for kind, i in DEBUG_SCORED {
			sc := kept.scores[i]
			debug.watch(SWARM_LAYOUT_WORDS[kind], fmt.tprintf("zoom %.2f%s", sc.zoom, sc.whole ? ", whole" : ""))
		}
		debug.watch("reads whole from", SWARM_ZOOM_LEAST)
	}
	debug.watch("times made", k.computed)
	debug.watch("last rebuild ms", kept.rebuild_ms)
	if debug.act("Rebuild") {
		if k.made {
			k.at = {}   // (nothing matches: the next sync makes it all again, its places kept)
			start := time.tick_now()
			swarm_sync(app, k.em, k.look)
			kept.rebuild_ms = time.duration_milliseconds(time.tick_since(start))
		}
	}
	if debug.act("Fit") {
		sv.fit_due = true
		host.host_settle(&app.window)
	}
}

// Each kind's zoom of the whole tree, as swarm_auto measures it: made again only when the swarm is.
@(private = "file")
debug_scores :: proc(k: ^Swarm_Kept) {
	if kept.scores_of == k.computed { return }
	kept.scores_of = k.computed
	kept.scores = {}
	n := len(k.model.nodes)
	if n == 0 { return }
	room := k.at.room
	w, h := k.em * SWARM_NODE_W_EM, swarm_node_h(k.em)
	inner := [2]f32{max(room.x - 2 * SWARM_FIT_MARGIN, 1), max(room.y - 2 * SWARM_FIT_MARGIN, 1)}
	tmp := make([][2]f32, n, context.temp_allocator)
	for kind, i in DEBUG_SCORED {
		swarm_layout(&k.model, kind, k.em, room, tmp)
		size := [2]f32{w, h}
		for p in tmp { size = {max(size.x, p.x + w), max(size.y, p.y + h)} }
		z := min(1, inner.x / size.x, inner.y / size.y)
		kept.scores[i] = {z, z >= SWARM_ZOOM_LEAST}
	}
}

@(private = "file")
debug_caches :: proc(app: ^App) {
	if debug.section("Pictures") {
		c := &app.pictures
		debug.watch("entries", len(c.pictures))
		debug.watch("bytes", timefmt.size(i64(c.held)))
		debug.watch("budget", timefmt.size(i64(c.o.budget_bytes)))
		debug.watch("queued", len(c.queue))
		debug.watch("decoding", c.decoding)
	}
	if debug.section("Thumbnails") {
		th := &app.server_files.thumbs
		debug.watch("workers started", th.started)
		debug.watch("in flight", len(th.jobs))
	}
	if debug.section("Media") {
		l := &main_pane(app).chat.media
		debug.watch("items", len(l.items))
		for n, kind in l.counts { debug.watch(fmt.tprint(kind), n) }
		debug.watch("times made", l.builds)
	}
}

@(private = "file")
debug_updates :: proc(app: ^App) {
	u := &app.updates
	debug.watch("channel", u.channel == "" ? "(none)" : u.channel)
	folder := u.folder
	if folder == "" { for ch in u.options.channels { if ch.name == u.channel { folder = ch.folder } } }
	debug.watch("manifest", strings.concatenate({folder, update.manifest_name(update.PLATFORM, u.channel, context.temp_allocator)}, context.temp_allocator))
	if u.updater == nil {
		debug.note("The updater is not started.")
		return
	}
	debug.watch("state", update.status_words(update.status(u.updater)))
	debug.watch("last change", kept.update_at == 0 ? "none seen" : fmt.tprintf("%.0f s ago", (now_epoch_ms() - kept.update_at) / 1000))
	if debug.act("Check now") { update.check_now(u.updater) }
}

@(private = "file")
debug_flags :: proc(app: ^App) {
	for name in DEBUG_FLAGS {
		on := config.bool_of(&app.cfg_prefs, name)
		if debug.toggle(name, &on) { pref_set(app, name, on ? "true" : "false") }
	}
}
