// Several opencode servers: the desktop app's on this computer (service.json, always first), those the user added
// (config_dir(): %APPDATA%\FromentSoftware\Tower\servers.txt), the one of --url. Several stay connected, one shown at a time
// (connections.odin): switching to a live one shows its world as it is; to another, it connects and reads everything.
package tower

import "core:fmt"
import tasks "gt:tasks"
import "core:math"
import "core:mem/virtual"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"
import store "gt:store"
import secrets "gt:secrets"
import "gt:ui"
import lucide "gt:lucide"
import remote "gt:remote"
import i18n "gt:i18n"

Server :: struct {
	name:     string,
	url:      string,   // "http(s)://host[:port]"
	password: string,   // Basic authentication as "opencode" ("" : none, or its field not opened yet)
	field:    string,   // what the file holds for the password ("" : none): a forget must name the item the field names
	local:    bool,     // the desktop app's (found again at every start, not saved)
	argv:     bool,     // given by --url (not saved)
	// an ACP agent (agents.md): the command line that starts it ("": an opencode server), the folder its new sessions start in
	command:  string,
	folder:   string,
	hidden:   bool,     // out of the tabs, the All servers inbox and the notifications; kept (hidden-servers.md)
}

// The value of an agent's line in servers.txt starts with this word and a tab: no address does.
AGENT_ENTRY :: "agent"
// The value of "This computer"'s line in servers.txt, keeping its place in the tab order: no address equals it.
LOCAL_ENTRY :: "local"

// The value of a hidden server's line starts with this word and a tab, then the line as it would be: no address does.
HIDDEN_ENTRY :: "hidden"

// What servers.txt holds of a server or an agent after its name.
server_entry_value :: proc(s: Server, allocator := context.allocator) -> string {
	mark := s.hidden ? HIDDEN_ENTRY + "\t" : ""
	if s.local { return strings.concatenate({mark, LOCAL_ENTRY}, allocator) }
	if s.command != "" { return fmt.aprintf("%s%s	%s	%s", mark, AGENT_ENTRY, s.command, s.folder, allocator = allocator) }
	return fmt.aprintf("%s%s	%s", mark, s.url, s.field, allocator = allocator)
}

// A line's value read back: this computer's server, an agent, or a server's address and password field (all cloned).
server_entry_read :: proc(name, value: string) -> Server {
	if strings.has_prefix(value, HIDDEN_ENTRY + "\t") {
		s := server_entry_read(name, value[len(HIDDEN_ENTRY) + 1:])
		s.hidden = true
		return s
	}
	if value == LOCAL_ENTRY { return Server{name = strings.clone(i18n.later("This computer")), local = true} }
	first, _, rest := strings.partition(value, "	")
	if first == AGENT_ENTRY {
		command, _, folder := strings.partition(rest, "	")
		return Server{name = strings.clone(name), command = strings.clone(command), folder = strings.clone(folder)}
	}
	return Server{name = strings.clone(name), url = strings.clone(first), field = strings.clone(rest)}
}

server_free :: proc(s: Server) {
	delete(s.name); delete(s.url); delete(s.password); delete(s.field); delete(s.command); delete(s.folder)
}

// The `app` of every gt:secrets call: the attribute that keeps this program's items apart in a keyring.
SECRETS_APP :: "tower"

servers_path :: proc() -> string {
	return pjoin({config_dir(), "servers.txt"})
}

// A field of the file as a password (temp memory): what secrets.seal wrote, or a password in clear where no store took it.
// A sealed field that cannot be opened here gives no password: the field stays, and the next connection asks again.
// Blocks on the system: a chore's.
password_from_field :: proc(field: string) -> (password: string, clear_text: bool) {
	if field == "" { return "", false }
	p, opened := secrets.open(SECRETS_APP, field, context.temp_allocator)
	switch opened {
	case .Opened:     return p, false
	case .Not_Sealed: return field, true
	case .Refused:    return "", false
	}
	return "", false
}

// The list at start, as far as it is known without reading anything: this computer's server, the saved ones (a line
// "name<TAB>url<TAB>protected password"), then --url's. Where this computer's server runs (its files), --url's password and the
// saved passwords (the keyring) are read on a chore when one of them is connected to (server_connect): until then a saved
// server has its field and no password, as one the keyring would not open.
servers_init :: proc(app: ^App) {
	argv := app.cli.url != ""
	has_local := false
	for e in store.list(&app.stores.servers) {   // (read at the start, stores_open: the name, then "url<TAB>field")
		if strings.trim_space(e.key) == "" { continue }
		s := server_entry_read(e.key, e.value)
		if s.local {
			if has_local { server_free(s); continue }
			has_local = true
		}
		append(&app.servers, s)
	}
	if !has_local {
		inject_at(&app.servers, 0, Server{name = strings.clone(i18n.later("This computer")), local = true})
	}
	app.server = 0
	if argv {
		append(&app.servers, Server{name = strings.clone(i18n.later("Command line")), argv = true})
		app.server = len(app.servers) - 1
	} else if last := settings_get(app, "server"); last != "" {
		for s, i in app.servers { if s.name == last { app.server = i } }
	}
	if app.servers[app.server].hidden { app.server = server_first_visible(app) }
	if name := app.cli.server; name != "" {   // --server=<name>: that one at start, shown again if it was hidden
		for &s, i in app.servers { if s.name == name { app.server = i; s.hidden = false } }
	}
}

// The servers that are not hidden, by their index in app.servers: the tabs, in order (temp).
servers_visible :: proc(app: ^App) -> []int {
	out := make([dynamic]int, 0, len(app.servers), context.temp_allocator)
	for s, i in app.servers { if !s.hidden { append(&out, i) } }
	return out[:]
}

server_first_visible :: proc(app: ^App) -> int {
	for s, i in app.servers { if !s.hidden { return i } }
	return 0
}

