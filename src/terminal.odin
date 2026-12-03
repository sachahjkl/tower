// The Terminal panel: shells of the server (its PTYs), wherever the server runs, shown and typed in here. Emulation is libghostty-vt's
// (gt:vt): the bytes of a PTY go in, the grid comes out, and the keys go through its encoders, so that what programs ask of a terminal
// is answered as Ghostty answers it. The grid on the screen is the toolkit's widget (gt:term), its source the emulation's
// (vt.source), with the size it rests at told to the server from here.
//
// A shell is a view (TERMINAL_VIEW, an instance per shell, named by the server's id): at first a tab along the bottom of the
// conversation, moved, stacked, split, floated, put in a window of its own and closed like any view. The instance "" is what
// stands there while there is no shell yet: the reading of the list, a failure and its Try again.
//
// A thread per shell owns its WebSocket: it reads, posts what comes, and sends what waits in the shell's outbox between two reads. The
// interface only ever puts bytes in that box: it never waits for the network, whatever the shell does. A shell reads the input of the
// window it is built in: its keys are taken out of that window's events before the interface sees them (term_events, the input
// hook of the main window and of the views' windows): Ctrl+K belongs to the shell there, and Escape does not stop a run.
// Ctrl+Shift+C and V copy and paste. A shell outlives the program and a lost socket: it is found again when the panel opens, its output replayed by the
// server, and a socket that drops is opened again where it stopped. A shell lives on one server: Term.server is the connection everything
// about it goes by, and leaving that server leaves its shells running there (terminals_forget).
package tower

import host "gt:host"
import tk_json "gt:json"
import "core:encoding/json"
import "core:fmt"
import tk_http "gt:http"
import "core:math"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"
import "gt:draw"
import "gt:platform"
import "gt:term"
import "gt:ui"
import vt "gt:vt"
import lucide "gt:lucide"
import remote "gt:remote"
import i18n "gt:i18n"

// In the program, which is one file: the licence asks to go with the code.
GHOSTTY_LICENSE :: #load("../assets/GHOSTTY-LICENSE.txt", string)

// Where a shell's socket stands. Only its thread moves it, by term_news.
Term_Link :: enum u8 {
	Connecting,   // the first socket is on its way: what is typed waits in the outbox
	Attached,
	Lost,         // the socket went and the shell may run on: its thread tries again (Term.given_up: it stopped trying)
	Closed,       // the server says the shell is over
}

// What a shell's thread shares with the interface. (Never freed: a thread may still look at it after the shell is gone, and it is small.)
Term_Conn :: struct {
	stop:   bool,
	renew:  bool,          // (atomic) the socket may be dead without knowing it: opened again, from the cursor
	lock:   sync.Mutex,
	out:    [dynamic]u8,   // what goes to the shell
	cursor: i64,           // how far its output was read, as the server counts: where the next socket starts (the thread's while it runs)
}

Term :: struct {
	id, title, dir: string,   // (owned)
	server: ^Conn,            // the server it lives on: what is asked about it goes there
	app:    ^App,             // what its size is told through (nil: an output's grid, no shell to tell)
	link:   Term_Link,
	given_up: bool,           // Lost, and its thread is over: a click, or the server coming back, starts another
	// The grid on the screen: what is drawn, selected, typed, scrolled and zoomed (gt:term). Its source is the emulation
	// below (term_source); its read_only is a command's output (output_view.odin): the keys that are not for reading are
	// the program's.
	view:      term.View,
	emulation: ^vt.Terminal,   // (nil: the library refused)
	conn:   ^Term_Conn,
	size_sent, size_asked: [2]u16,   // what the server was last told, what is on its way
	size_flying: bool,         // one at a time: the size that goes next is the last one
	told_ms:  f64,             // when the shell took a size: what it paints then comes in pieces (0: nothing is awaited)
	fed_ms:   f64,             // when it last wrote
	asked_ms: f64,             // when the size on its way left (0: none is)
	shown:  bool,              // its view was built in this frame, and seen (term_shown_reset at the main window's build)
	built_in: ^ui.State,       // the window's State its last build ran in: the main one's input goes to it by term_events
}

// The user asked for a shell to have the keyboard. It takes it when it is there, unless the focus went elsewhere meanwhile: an answer
// does not move the keyboard by itself. (`term` nil: the next shell, the one on its way.)
Term_Focus_Ask :: struct { on: bool, term: ^Term, from: ui.Key }

Terminals :: struct {
	open:    bool,             // the shells have their views (hidden: they run on, closed)
	read:    remote.Remote,           // the list of the server's shells
	made:    remote.Remote,           // a new shell on its way
	make_after: bool,          // one was asked for while the list was read: what it says comes first
	list:    [dynamic]^Term,
	gone:    [dynamic]^Term,   // closed in this frame: what was built for them is still to be drawn (terminals_reap)
	last:     ^Term,           // the last shell that had the keyboard: it comes in front when the shells are shown
	replaces: ^Term,           // a shell restarted: the new one takes its place
	close_due: ^Term,          // a shell to close once the frame is built
	waiting_built: bool,       // what stands there while there is no shell was built in the last frame
	focused: ^Term,            // has the keyboard, in its last build (its grid has the focus of its window)
	ask:     Term_Focus_Ask,
	pressed: ^Term,            // a button is held on its grid (Term.view.press): the pointer goes to it until it is let go
	menu_for: ^Term,           // a right click asked for its menu (at menu_at): its next build opens it
	menu_at:  [2]f32,
}

@(private = "file")
term_path :: proc(t: ^Term, tail := "") -> string {
	q := location_query(t.dir)
	return fmt.tprintf("/api/pty/%s%s%s%s", tk_http.component_encode(t.id, context.temp_allocator), tail, q != "" ? "?" : "", q)
}

