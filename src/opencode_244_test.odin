package tower

// What opencode 2.4.3 and 2.4.4 changed and Tower follows: "Always" only when the server can keep it (permission-always.md);
// an archived session stays archived when a prompt goes to it (pinned-sessions.md); a session's id opens it on whichever
// server has it (session-jump.md); Regenerate the title in the session's menu (context-menus.md).

import "base:runtime"
import "core:fmt"
import "core:strings"
import "core:testing"
import "gt:ui"
import store "gt:store"
import session "gt:testkit/session"
import "gt:testkit/unwatched"

// A request without a save list (2.4.4: the policy experimental.permission.save denies it) has no "Always": not on its card,
// and an "always" sent anyway goes nowhere. A request with one has it.
@(test)
always_shows_only_when_the_request_can_be_saved :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		bench_event(app, `{"type":"permission.asked","data":{"request":{"id":"p1","sessionID":"` + BENCH_CHAT_ID + `","action":"bash","resources":["git push"]}}}`)
		session.frames(s, 3)
		card := session.find(s, "perm_p1")
		if !testing.expect(t, card != nil, "the card") { return }
		testing.expect(t, session.find(s, "once", within = card) != nil, "Allow once")
		testing.expect(t, session.find(s, "always", within = card) == nil, "no Always: the server keeps no rule for it")
		testing.expect(t, !app.permissions[0].savable)
		session.wait_idle(s)
		session.save_png(s, "permission_without_always.png")
		reply_permission(app, &app.permissions[0], "always")
		testing.expect(t, !app.permissions[0].replying, "nothing sent: its buttons stay")

		bench_event(app, `{"type":"permission.replied","data":{"id":"p1"}}`)
		bench_event(app, `{"type":"permission.asked","data":{"request":{"id":"p2","sessionID":"` + BENCH_CHAT_ID + `","action":"bash","resources":["git push"],"save":["git push *"]}}}`)
		session.frames(s, 3)
		card = session.find(s, "perm_p2")
		if !testing.expect(t, card != nil, "the second card") { return }
		testing.expect(t, session.find(s, "always", within = card) != nil, "Always: the server keeps git push *")
		session.save_png(s, "permission_with_always.png")
		session.click(s, "always")
		session.frames(s, 2)
		testing.expect(t, app.permissions[0].replying, "its answer is on its way")
	})
}

// A prompt sent to an archived session: the prompt goes, the session stays in Archived. Nothing brings it back but the
// server's session.unarchived (a person's act).
@(test)
a_prompt_to_an_archived_session_leaves_it_archived :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := bench_new()
	append(&app.sessions, Session_Info{id = "s1", title = "One", archived = 3})
	sessions_changed(app)
	open_chat(app, "s1")
	bench_clear(app)
	outgoing_composer(app, main_pane(app), "go on", "")
	testing.expect_value(t, bench_count(.Prompt), 1)
	testing.expect_value(t, bench_count(.Action), 0)
	testing.expect(t, session_is_archived(app, "s1"), "still archived")
	bench_event(app, `{"type":"session.unarchived","created":9,"data":{"sessionID":"s1"}}`)
	testing.expect(t, !session_is_archived(app, "s1"), "the server's word brings it back")
	clear(&app.sessions)
	sessions_changed(app)
}

// Two servers, A and B, each live with its list; B shown, A parked.
@(private = "file")
jump_servers :: proc(t: ^testing.T) -> (app: ^App, a, b: ^Conn) {
	app = bench_new()
	append(&app.servers, Server{name = strings.clone("A")}, Server{name = strings.clone("B")})
	a = app.conn
	a.server = 0
	append(&app.live, a)
	refresh_sessions(app)
	bench_answer(app, bench_take(t, .Sessions), 200, `{"data":[{"id":"ses_a1","time":{"updated":300}}]}`)
	b = bench_conn(app)
	b.server = 1
	world_new(app, b)
	app.server = 1
	app.link = .Online
	refresh_sessions(app)
	bench_answer(app, bench_take(t, .Sessions), 200, `{"data":[{"id":"ses_b1","time":{"updated":200}}]}`)
	rosters_follow(app)
	bench_clear(app)
	return
}