// Whether server `i` can be hidden: a saved one, not the last that shows.
server_hideable :: proc(app: ^App, i: int) -> bool {
	if i < 0 || i >= len(app.servers) || app.servers[i].argv || app.servers[i].hidden { return false }
	return len(servers_visible(app)) > 1
}

// Server `i` hidden (hidden-servers.md): disconnected, its rows out of the All servers inbox, the first server that shows
// shown in its place when it was the one shown. Shown again (`hide` false): connected and shown.
server_hide :: proc(app: ^App, i: int, hide: bool) {
	if i < 0 || i >= len(app.servers) || app.servers[i].hidden == hide { return }
	if hide {
		if !server_hideable(app, i) { return }
		app.servers[i].hidden = true
		if live := live_find(app, i); live != nil { conn_disconnect(app, live) }
		roster_forget(app, app.servers[i].name)
		if app.server == i { server_connect(app, server_first_visible(app)) }
		servers_save(app)
	} else {
		server_connect(app, i)   // (it shows it again, and saves)
	}
}

REDISCOVER_MS :: 2500

// While this computer's server does not answer, look again every few seconds where it runs: the service may have
// started since, or restarted on another port. A new address reconnects at once. Its files are read on a chore, one look at a time.
servers_rediscover :: proc(app: ^App) {
	if !rediscovering(app) || app.rediscover_busy { return }
	now := ui.now_ms()
	if now - app.rediscover_ms < REDISCOVER_MS { return }
	app.rediscover_ms = now
	app.rediscover_busy = true
	tasks.add(&app.cx.chores, rediscover_work, app)
}

@(private = "file")
Rediscovered :: struct { app: ^App, cfg: Server_Config }

@(private = "file")
rediscover_work :: proc(data: rawptr) {
	found := new(Rediscovered)
	found^ = {(^App)(data), discover_server()}
	if !ui.post(&found.app.state, rediscover_found, found) { delete(found.cfg.host); delete(found.cfg.password); free(found) }
}

@(private = "file")
rediscover_found :: proc(data: rawptr, word: u64) {
	found := (^Rediscovered)(data)
	app, cfg := found.app, found.cfg
	defer { delete(cfg.host); delete(cfg.password); free(found) }
	app.rediscover_busy = false
	if !rediscovering(app) { return }   // (it answered meanwhile, or another server was chosen)
	url := server_url(cfg)
	s := &app.servers[app.server]
	if url == s.url && cfg.password == s.password { delete(url); return }
	delete(s.url); delete(s.password)
	s.url, s.password = url, strings.clone(cfg.password)
	reopen_keep(app)
	server_connect(app, app.server, again = true)
}

@(private = "file")
rediscovering :: proc(app: ^App) -> bool {
	return !online(app) && app.link != .Off && app.server >= 0 && app.server < len(app.servers) && app.servers[app.server].local
}

// When the next look is due (deferred_tick). 0: not looking.
rediscover_in_ms :: proc(app: ^App) -> int {
	if !rediscovering(app) { return 0 }
	return max(int(app.rediscover_ms + REDISCOVER_MS - ui.now_ms()) + 1, 1)
}

// The same service, come back on another port, has the same sessions: nothing else says it is the same one. So what was shown
// is noted here, and sessions_load opens it again if the server's list has it.
@(private = "file")
reopen_keep :: proc(app: ^App) {
	pane := main_pane(app)
	cx := &app.cx
	reopen_clear(app)
	if pane.chat.id == "" { return }
	cx.reopen = {id = strings.clone(pane.chat.id), msg = strings.clone(pane.chat.view_msg), dy = pane.chat.view_dy, bottom = chat_following(pane)}
}

reopen_clear :: proc(app: ^App) {
	delete(app.cx.reopen.id); delete(app.cx.reopen.msg)
	app.cx.reopen = {}
}

// The whole list at once to its store, whose worker writes it beside the file, then moves it over, readable by the user only
// (stores_open). The passwords are sealed on a chore (gt:secrets: a call over D-Bus, or DPAPI), the list handed over when that is done;
// where no store takes one, it stays in clear and the dialog says so. `forget`: the field of a server renamed or removed, whose item goes
// once every password is sealed (server-passwords.md). The chores keep their order: two saves land as they were asked.
servers_save :: proc(app: ^App, forget := "") {
	job := new(Servers_Save)
	job.app = app
	job.forget = strings.clone(forget)
	for s in app.servers {
		if s.argv { continue }
		append(&job.servers, Server{name = strings.clone(s.name), url = strings.clone(s.url), password = strings.clone(s.password), field = strings.clone(s.field), local = s.local, command = strings.clone(s.command), folder = strings.clone(s.folder), hidden = s.hidden})
	}
	tasks.add(&app.cx.chores, servers_save_work, job)
}

@(private = "file")
Servers_Save :: struct {
	app:      ^App,
	servers:  [dynamic]Server,        // (copies, owned; `field` becomes what is written)
	forget:   string,                 // (owned)
	in_clear: bool,                   // a password that no store took: written in clear
	entries:  [dynamic]store.Entry,   // what goes to the store (owned)
}

@(private = "file")
servers_save_work :: proc(data: rawptr) {
	job := (^Servers_Save)(data)
	for &s in job.servers {
		if s.password != "" {
			field, sealed := secrets.seal(SECRETS_APP, s.name, s.password)
			if sealed == .Unavailable { field = strings.clone(s.password); job.in_clear = true }
			delete(s.field)
			s.field = field
		}
		append(&job.entries, store.Entry{strings.clone(s.name), server_entry_value(s)})
	}
	if server_forget_after(job.forget, job.servers[:]) { secrets.forget(SECRETS_APP, job.forget) }
	if !ui.post(&job.app.state, servers_saved, job) { servers_save_free(job) }
}