// The emulation of a shell, connected to nothing yet.
term_new :: proc(id, title, dir: string, cols: u16 = TERM_COLS, rows: u16 = TERM_ROWS) -> ^Term {
	t := new(Term)
	t.id, t.title, t.dir = strings.clone(id), strings.clone(title), strings.clone(dir)
	heard := vt.Callbacks{
		user  = t,
		// (what a program asks of the terminal is answered to it, device status, modes: it would wait for ever otherwise)
		send  = proc(user: rawptr, bytes: string) { term_send((^Term)(user), bytes) },
		title = term_title_changed,
	}
	t.emulation = vt.create(int(cols), int(rows), heard, term_colours(), TERM_SCROLLBACK_LINES)
	term.init(&t.view, term_source(t), int(cols), int(rows))
	return t
}

// The grid's own background and text, the theme's, and the 16 colours a program asks for by number: the theme's hues (as
// the code's and the diffs' are). The cube and the greys after them are made between the background and the text
// (vt.palette_of): Ghostty's own were a console's, the same in every theme.
term_colours :: proc() -> vt.Colours {
	c := theme_colors()
	h := c.hues   // (accent, blue, purple, green, yellow, red, cyan, rose)
	named := [16]u32{
		c.steps[4], h[5], h[3], h[4], h[1], h[2], h[6], c.texts[2],
		c.texts[0], h[5], h[3], h[4], h[1], h[2], h[6], c.texts[3],
	}
	out := vt.Colours{background = c.steps[1] | 0xff, foreground = c.texts[2] | 0xff}
	for x, i in named {
		y := x | 0xff   // (alpha 0 would leave Ghostty's own)
		// (the bright eight: a step toward white, as terminals draw them)
		if i >= 9 && i <= 14 { l := ui.lighten(draw.hex(y), 0.25); y = u32(l.r * 255) << 24 | u32(l.g * 255) << 16 | u32(l.b * 255) << 8 | 0xff }
		out.named[i] = y
	}
	return out
}

term_recolour :: proc(t: ^Term) {
	if t.emulation == nil { return }
	vt.recolour(t.emulation, term_colours())
	term.recolour(&t.view)   // (the rows hold the colours they were built with)
}

// Another theme: every grid's own colours follow it.
terms_recolour :: proc(app: ^App) {
	for t in app.cx.terms.list { term_recolour(t) }
	for v in app.cx.outputs.list { term_recolour(v.term) }
}

term_free :: proc(t: ^Term) {
	if t.conn != nil { sync.atomic_store(&t.conn.stop, true) }
	vt.destroy(t.emulation)
	term.destroy(&t.view)
	delete(t.id); delete(t.title); delete(t.dir)
	free(t)
}

@(private = "file")
term_title_changed :: proc(user: rawptr, title: string) {
	t := (^Term)(user)
	if title == "" { return }
	delete(t.title)
	t.title = strings.clone(title)
}

// (Nothing reads the outbox of a shell without a socket: keys typed then are dropped, and they would run later, unseen.)
term_send :: proc(t: ^Term, s: string) {
	if t.conn == nil || len(s) == 0 || t.link >= .Lost { return }
	sync.lock(&t.conn.lock)
	if len(t.conn.out) + len(s) <= TERM_OUT_MAX { append(&t.conn.out, s) }
	sync.unlock(&t.conn.lock)
}

// (on the shell's thread)
@(private = "file")
term_flush :: proc(ws: ^tk_http.Socket, c: ^Term_Conn) {
	sync.lock(&c.lock)
	data := make([]u8, len(c.out), context.temp_allocator)
	copy(data, c.out[:])
	clear(&c.out)
	sync.unlock(&c.lock)
	if len(data) > 0 { _ = WS_OPS.send(ws, data) }
	free_all(context.temp_allocator)
}

////////////////////////////////
// The shell's thread

@(private = "file")
Term_Thread :: struct { app: ^App, conn: ^Term_Conn, server: ^Conn, id, path, list_path: string }   // (it holds `server`: conn_hold)

// What a shell's thread says: output, or where its socket stands.
@(private = "file")
Term_News :: struct { conn: ^Term_Conn, text: string, is_link: bool, link: Term_Link, given_up: bool }

// A frame of the socket: the output it holds moves the cursor. The server counts what a JavaScript string counts, 16-bit units, whatever
// the bytes on the wire; a frame with a zero first and a cursor says where it stands and is not output. (A zero that only starts the output is.)
term_frame :: proc(c: ^Term_Conn, frame: string) -> (output: bool) {
	if len(frame) == 0 { return false }
	if frame[0] == 0 {
		v, err := json.parse_string(frame[1:], parse_integers = true, allocator = context.temp_allocator)
		if err == nil && tk_json.get(v, "cursor") != nil {
			c.cursor = i64(tk_json.number(v, "cursor"))
			return false
		}
	}
	for b in transmute([]u8)frame {
		if b & 0xC0 != 0x80 { c.cursor += 1 }   // (a character)
		if b >= 0xF0 { c.cursor += 1 }          // (... beyond 16 bits: two units)
	}
	return true
}

// How long before the `tries`-th attempt.
term_backoff_ms :: proc(tries: int) -> int { return min(TERM_RETRY_MS << uint(clamp(tries - 1, 0, 16)), TERM_RETRY_MOST_MS) }

// Whether the server's list of shells has this one running.
term_listed :: proc(list: string, id: string) -> bool {
	v, err := json.parse_string(list, parse_integers = true, allocator = context.temp_allocator)
	if err != nil { return true }   // (nothing can be said from that: tried again)
	for it in tk_json.array(v, "data") { if tk_json.text(it, "id") == id { return tk_json.text(it, "status") == "running" } }
	return false
}

@(private = "file")
term_post :: proc(job: ^Term_Thread, news: Term_News) {
	d := new(Term_News)
	d^ = news
	d.conn = job.conn
	if !ui.post(&job.app.state, term_news, d) { delete(d.text); free(d) }
}