// The id is in the roster of the server not shown: that server is shown and the session opens, with no request.
@(test)
a_session_id_of_another_servers_roster_opens_there :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app, a, _ := jump_servers(t)
	session_jump(app, "ses_a1")
	nav_apply(app)
	testing.expect_value(t, bench_count(.Session_Find), 0)
	testing.expect_value(t, app.conn, a)
	testing.expect_value(t, main_pane(app).chat.id, "ses_a1")
}

// An id that no list holds (an archived or an old session, a sub-agent): each live server is asked; the one that has it is
// shown and the session opens, though its answer came in its parked world.
@(test)
a_session_id_that_no_list_holds_is_asked_of_every_live_server :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app, a, b := jump_servers(t)
	session_jump(app, "ses_old")
	testing.expect_value(t, bench_count(.Session_Find), 2)
	first, second := bench_take(t, .Session_Find), bench_take(t, .Session_Find)
	from_a := first.conn == a ? first : second
	from_b := first.conn == a ? second : first
	testing.expect_value(t, from_a.path, "/api/session/ses_old")
	bench_answer(app, from_b, 404, `{"message":"not found"}`)
	bench_answer(app, from_a, 200, `{"data":{"id":"ses_old","title":"Old"}}`)
	testing.expect_value(t, app.conn, b)   // (not in the answer's visit: at the end of the frame)
	session_jump_follow(app)
	nav_apply(app)
	testing.expect_value(t, app.conn, a)
	testing.expect_value(t, main_pane(app).chat.id, "ses_old")
	testing.expect_value(t, app.jump.id, "")
}

// No server has it: one toast, once every answer came.
@(test)
a_session_id_that_no_server_has_says_so_once :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app, _, _ := jump_servers(t)
	session_jump(app, "ses_none")
	first, second := bench_take(t, .Session_Find), bench_take(t, .Session_Find)
	bench_answer(app, first, 404, `{"message":"not found"}`)
	session_jump_follow(app)
	testing.expect_value(t, len(app.cx.effects), 0)
	bench_lost(app, second)
	clear(&app.cx.effects)   // (the failures say nothing of their own)
	session_jump_follow(app)
	testing.expect_value(t, len(app.cx.effects), 1)
	if len(app.cx.effects) == 1 {
		e, _ := app.cx.effects[0].(Effect_Toast)
		testing.expect(t, strings.contains(e.text, "ses_none"), e.text)
	}
	testing.expect_value(t, app.jump.id, "")
}

// What is an id: a ses_ word, or the opencode:// link to one; and a link in a message is the same jump, which keeps Back
// on the shown server.
@(test)
a_session_link_is_an_id_or_its_opencode_link :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	testing.expect_value(t, session_id_of("  ses_01HZabc "), "ses_01HZabc")
	testing.expect_value(t, session_id_of("opencode://session/ses_01HZabc"), "ses_01HZabc")
	testing.expect_value(t, session_id_of("opencode://session/ses_01HZabc/"), "ses_01HZabc")
	testing.expect_value(t, session_id_of("ses_"), "")
	testing.expect_value(t, session_id_of("ses_a b"), "")
	testing.expect_value(t, session_id_of("fix the session"), "")
	runs := make([dynamic]ui.Rich_Run, context.temp_allocator)
	ui.rich_links("open opencode://session/ses_x1 now", {}, &runs)
	link := ""
	for r in runs { if r.link != "" { link = r.link } }
	testing.expect_value(t, link, "opencode://session/ses_x1")
	app, _, _ := jump_servers(t)
	the_app = app
	link_open("opencode://session/ses_b1")
	testing.expect(t, len(app.nav.steps) == 1 && app.nav.steps[0].kind == .Drill && app.nav.steps[0].id == "ses_b1", "on the shown server: Back comes back")
}

// In the palette, a pasted opencode:// link to a session is one row first, its id; Enter opens the session. A query that
// is no id has no such row.
@(test)
a_session_id_pasted_in_the_palette_opens_it :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		palette_up(s, app)
		palette_type(s, app, "frame pacing")
		testing.expect_value(t, palette_row_of(app, &app.palette.jump, "ses_7"), -1)
		palette_type(s, app, "opencode://session/ses_7")
		testing.expect_value(t, palette_row_of(app, &app.palette.jump, "ses_7"), 0)
		session.wait_idle(s)
		session.save_png(s, "palette_session_id.png")
		session.key(s, .Return)
		session.wait_until(s, proc(s: ^session.Session) -> bool { return main_pane((^App)(s.user)).chat.id == "ses_7" }, "the session open")
		testing.expect(t, !palette_shown(app), "the palette closed")
	})
}