// Whether a save forgets `forget`: not when a field just written is the same one (Linux: the item a seal under that name just replaced).
server_forget_after :: proc(forget: string, written: []Server) -> bool {
	if forget == "" { return false }
	for s in written { if s.field == forget { return false } }
	return true
}

@(private = "file")
servers_saved :: proc(data: rawptr, word: u64) {
	job := (^Servers_Save)(data)
	defer servers_save_free(job)
	app := job.app
	store.replace(&app.stores.servers, job.entries[:])
	app.servers_in_clear = false
	app.passwords_in_clear = job.in_clear
	// (by name and password: a server edited meanwhile keeps its own, which its own save writes)
	for saved in job.servers {
		if saved.password == "" { continue }   // (nothing sealed: its field was the server's own)
		for &s in app.servers {
			if s.local || s.argv || s.name != saved.name || s.password != saved.password || s.field == saved.field { continue }
			delete(s.field)
			s.field = strings.clone(saved.field)
		}
	}
}

@(private = "file")
servers_save_free :: proc(job: ^Servers_Save) {
	for s in job.servers { server_free(s) }
	for e in job.entries { delete(e.key); delete(e.value) }
	delete(job.servers); delete(job.entries)
	delete(job.forget)
	free(job)
}

// What a connection needs read first, read on a chore (files, the keyring: the interface waits for neither). A password that could not be
// opened (a locked keyring) is asked again at the next connection: a keyring unlocked meanwhile needs no restart.
@(private = "file")
Servers_Read :: struct {
	app:      ^App,
	seq:      u64,    // the connection it was read for (App.connect_seq): a later choice connects instead, what was read is kept
	index:    int,    // the server to connect to once read
	local:    bool,   // where this computer's server runs: its files
	argv:     bool,   // --url's address and password (this computer's password, if it is this computer's server)
	cli_url, cli_password: string,   // (owned)
	fields:   [dynamic]Field_Read,
	local_cfg, argv_cfg: Server_Config,
}

// A saved server's field, and what it holds (all owned).
@(private = "file")
Field_Read :: struct { name, field, password: string, clear_text: bool }

@(private = "file")
servers_read_work :: proc(data: rawptr) {
	job := (^Servers_Read)(data)
	if job.local { job.local_cfg = discover_server() }
	if job.argv { job.argv_cfg = discover_server(job.cli_url, job.cli_password) }
	for &f in job.fields {
		password, clear_text := password_from_field(f.field)
		f.password, f.clear_text = strings.clone(password), clear_text
	}
	if !ui.post(&job.app.state, servers_read_done, job) { servers_read_free(job) }
}

@(private = "file")
servers_read_free :: proc(job: ^Servers_Read) {
	for f in job.fields { delete(f.name); delete(f.field); delete(f.password) }
	delete(job.fields)
	delete(job.cli_url); delete(job.cli_password)
	delete(job.local_cfg.host); delete(job.local_cfg.password)
	delete(job.argv_cfg.host); delete(job.argv_cfg.password)
	free(job)
}

@(private = "file")
servers_read_done :: proc(data: rawptr, word: u64) {
	job := (^Servers_Read)(data)
	app := job.app
	defer servers_read_free(job)
	for &s in app.servers {
		switch {
		case s.local && job.local:
			delete(s.url); delete(s.password)
			s.url, s.password = server_url(job.local_cfg), strings.clone(job.local_cfg.password)
		case s.argv && job.argv:
			delete(s.url); delete(s.password)
			s.url, s.password = server_url(job.argv_cfg), strings.clone(job.argv_cfg.password)
		case !s.local && !s.argv && s.password == "":
			// (by its name and the field read: a server renamed or edited meanwhile keeps what it has now)
			for f in job.fields {
				if f.name != s.name || f.field != s.field || f.password == "" { continue }
				s.password = strings.clone(f.password)
				if f.clear_text { app.servers_in_clear = true }
			}
		}
	}
	if app.servers_in_clear { servers_save(app) }   // (a password in clear: sealed now, if a store takes it)
	if job.seq == app.connect_seq { server_connect_now(app, job.index) }
}

// "host:port" or "https://host" as typed: a full address ("http://" when no scheme is said, no trailing slash).
server_normalize :: proc(url: string) -> string {
	u := strings.trim_space(url)
	u = strings.trim_right(u, "/")
	if !strings.has_prefix(u, "http://") && !strings.has_prefix(u, "https://") { u = strings.concatenate({"http://", u}, context.temp_allocator) }
	return u
}

// The base of the server connected ("" : none); an agent's command line.
server_base :: proc(app: ^App) -> string {
	if app.conn != nil && app.conn.acp != nil { return app.conn.acp.command_line }
	return app.conn != nil ? app.conn.http.base : ""
}

server_name :: proc(app: ^App) -> string { return app.server >= 0 && app.server < len(app.servers) ? app.servers[app.server].name : "" }