// Reads until the socket goes.
@(private = "file")
term_read :: proc(job: ^Term_Thread, ws: ^tk_http.Socket) {
	ws_pump(WS_OPS, ws, TERM_READ_MS * time.Millisecond, job,
		proc(job: ^Term_Thread) -> bool { return !sync.atomic_load(&job.conn.stop) && !sync.atomic_load(&job.conn.renew) },
		proc(job: ^Term_Thread, ws: ^tk_http.Socket) { term_flush(ws, job.conn) },
		proc(job: ^Term_Thread, text: string) { if term_frame(job.conn, text) { term_post(job, {text = strings.clone(text)}) } })
}

// A socket that ends says nothing of why: the list of the server does. A shell that exited is over, at once; a server that does not answer
// may come back, so the socket is tried again, TERM_RETRIES times, each wait longer, from where the output stopped.
@(private = "file")
term_thread :: proc(job: ^Term_Thread) {
	c := job.conn
	tries := 0
	for !sync.atomic_load(&c.stop) {
		path := fmt.aprintf("%s%scursor=%d", job.path, strings.contains(job.path, "?") ? "&" : "?", c.cursor)
		ws := job.server.transport.ws_open(&job.server.http, path)
		delete(path)
		free_all(context.temp_allocator)
		if ws != nil {
			began := time.tick_now()
			term_post(job, {is_link = true, link = .Attached})
			term_read(job, ws)
			WS_OPS.close(ws)
			if time.duration_milliseconds(time.tick_since(began)) >= TERM_STABLE_MS { tries = 0 }
		}
		if sync.atomic_load(&c.stop) { break }
		if sync.atomic_exchange(&c.renew, false) { continue }   // (asked for: nothing happened to the shell)
		status, body, reached := job.server.transport.fetch(job.server, "GET", job.list_path, "", context.allocator)
		gone := reached && status == 200 && !term_listed(body, job.id)
		delete(body)
		free_all(context.temp_allocator)
		if gone { term_post(job, {is_link = true, link = .Closed}); break }
		tries += 1
		if tries > TERM_RETRIES { term_post(job, {is_link = true, link = .Lost, given_up = true}); break }
		term_post(job, {is_link = true, link = .Lost})
		for left := term_backoff_ms(tries); left > 0 && !sync.atomic_load(&c.stop); left -= TERM_RETRY_STEP_MS { time.sleep(TERM_RETRY_STEP_MS * time.Millisecond) }
	}
	conn_release_post(job.server)
	delete(job.id); delete(job.path); delete(job.list_path)
	free(job)
}

// The event stream came back after a loss. A socket reads nothing on a link that died in silence and cannot tell it from a quiet shell, and
// what is typed goes nowhere: the stream, which has a limit on silence, is what knows. From the cursor, opening a healthy one again repeats
// nothing.
terminals_renew :: proc(app: ^App) {
	for t in app.cx.terms.list { if t.server == app.conn && t.conn != nil { sync.atomic_store(&t.conn.renew, true) } }
}

@(private = "file")
term_connect :: proc(app: ^App, t: ^Term) {
	if t.conn == nil { t.conn = new(Term_Conn) }
	if t.server.transport.ws_open == nil { return }   // (a transport without sockets, a test's: it says what the thread would)
	job := new(Term_Thread)
	job^ = {app, t.conn, t.server, strings.clone(t.id), strings.clone(term_path(t, "/connect")), strings.clone(term_list_path(t.dir))}
	conn_hold(t.server)
	thread.create_and_start_with_poly_data(job, term_thread, self_cleanup = true)
}

// On the interface's thread.
@(private = "file")
term_news :: proc(data: rawptr, word: u64) {
	app := the_app
	d := (^Term_News)(data)
	defer { delete(d.text); free(d) }
	t := term_of_conn(app, d.conn)
	if t == nil { return }   // (a shell closed, a server left)
	if d.is_link { term_link_set(app, t, d.link, d.given_up) } else { term_feed(t, d.text) }
	if t.told_ms != 0 { ui.deferred_ask(&app.cx.due[.Term_Size], TERM_PAINT_QUIET_MS, TERM_PAINT_MOST_MS) }
	host.host_settle(&app.window)
}

term_link_set :: proc(app: ^App, t: ^Term, link: Term_Link, given_up := false) {
	t.link, t.given_up = link, given_up
	if link >= .Lost && t.conn != nil {
		sync.lock(&t.conn.lock)
		clear(&t.conn.out)
		sync.unlock(&t.conn.lock)
	}
	if link == .Attached {
		t.size_sent = {}   // (a shell found again, a server back: it is told, once)
		term_size_send(app, t)
	}
}

term_feed :: proc(t: ^Term, s: string) {
	if t.emulation == nil || len(s) == 0 { return }
	t.fed_ms = ui.now_ms()
	vt.feed(t.emulation, s)
}

term_find :: proc(app: ^App, id: string) -> ^Term {
	for t in app.cx.terms.list { if t.id == id { return t } }
	return nil
}

@(private = "file")
term_of_conn :: proc(app: ^App, c: ^Term_Conn) -> ^Term {
	for t in app.cx.terms.list { if t.conn == c { return t } }
	return nil
}

// Whether `t` is one of the shells (a pointer kept across frames may name one closed since).
term_alive :: proc(app: ^App, t: ^Term) -> bool {
	if t == nil { return false }
	for o in app.cx.terms.list { if o == t { return true } }
	return false
}

////////////////////////////////
// The shells of the server

@(private = "file")
term_list_path :: proc(dir: string) -> string {
	q := location_query(dir)
	return fmt.tprintf("/api/pty%s%s", q != "" ? "?" : "", q)
}

// The server's shells are read: a new reading, when the panel opens, on Try again, when the server answers again.
terminals_ask :: proc(app: ^App) {
	s := &app.cx.terms
	dir := chat_dir(app)
	remote.begin(&s.read)
	request(app, .Pty_List, "GET", term_list_path(dir), tag = dir, reading = &s.read)
}

