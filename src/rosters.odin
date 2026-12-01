// The sidebar's All servers mode (md/features/all-servers.md): a light roster of each server's sessions, kept past a Disconnect,
// and the inbox merged from them.
package tower

import "core:fmt"
import "core:hash"
import "core:math"
import "core:mem/virtual"
import "core:slice"
import "core:strings"
import "gt:config"
import "gt:ui"
import i18n "gt:i18n"

// A session across servers: its server's name, and its id there (an id is unique on its server only).
Session_Ref :: struct { server, id: string }

// What a row of the All servers inbox needs of a session (in its roster's arena).
Roster_Row :: struct {
	id, title, directory, outcome, lazy_id: string,
	key:     u64,   // (its server's name and its id: its row's box is ###ar_<key>, its lazy item ###al_<key>)
	updated: f64,
	light:   Session_Light,
}

// A server's rows, as its world last listed them. In the App, not in a world: it outlives its connection.
Roster :: struct {
	server:   string,          // its server's name (owned)
	arena:    virtual.Arena,
	rows:     []Roster_Row,
	conn:     ^Conn,           // the connection it was made from, and that world's count then (World.world_ver)
	made_ver: u64,
	offline:  bool,            // its server has no live connection, or its link is not up
}

// An offline row's badge, as faint as its title: a badge at full colour read as a row still live.
OFFLINE_BADGE_ALPHA :: 0.45

roster_find :: proc(app: ^App, server: string) -> ^Roster {
	for &r in app.rosters { if r.server == server { return &r } }
	return nil
}

server_index :: proc(app: ^App, name: string) -> int {
	for s, i in app.servers { if s.name == name { return i } }
	return -1
}

// The rosters follow their worlds, after each frame: each world whose count moved is listed again (a parked one entered for
// it), and each roster's link is read. One check per live connection and per roster: nothing in proportion to the sessions
// unless a list changed.
rosters_follow :: proc(app: ^App) {
	if app.visiting != nil { return }
	if app.conn != nil { roster_take(app) }
	for c in app.live {
		if c == app.conn || c.world == nil || !c.world.known.sessions_loaded { continue }
		if r := roster_of_conn(app, c); r != nil && r.conn == c && r.made_ver == c.world.world_ver { continue }
		if !world_enter(app, c) { continue }
		roster_take(app)
		world_leave(app, c)
	}
	for &r in app.rosters {
		offline := !roster_online(app, r.server)
		if offline != r.offline { r.offline = offline; app.rosters_ver += 1 }
	}
}

@(private = "file")
roster_of_conn :: proc(app: ^App, c: ^Conn) -> ^Roster {
	if c.server < 0 || c.server >= len(app.servers) { return nil }
	return roster_find(app, app.servers[c.server].name)
}

@(private = "file")
roster_online :: proc(app: ^App, server: string) -> bool {
	c := live_find(app, server_index(app, server))
	if c == nil { return false }
	if c == app.conn { return app.link == .Online }
	return c.world != nil && c.world.known.link == .Online
}

// The roster of the world in the App, made again if its count moved. A list not loaded (just connected, forgotten) keeps the last.
@(private = "file")
roster_take :: proc(app: ^App) {
	c := app.conn
	if c == nil || !app.sessions_loaded || c.server < 0 || c.server >= len(app.servers) { return }
	name := app.servers[c.server].name
	r := roster_find(app, name)
	if r == nil {
		append(&app.rosters, Roster{server = strings.clone(name)})
		r = &app.rosters[len(app.rosters) - 1]
	}
	if r.conn == c && r.made_ver == app.cx.world_ver { return }
	r.conn, r.made_ver = c, app.cx.world_ver
	a := arena_renew(&r.arena)
	rows := make([dynamic]Roster_Row, 0, len(app.sessions), a)
	for &s in app.sessions {
		if s.parent != "" || s.archived > 0 { continue }
		key := hash.fnv64a(transmute([]u8)fmt.tprintf("%s %s", name, s.id))
		append(&rows, Roster_Row{
			id = strings.clone(s.id, a), title = strings.clone(s.title, a), directory = strings.clone(s.directory, a),
			outcome = strings.clone(s.outcome, a), lazy_id = fmt.aprintf("###al_%x", key, allocator = a), key = key,
			updated = s.updated, light = session_light(app, &s),
		})
	}
	r.rows = rows[:]
	app.rosters_ver += 1
}