// Shows server `i`: its live connection at once, as it is (connections.odin); else a new connection, whose event stream loads
// everything when it connects (stream_up), while the one shown stays live in the background.
// `all`: every saved password is read, not only this server's (the start: those in clear are sealed then).
// `again`: its live connection is dropped first, with its world (Try again, a new address or password).
server_connect :: proc(app: ^App, i: int, all := false, again := false) {
	if i < 0 || i >= len(app.servers) { return }
	// (a server shown has its tab: a hidden one asked for comes back, hidden-servers.md)
	if app.servers[i].hidden { app.servers[i].hidden = false; servers_save(app) }
	app.connect_seq += 1
	if live := live_find(app, i); live != nil {
		if !again {
			if live != app.conn { world_show(app, live); server_shown(app, i) }
			return
		}
		shown := live == app.conn
		conn_disconnect(app, live)
		if shown { app.link = .Connecting }   // (it connects again: not Off)
	}
	when TOWER_DEMO {   // (no server to look for, no password to read: demo-data.md)
		server_connect_now(app, i)
		return
	}
	job := new(Servers_Read)
	job^ = {app = app, seq = app.connect_seq, index = i}
	for s, k in app.servers {
		if s.local && s.url == "" && (all || k == i) { job.local = true }
		if s.argv && s.url == "" && (all || k == i) {
			job.argv = true
			job.cli_url, job.cli_password = strings.clone(app.cli.url), strings.clone(app.cli.password)
		}
		if !s.local && !s.argv && s.password == "" && s.field != "" && (all || k == i) {
			append(&job.fields, Field_Read{name = strings.clone(s.name), field = strings.clone(s.field)})
		}
	}
	if !job.local && !job.argv && len(job.fields) == 0 {
		servers_read_free(job)
		server_connect_now(app, i)
		return
	}
	tasks.add(&app.cx.chores, servers_read_work, job)
}

// Connects to server `i`, all it needs known.
@(private = "file")
server_connect_now :: proc(app: ^App, i: int) {
	if i < 0 || i >= len(app.servers) { return }
	s := app.servers[i]
	c: ^Conn
	when TOWER_DEMO {
		c = demo_conn_make(app)
	} else {
		c = s.command != "" ? acp_conn_make(app, s) : conn_make(app, http_init(s.url, "opencode", s.password), HTTP_TRANSPORT, CONN_WORKERS)
	}
	c.server = i
	world_new(app, c)   // (the one shown stays live, parked: connections.odin)
	server_shown(app, i)
	open_next_take(app, i)
	when TOWER_DEMO { demo_start(app, c); return }
	if c.acp != nil { acp_start(c.acp); return }   // (its process is its event stream: acp.odin)
	conn_hold(c)   // (the event thread's: conn_release_post at its end)
	thread.create_and_start_with_data(c, events_thread, self_cleanup = true)
}

// Server `i` is the one shown, and the one the next start shows.
@(private = "file")
server_shown :: proc(app: ^App, i: int) {
	app.server = i
	if !app.servers[i].argv { settings_set(app, "server", app.servers[i].name) }
}

// What holds something of a server. Every one is here: a new one does not compile until it says what it forgets and what it hides
// (FEATURE_HIDE), what it holds and every flag
// that says something is on its way, since the answer will be dropped (answer) and could not lower it. A Remote is reset there too.
Feature :: enum u8 {
	View, Activity, Find, Waits, Permissions, Forms, Busy, Slash, Queue, Outgoing, Dialogs, Known, Facts, Mcp_Events, Stats, Changes, Integrations, Plugins,
	Automations, Artifacts, Server_Files, Mentions, Terminals, Outputs, Browser, Preview, Free_Limit,
}

@(rodata) FEATURE_FORGET := [Feature]proc(app: ^App){
	.View         = server_view_forget,
	.Activity     = activity_forget,
	.Find         = find_forget,
	.Waits        = waits_forget,
	.Permissions  = permissions_clear,
	.Forms        = forms_clear,
	.Busy         = busy_forget,
	.Slash        = slash_forget,
	.Queue        = queue_forget,
	.Outgoing     = outgoing_forget,
	.Dialogs      = server_dialogs_forget,
	.Known        = server_known_end,
	.Facts        = server_facts_forget,
	.Mcp_Events   = mcp_events_forget,
	.Stats        = stats_forget,
	.Changes      = changes_forget,
	.Integrations = integrations_forget,
	.Plugins      = plugins_forget,
	.Automations  = automations_forget,
	.Artifacts    = artifacts_forget,
	.Server_Files = nil,   // (the screen's only: FEATURE_HIDE)
	.Mentions     = mentions_forget,
	.Terminals    = nil,
	.Outputs      = nil,
	.Browser      = nil,
	.Preview      = nil,
	.Free_Limit   = free_limit_forget,
}

// What only the screen has of a server, gone or closed when its world leaves the screen (a switch, a disconnect), while the rest of
// the world is parked on its connection (connections.odin): the dialogs that hold its ids, and what is not part of a world. A
// parked world's forget (FEATURE_FORGET) must then touch nothing on the screen: it is another connection's.
@(rodata) FEATURE_HIDE := [Feature]proc(app: ^App){
	.View         = btw_close,   // (the panel is a view of the screen; its composer's text waits in the session's draft)
	.Activity     = nil,
	.Find         = nil,
	.Waits        = nil,
	.Permissions  = nil,
	.Forms        = nil,
	.Busy         = nil,
	.Slash        = nil,
	.Queue        = nil,
	.Outgoing     = nil,
	.Dialogs      = server_dialogs_hide,
	.Known        = pair_forget,
	.Facts        = nil,
	.Mcp_Events   = nil,
	.Stats        = stats_hide,
	.Changes      = nil,   // (its view follows the world's state machine: it closes with it, and opens again with it)
	.Integrations = nil,
	.Plugins      = nil,
	.Automations  = automations_hide,
	.Artifacts    = artifacts_hide,
	.Server_Files = server_files_forget,
	.Mentions     = nil,
	.Terminals    = terminals_forget,   // (a shell lives on its server: it runs on there, and is listed again)
	.Outputs      = output_views_forget,
	.Browser      = browser_forget,
	.Preview      = preview_forget,
	.Free_Limit   = nil,
}

// The world shown is dropped: what the screen has of it, then what was read from it. `app.conn` is still that server: what must be
// undone there can be asked of it (changes_forget, integrations_forget).
server_forget :: proc(app: ^App) {
	world_hide(app)
	world_forget(app)
}

world_hide :: proc(app: ^App) { for hide in FEATURE_HIDE { if hide != nil { hide(app) } } }