// The next shell built, or `t`, takes the keyboard. Only the user asks.
term_focus_ask :: proc(app: ^App, t: ^Term = nil) {
	app.cx.terms.ask = {on = true, term = t, from = ui.focus_key()}
}

// (a build of `t` asks: the request ends here, whichever way. A shell on its way is not the one already shown.)
term_takes_focus :: proc(s: ^Terminals, t: ^Term, focus: ui.Key) -> bool {
	a := &s.ask
	if !a.on || a.term != t { return false }
	a.on = false
	return focus == a.from
}

// The shells' views follow what is open: each shell has its view, and nothing else does; the instance "" while there is no shell
// to show. (One open is left where it is: opened again, it would come in front of its stack.)
terminals_views :: proc(app: ^App) {
	s := &app.cx.terms
	vs := &app.program_views
	if !s.open {
		for t in s.list { ui.view_close(vs, TERMINAL_VIEW, t.id) }
		ui.view_close(vs, TERMINAL_VIEW)
		return
	}
	for t in s.list {
		if !ui.view_is_open(vs, TERMINAL_VIEW, t.id) { ui.view_open(vs, TERMINAL_VIEW, app, t.id, owner = &app.state) }
	}
	if len(s.list) > 0 {
		ui.view_close(vs, TERMINAL_VIEW)
	} else if !ui.view_is_open(vs, TERMINAL_VIEW) {
		ui.view_open(vs, TERMINAL_VIEW, app, owner = &app.state)
	}
}

// `t` in front of its stack (nil: what stands there while there is no shell).
term_front :: proc(app: ^App, t: ^Term) {
	ui.view_open(&app.program_views, TERMINAL_VIEW, app, t != nil ? t.id : "", owner = &app.state)
}

// Whether one of the shells can be seen.
@(private = "file")
terminals_seen :: proc(app: ^App) -> bool {
	for t in app.cx.terms.list { if view_seen(app, TERMINAL_VIEW, t.shown, t.id) { return true } }
	return view_seen(app, TERMINAL_VIEW, app.cx.terms.waiting_built)
}

// Shown, hidden: the shells run on either way. (Open, but under another tab: it comes up. What the key is for is to see them.)
terminal_toggle :: proc(app: ^App) {
	s := &app.cx.terms
	switch {
	case !s.open:
		terminals_show(app)
	case !terminals_seen(app):
		t := term_alive(app, s.last) ? s.last : len(s.list) > 0 ? s.list[0] : nil
		term_front(app, t)
		term_focus_ask(app, t)
	case:
		terminals_hide(app)
	}
	host.host_settle(&app.window)
}

// (the palette) Another shell, the panel opened for it if need be.
terminal_new :: proc(app: ^App) {
	if !app.cx.terms.open { terminals_show(app) }
	if len(app.cx.terms.list) > 0 { term_create(app) }
}

@(private = "file")
terminals_show :: proc(app: ^App) {
	s := &app.cx.terms
	s.open = true
	terminals_views(app)
	t := len(s.list) > 0 ? s.list[0] : nil
	if term_alive(app, s.last) { t = s.last }
	term_focus_ask(app, t)
	if t != nil { term_front(app, t) }
	switch {
	case s.read.state == .Loading:
	case !remote.shows(&s.read):  terminals_ask(app)
	case len(s.list) == 0:        term_create(app)
	}
}

// Every view closed: the shells stay, their threads read on, and the keyboard goes back to the conversation.
terminals_hide :: proc(app: ^App) {
	pane := main_pane(app)
	s := &app.cx.terms
	had_keys := s.focused != nil
	term_press_end(s)
	s.open = false
	s.focused = nil
	s.ask = {}
	s.make_after = false
	terminals_views(app)
	if had_keys { pane.composer.focus_next = true }
}

// (a shell the list and this client both know is left as it is: the reading only adds)
@(private = "file")
term_add :: proc(app: ^App, it: json.Value, dir: string) -> ^Term {
	s := &app.cx.terms
	id := tk_json.text(it, "id")
	if id == "" || term_find(app, id) != nil { return nil }
	t := term_new(id, tk_json.text(it, "title"), dir)
	t.view.zone.memory = &app.term_zooms   // (its grid's zoom is remembered by its id: term.build's zoom_key)
	t.server = app.conn
	t.app = app
	append(&s.list, t)
	term_connect(app, t)
	return t
}

// What was left running comes back, in the places the layout keeps for it; else a first shell, if the panel still waits for one.
terminals_load :: proc(app: ^App, dir: string, v: json.Value) {
	s := &app.cx.terms
	added := false
	for it in tk_json.array(v, "data") { if tk_json.text(it, "status") == "running" && term_add(app, it, dir) != nil { added = true } }
	if s.open {
		if added { terminals_views(app) }
		if len(s.list) == 0 || s.make_after {
			term_make(app, dir, term_next_title(s))
		} else if s.ask.on && s.ask.term == nil {
			s.ask.term = s.list[len(s.list) - 1]   // (what was asked for is what was found)
			term_front(app, s.ask.term)
		}
	}
	s.make_after = false
}

@(private = "file")
term_next_title :: proc(s: ^Terminals) -> string { return fmt.tprintf("Terminal %d", len(s.list) + 1) }

// A new shell, asked for by the user. While the list is read, its answer decides: one shell is enough to answer both.
term_create :: proc(app: ^App) {
	s := &app.cx.terms
	term_focus_ask(app)
	if s.read.state == .Ready {
		term_make(app, chat_dir(app), term_next_title(s))
		return
	}
	s.make_after = true
	if s.read.state != .Loading { terminals_ask(app) }
}

// (one at a time)
@(private = "file")
term_make :: proc(app: ^App, dir, title: string) {
	s := &app.cx.terms
	if s.made.state == .Loading { return }
	remote.begin(&s.made)
	request(app, .Pty_Made, "POST", term_list_path(dir), fmt.tprintf(`{{"title":%s}}`, tk_json.quote(title)), dir, reading = &s.made)
}