// A server removed: its roster goes with it.
roster_forget :: proc(app: ^App, server: string) {
	for &r, i in app.rosters {
		if r.server != server { continue }
		virtual.arena_destroy(&r.arena)
		delete(r.server)
		ordered_remove(&app.rosters, i)
		app.rosters_ver += 1
		return
	}
}

// A row of the merged list: its roster, its row there (and its activity, to sort by).
All_Row :: struct { roster, row: int, updated: f64 }

// The merged list, kept until a roster or the search changes.
All_Kept :: struct {
	arena:    virtual.Arena,
	made:     bool,
	ver:      u64,       // App.rosters_ver it was made at
	query:    string,    // (arena)
	rows:     []All_Row,
	sections: []Side_Section,   // (items: indices into rows)
	computed: int,              // times it was made (tests)
}

// What needs the person first, as the Inbox deals it. An offline row is with the rest: what it showed is not known any more.
@(private = "file")
row_class :: proc(r: ^Roster, row: ^Roster_Row) -> Inbox_Class {
	if r.offline { return .Rest }
	switch row.light {
	case .Waits:                  return .Waiting
	case .Running, .Background:   return .Running
	case .Unseen:                 return .Finished
	case .Rest:
	}
	return .Rest
}

// The rows and sections of the All servers inbox, made again only when a roster or the search changed.
all_view :: proc(app: ^App, query: string) -> (rows: []All_Row, sections: []Side_Section) {
	k := &app.sidebar.all
	if k.made && k.ver == app.rosters_ver && k.query == query { return k.rows, k.sections }
	a := arena_renew(&k.arena)
	k.made, k.ver, k.query = true, app.rosters_ver, strings.clone(query, a)
	k.computed += 1
	lower := strings.to_lower(query, context.temp_allocator)
	searching := strings.trim_space(lower) != ""
	list := make([dynamic]All_Row, a)
	for &r, ri in app.rosters {
		label := i18n.tr(r.server)
		for &row, i in r.rows {
			if searching && !config.words_match(lower, row.title, row.id, row.directory, label) { continue }
			append(&list, All_Row{ri, i, row.updated})
		}
	}
	slice.stable_sort_by(list[:], proc(x, y: All_Row) -> bool { return x.updated > y.updated })
	k.rows = list[:]
	dealt: [Inbox_Class][dynamic]int
	for c in Inbox_Class { dealt[c] = make([dynamic]int, a) }
	for x, i in k.rows {
		r := &app.rosters[x.roster]
		append(&dealt[row_class(r, &r.rows[x.row])], i)
	}
	secs := make([dynamic]Side_Section, a)
	for c in Inbox_Class {
		if len(dealt[c]) == 0 { continue }
		key := hash.fnv64a(transmute([]u8)fmt.tprintf("all:%v", c))
		append(&secs, Side_Section{key = key, lazy_id = fmt.aprintf("###alg%d", key, allocator = a), title = INBOX_TITLES[c], items = dealt[c]})
	}
	k.sections = secs[:]
	return k.rows, k.sections
}

// A session of any server shown: its server first (a live one at once; another connects, and its list opens the session).
session_ref_open :: proc(app: ^App, ref: Session_Ref) {
	i := server_index(app, ref.server)
	if i < 0 { return }
	if i == app.server && app.conn != nil { open_root(app, ref.id); return }
	if live := live_find(app, i); live != nil {
		server_connect(app, i)
		open_root(app, ref.id)
		return
	}
	open_next_clear(app)
	app.open_next = {strings.clone(ref.server), strings.clone(ref.id)}
	server_connect(app, i)
}

open_next_clear :: proc(app: ^App) {
	delete(app.open_next.server); delete(app.open_next.id)
	app.open_next = {}
}

// A world just made for server `i`: the session a row asked for opens when its list comes (sessions_load, as a server found again).
open_next_take :: proc(app: ^App, i: int) {
	if app.open_next.id == "" || app.servers[i].name != app.open_next.server { return }
	reopen_clear(app)
	app.cx.reopen = {id = app.open_next.id, bottom = true}
	delete(app.open_next.server)
	app.open_next = {}
}