// What was read from the connection whose world is in the App, in the order of Feature.
world_forget :: proc(app: ^App) {
	app.link = .Connecting
	for forget in FEATURE_FORGET { if forget != nil { forget(app) } }
}

@(private = "file")
server_view_forget :: proc(app: ^App) {
	pane := main_pane(app)   // (the main view goes home: its session is the server's left)
	chat_home(app)
	remote.reset(&pane.read)
	for id in app.nav.drilled { delete(id) }
	clear(&app.nav.drilled)
	for st in app.nav.steps { delete(st.id) }
	clear(&app.nav.steps)
	nav_clear(app)
}

// (Their ids are that server's: nothing acts on one with what came from another.)
@(private = "file")
server_dialogs_hide :: proc(app: ^App) {
	ui.palette_close(&app.palette.chooser)
	ui.view_close(&app.program_views, DELETE_VIEW)
	ui.view_close(&app.program_views, RENAME_VIEW)
	app.rename.at = .None
	sidebar_hold_end(app)
}

@(private = "file")
server_dialogs_forget :: proc(app: ^App) {
	for k in WORLD_DUE { app.cx.due[k] = {} }
	for &pane in app.panes {
		delete(pane.composer.fork_prompt)
		pane.composer.fork_prompt = ""
	}
	app.opened_first = false
	app.start_session = ""
}

// (What it owns, and then all of it.)
@(private = "file")
server_known_end :: proc(app: ^App) {
	agents_clear(app)
	models_clear(app)
	delete(app.server_version)
	server_urls_clear(app)
	delete(app.busy)
	delete(app.agents)
	delete(app.models)
	delete(app.permissions)
	virtual.arena_destroy(&app.sess_arena)
	virtual.arena_destroy(&app.proj_arena)
	app.known = {}
	app.cx.sessions_ver += 1   // (no list, no busy, no waits: what was made from them goes)
}

// The window closes. Every connection's threads are told; none is waited for, workers included (one may be blocked in a read: the
// process ends with it).
threads_stop :: proc(app: ^App) {
	for c in app.cx.conns { conn_stop(c) }
	terminals_stop(app)
	browser_stop(app)
}

////////////////////////////////
// The interface: the servers' tabs at the top of the sidebar, their menu, the link's state, the dialog that adds or edits one

// The state of the link to the server connected: a pip when it is up (the normal state), a lamp that breathes while it is not.
link_lamp :: proc(app: ^App, id: string, size: f32) {
	if online(app) { pip(id, ui.hue(.Green), size); return }
	if app.link == .Off { lamp(id, link_color(app), 1, size = size); return }   // (nothing is on its way: it does not breathe)
	lamp(id, link_color(app), 1, pulse = true, size = size)
	animate(app)
}

link_color :: proc(app: ^App) -> Color {
	switch app.link {
	case .Online:       return ui.hue(.Green)
	case .Auth_Refused, .Agent_Ended, .Agent_Sign_In: return ui.hue(.Red)
	case .Off:          return ui.theme_color("faint text")
	case .Connecting, .Retrying:
	}
	return ui.hue(.Yellow)
}

link_word :: proc(app: ^App) -> string {
	switch app.link {
	case .Connecting:   return i18n.tr("connecting")
	case .Online:       return i18n.tr("connected")
	case .Retrying:     return i18n.tr("reconnecting")
	case .Auth_Refused: return i18n.tr("auth refused")
	case .Agent_Ended:   return i18n.tr("stopped")
	case .Agent_Sign_In: return i18n.tr("sign-in needed")
	case .Off:           return i18n.tr("disconnected")
	}
	return ""
}

SERVER_MENU_KEY :: "server_menu"
SERVER_TAB_MENU_KEY :: "server_tab_menu"

// A tab per server, at the top of the sidebar: the toolkit's Underline tabs (ui.tabs_ex) over the sidebar's ground; a click on
// another shows it (connections.odin), and a right click (or Menu / Shift+F10) opens that tab's menu (server_tab_menu). Even a single server has its tab:
// the choice is always in the same place. After the tabs, the state of the link (a pip when it is up, a lamp that breathes
// while it is not) and the menu of the servers, which adds a server or an agent (no "+" of its own: two servers' names had
// no room beside it). Each tab keeps its full natural text width (server_tab_content); when the tabs exceed the row, the
// toolkit's strip scrolls with arrows and faded edges. The row starts with the sidebar's fold button (`v`: the sidebar's
// view), where the rail has it too (sidebar-rail.md).
server_tabs :: proc(app: ^App, v: ^ui.View, em: f32) {
	h := math.round(em * SERVER_TABS_H_EM)
	ui.next({width = ui.fill(), height = ui.px(h), axis = .X, cross = .Center})
	if ui.row(.Center, id = "###srv_tabs") {
		if sidebar_fold(v, em) { ui.space(ui.SPACE_1) } else { ui.space(ui.SPACE_3) }
		fs := math.round(em * FS_SMALL)
		ui.next({width = ui.fill(), height = ui.pct(1), axis = .X, cross = .Center})
		if ui.row(.Start, id = "###srv_tab_room") {
			room := ui.parent_box()
			room_w := room.rect.max.x - room.rect.min.x
			// (a tab per server that is not hidden: a tab's index is a position in `shown`, mapped to app.servers here)
			shown := servers_visible(app)
			names := make([]string, len(shown), context.temp_allocator)
			for i, k in shown { names[k] = label_safe(i18n.tr(app.servers[i].name)) }   // ("This computer" is the program's word)
			icons: []string
			if all := server_tab_icons(app); all != nil {
				icons = make([]string, len(shown), context.temp_allocator)
				for i, k in shown { icons[k] = all[i] }
			}
			chosen := -1
			for i, k in shown { if i == app.server { chosen = k } }
			if ui.tabs_over(.Underline, {ground = ui.theme_color("bar background")}) {
				if ui.style({font_size = fs}) {
					// (strictness 0 px width keeps the strip from inflating past ###srv_tab_room when a single tab is wider than the sidebar)
					if room_w > 0 { ui.next({width = ui.px(room_w, 0), height = ui.pct(1)}) }
					tab_ctx := Server_Tab_Ctx{icons = icons, fs = fs}
					res := ui.tabs_ex("###srv_tab", names, icons, &chosen, {style = .Underline, reorder = true, content = server_tab_content, user = &tab_ctx})
					if res.moved.from >= 0 {
						server_move(app, shown[res.moved.from], shown[res.moved.to])
					} else if res.changed && chosen >= 0 && shown[chosen] != app.server {
						server_connect(app, shown[chosen])
					}
					if res.menu >= 0 {
						app.tab_menu = shown[res.menu]
						ui.menu_open(SERVER_TAB_MENU_KEY, res.menu_at, from_keyboard = res.menu_keyboard)
					}
				}
			}
		}
		ui.space(ui.SPACE_1)
		link_lamp(app, "###srv_lamp", em * 0.8)
		menu := ui.button("srv_menu", icon = lucide.CHEVRON_DOWN, o = {tip = i18n.tr("Servers"), height = h - 2 * math.round(em * 0.15), face = .Ghost})
		if menu.clicked { ui.menu_open(SERVER_MENU_KEY, menu.box.rect, menu.box.key) }
		ui.space(ui.SPACE_3)
	}
	server_menu(app, SERVER_MENU_KEY, em)
	server_tab_menu(app, SERVER_TAB_MENU_KEY, em)
}