term_made :: proc(app: ^App, dir: string, v: json.Value) {
	s := &app.cx.terms
	t := term_add(app, tk_json.get(v, "data"), dir)
	if t == nil {
		remote.settle(&s.made, .Failed, i18n.tr("Unreadable answer"))
		s.replaces = nil
		return
	}
	if s.ask.on && s.ask.term == nil { s.ask.term = t }
	replaced := term_alive(app, s.replaces) ? s.replaces : nil
	s.replaces = nil
	if replaced != nil { term_forget_one(app, replaced) }   // (the new one opens where the shells go: the views' memory)
	if !s.open { return }
	terminals_views(app)
	term_front(app, t)
}

// What failed for a new shell: told in the panel while there is no other, by a toast else.
term_made_failed :: proc(app: ^App) -> (told: bool) {
	s := &app.cx.terms
	s.replaces = nil
	return s.open && len(s.list) == 0
}

// A shell made on a server left, with nobody to use it: it does not stay there.
pty_made_on_left :: proc(app: ^App, r: ^Request) {
	if !r.ok || r.status >= 400 { return }
	v, _ := json.parse_string(r.resp, parse_integers = true, allocator = context.temp_allocator)
	id := tk_json.text(v, "data", "id")
	if id == "" { return }
	q := location_query(r.tag)
	request(app, .Action, "DELETE", fmt.tprintf("/api/pty/%s%s%s", tk_http.component_encode(id, context.temp_allocator), q != "" ? "?" : "", q), conn = r.conn)
}

// Out of the client, and its view closed. It is freed after the frame (terminals_reap): this build's box may still draw it.
@(private = "file")
term_forget_one :: proc(app: ^App, t: ^Term) {
	s := &app.cx.terms
	if s.pressed == t { term_press_end(s) }
	if s.focused == t { s.focused = nil }
	if s.last == t { s.last = nil }
	if s.close_due == t { s.close_due = nil }
	if s.ask.term == t { s.ask = {} }
	ui.view_close(&app.program_views, TERMINAL_VIEW, t.id)
	for o, i in s.list { if o == t { ordered_remove(&s.list, i); break } }
	if t.conn != nil { sync.atomic_store(&t.conn.stop, true) }
	append(&s.gone, t)
}

// A tab closed: the shell is closed on its server (unless it is over already). The last one closes the area.
term_close :: proc(app: ^App, t: ^Term) {
	pane := main_pane(app)
	s := &app.cx.terms
	had_keys := s.focused == t
	if t.link != .Closed { request(app, .Action, "DELETE", term_path(t), conn = t.server) }
	ui.zoom_memory_forget(&app.term_zooms, t.id)
	term_forget_one(app, t)
	if len(s.list) == 0 {
		s.open = false
		s.ask = {}
		if had_keys { pane.composer.focus_next = true }
	} else if had_keys {
		for o in s.list { if view_seen(app, TERMINAL_VIEW, o.shown, o.id) { term_focus_ask(app, o); break } }
	}
	if len(s.list) == 0 { terminals_views(app) }
}

// A shell that ended begins again, in the same folder.
term_restart :: proc(app: ^App, t: ^Term) {
	s := &app.cx.terms
	if s.made.state == .Loading { return }
	s.replaces = t
	term_focus_ask(app)
	term_make(app, t.dir, t.title)
}

// A socket given up on is tried again.
term_reconnect :: proc(app: ^App, t: ^Term) {
	if t.link != .Lost || !t.given_up { return }
	t.link, t.given_up = .Connecting, false
	term_connect(app, t)
}

// The server answers again: what was not read is, and the sockets given up on are tried again.
terminals_reread :: proc(app: ^App) {
	s := &app.cx.terms
	if s.open && remote.failed(&s.read) { terminals_ask(app) }
	for t in s.list { term_reconnect(app, t) }
}

// The server is left. Its shells run on there and this client lets go of them: nothing is asked of it, nothing of theirs stays here, the
// panel closes (the next server's list is read when it opens: no shell is made on a server for having been open on another).
terminals_forget :: proc(app: ^App) {
	s := &app.cx.terms
	term_press_end(s)
	for len(s.list) > 0 { term_forget_one(app, s.list[len(s.list) - 1]) }
	ui.view_close(&app.program_views, TERMINAL_VIEW)
	s.open = false
	s.focused = nil
	s.ask = {}
	s.make_after = false
	s.last, s.replaces, s.close_due = nil, nil, nil
	remote.reset(&s.read)
	remote.reset(&s.made)
}

// After the frame: what was closed in it has been drawn.
terminals_reap :: proc(app: ^App) {
	s := &app.cx.terms
	for t in s.gone { term_free(t) }
	clear(&s.gone)
}

// The window closes: the shells' threads go with it. (Nothing to close on the server: they outlive the program.)
terminals_stop :: proc(app: ^App) {
	for t in app.cx.terms.list { if t.conn != nil { sync.atomic_store(&t.conn.stop, true) } }
}

////////////////////////////////
// The emulation as the grid's source (term.Source)

// vt.source, but the size the grid rests at goes to the server here, even one the emulation has already: a shell found
// again, a server back, is told the size of a grid that did not move (term_size_send says when, one request at a time).
@(private = "file")
term_source :: proc(t: ^Term) -> term.Source {
	src := vt.source(t.emulation)
	src.resize = term_grid_resized
	return src
}

// The grid takes a new size only once its box has rested (term.REST_MS, the toolkit's), so the shell is told at once: the last size, one
// request at a time. A window being dragged would otherwise send one for each step, on as many threads, in no order, and the last to
// arrive would be any of them. (A second rest here only doubled the wait: gui_toolkit 0.377.0, term-resize.md.)
@(private = "file")
term_grid_resized :: proc(data: rawptr, cols, rows: int, cell: [2]int, changed: bool) {
	e := (^vt.Terminal)(data)
	if e == nil { return }
	if changed { vt.resize(e, cols, rows, cell) }
	t := (^Term)(e.callbacks.user)
	if t.app != nil { term_size_send(t.app, t) }
}