// The All servers inbox in the sidebar (sessions_list's place in this mode), drawn from what all_view keeps.
all_list :: proc(app: ^App, em: f32) {
	rows, sections := all_view(app, ui.line_edit_string(&app.sidebar.search))
	now := now_epoch_ms()
	ui.space(ui.SPACE_2)
	ui.next({width = ui.fill(), height = ui.children_sum(), axis = .Y})
	if ui.column(id = "###all_rows") {
		lz := ui.lazy_begin()
		gap := false
		for &sec in sections {
			folded := app.sidebar.folded[sec.key] or_else false
			if ui.lazy_item(lz, sec.lazy_id) {
				if gap { ui.space(ui.SPACE_2) }
				inbox_header(app, &sec, folded, em)
			}
			gap = !folded
			if folded { continue }
			for i in sec.items {
				r := &app.rosters[rows[i].roster]
				row := &r.rows[rows[i].row]
				if ui.lazy_item(lz, row.lazy_id) { all_item(app, r, row, em, now) }
			}
		}
	}
}

// A row of another server, or of this one: as an Inbox row (its badge, its lamp, its title, its folder and its age), its server
// named before its folder. Offline: the same height and place, the title dimmed, "offline" said, no lamp.
@(private = "file")
all_item :: proc(app: ^App, r: ^Roster, row: ^Roster_Row, em: f32, now: f64) {
	pane := main_pane(app)
	selected := app.conn != nil && r.server == server_name(app) && row.id == pane.chat.id
	ui.next({width = ui.fill(), height = ui.px(math.round(em * SIDE_INBOX_ROW_EM)), axis = .X, cross = .Center})
	if ui.row(.Center, id = fmt.tprintf("###ar_%x", row.key)) {
		ui.spacer(ui.px(em * ui.SPACE_2))
		ui.next({width = ui.fill(), height = ui.pct(1), axis = .X, cross = .Center, bg = selected ? session_ground() : nil})
		b := chosen_box({.Clickable, .Focusable}, "###item", selected, .Nav)
		d := ui.frame_new(Item_Draw)
		d.selected = selected
		b.custom = item_draw
		b.custom_user = d
		if ui.signal(b).clicked { session_ref_open(app, {r.server, row.id}) }
		if ui.parent(b) {
			ui.spacer(ui.px(em * ui.SPACE_4))
			letter_badge(app, row.id, row.title, math.round(em * SESSION_BADGE_INBOX_EM), r.offline ? OFFLINE_BADGE_ALPHA : 1)
			ui.space(ui.ICON_GAP)
			if !r.offline && row.light != .Rest {
				session_light_lamp(&Session_Info{outcome = row.outcome}, row.light, em)
				ui.space(ui.SPACE_1)
			}
			title := row.title != "" ? row.title : i18n.tr("Untitled")
			tcol := r.offline ? ui.theme_color("faint text") : ui.theme_color("soft text")
			if selected { tcol = inked(b, ui.theme_color("bright text")) }
			quiet := selected ? inked(b, ui.theme_color("weak text")) : ui.theme_color("faint text")
			ui.next({width = ui.fill(), height = ui.pct(1), axis = .Y})
			if ui.column(id = "###words") {
				ui.spacer(ui.fill())
				text_found("t", title, ui.line_edit_string(&app.sidebar.search), tcol, ui.Style_Mod{font_size = math.round(em * FS_LABEL), height = ui.px(math.round(em * 1.3))}, ui.fill())
				where_ := row.directory != "" ? base_name(row.directory) : i18n.tr("(no folder)")
				line := r.offline ? fmt.tprintf("%s · %s · %s", i18n.tr(r.server), i18n.tr("offline"), where_) : fmt.tprintf("%s · %s", i18n.tr(r.server), where_)
				text("p", ellipsize(line, SIDE_PROJECT_CHARS), quiet, ui.Style_Mod{font_size = math.round(em * FS_CAPTION), height = ui.px(math.round(em * 1.1))}, ui.fill())
				ui.spacer(ui.fill())
			}
			ui.space(ui.SPACE_2)
			text("a", age_text(now, row.updated), quiet, ui.Style_Mod{font = app.mono, font_size = math.round(em * FS_CAPTION)})
			ui.space(ui.SPACE_3)
		}
		ui.space(ui.SPACE_2)
	}
}