// What a tab of a live connection in the background shows (connections.odin world_marks): a wait, else a run. nil when no tab has
// a mark: the tabs keep no room for an icon. (Temp.)
server_tab_icons :: proc(app: ^App) -> []string {
	icons: []string
	for c in app.live {
		if c == app.conn || (!c.waiting && !c.running) || c.server < 0 || c.server >= len(app.servers) { continue }
		if icons == nil { icons = make([]string, len(app.servers), context.temp_allocator) }
		icons[c.server] = c.waiting ? lucide.BELL_DOT : lucide.CIRCLE_DOT
	}
	return icons
}

// A tab's own menu (a right click, Menu, Shift+F10): its connection, and its entry.
server_tab_menu :: proc(app: ^App, key: string, em: f32) {
	i := app.tab_menu
	open := ui.menu(key, em * 16)   // (a statement: the menu ends with the procedure, ui.menu)
	if !open || i < 0 || i >= len(app.servers) { return }
	if live := live_find(app, i); live != nil {
		if ui.menu_item(i18n.tr("Disconnect"), icon = lucide.UNPLUG).clicked { conn_disconnect(app, live) }
	} else {
		if ui.menu_item(i18n.tr("Connect"), icon = lucide.PLUG).clicked { server_connect(app, i) }
	}
	ui.menu_separator()
	s := app.servers[i]
	if s.command != "" {
		if ui.menu_item(i18n.tr("Edit this agent…"), icon = lucide.PENCIL).clicked { agent_edit_open(app, i) }
	} else {
		if ui.menu_item(i18n.tr("Edit this server…"), icon = lucide.PENCIL, disabled = s.local || s.argv).clicked { server_edit_open(app, i) }
	}
	if ui.menu_item(i18n.tr("Hide"), icon = lucide.EYE_OFF, disabled = !server_hideable(app, i)).clicked { server_hide(app, i, true) }
}

@(private = "file")
Server_Tab_Ctx :: struct {
	icons: []string,
	fs:    f32,
}

// Each server tab keeps its full natural text width (strictness 1, no truncation) so the strip scrolls via < / > arrows
// instead of compressing or eliding server names.
@(private = "file")
server_tab_content :: proc(user: rawptr, t: ui.Tab_Content) {
	ctx := (^Server_Tab_Ctx)(user)
	pad := math.round(ctx.fs * 0.7)
	ui.spacer(ui.px(pad))
	if t.index < len(ctx.icons) && ctx.icons[t.index] != "" {
		ui.icon(ctx.icons[t.index], ctx.fs * 1.3)
		ui.spacer(ui.px(math.round(ctx.fs * 0.25)))
	}
	ui.next({width = ui.text_size(0), height = ui.pct(1), text_pad = 0, font_size = ctx.fs})
	ui.build_box({.Draw_Text, .No_Text_Trunc}, t.label)
	ui.spacer(ui.px(pad))
}

Server_Edit :: struct {
	index:    int,          // the server edited (-1: a new one)
	name:     ui.Line_Edit,
	url:      ui.Line_Edit,
	password: ui.Line_Edit,
	password_shown: bool,   // the password's eye: shown as text
}

server_edit_open :: proc(app: ^App, i: int) {
	e := &app.server_edit
	ui.view_open(&app.program_views, SERVER_VIEW, app)
	e.password_shown = false   // (each time it opens, hidden)
	e.index = i
	if i >= 0 {
		s := app.servers[i]
		ui.line_edit_set(&e.name, s.name)
		ui.line_edit_set(&e.url, s.url)
		ui.line_edit_set(&e.password, s.password)
	} else {
		ui.line_edit_set(&e.name, "")
		ui.line_edit_set(&e.url, "")
		ui.line_edit_set(&e.password, "")
	}
}