// The text of the screen, its scrollback with it.
term_text :: proc(t: ^Term) -> string { return vt.text(t.emulation, context.temp_allocator) }

////////////////////////////////
// Input

// Whether the grid of `t`, built in the window of `st`, is under `p` with nothing over it (a floating window, a dialog's
// scrim): by that window's last layout, at the event's own position. (No box of the last layout: nothing over it.)
@(private = "file")
term_under :: proc(st: ^ui.State, t: ^Term, p: [2]f32) -> bool {
	if t == nil || t.emulation == nil || !t.shown || t.built_in != st || !term.contains(&t.view, p) { return false }
	b := ui.box_of(st, t.view.box)
	return b == nil || ui.pointer_on_at(b, p)
}

// The grid of the window of `st` under `p`: a shell's, or a command's output's.
term_at :: proc(app: ^App, st: ^ui.State, p: [2]f32) -> ^Term {
	for t in app.cx.terms.list { if term_under(st, t, p) { return t } }
	for v in app.cx.outputs.list { if !v.gone && term_under(st, v.term, p) { return v.term } }
	return nil
}

// What the button held on a grid stops, wherever it was let go or whatever took it away (term.press_end).
term_press_end :: proc(s: ^Terminals) {
	t := s.pressed
	s.pressed = nil
	if t != nil { term.press_end(&t.view) }
}

// Before a window's interface sees them (its input hook: the main window's, a view's window's): what goes to a grid built in
// it (a shell's, a command's output's) is taken out. Returns what is left. The keys go to the grid that has the keyboard (a
// dialog that opens over it takes the focus, and the keys with it); none while a menu is open. The pointer goes to the grid
// that holds a press, else to the one it is over, with nothing over it.
term_events :: proc(app: ^App, st: ^ui.State, events: []platform.Event) -> []platform.Event {
	s := &app.cx.terms
	keyboard := s.focused
	if keyboard != nil && (keyboard.built_in != st || len(st.menus) > 0) { keyboard = nil }
	pressed := s.pressed
	if pressed != nil && pressed.built_in != st { pressed = nil }
	// (a dialog or a menu opened over a shell's selection: the release will not come to it. A selection inside the dialog
	// is the dialog's own: a command's output, a shell the user put in a dialog)
	covered := st == &app.state ? overlay_open(app) : len(st.modals_open) > 0 || len(st.menus) > 0
	if pressed != nil && covered && !pressed.view.read_only && ui.view_presentation(&app.program_views, TERMINAL_VIEW, pressed.id) != .Dialog {
		term_press_end(s)
		pressed = nil
	}
	kept := 0
	for e in events {
		out := term.Outcome.Ignored
		t: ^Term
		#partial switch e.kind {
		case .Key_Press, .Key_Release, .Text:
			t = keyboard
			if t == nil || t.emulation == nil { t = nil; break }
			if e.kind == .Key_Press && e.key == .T && e.mods == {.Ctrl, .Shift} { break }   // (the key that hides the shells works from inside them)
			out = term.event(&t.view, e)
		case .Scroll, .Mouse_Press:
			t = term_at(app, st, e.pos)
			if t == nil { break }
			out = term.event(&t.view, e)
			if t.view.press != .None && s.pressed != t {
				term_press_end(s)
				s.pressed, pressed = t, t
			}
		case .Mouse_Release, .Mouse_Move:
			t = pressed
			if t == nil { t = term_at(app, st, e.pos) }
			if t == nil || t.emulation == nil { t = nil; break }
			out = term.event(&t.view, e)
			if s.pressed == t && t.view.press == .None { s.pressed, pressed = nil, nil }
		}
		term_outcome(app, t, out, e.pos)
		if out == .Ignored {
			events[kept] = e
			kept += 1
		}
	}
	return events[:kept]
}

// What the grid could not do alone.
@(private = "file")
term_outcome :: proc(app: ^App, t: ^Term, out: term.Outcome, at: [2]f32) {
	s := &app.cx.terms
	switch out {
	case .Ignored, .Taken:
	case .Copy:   clip_set(term.selection_text(&t.view))
	case .Paste:  term_paste(app, t)
	case .Menu:   s.menu_for, s.menu_at = t, at
	}
}

@(private = "file")
term_paste :: proc(app: ^App, t: ^Term) {
	ui.paste_request(t.view.box)   // (the clipboard's owner may be slow: its text comes in a later build, terminal_panel)
}

////////////////////////////////
// The panel

// Before the views of the main window's build: what was shown is shown again only if it is built.
terminals_begin :: proc(app: ^App) {
	s := &app.cx.terms
	for t in s.list { t.shown = false }
	for v in app.cx.outputs.list { v.term.shown = false }
	s.waiting_built = false
}

// After the main window's build, its late views too (end_build): a grid of this window that was not built (its view closed,
// under another tab, in a folded stack) has neither the keys nor the pointer.
terminals_end :: proc(app: ^App) {
	s := &app.cx.terms
	// (a button held on a grid that lost the press to something else, a menu, another box, is let go too)
	if t := s.pressed; t != nil && t.built_in == &app.state && (!t.shown || ui.active_key() != t.view.box) { term_press_end(s) }
	if t := s.focused; t != nil && t.built_in == &app.state && !t.shown { s.focused = nil }
}

// In a grid's build: who has the keyboard, from what is really built (a shell hidden, under another tab, in a folded stack
// has neither the keys nor the pointer). A button held on it that lost the press to something else (a menu, another box) is
// let go.
@(private = "file")
term_settle :: proc(app: ^App, t: ^Term) {
	s := &app.cx.terms
	t.shown, t.built_in = true, ui.current_state()
	if ui.focus_key() == t.view.box && t.view.box != 0 {
		s.focused = t
		if term_alive(app, t) { s.last = t }
	} else if s.focused == t {
		s.focused = nil
	}
	if s.pressed == t && ui.active_key() != t.view.box { term_press_end(s) }
}