// The session's menu offers Regenerate the title under Rename: an empty title, which the server writes from the
// conversation.
@(test)
the_session_menu_regenerates_the_title :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		c := bench_conn(app)
		app.conn = c
		append(&app.live, c)
		session.frames(s, 3)
		id := app.sessions[0].id
		row := session.find(s, fmt.tprintf("r_%s", id))
		if !testing.expect(t, row != nil, "the row") { return }
		session.click_at(s, session.center(row), .Right)
		session.frames(s, 3)
		item := session.find_text(s, "Regenerate the title")
		if !testing.expect(t, item != nil, "the item") { return }
		session.save_png(s, "session_menu_regenerate_title.png")
		session.click_at(s, session.center(item))
		session.frames(s, 2)
		r := bench_take(t, .Action)
		testing.expect_value(t, r.method, "PATCH")
		testing.expect_value(t, r.path, fmt.tprintf("/api/session/%s", id))
		testing.expect_value(t, r.body, `{"title":""}`)
	})
}

// A hidden server's line in servers.txt keeps what it was, behind its mark; each kind reads back hidden.
@(test)
a_hidden_servers_line_reads_back_hidden :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	for s in ([]Server{{name = "Work", url = "http://host:4096", field = "sealed", hidden = true}, {name = "Agy", command = "agy acp", folder = "/code", hidden = true}, {name = "This computer", local = true, hidden = true}, {name = "Lab", url = "http://lab:4096"}}) {
		value := server_entry_value(s, context.temp_allocator)
		testing.expect_value(t, strings.has_prefix(value, "hidden\t"), s.hidden)
		back := server_entry_read(s.name, value)
		defer server_free(back)
		testing.expect_value(t, back.hidden, s.hidden)
		testing.expect_value(t, back.url, s.url)
		testing.expect_value(t, back.field, s.field)
		testing.expect_value(t, back.command, s.command)
		testing.expect_value(t, back.local, s.local)
	}
}

// Hide in a tab's menu: the tab goes, the server is kept in servers.txt, hidden; the last server that shows cannot be
// hidden. The chevron menu's Hidden servers shows it again, connected.
@(test)
a_hidden_server_leaves_the_tabs_and_comes_back_from_the_menu :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		append(&app.servers, Server{name = strings.clone("Work"), url = strings.clone("http://work:4096")}, Server{name = strings.clone("Lab"), url = strings.clone("http://lab:4096")})
		session.frames(s, 3)
		session.click(s, "srv_tab_1", .Right)
		session.frames(s, 2)
		hide := session.find_text(s, "Hide")
		if !testing.expect(t, hide != nil, "Hide in the tab's menu") { return }
		session.click_at(s, session.center(hide))
		session.frames(s, 3)
		testing.expect(t, app.servers[1].hidden, "Work hidden")
		testing.expect(t, session.find(s, "srv_tab_2") == nil, "two tabs left")
		testing.expect(t, session.find_text(s, "Work") == nil, "no tab says Work")
		vis := servers_visible(app)
		testing.expect(t, len(vis) == 2 && vis[1] == 2, "Lab's tab is the second")
		session.wait_until(s, proc(s: ^session.Session) -> bool {
			for e in store.list(&(^App)(s.user).stores.servers) { if e.key == "Work" { return strings.has_prefix(e.value, "hidden\t") } }
			return false
		}, "servers.txt keeps it, hidden")
		session.save_png(s, "server_hidden_tabs.png")
		// (Lab hidden too: This computer is the last that shows)
		server_hide(app, 2, true)
		testing.expect(t, !server_hideable(app, 0), "the last tab stays")
		session.click(s, "srv_menu")
		session.frames(s, 2)
		sub := session.find_text(s, "Hidden servers")
		if !testing.expect(t, sub != nil, "the submenu") { return }
		session.click_at(s, session.center(sub))
		session.frames(s, 3)
		session.save_png(s, "server_hidden_menu.png")
		work := session.find_text(s, "Work")
		if !testing.expect(t, work != nil, "Work under it") { return }
		session.click_at(s, session.center(work))
		session.frames(s, 3)
		testing.expect(t, !app.servers[1].hidden, "shown again")
		testing.expect_value(t, app.server, 1)
		testing.expect(t, session.find(s, "srv_tab_1") != nil, "its tab back")
	})
}