server_menu :: proc(app: ^App, key: string, em: f32) {
	if !ui.menu_is_open(key) { app.facts.shell_menu_read = false }
	if ui.menu(key, em * 26) {
		// (once per opening: what its shell submenu shows, read again)
		if !app.facts.shell_menu_read && app.conn != nil && caps_has(app, .Server_Config) {
			app.facts.shell_menu_read = true
			shell_menu_read(app)
		}
		hidden := 0
		for s, i in app.servers {
			if s.hidden { hidden += 1; continue }
			label := fmt.tprintf("%s   %s###srv%d", label_safe(i18n.tr(s.name)), label_safe(s.command != "" ? s.command : s.url), i)
			if ui.menu_item(label, "", i == app.server, icon = s.command != "" ? lucide.BOT : lucide.SERVER).clicked && i != app.server { server_connect(app, i) }
		}
		// (a hidden server shown again: chosen here, it comes back to the tabs and connects)
		if hidden > 0 {
			if ui.menu_submenu(i18n.tr("Hidden servers"), lucide.EYE_OFF, icon_font = ui.lucide_icons()) {
				for s, i in app.servers {
					if !s.hidden { continue }
					label := fmt.tprintf("%s   %s###srvh%d", label_safe(i18n.tr(s.name)), label_safe(s.command != "" ? s.command : s.url), i)
					if ui.menu_item(label, icon = lucide.EYE).clicked { server_hide(app, i, false) }
				}
			}
		}
		ui.menu_separator()
		if ui.menu_item(i18n.tr("Add a server…"), icon = lucide.PLUG).clicked { server_edit_open(app, -1) }
		if ui.menu_item(i18n.tr("Add an agent…"), icon = lucide.BOT).clicked { agent_edit_open(app, -1) }
		cur := app.server >= 0 && app.server < len(app.servers) ? app.servers[app.server] : Server{local = true}
		if cur.command != "" {
			if ui.menu_item(i18n.tr("Edit this agent…"), icon = lucide.PENCIL).clicked { agent_edit_open(app, app.server) }
		} else {
			if ui.menu_item(i18n.tr("Edit this server…"), icon = lucide.PENCIL, disabled = cur.local || cur.argv).clicked { server_edit_open(app, app.server) }
		}
		// (this server's terminal shell, as opencode 2.3.0's server menu; an agent has none)
		if caps_has(app, .Server_Config) {
			if ui.menu_submenu(i18n.tr("Terminal shell"), lucide.SQUARE_TERMINAL, disabled = app.conn == nil, icon_font = ui.lucide_icons()) { shell_menu_items(app) }
		}
	}
}

SERVER_DIALOG_TOP :: 0.2   // of the window's height

server_view :: proc(v: ^ui.View, app: ^App) {
	e := &app.server_edit
	em := ui.font_size()
	ui.view_title(v, e.index >= 0 ? i18n.tr("Edit the server") : i18n.tr("Add a server"))
	{
		ui.space(ui.SPACE_4)
		field :: proc(id, label, hint: string, f: ^ui.Line_Edit, em: f32, secret := false, reveal: ^bool = nil) -> ui.Edit_Result {
			res: ui.Edit_Result
			ui.next({width = ui.fill(), height = ui.children_sum(), axis = .X, cross = .Center})
			if ui.row(.Center, id = id) {
				ui.space(ui.PAGE_MARGIN)
				text("k", label, ui.theme_color("weak text"), ui.Style_Mod{font_size = math.round(em * FS_NOTE), height = ui.px(em * 1.5)}, ui.px(em * 6))
				ui.next({width = ui.fill(), height = ui.px(math.round(em * FIELD_H_EM)), axis = .X, cross = .Center})
				if ui.well("###w", .X) {
					if ui.tags("bare") {
						ui.next({width = ui.fill(), height = ui.pct(1), text_pad = em * 0.5})
						res = ui.line_edit("###e", f, {placeholder = hint, kind = secret ? .Secret : .Plain, reveal = reveal})
					}
				}
				ui.space(ui.PAGE_MARGIN)
			}
			ui.space(ui.SPACE_2)
			return res
		}
		r1 := field("###fn", i18n.tr("Name"), i18n.tr("Work laptop"), &e.name, em)
		r2 := field("###fu", i18n.tr("Address"), "http://host:4096", &e.url, em)
		r3 := field("###fp", i18n.tr("Password"), i18n.tr("none"), &e.password, em, secret = true, reveal = &e.password_shown)
		if ui.tags("weak") {
			ui.next({width = ui.fill(), height = ui.children_sum(), axis = .X})
			if ui.row() {
				ui.spacer(ui.px(em * 7.4))
				text("h", i18n.tr("the server's OPENCODE_SERVER_PASSWORD, as user opencode"), ui.theme_color("faint text"), ui.Style_Mod{font_size = math.round(em * FS_SMALL), height = ui.px(em * 1.3)}, ui.fill())
				ui.space(ui.PAGE_MARGIN)
			}
			if note := password_note(app); note != "" {
				ui.next({width = ui.fill(), height = ui.children_sum(), axis = .X})
				if ui.row(id = "###storenote") {
					ui.spacer(ui.px(em * 7.4))
					ui.next({width = ui.fill(), height = ui.children_sum(), axis = .Y})
					if ui.column() { info_line(app, "###note", note, em, ui.hue(.Yellow)) }
					ui.space(ui.PAGE_MARGIN)
				}
			}
		}
		ui.space(ui.SPACE_4)
		name := strings.trim_space(ui.line_edit_string(&e.name))
		url := strings.trim_space(ui.line_edit_string(&e.url))
		taken := false
		for s, i in app.servers { if s.name == name && i != e.index { taken = true } }
		valid := name != "" && url != "" && !taken
		save := r1.committed || r2.committed || r3.committed
		ui.next({width = ui.fill(), height = ui.children_sum(), axis = .X, cross = .Center})
		if ui.row(.Center) {
			ui.space(ui.PAGE_MARGIN)
			if e.index >= 0 {
				if ui.button("rm", i18n.tr("Remove"), lucide.TRASH_2, {intent = .Danger}).clicked {
					server_remove(app, e.index)
					ui.view_end(v, ui.VIEW_CANCELLED)
				}
			}
			ui.spacer(ui.fill())
			if taken { text("tk", i18n.tr("That name is taken"), ui.hue(.Red), ui.Style_Mod{font_size = math.round(em * FS_SMALL), height = ui.px(em * 1.5)}); ui.space(ui.SPACE_2) }
			if ui.button("cancel", i18n.tr("Cancel")).clicked { ui.view_end(v, ui.VIEW_CANCELLED) }
			ui.space(ui.CONTROL_GAP)
			if ui.button("ok", ui.text_shown(e.index >= 0 ? i18n.tr("Save and connect") : i18n.tr("Add and connect")), lucide.CHECK, {intent = .Success, disabled = !valid}).clicked { save = true }
			ui.space(ui.PAGE_MARGIN)
		}
		if save && valid {
			s := Server{name = strings.clone(name), url = strings.clone(server_normalize(url)), password = strings.clone(ui.line_edit_string(&e.password))}
			i := e.index
			forget := ""   // (after the save: the old field's item goes once the new password is sealed)
			if i >= 0 {
				old := app.servers[i]
				field, drop := server_password_moves(old, s)
				s.field = strings.clone(field)
				forget = strings.clone(drop, context.temp_allocator)
				roster_forget(app, old.name)   // (another address may be another server: its rows come with its list)
				server_free(old)
				app.servers[i] = s
			} else {
				append(&app.servers, s)
				i = len(app.servers) - 1
			}
			servers_save(app, forget = forget)
			ui.view_end(v, ui.VIEW_CANCELLED)
			server_connect(app, i, again = true)   // (a new address or password: its live connection goes)
		}
		ui.space(ui.SPACE_4)
	}
}