// What says a shell is not there, and what can be done about it.
@(private = "file")
term_banner :: proc(app: ^App, t: ^Term, em: f32) {
	s := &app.cx.terms
	if t.link < .Lost { return }
	words := t.link == .Closed ? i18n.tr("This shell ended.") : t.given_up ? i18n.tr("The connection to this shell was lost.") : i18n.tr("The connection to this shell was lost: trying again…")
	ui.next({width = ui.fill(), height = ui.px(math.round(em * TERM_BANNER_H_EM)), axis = .X, cross = .Center})
	if ui.row(.Center, id = "###term_banner") {
		ui.space(ui.SPACE_2)
		text("w", words, t.link == .Closed ? ui.theme_color("weak text") : ui.hue(.Yellow), ui.Style_Mod{font_size = math.round(em * FS_NOTE)}, ui.fill())
		h := math.round(em * BUTTON_COMPACT_H_EM)
		if t.link == .Closed {
			if ui.button("term_restart", i18n.tr("Restart"), lucide.REFRESH_CW, {height = h, disabled = s.made.state == .Loading}).clicked { term_restart(app, t) }
		} else if t.given_up {
			if ui.button("term_again", i18n.tr("Reconnect"), lucide.REFRESH_CW, {height = h}).clicked { term_reconnect(app, t) }
		}
		ui.space(ui.SPACE_1)
		if ui.button("term_close", i18n.tr("Close"), lucide.X, {face = .Ghost, height = h}).clicked { s.close_due = t }
		ui.space(ui.CONTROL_GAP)
	}
}

// The look of a grid, the theme's and the program's faces.
@(private = "file")
term_style :: proc(app: ^App, em: f32) -> term.Style {
	return {
		fonts = &app.fonts, font = app.term_font, font_bold = app.term_font_bold, font_size = em * FS_NOTE, pad = TERM_PAD,
		background = ui.theme_color("background"), selection = between("background", "hue_blue", 0.42), faint = TERM_FAINT, cursor_alpha = TERM_CURSOR_ALPHA,
	}
}

// A shell's view: what stands there while there is no shell (instance ""), else the shell named by its instance.
terminal_view :: proc(v: ^ui.View, app: ^App) {
	em := ui.font_size()
	s := &app.cx.terms
	if v.instance == "" {
		s.waiting_built = s.waiting_built || v.shown
		terminal_waiting(app, em)
		return
	}
	t := term_find(app, v.instance)
	if t == nil { return }   // (closed in this frame: its view goes)
	ui.view_title(v, term_label(t))
	// (docked, the strip's "+" makes another: View_Options.new_tab. Floating or in a window of its own, the view holds one
	// shell and has no strip: its header has the "+")
	if v.presentation != .Panel {
		if ui.view_header_tools(v) {
			ui.a11y({role = .Button, name = i18n.tr("New terminal")})
			ui.next({width = ui.px(math.round(em * TERM_NEW_EM)), height = ui.px(math.round(em * TERM_NEW_EM))})
			if ui.button("term_new", icon = lucide.PLUS).clicked { term_create(app) }
		}
	}
	terminal_panel(app, em, t, v.shown)
}

// A grid in its view: a shell's, or a command's output's. (`shown` false: its view is measured unseen; it reads no input.
// `focus`: it takes the keyboard in this build.)
terminal_panel :: proc(app: ^App, em: f32, t: ^Term, shown := true, focus := false) {
	s := &app.cx.terms
	term_banner(app, t, em)
	// (the picture read last holds the screen from before the shell's new size, until it has painted the new one)
	t.view.hold = term_painting(ui.now_ms(), t.told_ms, t.fed_ms, t.asked_ms)
	// (a shell of the server keeps its zoom by its id, found again at the next start; an output's grid has its own while open)
	zoom_key := term_find(app, t.id) == t ? t.id : ""
	term.build(&t.view, term_style(app, em), focus || term_takes_focus(s, t, ui.focus_key()), zoom_key = zoom_key)
	if a, ok := ui.paste_answer(t.view.box, {.Text}); ok { term.paste(&t.view, a.text) }
	if shown { term_settle(app, t) }
	menu := fmt.tprintf("term_menu_%x", u64(t.view.box))
	if s.menu_for == t { ui.menu_open(menu, s.menu_at); s.menu_for = nil }
	if ui.menu(menu, em * TERM_MENU_EM) { term_menu(app, t) }
}

// What a right click on a shell's grid offers: its selection, what the clipboard holds, the whole screen; a command's output, all of it.
@(private = "file")
term_menu :: proc(app: ^App, t: ^Term) {
	v := &t.view
	if ui.menu_item(i18n.tr("Copy"), v.read_only ? "Ctrl+C" : platform.key_text("Ctrl+Shift+C"), icon = lucide.COPY, disabled = !term.has_selection(v)).clicked {
		clip_set(term.selection_text(v))
	}
	if !v.read_only && ui.menu_item(i18n.tr("Paste"), platform.key_text("Ctrl+Shift+V"), icon = lucide.CLIPBOARD_PASTE).clicked { term_paste(app, t) }
	if ui.menu_item(i18n.tr("Select all"), icon = lucide.TEXT_CURSOR_INPUT, disabled = t.emulation == nil).clicked { term.select_all(v) }
	ui.menu_separator()
	step := ui.feel(&app.state).zoom_step
	if ui.menu_item(i18n.tr("Zoom in"), "Ctrl+=", icon = lucide.PLUS).clicked { ui.zoom_zone_by(&v.zone, step) }
	if ui.menu_item(i18n.tr("Zoom out"), "Ctrl+-", icon = lucide.CHEVRON_DOWN).clicked { ui.zoom_zone_by(&v.zone, 1 / step) }
	zoom := ui.zoom_zone_value(&v.zone)
	reset := zoom != 1 ? fmt.tprintf(i18n.tr("Reset the zoom (%s)"), i18n.percent(math.round(f64(zoom) * 100) / 100)) : i18n.tr("Reset the zoom")
	if ui.menu_item(reset, "Ctrl+0", icon = lucide.UNDO_2, disabled = zoom == 1).clicked { ui.zoom_zone_reset(&v.zone) }
	if o := output_view_of_term(app, t); o != nil {
		ui.menu_separator()
		if ui.menu_item(i18n.tr("Copy all the output"), icon = lucide.COPY, disabled = len(o.raw) == 0).clicked { clip_set(plain_output(string(o.raw[:]))) }
	}
}