SECRET_ASK_S :: 5   // how long what the store answered holds

// Whether a store answers, as the chores last found it: secrets.available waits on the system, so it is never called on the interface's
// thread. Read by the dialog at each frame, asked again SECRET_ASK_S after the last ask (a service may start), one ask at a time.
@(private = "file") store_up, store_known, store_asking: bool   // (atomic: a chore writes them)
@(private = "file") store_asked: time.Tick                      // (the interface's thread only)

secret_available :: proc(app: ^App) -> (up, known: bool) {
	stale := !sync.atomic_load(&store_known) || time.duration_seconds(time.tick_since(store_asked)) >= SECRET_ASK_S
	if stale && !sync.atomic_load(&store_asking) {
		sync.atomic_store(&store_asking, true)
		store_asked = time.tick_now()
		tasks.add(&app.cx.chores, secret_ask_work, app)
	}
	return sync.atomic_load(&store_up), sync.atomic_load(&store_known)
}

@(private = "file")
secret_ask_work :: proc(data: rawptr) {
	app := (^App)(data)
	up := secrets.available()
	changed := !sync.atomic_load(&store_known) || up != sync.atomic_load(&store_up)
	sync.atomic_store(&store_up, up)
	sync.atomic_store(&store_known, true)
	sync.atomic_store(&store_asking, false)
	if changed { ui.post(&app.state, proc(data: rawptr, word: u64) {}, nil) }   // (a frame: the dialog says what is known now)
}

// What the server dialog says of where a password goes: "" when it is sealed. What it says of the servers is what their last save found
// (App.passwords_in_clear): a keyring unlocked since, and the next save moves the password there.
password_note :: proc(app: ^App) -> string {
	up, known := secret_available(app)
	if !known || (up && !app.passwords_in_clear) { return "" }   // (not known yet: nothing said rather than a warning that may be wrong)
	return i18n.tr("No usable Secret Service (none here, or its keyring is locked): the password stays in clear in servers.txt, which only you can read (mode 0600).")
}

// A server edited: the field it keeps, and the field whose item the save forgets. A password left empty that could not be opened (a locked
// keyring) keeps its field, which names its item whatever the server is called: it is the only copy, and renaming must not lose it. A
// password typed or removed leaves the old field to forget, after the new one is sealed.
server_password_moves :: proc(old, new: Server) -> (field, forget: string) {
	if new.password == "" && old.password == "" { return old.field, "" }
	return "", old.field
}

// Moves server `from` to `to` (drag or keyboard reorder on the tab strip): updates the shown index, every live
// connection's index, any open tab menu or edit dialog, and saves the new order to servers.txt.
server_move :: proc(app: ^App, from, to: int) {
	if from == to || from < 0 || from >= len(app.servers) || to < 0 || to >= len(app.servers) { return }
	app.server = ui.list_move(app.servers[:], from, to, app.server)
	seen_conn := false
	for c in app.live {
		if c == app.conn { seen_conn = true }
		if c.server >= 0 { c.server = ui.reorder_index_after(from, to, c.server) }
	}
	if app.conn != nil && !seen_conn && app.conn.server >= 0 {
		app.conn.server = ui.reorder_index_after(from, to, app.conn.server)
	}
	if app.tab_menu >= 0 { app.tab_menu = ui.reorder_index_after(from, to, app.tab_menu) }
	if app.server_edit.index >= 0 { app.server_edit.index = ui.reorder_index_after(from, to, app.server_edit.index) }
	if app.agent_edit.index >= 0 { app.agent_edit.index = ui.reorder_index_after(from, to, app.agent_edit.index) }
	servers_save(app)
}

server_remove :: proc(app: ^App, i: int) {
	if i < 0 || i >= len(app.servers) || app.servers[i].local { return }
	if live := live_find(app, i); live != nil { conn_disconnect(app, live) }
	for c in app.live { if c.server > i { c.server -= 1 } }
	s := app.servers[i]
	roster_forget(app, s.name)
	ordered_remove(&app.servers, i)
	servers_save(app, forget = s.field)
	server_free(s)
	if app.server == i {
		server_connect(app, 0)
	} else if app.server > i {
		app.server -= 1
	}
}