// What stands where the shells go while there is no shell: the reading of the list or of the new shell, and how it ended.
terminal_waiting :: proc(app: ^App, em: f32) {
	s := &app.cx.terms
	ui.space(ui.SPACE_3)
	ui.next({width = ui.fill(), height = ui.children_sum(), axis = .X})
	if ui.row(id = "###term_wait") {
		ui.space(ui.SPACE_4)
		ui.next({width = ui.fill(), height = ui.children_sum(), axis = .Y})
		if ui.column() {
			if read_shown(app, "###term_read", &s.read, em, terminals_ask) { read_shown(app, "###term_made", &s.made, em, term_create) }
		}
		ui.space(ui.SPACE_4)
	}
}

// A shell names itself by the path of its program: the program is enough.
term_label :: proc(t: ^Term) -> string {
	name := base_name(t.title)
	name = strings.trim_suffix(strings.trim_suffix(name, ".exe"), ".EXE")
	shown := t.link == .Closed ? fmt.tprintf(i18n.tr("%s (ended)"), name) : t.link == .Lost ? fmt.tprintf(i18n.tr("%s (lost)"), name) : name
	return ellipsize(shown, TERM_TAB_CHARS)
}

// Is what the shell paints after a new size still coming? The picture before it stays until then: never one of its pieces.
term_painting :: proc(now, told_ms, fed_ms, asked_ms: f64) -> bool {
	if asked_ms != 0 && now - asked_ms < TERM_PAINT_MOST_MS { return true }   // (an answer that never comes holds nothing for long)
	if told_ms == 0 || now - told_ms >= TERM_PAINT_MOST_MS { return false }
	return now - max(told_ms, fed_ms) < TERM_PAINT_QUIET_MS
}

// (Only to a shell attached: one that ended has no size to take; what happened meanwhile goes when it is attached, term_link_set.)
term_size_send :: proc(app: ^App, t: ^Term) {
	size := [2]u16{u16(t.view.cols), u16(t.view.rows)}
	if t.link != .Attached || !t.view.fitted || t.size_flying || size == t.size_sent { return }
	t.size_flying, t.size_asked, t.asked_ms = true, size, ui.now_ms()
	request(app, .Pty_Size, "PUT", term_path(t), fmt.tprintf(`{{"size":{{"rows":%d,"cols":%d}}}}`, size[1], size[0]), t.id, conn = t.server)
}

// Refused, it is not asked again for the same size: the frames would ask for ever.
term_size_answered :: proc(app: ^App, id: string) {
	t := term_find(app, id)
	if t == nil { return }
	t.size_flying, t.size_sent = false, t.size_asked
	t.told_ms, t.asked_ms = ui.now_ms(), 0
	ui.deferred_ask(&app.cx.due[.Term_Size], TERM_PAINT_QUIET_MS, TERM_PAINT_MOST_MS)
	term_size_send(app, t)
}

// The banner's Close, wherever its view is: after the frame, whichever window built it.
terms_close_due :: proc(app: ^App) {
	s := &app.cx.terms
	t := s.close_due
	s.close_due = nil
	if term_alive(app, t) { term_close(app, t) }
}

// What comes due after a size: the shell is told, or its picture shown. (A frame, where the window may be at rest.)
terms_size_due :: proc(app: ^App) {
	s := &app.cx.terms
	now := ui.now_ms()
	for t in s.list {
		term_size_send(app, t)
		if t.told_ms == 0 { continue }
		if term_painting(now, t.told_ms, t.fed_ms, t.asked_ms) {
			ui.deferred_ask(&app.cx.due[.Term_Size], TERM_PAINT_QUIET_MS, TERM_PAINT_MOST_MS)
		} else {
			t.told_ms = 0
		}
	}
	host.host_settle(&app.window)
}

////////////////////////////////
// What the answers to its requests do (net.odin REQ_FACTS)

pty_list_on_ok :: proc(app: ^App, r: ^Request, v: json.Value) { terminals_load(app, r.tag, v) }

pty_list_on_fail :: proc(app: ^App, r: ^Request, f: Failure, message: string) -> (told: bool) {
	return app.cx.terms.open   // (the panel says it, with its Try again)
}

pty_made_on_ok :: proc(app: ^App, r: ^Request, v: json.Value) { term_made(app, r.tag, v) }

pty_made_on_fail :: proc(app: ^App, r: ^Request, f: Failure, message: string) -> (told: bool) { return term_made_failed(app) }

pty_size_on_ok :: proc(app: ^App, r: ^Request, v: json.Value) { term_size_answered(app, r.tag) }

// The grid has its size; a server that refuses it says nothing worth a toast at each step of a drag.
pty_size_on_fail :: proc(app: ^App, r: ^Request, f: Failure, message: string) -> (told: bool) {
	term_size_answered(app, r.tag)
	return true
}

// Path for POST /api/pty in `dir` (shared with tower_mcp.odin tabs_open).
term_mcp_list_path :: proc(dir: string) -> string { return term_list_path(dir) }

// Adopts a PTY created by tools.tower.tabs_open into the Terminal panel.
term_mcp_add :: proc(app: ^App, dir: string, v: json.Value, focus: bool) -> ^Term {
	t := term_add(app, tk_json.get(v, "data"), dir)
	if t == nil { return nil }
	app.cx.terms.open = true
	terminals_views(app)
	if focus { term_front(app, t) }
	return t
}
