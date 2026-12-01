// An ACP agent as a connection (src/md/infrastructure/agents.md): its process and its JSON-RPC are gt:rpc's, its
// translation is here. The agent's updates become the events of opencode's stream, posted as the stream's are; Tower's
// requests are answered from what the agent said (the sessions, their messages kept for the run) or become its methods.
// Nothing here runs on the interface's thread but the posts it makes: the drains run on the agent's own worker, the
// calls on the connection's.
package tower

import "core:encoding/json"
import "core:fmt"
import "core:log"
import "core:mem"
import "core:mem/virtual"
import "core:net"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:time"
import fsx "gt:fsx"
import tk_json "gt:json"
import rpc "gt:rpc"
import tasks "gt:tasks"
import "gt:ui"
import i18n "gt:i18n"

ACP_PROTOCOL :: 1                     // v1 first (agents.md, "v1 first")
ACP_CALL_TIMEOUT :: 120 * time.Second  // initialize, a new session, a load, the list; never a prompt: a turn has no bound
ACP_DRAIN_BUDGET :: 256                // messages per drain: a burst is spread, the wake comes again
ACP_AUTH_REQUIRED :: -32000            // ACP's auth_required
ACP_FIND_BOUND :: 20000                // entries an @ search reads at most: a home folder must not hold a worker for long
ACP_LIST_BOUND :: 500                  // entries of a folder an @ list gives at most
ACP_DEFAULT :: "default"               // the value of a level that the composer shows as its own "default"

@(private = "file")
Tag :: enum u64 { Initialize = 1, List, New, Load, Prompt, Set }

Acp :: struct {
	app:          ^App,
	conn:         ^Conn,
	command:      []string,   // (owned)
	env:          []string,   // the child's whole environment (nil: this process's; a test's agent sets it)
	command_line, folder, name, login: string,   // (owned) login: what a person runs to sign in (agents.md, "Authentication")
	peer:         ^rpc.Peer,
	pool:         tasks.Pool, // one thread: the drains, one at a time and in order
	lock:         sync.Mutex, // what follows, and closing
	closing:      bool,
	arena:        virtual.Arena,
	alloc:        mem.Allocator,
	up:           bool,
	load_session, can_list: bool,
	image, embedded: bool,    // promptCapabilities: image blocks, embedded resources
	version:      string,
	// (the last lists a session gave: Tower's pickers read one per connection, agents.md "As built (step 4)")
	catalog:      [Acp_Setting][dynamic]Acp_Value,
	commands:     [dynamic]Acp_Value,
	caps_said:    Backend_Caps,   // the caps posted to the connection so far (they only grow)
	sessions:     [dynamic]^Acp_Session,
	perms:        [dynamic]Acp_Permission,
	forms:        [dynamic]Acp_Form,
	unsupported:  int,        // requests it had no answer for (the caps test reads it)
	made:         int,        // the ids it made
	// (the interface's thread only: what the home page says of it, set by posts)
	end_text:     string,     // (owned) why it ended: its last words on its standard error
}

// A session as the agent's connection knows it: the agent owns its history, this is what Tower saw of it in this run.
Acp_Session :: struct {
	id, cwd, title: string,
	parent:    string,            // a sub-agent's: the session that announced it (subagent_update)
	agent:     string,            // a sub-agent's type (the subagent_update's description)
	card:      string,            // a sub-agent's card in its parent: the id of the task's message
	created, updated: f64,
	busy:      bool,
	loaded:    bool,              // its messages are known (made here, or replayed by session/load)
	loading:   bool,              // a replay runs: what comes is history, no run is said
	waiting:   [dynamic]^Request, // pages asked during the replay
	messages:  [dynamic]Acp_Message,
	assistant: int,               // the open answer (-1: none)
	part:      int,               // its open text or thinking (-1: none)
	choices:   [Acp_Setting]Acp_Choice,
}

// What a session can be set to: its mode (Tower's agent), its model, its level of thought (Tower's variant).
Acp_Setting :: enum u8 { Mode, Model, Effort }

Acp_Choice :: struct {
	values:  [dynamic]Acp_Value,
	current: string,
	option:  string,   // its config option's id; "": the agent's own method (session/set_mode, session/set_model)
}

// A value the agent offers: a mode, a model, a level of thought, a command (its name is the id).
Acp_Value :: struct { id, name, description: string }

Acp_Message :: struct {
	id:        string,
	user:      bool,
	text:      [dynamic]u8,       // a user's
	files:     string,            // a user's files, as the prompt's JSON gave them ("": none)
	agent, model, variant: string,   // an answer's: what the session was set to when it started
	created, completed: f64,
	finish:    string,
	parts:     [dynamic]Acp_Part,
}

Acp_Part :: struct {
	kind:    Part_Kind,
	ordinal: int,
	text:    [dynamic]u8,
	tool_id, name, status, input, output: string,
}

Acp_Permission :: struct {
	id:       string,
	rpc_id:   rpc.Id,
	session:  string,
	options:  [dynamic]Acp_Option,
}

Acp_Option :: struct { id, kind: string }

// An elicitation waiting for its answer: the form Tower shows (its JSON, as GET /form gives it).
Acp_Form :: struct {
	id:      string,
	rpc_id:  rpc.Id,
	session: string,
	json:    string,
}

// A session/new on its way: the request it answers, the folder asked.
@(private = "file")
Acp_New :: struct { r: ^Request, cwd: string }

// A choice on its way: the request it answers once each of its calls is answered.
@(private = "file")
Acp_Set :: struct { r: ^Request, s: ^Acp_Session, left: int, failure: string }

@(private = "file")
Acp_Set_Call :: struct { set: ^Acp_Set, setting: Acp_Setting, value: string }

ACP_TRANSPORT :: Transport{call = acp_call, fetch = acp_fetch, close = acp_close}

// The connection of an agent entry: its process starts with acp_start.
acp_conn_make :: proc(app: ^App, s: Server, env: []string = nil) -> ^Conn {
	a := new(Acp)
	a.app = app
	a.command = acp_split_command(s.command)
	a.command_line = strings.clone(s.command)
	a.folder = strings.clone(s.folder)
	a.name = strings.clone(s.name)
	a.login = acp_login_command(s.command)
	if env != nil {
		a.env = make([]string, len(env))
		for e, i in env { a.env[i] = strings.clone(e) }
	}
	_ = virtual.arena_init_growing(&a.arena)
	a.alloc = virtual.arena_allocator(&a.arena)
	a.sessions = make([dynamic]^Acp_Session)
	a.perms = make([dynamic]Acp_Permission)
	a.forms = make([dynamic]Acp_Form, a.alloc)
	for &list in a.catalog { list = make([dynamic]Acp_Value, a.alloc) }
	a.commands = make([dynamic]Acp_Value, a.alloc)
	a.caps_said = AGENT_CAPS
	c := conn_make(app, {}, ACP_TRANSPORT, CONN_WORKERS, caps = AGENT_CAPS)
	c.acp = a
	a.conn = c
	return c
}

// (The interface's thread.) The process starts, initialize is asked; the connection is held until its end is drained.
acp_start :: proc(a: ^Acp) {
	conn_hold(a.conn)
	tasks.start(&a.pool, {threads = 1})
	dir := a.folder
	if dir != "" && !os.is_dir(dir) { dir = "" }   // (a folder gone: the agent starts where Tower runs; each session says its cwd)
	a.peer = rpc.start({command = a.command, dir = dir, env = a.env, wake = acp_wake, wake_user = a})
	// (sub-agents as sessions, questions as forms, a command's output as text: agents.md, "As built (step 4, what Claude
	// Code offers)"; the terminal_output keys are the _meta extension of Claude's and Codex's adapters)
	params := fmt.tprintf(`{{"protocolVersion":%d,"clientCapabilities":{{"fs":{{"readTextFile":false,"writeTextFile":false}},"terminal":false,"subagents":{{}},"elicitation":{{"form":{{}}}},"_meta":{{"terminal_output":true,"terminal_output_delta":true}}}},"clientInfo":{{"name":"Tower","version":%s}}}}`, ACP_PROTOCOL, tk_json.quote(APP_VERSION))
	rpc.call(a.peer, "initialize", params, tag = u64(Tag.Initialize), timeout = ACP_CALL_TIMEOUT)
}

// Its end is asked (a server switch, the window closed): its input closes, then the tree goes. Any thread.
acp_stop :: proc(a: ^Acp) { if a.peer != nil { rpc.stop(a.peer) } }

// On a chore, once nothing holds the connection: no drain runs after this, the process is gone.
@(private = "file")
acp_close :: proc(c: ^Conn) {
	a := c.acp
	if a == nil { return }
	sync.lock(&a.lock)
	a.closing = true   // (a wake from now on queues nothing)
	sync.unlock(&a.lock)
	tasks.stop(&a.pool)
	if a.peer != nil { rpc.destroy(a.peer) }
	for s in a.sessions { delete(s.waiting) }
	delete(a.sessions)
	delete(a.perms)
	virtual.arena_destroy(&a.arena)
	for x in a.command { delete(x) }
	delete(a.command)
	for x in a.env { delete(x) }
	delete(a.env)
	delete(a.command_line); delete(a.folder); delete(a.name); delete(a.login); delete(a.end_text)
	free(a)
	c.acp = nil
}

@(private = "file")
acp_fetch :: proc(c: ^Conn, method, path, body: string, allocator: mem.Allocator) -> (status: int, resp: string, ok: bool) { return 0, "", false }

// A peer's thread: messages wait. A drain goes to the agent's worker (never the interface's).
@(private = "file")
acp_wake :: proc(user: rawptr) {
	a := (^Acp)(user)
	sync.lock(&a.lock)
	defer sync.unlock(&a.lock)
	if !a.closing { tasks.add(&a.pool, acp_drain, a) }
}

@(private = "file")
acp_drain :: proc(data: rawptr) {
	a := (^Acp)(data)
	rpc.drain(a.peer, acp_on_message, a, ACP_DRAIN_BUDGET)
	free_all(context.temp_allocator)
}

////////////////////////////////
// The command line

// "agy acp" as its words; a quoted part with spaces stays one word ("C:/Program Files/x/agent.exe" --acp). (Owned.)
acp_split_command :: proc(line: string) -> []string {
	out := make([dynamic]string)
	b := strings.builder_make(context.temp_allocator)
	quoted, has := false, false
	for r in line {
		switch {
		case r == '"':
			quoted, has = !quoted, true
		case (r == ' ' || r == '\t') && !quoted:
			if has { append(&out, strings.clone(strings.to_string(b))); strings.builder_reset(&b); has = false }
		case:
			strings.write_rune(&b, r)
			has = true
		}
	}
	if has { append(&out, strings.clone(strings.to_string(b))) }
	return out[:]
}

// What a person runs in a terminal to sign in to the agent of this command line (owned).
acp_login_command :: proc(line: string) -> string {
	parts := acp_split_command(line)
	defer { for p in parts { delete(p) }; delete(parts) }
	program := len(parts) > 0 ? strings.to_lower(filepath.stem(filepath.base(parts[0])), context.temp_allocator) : ""
	for p in AGENT_PRESETS {
		if p.login == "" { continue }
		if p.program == program || (p.npx != "" && strings.trim_space(line) == p.npx) { return strings.clone(p.login) }
	}
	return strings.concatenate({line, " --login"})
}

////////////////////////////////
// Events, written as opencode's stream writes them (model.odin apply_event reads them)

@(private = "file")
Ev :: struct {
	b: strings.Builder,
	w: tk_json.Writer,
}

@(private = "file")
ev_start :: proc(e: ^Ev, kind, sid: string) {
	e.b = strings.builder_make(context.temp_allocator)
	e.w = tk_json.writer_make(&e.b)
	tk_json.begin_object(&e.w)
	tk_json.key(&e.w, "type"); tk_json.write_text(&e.w, kind)
	tk_json.key(&e.w, "created"); tk_json.write_number(&e.w, now_epoch_ms())
	tk_json.key(&e.w, "data"); tk_json.begin_object(&e.w)
	if sid != "" { tk_json.key(&e.w, "sessionID"); tk_json.write_text(&e.w, sid) }
}

@(private = "file")
ev_text :: proc(e: ^Ev, k, v: string) { tk_json.key(&e.w, k); tk_json.write_text(&e.w, v) }

@(private = "file")
ev_post :: proc(a: ^Acp, e: ^Ev) {
	tk_json.end_object(&e.w)
	tk_json.end_object(&e.w)
	m := event_read(a.conn, strings.to_string(e.b))
	if !ui.post(&a.app.state, on_event, m, EVENT_WORD) { event_free(m) }
}

// An event with no data but its session.
@(private = "file")
ev_simple :: proc(a: ^Acp, kind, sid: string) {
	e: Ev
	ev_start(&e, kind, sid)
	ev_post(a, &e)
}

////////////////////////////////
// What the agent sends

@(private = "file")
acp_on_message :: proc(p: ^rpc.Peer, m: ^rpc.Message, user: rawptr) {
	a := (^Acp)(user)
	sync.lock(&a.lock)
	defer sync.unlock(&a.lock)
	switch m.kind {
	case .Reply:        acp_reply(a, m)
	case .Notification: if m.method == "session/update" { acp_update(a, m.params) }
	case .Request:      acp_request(a, m)
	case .Bad:          log.warnf("agent %s: %v (%d bytes): %s", a.name, m.bad, m.size, m.text)
	case .Ended:        acp_ended(a, m.end)
	}
}

@(private = "file")
acp_reply :: proc(a: ^Acp, m: ^rpc.Message) {
	switch Tag(m.tag) {
	case .Initialize:
		if !m.ok {
			if m.error.code == ACP_AUTH_REQUIRED { acp_sign_in(a) }
			acp_down(a, acp_failure(m), false)
			return
		}
		a.up = true
		caps := tk_json.get(m.result, "agentCapabilities")
		a.load_session = tk_json.boolean(caps, "loadSession")
		a.can_list = tk_json.get(caps, "sessionCapabilities", "list") != nil
		a.version = strings.clone(tk_json.text(m.result, "agentInfo", "version"), a.alloc)
		a.image = tk_json.boolean(caps, "promptCapabilities", "image")
		a.embedded = tk_json.boolean(caps, "promptCapabilities", "embeddedContext")
		if a.image || a.embedded { acp_caps_grow(a, {.Attachments}) }   // (before the stream is up: the composer is built with it)
		ui.post(&a.app.state, proc(data: rawptr, word: u64) { conn_stream_up((^Conn)(data)) }, a.conn)
		if a.can_list { rpc.call(a.peer, "session/list", "{}", tag = u64(Tag.List), timeout = ACP_CALL_TIMEOUT) }
	case .List:
		if !m.ok { return }   // (the list is a help: new sessions work without it)
		for it in tk_json.array(m.result, "sessions") {
			id := tk_json.text(it, "sessionId")
			if id == "" || acp_session(a, id) != nil { continue }
			s := acp_session_add(a, id, tk_json.text(it, "cwd"))
			s.title = strings.clone(tk_json.text(it, "title"), a.alloc)
			if t := acp_time(tk_json.text(it, "updatedAt")); t > 0 { s.created, s.updated = t, t }
		}
		ev_simple(a, "session.updated", "")   // (the list is read again: refresh_soon)
	case .New:
		n := (^Acp_New)(m.user)
		defer { delete(n.cwd); free(n) }
		if !m.ok {
			if m.error.code == ACP_AUTH_REQUIRED { acp_sign_in(a) }
			acp_finish(n.r, m.error.code == ACP_AUTH_REQUIRED ? 403 : 502, acp_error_body(acp_failure(m)))
			return
		}
		id := tk_json.text(m.result, "sessionId")
		s := acp_session_add(a, id, n.cwd)
		s.loaded = true
		// (its caps before its answer: the new session's first prompt sets its mode and model when the caps allow it)
		acp_choices_read(a, s, m.result)
		acp_catalog_note(a, s)
		acp_finish(n.r, 200, fmt.tprintf(`{{"data":{{"id":%s}}}}`, tk_json.quote(id)))
		ev_simple(a, "session.created", id)
	case .Load:
		s := (^Acp_Session)(m.user)
		acp_answer_close(a, s, "")
		s.loading = false
		s.loaded = m.ok
		for c in a.sessions { if c.parent == s.id { c.loading = false } }   // (its children replayed with it)
		if m.ok {
			acp_choices_read(a, s, m.result)
			acp_catalog_note(a, s)
			acp_selected(a, s)
		}
		for r in s.waiting {
			if m.ok { acp_finish(r, 200, acp_page(a, s)) } else { acp_finish(r, 502, acp_error_body(acp_failure(m))) }
		}
		clear(&s.waiting)
	case .Prompt:
		acp_turn_end(a, (^Acp_Session)(m.user), m)
	case .Set:
		call := (^Acp_Set_Call)(m.user)
		set := call.set
		s := set.s
		if m.ok {
			// (set_config_option answers with every option: a model may change the levels it offers)
			if options, is := tk_json.get(m.result, "configOptions").(json.Array); is {
				acp_options_read(a, s, options)
			} else {
				s.choices[call.setting].current = strings.clone(call.value, a.alloc)
			}
			acp_catalog_note(a, s)
		} else if set.failure == "" {
			set.failure = strings.clone(acp_failure(m))
		}
		delete(call.value)
		free(call)
		set.left -= 1
		if set.left > 0 { return }
		acp_selected(a, s)   // (before the answer: the composer says the session's own values when it is answered)
		if set.failure != "" { acp_finish(set.r, 502, acp_error_body(set.failure)) } else { acp_finish(set.r, 200, "{}") }
		delete(set.failure)
		free(set)
	}
}

////////////////////////////////
// What a session can be set to (agents.md, "As built (step 4)")

// The modes, models and options of a session/new or session/load answer, or of an update. The config options come last:
// an agent that gives both says that they win.
@(private = "file")
acp_choices_read :: proc(a: ^Acp, s: ^Acp_Session, v: json.Value) {
	if modes, is := tk_json.get(v, "modes").(json.Object); is {
		c := &s.choices[.Mode]
		acp_choice_reset(a, c, tk_json.text(modes, "currentModeId"), "")
		for it in tk_json.array(modes, "availableModes") { acp_value_add(a, &c.values, tk_json.text(it, "id"), it) }
	}
	// (removed from the schema on 2026-06-01; Antigravity 1.5.18 still sends it)
	if models, is := tk_json.get(v, "models").(json.Object); is {
		c := &s.choices[.Model]
		acp_choice_reset(a, c, tk_json.text(models, "currentModelId"), "")
		for it in tk_json.array(models, "availableModels") { acp_value_add(a, &c.values, tk_json.text(it, "modelId"), it) }
	}
	acp_options_read(a, s, tk_json.array(v, "configOptions"))
}

// The config options Tower has a control for: a select of category mode, model or thought_level.
@(private = "file")
acp_options_read :: proc(a: ^Acp, s: ^Acp_Session, options: json.Array) {
	for o in options {
		setting: Acp_Setting
		switch tk_json.text(o, "category") {
		case "mode":          setting = .Mode
		case "model":         setting = .Model
		case "thought_level": setting = .Effort
		case:                 continue
		}
		if tk_json.text(o, "type") != "select" { continue }
		c := &s.choices[setting]
		acp_choice_reset(a, c, tk_json.text(o, "currentValue"), tk_json.text(o, "id"))
		for it in tk_json.array(o, "options") {
			if tk_json.has(it, "group") {
				for x in tk_json.array(it, "options") { acp_value_add(a, &c.values, tk_json.text(x, "value"), x) }
			} else {
				acp_value_add(a, &c.values, tk_json.text(it, "value"), it)
			}
		}
	}
}

@(private = "file")
acp_choice_reset :: proc(a: ^Acp, c: ^Acp_Choice, current, option: string) {
	clear(&c.values)
	c.current = strings.clone(current, a.alloc)
	c.option = strings.clone(option, a.alloc)
}

@(private = "file")
acp_value_add :: proc(a: ^Acp, list: ^[dynamic]Acp_Value, id: string, it: json.Value) {
	if id == "" { return }
	append(list, Acp_Value{strings.clone(id, a.alloc), strings.clone(tk_json.text(it, "name"), a.alloc), strings.clone(tk_json.text(it, "description"), a.alloc)})
}

@(private = "file")
acp_values_same :: proc(x, y: []Acp_Value) -> bool {
	if len(x) != len(y) { return false }
	for v, i in x { if v != y[i] { return false } }
	return true
}

// A session's lists become the connection's: the caps they feed grow first, then Tower is told to read them again.
@(private = "file")
acp_catalog_note :: proc(a: ^Acp, s: ^Acp_Session) {
	changed: [Acp_Setting]bool
	for setting in Acp_Setting {
		values := s.choices[setting].values[:]
		if len(values) == 0 || acp_values_same(a.catalog[setting][:], values) { continue }
		clear(&a.catalog[setting])
		append(&a.catalog[setting], ..values)   // (the strings are the arena's: shared, never freed one by one)
		changed[setting] = true
	}
	grow: Backend_Caps
	if len(a.catalog[.Mode]) > 0 { grow += {.Agents} }
	if len(a.catalog[.Model]) > 0 { grow += {.Models} }
	acp_caps_grow(a, grow)
	if changed[.Mode] { ev_simple(a, "agent.updated", "") }
	if changed[.Model] || changed[.Effort] { ev_simple(a, "model.updated", "") }
}

// What the agent announced, added to the connection's caps on the interface's thread (they never shrink in a run).
@(private = "file")
acp_caps_grow :: proc(a: ^Acp, caps: Backend_Caps) {
	if caps <= a.caps_said { return }
	a.caps_said += caps
	Grow :: struct { conn: ^Conn, caps: Backend_Caps }
	g := new(Grow)
	g^ = {a.conn, a.caps_said}
	if !ui.post(&a.app.state, proc(data: rawptr, word: u64) {
		g := (^Grow)(data)
		g.conn.caps += g.caps
		free(g)
	}, g) { free(g) }
}

// The agent and the model a session is set to, said as opencode says a choice (model.odin reads them).
@(private = "file")
acp_selected :: proc(a: ^Acp, s: ^Acp_Session) {
	if s.loading { return }
	if len(s.choices[.Mode].values) > 0 {
		e: Ev
		ev_start(&e, "session.agent.selected", s.id)
		ev_text(&e, "agent", s.choices[.Mode].current)
		ev_post(a, &e)
	}
	if len(s.choices[.Model].values) > 0 {
		e: Ev
		ev_start(&e, "session.model.selected", s.id)
		tk_json.key(&e.w, "model"); acp_model_json(&e.w, a, s.choices[.Model].current, s.choices[.Effort].current)
		ev_post(a, &e)
	}
}

@(private = "file")
acp_model_json :: proc(w: ^tk_json.Writer, a: ^Acp, model, variant: string) {
	tk_json.begin_object(w)
	tk_json.key(w, "id"); tk_json.write_text(w, model)
	tk_json.key(w, "providerID"); tk_json.write_text(w, a.name)
	if variant != "" { tk_json.key(w, "variant"); tk_json.write_text(w, variant) }
	tk_json.end_object(w)
}

// What an answer of the session is by: its mode, else the agent's own name (an agent with no modes).
@(private = "file")
acp_mode :: proc(a: ^Acp, s: ^Acp_Session) -> string {
	mode := s.choices[.Mode].current
	return mode != "" ? mode : a.name
}

// Why a call failed, in words (temp).
@(private = "file")
acp_failure :: proc(m: ^rpc.Message) -> string {
	switch m.local {
	case .Timed_Out: return i18n.tr("The agent did not answer in time")
	case .Ended:     return i18n.tr("The agent stopped")
	case .None:
	}
	return m.error.message != "" ? strings.clone(m.error.message, context.temp_allocator) : fmt.tprintf("error %d", m.error.code)
}

@(private = "file")
acp_error_body :: proc(message: string) -> string { return fmt.tprintf(`{{"message":%s}}`, tk_json.quote(message)) }

// A request that waited for the agent, answered: as a worker ends one (request_finish), from the drain.
@(private = "file")
acp_finish :: proc(r: ^Request, status: int, body: string) {
	r.status, r.ok = status, true
	r.resp = strings.clone(body, context.allocator)
	request_finish(r)
}

@(private = "file")
acp_session :: proc(a: ^Acp, id: string) -> ^Acp_Session {
	for s in a.sessions { if s.id == id { return s } }
	return nil
}

@(private = "file")
acp_session_add :: proc(a: ^Acp, id, cwd: string) -> ^Acp_Session {
	s := new(Acp_Session, a.alloc)
	now := now_epoch_ms()
	s^ = {id = strings.clone(id, a.alloc), cwd = strings.clone(cwd, a.alloc), created = now, updated = now, assistant = -1, part = -1}
	s.messages = make([dynamic]Acp_Message, a.alloc)
	s.waiting = make([dynamic]^Request)
	for &c in s.choices { c.values = make([dynamic]Acp_Value, a.alloc) }
	append(&a.sessions, s)
	return s
}

// An ISO time ("2026-11-27T10:00:00Z") as epoch ms; 0 when it is not one.
@(private = "file")
acp_time :: proc(iso: string) -> f64 {
	t, consumed := time.iso8601_to_time_utc(iso)
	if consumed == 0 { return 0 }
	return f64(time.time_to_unix_nano(t)) / NS_PER_MS
}

@(private = "file")
acp_id :: proc(a: ^Acp, prefix: string) -> string {
	a.made += 1
	return fmt.aprintf("%s_acp%d", prefix, a.made, allocator = a.alloc)
}

////////////////////////////////
// A turn

// The open text or thinking ends: its whole text said.
@(private = "file")
acp_part_close :: proc(a: ^Acp, s: ^Acp_Session) {
	if s.assistant < 0 || s.part < 0 { return }
	m := &s.messages[s.assistant]
	p := &m.parts[s.part]
	s.part = -1
	if s.loading { return }
	e: Ev
	ev_start(&e, p.kind == .Text ? "session.text.ended" : "session.reasoning.ended", s.id)
	ev_text(&e, "assistantMessageID", m.id)
	tk_json.key(&e.w, "ordinal"); tk_json.write_integer(&e.w, i64(p.ordinal))
	ev_text(&e, "text", string(p.text[:]))
	ev_post(a, &e)
}

// The open answer ends (another starts, or the turn ends).
@(private = "file")
acp_answer_close :: proc(a: ^Acp, s: ^Acp_Session, finish: string) {
	acp_part_close(a, s)
	if s.assistant < 0 { return }
	m := &s.messages[s.assistant]
	s.assistant = -1
	m.completed = now_epoch_ms()
	m.finish = strings.clone(finish, a.alloc)
	if s.loading { return }
	e: Ev
	ev_start(&e, "session.step.ended", s.id)
	ev_text(&e, "assistantMessageID", m.id)
	ev_text(&e, "finish", finish)
	ev_post(a, &e)
}

// The answer that what comes goes to: the open one, or a new one (id: the agent's messageId; "": the open one, else made).
@(private = "file")
acp_answer :: proc(a: ^Acp, s: ^Acp_Session, id: string) -> ^Acp_Message {
	if s.assistant >= 0 && (id == "" || s.messages[s.assistant].id == id) { return &s.messages[s.assistant] }
	acp_answer_close(a, s, "")
	mid := id != "" ? strings.clone(id, a.alloc) : acp_id(a, "msg")
	append(&s.messages, Acp_Message{id = mid, created = now_epoch_ms(), parts = make([dynamic]Acp_Part, a.alloc),
		agent = acp_mode(a, s), model = s.choices[.Model].current, variant = s.choices[.Effort].current})
	s.assistant = len(s.messages) - 1
	if !s.loading {
		m := &s.messages[s.assistant]
		e: Ev
		ev_start(&e, "session.step.started", s.id)
		ev_text(&e, "assistantMessageID", mid)
		ev_text(&e, "agent", m.agent)
		if m.model != "" { tk_json.key(&e.w, "model"); acp_model_json(&e.w, a, m.model, m.variant) }
		tk_json.key(&e.w, "started"); tk_json.write_number(&e.w, now_epoch_ms())
		ev_post(a, &e)
	}
	return &s.messages[s.assistant]
}

// A piece of text or thinking.
@(private = "file")
acp_text :: proc(a: ^Acp, s: ^Acp_Session, kind: Part_Kind, delta, id: string) {
	m := acp_answer(a, s, id)
	if s.part < 0 || m.parts[s.part].kind != kind {
		acp_part_close(a, s)
		n := 0
		for p in m.parts { if p.kind == kind { n += 1 } }
		append(&m.parts, Acp_Part{kind = kind, ordinal = n, text = make([dynamic]u8, a.alloc)})
		s.part = len(m.parts) - 1
		if !s.loading {
			e: Ev
			ev_start(&e, kind == .Text ? "session.text.started" : "session.reasoning.started", s.id)
			ev_text(&e, "assistantMessageID", m.id)
			tk_json.key(&e.w, "ordinal"); tk_json.write_integer(&e.w, i64(n))
			ev_post(a, &e)
		}
	}
	p := &m.parts[s.part]
	append(&p.text, delta)
	if s.loading { return }
	e: Ev
	ev_start(&e, kind == .Text ? "session.text.delta" : "session.reasoning.delta", s.id)
	ev_text(&e, "assistantMessageID", m.id)
	tk_json.key(&e.w, "ordinal"); tk_json.write_integer(&e.w, i64(p.ordinal))
	ev_text(&e, "delta", delta)
	ev_post(a, &e)
}

// A user's message of a replay (the live one is the prompt's).
@(private = "file")
acp_user_text :: proc(a: ^Acp, s: ^Acp_Session, text, id: string) {
	n := len(s.messages)
	if n > 0 && s.messages[n - 1].user && (id == "" || s.messages[n - 1].id == id) {
		append(&s.messages[n - 1].text, text)
		return
	}
	acp_answer_close(a, s, "")
	m := Acp_Message{id = id != "" ? strings.clone(id, a.alloc) : acp_id(a, "msg"), user = true, created = now_epoch_ms(), text = make([dynamic]u8, a.alloc)}
	append(&m.text, text)
	append(&s.messages, m)
}

// The tool an ACP kind is in Tower's views (tool_views.odin reads the name).
@(private = "file")
acp_tool_name :: proc(kind, title: string) -> string {
	switch kind {
	case "read":    return "read"
	case "edit":    return "edit"
	case "delete":  return "delete"
	case "move":    return "move"
	case "search":  return "grep"
	case "execute": return "bash"
	case "think":   return "think"
	case "fetch":   return "webfetch"
	}
	return title != "" ? title : "tool"
}

// Claude's own name of a call (_meta.claudeCode.toolName), when it is one of Tower's tools. "": not one.
@(private = "file")
acp_claude_tool :: proc(u: json.Value) -> string {
	name := strings.to_lower(tk_json.text(u, "_meta", "claudeCode", "toolName"), context.temp_allocator)
	switch name {
	case "bash", "edit", "write", "read", "grep", "glob", "webfetch", "websearch": return name
	}
	return ""
}

// The child session a call operates on (a `session` reference in its content). "": none.
@(private = "file")
acp_tool_child :: proc(u: json.Value) -> string {
	for c in tk_json.array(u, "content") { if tk_json.text(c, "type") == "session" { return tk_json.text(c, "sessionId") } }
	return ""
}

// A call's input as Tower's views read it: the agent's rawInput, with the keys they need that ACP gives elsewhere (the
// path of its first location, a diff's texts, a command's title). (Temp.)
@(private = "file")
acp_tool_input :: proc(update: json.Value, name, prev: string) -> string {
	b := strings.builder_make(context.temp_allocator)
	w := tk_json.writer_make(&b)
	tk_json.begin_object(&w)
	raw := tk_json.object(update, "rawInput")
	// (an update without rawInput adds to what the call had: Claude's last update of a sub-agent carries only its result)
	if !tk_json.has(update, "rawInput") && prev != "" {
		v, _ := json.parse_string(prev, allocator = context.temp_allocator)
		raw = tk_json.object(v)
	}
	for k, v in raw { tk_json.key(&w, k); tk_json.write_value(&w, v) }
	add :: proc(w: ^tk_json.Writer, raw: json.Object, k, v: string) {
		if v == "" || k in raw { return }
		tk_json.key(w, k); tk_json.write_text(w, v)
	}
	path := ""
	if locs := tk_json.array(update, "locations"); len(locs) > 0 { path = tk_json.text(locs[0], "path") }
	for c in tk_json.array(update, "content") {
		if tk_json.text(c, "type") != "diff" { continue }
		path = tk_json.text(c, "path")
		add(&w, raw, "oldString", tk_json.text(c, "oldText"))
		add(&w, raw, "newString", tk_json.text(c, "newText"))
	}
	add(&w, raw, "filePath", path)
	if name == "bash" { add(&w, raw, "command", tk_json.text(update, "title")) }
	// (the call that launched a sub-agent: the keys of Tower's sub-agent card, model.odin tool_set_input)
	if child := acp_tool_child(update); child != "" {
		agent := tk_json.text(raw["subagent_type"] or_else nil)
		add(&w, raw, "agent", agent != "" ? agent : "agent")
		prompt := tk_json.text(raw["prompt"] or_else nil)
		add(&w, raw, "prompt", prompt != "" ? prompt : tk_json.text(update, "title"))
		add(&w, raw, "description", tk_json.text(update, "title"))
		add(&w, raw, "sessionID", child)
	}
	if len(raw) == 0 && path == "" && name != "bash" { add(&w, raw, "title", tk_json.text(update, "title")) }
	tk_json.end_object(&w)
	return strings.to_string(b)
}

// The words of a call's content, else its rawOutput. (Temp.)
@(private = "file")
acp_tool_output :: proc(update: json.Value) -> string {
	b := strings.builder_make(context.temp_allocator)
	for c in tk_json.array(update, "content") {
		t := ""
		switch tk_json.text(c, "type") {
		case "content": t = tk_json.text(c, "content", "text")
		case "diff":    t = tk_json.text(c, "path")
		}
		if t == "" { continue }
		if strings.builder_len(b) > 0 { strings.write_byte(&b, '\n') }
		strings.write_string(&b, t)
	}
	if strings.builder_len(b) == 0 {
		raw := tk_json.get(update, "rawOutput")
		if text, is := raw.(json.String); is { return string(text) }
		if raw != nil { return tk_json.to_text(raw) }
	}
	return strings.to_string(b)
}

@(private = "file")
acp_tool_find :: proc(s: ^Acp_Session, id: string) -> (^Acp_Message, ^Acp_Part) {
	#reverse for &m in s.messages {
		for &p in m.parts { if p.kind == .Tool && p.tool_id == id { return &m, &p } }
	}
	return nil, nil
}

// A call made (tool_call), or a call said again with what it now knows (tool_call_update).
@(private = "file")
acp_tool :: proc(a: ^Acp, s: ^Acp_Session, u: json.Value, made: bool) {
	id := tk_json.text(u, "toolCallId")
	m, p := acp_tool_find(s, id)
	fresh := p == nil
	if fresh {
		if !made && id == "" { return }
		m = acp_answer(a, s, "")
		acp_part_close(a, s)
		name := acp_claude_tool(u)
		if name == "" { name = tk_json.text(u, "name") }
		if name == "" { name = acp_tool_name(tk_json.text(u, "kind"), tk_json.text(u, "title")) }
		append(&m.parts, Acp_Part{kind = .Tool, tool_id = strings.clone(id, a.alloc), name = strings.clone(name, a.alloc), status = "running"})
		p = &m.parts[len(m.parts) - 1]
	}
	if fresh || tk_json.has(u, "rawInput") || len(tk_json.array(u, "content")) > 0 || tk_json.has(u, "locations") {
		p.input = strings.clone(acp_tool_input(u, p.name, p.input), a.alloc)
		if !s.loading {
			e: Ev
			if fresh {
				ev_start(&e, "session.tool.input.started", s.id)
				ev_text(&e, "assistantMessageID", m.id); ev_text(&e, "id", p.tool_id); ev_text(&e, "name", p.name)
				ev_post(a, &e)
			}
			ev_start(&e, "session.tool.called", s.id)
			ev_text(&e, "assistantMessageID", m.id); ev_text(&e, "id", p.tool_id)
			tk_json.key(&e.w, "input"); tk_json.write_raw(&e.w, p.input)
			ev_post(a, &e)
		}
	}
	if out := acp_tool_output(u); out != "" { p.output = strings.clone(out, a.alloc) }
	// (a display terminal: its whole output, or what it added; agents.md "A command's output is its terminal's")
	meta := tk_json.get(u, "_meta")
	if t := tk_json.get(meta, "terminal_output"); t != nil { p.output = strings.clone(tk_json.text(t, "data"), a.alloc) }
	if t := tk_json.get(meta, "terminal_output_delta"); t != nil { p.output = strings.concatenate({p.output, tk_json.text(t, "data")}, a.alloc) }
	switch tk_json.text(u, "status") {
	case "completed": acp_tool_end(a, s, m, p, "completed")
	case "failed":    acp_tool_end(a, s, m, p, "error")
	}
}

@(private = "file")
acp_tool_end :: proc(a: ^Acp, s: ^Acp_Session, m: ^Acp_Message, p: ^Acp_Part, status: string) {
	p.status = status
	if s.loading { return }
	e: Ev
	if status == "completed" {
		ev_start(&e, "session.tool.success", s.id)
		ev_text(&e, "assistantMessageID", m.id); ev_text(&e, "id", p.tool_id)
		tk_json.key(&e.w, "content"); tk_json.begin_array(&e.w)
		tk_json.begin_object(&e.w); ev_text(&e, "type", "text"); ev_text(&e, "text", p.output); tk_json.end_object(&e.w)
		tk_json.end_array(&e.w)
	} else {
		ev_start(&e, "session.tool.failed", s.id)
		ev_text(&e, "assistantMessageID", m.id); ev_text(&e, "id", p.tool_id)
		tk_json.key(&e.w, "error"); tk_json.begin_object(&e.w); ev_text(&e, "message", p.output); tk_json.end_object(&e.w)
	}
	ev_post(a, &e)
}

// A plan is a todo list: Tower's todowrite call, which the tray and the activity read.
@(private = "file")
acp_plan :: proc(a: ^Acp, s: ^Acp_Session, u: json.Value) {
	b := strings.builder_make(context.temp_allocator)
	w := tk_json.writer_make(&b)
	tk_json.begin_object(&w)
	tk_json.key(&w, "todos"); tk_json.begin_array(&w)
	for it in tk_json.array(u, "entries") {
		tk_json.begin_object(&w)
		tk_json.key(&w, "content"); tk_json.write_text(&w, tk_json.text(it, "content"))
		tk_json.key(&w, "status"); tk_json.write_text(&w, tk_json.text(it, "status"))
		tk_json.key(&w, "priority"); tk_json.write_text(&w, tk_json.text(it, "priority"))
		tk_json.end_object(&w)
	}
	tk_json.end_array(&w)
	tk_json.end_object(&w)
	m := acp_answer(a, s, "")
	acp_part_close(a, s)
	append(&m.parts, Acp_Part{kind = .Tool, tool_id = acp_id(a, "plan"), name = "todowrite", status = "completed", input = strings.clone(strings.to_string(b), a.alloc)})
	p := &m.parts[len(m.parts) - 1]
	if s.loading { return }
	e: Ev
	ev_start(&e, "session.tool.input.started", s.id)
	ev_text(&e, "assistantMessageID", m.id); ev_text(&e, "id", p.tool_id); ev_text(&e, "name", p.name)
	ev_post(a, &e)
	ev_start(&e, "session.tool.called", s.id)
	ev_text(&e, "assistantMessageID", m.id); ev_text(&e, "id", p.tool_id)
	tk_json.key(&e.w, "input"); tk_json.write_raw(&e.w, p.input)
	ev_post(a, &e)
	acp_tool_end(a, s, m, p, "completed")
}

@(private = "file")
acp_update :: proc(a: ^Acp, params: json.Value) {
	u := tk_json.get(params, "update")
	if tk_json.text(u, "sessionUpdate") == "available_commands_update" {
		// (the connection's, whatever the session: it may come before session/new's answer names it)
		clear(&a.commands)
		for it in tk_json.array(u, "availableCommands") { acp_value_add(a, &a.commands, tk_json.text(it, "name"), it) }
		acp_caps_grow(a, {.Commands})
		ev_simple(a, "command.updated", "")
		return
	}
	s := acp_session(a, tk_json.text(params, "sessionId"))
	if s == nil { return }   // (a session this connection never named: a sub-agent's, later)
	mid := tk_json.text(u, "messageId")
	switch tk_json.text(u, "sessionUpdate") {
	case "agent_message_chunk": if t := tk_json.text(u, "content", "text"); t != "" { acp_text(a, s, .Text, t, mid) }
	case "agent_thought_chunk": if t := tk_json.text(u, "content", "text"); t != "" { acp_text(a, s, .Reasoning, t, mid) }
	case "user_message_chunk":  if s.loading { acp_user_text(a, s, tk_json.text(u, "content", "text"), mid) }
	case "tool_call":           acp_tool(a, s, u, true)
	case "tool_call_update":    acp_tool(a, s, u, false)
	case "plan":                acp_plan(a, s, u)
	case "subagent_update":      acp_child(a, s, u)
	case "session_message", "session_message_chunk": acp_message(a, s, u, mid)
	case "current_mode_update":
		s.choices[.Mode].current = strings.clone(tk_json.text(u, "currentModeId"), a.alloc)
		acp_selected(a, s)
	case "config_option_update":
		acp_options_read(a, s, tk_json.array(u, "configOptions"))
		acp_catalog_note(a, s)
		acp_selected(a, s)
	case "session_info_update":
		if t := tk_json.text(u, "title"); t != "" { s.title = strings.clone(t, a.alloc) }
		s.updated = now_epoch_ms()
		if !s.loading { ev_simple(a, "session.updated", s.id) }
	case "usage_update":
		if s.loading { return }
		e: Ev
		ev_start(&e, "session.usage.updated", s.id)
		tk_json.key(&e.w, "cost"); tk_json.write_number(&e.w, tk_json.number(u, "cost", "amount"))
		tk_json.key(&e.w, "tokens"); tk_json.begin_object(&e.w)
		tk_json.key(&e.w, "input"); tk_json.write_number(&e.w, tk_json.number(u, "used"))
		tk_json.end_object(&e.w)
		ev_post(a, &e)
	}
}

// A sub-agent announced by its parent, or what it does now (the subagents RFD): a child session of the connection.
@(private = "file")
acp_child :: proc(a: ^Acp, parent: ^Acp_Session, u: json.Value) {
	id := tk_json.text(u, "sessionId")
	if id == "" || id == parent.id { return }
	c := acp_session(a, id)
	fresh := c == nil
	if fresh {
		cwd := tk_json.text(u, "cwd")
		c = acp_session_add(a, id, cwd != "" ? cwd : parent.cwd)
		c.parent = strings.clone(parent.id, a.alloc)
		c.loaded = true
		c.loading = parent.loading   // (announced in a replay: its updates are history too)
		acp_caps_grow(a, {.Children})
	}
	title := tk_json.text(u, "title")
	if title == "" && c.title == "" { title = tk_json.text(u, "description") }
	if title != "" { c.title = strings.clone(title, a.alloc) }
	if d := tk_json.text(u, "description"); d != "" && c.agent == "" { c.agent = strings.clone(d, a.alloc) }
	c.updated = now_epoch_ms()
	if !c.loading { ev_simple(a, fresh ? "session.created" : "session.updated", c.id) }
	state, is := tk_json.get(u, "state").(json.Object)
	if !is { return }
	switch tk_json.text(state, "state") {
	case "running", "requires_action":
		if c.busy { return }
		c.busy = true
		if !c.loading { ev_simple(a, "session.execution.started", c.id) }
	case "idle":
		if !c.busy { return }
		reason := tk_json.text(state, "stopReason")
		acp_answer_close(a, c, reason)
		c.busy = false
		switch reason {
		case "cancelled", "error", "refusal": acp_card_end(a, parent, c, "", "failed")   // (no reply comes)
		}
		if c.loading { return }
		switch reason {
		case "cancelled":        ev_simple(a, "session.execution.interrupted", c.id)
		case "error", "refusal": ev_simple(a, "session.execution.failed", c.id)
		case:                    ev_simple(a, "session.execution.succeeded", c.id)
		}
	}
}

// A message between a session and its sub-agent (the subagents RFD): to the child, its task (a user message there, a
// card in the parent); from the child, its report (the card's result).
@(private = "file")
acp_message :: proc(a: ^Acp, s: ^Acp_Session, u: json.Value, mid: string) {
	b := strings.builder_make(context.temp_allocator)
	strings.write_string(&b, tk_json.text(u, "content", "text"))   // (a chunk carries one block)
	for c in tk_json.array(u, "content") {
		t := tk_json.text(c, "text")
		if strings.has_prefix(t, "<tools-used-before-summary>") { continue }   // (the adapter's note for the model)
		strings.write_string(&b, t)
	}
	text := strings.to_string(b)
	if tk_json.text(u, "sessionUpdate") == "session_message_chunk" {
		if s.parent != "" && text != "" { acp_user_text(a, s, text, mid) }
		return
	}
	from, to := tk_json.text(u, "senderSessionId"), tk_json.text(u, "recipientSessionId")
	if to == s.id {
		if c := acp_session(a, from); c != nil && c.parent == s.id {
			acp_card_end(a, s, c, text, "completed")
		} else if text != "" {
			acp_user_text(a, s, text, mid)
		}
		return
	}
	c := acp_session(a, to)
	if from != s.id || c == nil || c.parent != s.id || c.card != "" || mid == "" { return }
	c.card = strings.clone(mid, a.alloc)
	vb := strings.builder_make(context.temp_allocator)
	w := tk_json.writer_make(&vb)
	tk_json.begin_object(&w)
	tk_json.key(&w, "toolCallId"); tk_json.write_text(&w, mid)
	tk_json.key(&w, "name"); tk_json.write_text(&w, "subagent")
	tk_json.key(&w, "status"); tk_json.write_text(&w, "pending")
	tk_json.key(&w, "rawInput"); tk_json.begin_object(&w)
	tk_json.key(&w, "agent"); tk_json.write_text(&w, c.agent != "" ? c.agent : "agent")
	tk_json.key(&w, "description"); tk_json.write_text(&w, c.title)
	tk_json.key(&w, "prompt"); tk_json.write_text(&w, text)
	tk_json.key(&w, "sessionID"); tk_json.write_text(&w, c.id)
	tk_json.end_object(&w)
	tk_json.end_object(&w)
	v, _ := json.parse_string(strings.to_string(vb), allocator = context.temp_allocator)
	acp_tool(a, s, v, true)
}

// A sub-agent's card ended: with its report, or failed. Once: a later reply finds no card.
@(private = "file")
acp_card_end :: proc(a: ^Acp, parent, c: ^Acp_Session, report, status: string) {
	if c.card == "" { return }
	vb := strings.builder_make(context.temp_allocator)
	w := tk_json.writer_make(&vb)
	tk_json.begin_object(&w)
	tk_json.key(&w, "toolCallId"); tk_json.write_text(&w, c.card)
	tk_json.key(&w, "status"); tk_json.write_text(&w, status)
	if report != "" {
		tk_json.key(&w, "content"); tk_json.begin_array(&w); tk_json.begin_object(&w)
		tk_json.key(&w, "type"); tk_json.write_text(&w, "content")
		tk_json.key(&w, "content"); tk_json.begin_object(&w)
		tk_json.key(&w, "type"); tk_json.write_text(&w, "text"); tk_json.key(&w, "text"); tk_json.write_text(&w, report)
		tk_json.end_object(&w); tk_json.end_object(&w); tk_json.end_array(&w)
	}
	tk_json.end_object(&w)
	v, _ := json.parse_string(strings.to_string(vb), allocator = context.temp_allocator)
	c.card = ""
	acp_tool(a, parent, v, false)
}

// The prompt's answer is the turn's end (v1).
@(private = "file")
acp_turn_end :: proc(a: ^Acp, s: ^Acp_Session, m: ^rpc.Message) {
	reason := m.ok ? tk_json.text(m.result, "stopReason") : "error"
	acp_answer_close(a, s, reason)
	s.busy = false
	s.updated = now_epoch_ms()
	if !m.ok { log.warnf("agent %s: the turn failed: %s", a.name, acp_failure(m)) }
	switch {
	case reason == "cancelled":        ev_simple(a, "session.execution.interrupted", s.id)
	case !m.ok || reason == "refusal": ev_simple(a, "session.execution.failed", s.id)
	case:                              ev_simple(a, "session.execution.succeeded", s.id)
	}
}

////////////////////////////////
// What the agent asks

@(private = "file")
acp_request :: proc(a: ^Acp, m: ^rpc.Message) {
	switch m.method {
	case "session/request_permission": acp_permission_ask(a, m)
	case "elicitation/create":         acp_elicit(a, m)
	case:
		// (no fs/*, no terminal/*: not advertised, agents.md "Tower serves no fs and no terminal")
		rpc.reply_error(a.peer, m.id, rpc.METHOD_NOT_FOUND, "not offered by this client")
	}
}

// A question as a form (agents.md, "An elicitation is a form"): each property of its schema a field, in the order of
// their keys.
@(private = "file")
acp_elicit :: proc(a: ^Acp, m: ^rpc.Message) {
	sid := tk_json.text(m.params, "sessionId")
	if tk_json.text(m.params, "mode") != "form" || acp_session(a, sid) == nil {
		// (a URL is not advertised; a question outside a session has no place to show)
		rpc.reply(a.peer, m.id, `{"action":"decline"}`)
		return
	}
	schema := tk_json.get(m.params, "requestedSchema")
	props := tk_json.object(schema, "properties")
	keys := make([dynamic]string, context.temp_allocator)
	for k in props { append(&keys, k) }
	slice.sort(keys[:])
	required := tk_json.array(schema, "required")
	id := acp_id(a, "frm")
	b := strings.builder_make(context.temp_allocator)
	w := tk_json.writer_make(&b)
	tk_json.begin_object(&w)
	tk_json.key(&w, "id"); tk_json.write_text(&w, id)
	tk_json.key(&w, "sessionID"); tk_json.write_text(&w, sid)
	tk_json.key(&w, "title"); tk_json.write_text(&w, tk_json.text(m.params, "message"))
	tk_json.key(&w, "fields"); tk_json.begin_array(&w)
	for k in keys {
		f := props[k]
		kind := tk_json.text(f, "type")
		choices := f
		switch kind {
		case "array":                       kind, choices = "multiselect", tk_json.get(f, "items")
		case "number", "integer", "boolean":
		case:                               kind = "string"
		}
		tk_json.begin_object(&w)
		tk_json.key(&w, "key"); tk_json.write_text(&w, k)
		tk_json.key(&w, "type"); tk_json.write_text(&w, kind)
		tk_json.key(&w, "title"); tk_json.write_text(&w, tk_json.text(f, "title"))
		tk_json.key(&w, "description"); tk_json.write_text(&w, tk_json.text(f, "description"))
		must := false
		for r in required { if tk_json.text(r) == k { must = true } }
		tk_json.key(&w, "required"); tk_json.write_boolean(&w, must)
		if tk_json.has(f, "minimum") { tk_json.key(&w, "minimum"); tk_json.write_number(&w, tk_json.number(f, "minimum")) }
		if tk_json.has(f, "maximum") { tk_json.key(&w, "maximum"); tk_json.write_number(&w, tk_json.number(f, "maximum")) }
		if d := tk_json.get(f, "default"); d != nil { tk_json.key(&w, "default"); tk_json.write_value(&w, d) }
		tk_json.key(&w, "options"); tk_json.begin_array(&w)
		for e in tk_json.array(choices, "enum") {
			tk_json.begin_object(&w)
			tk_json.key(&w, "value"); tk_json.write_text(&w, tk_json.text(e)); tk_json.key(&w, "label"); tk_json.write_text(&w, tk_json.text(e))
			tk_json.end_object(&w)
		}
		listed := tk_json.array(choices, "oneOf")
		if len(listed) == 0 { listed = tk_json.array(choices, "anyOf") }
		for o in listed {
			value := tk_json.text(o, "const")
			label := tk_json.text(o, "title")
			tk_json.begin_object(&w)
			tk_json.key(&w, "value"); tk_json.write_text(&w, value)
			tk_json.key(&w, "label"); tk_json.write_text(&w, label != "" ? label : value)
			tk_json.key(&w, "description"); tk_json.write_text(&w, tk_json.text(o, "description"))
			tk_json.end_object(&w)
		}
		tk_json.end_array(&w)
		tk_json.end_object(&w)
	}
	tk_json.end_array(&w)
	tk_json.end_object(&w)
	form := Acp_Form{id = id, rpc_id = m.id, session = strings.clone(sid, a.alloc), json = strings.clone(strings.to_string(b), a.alloc)}
	append(&a.forms, form)
	acp_caps_grow(a, {.Questions})
	e: Ev
	ev_start(&e, "form.created", sid)
	tk_json.key(&e.w, "form"); tk_json.write_raw(&e.w, form.json)
	ev_post(a, &e)
}

// A form answered: accept with its content, decline, or cancel (a Stop). Gone from Tower's view.
@(private = "file")
acp_form_answer :: proc(a: ^Acp, i: int, result: string) {
	f := a.forms[i]
	ordered_remove(&a.forms, i)
	rpc.reply(a.peer, f.rpc_id, result)
	e: Ev
	ev_start(&e, "form.replied", f.session)
	ev_text(&e, "id", f.id)
	ev_post(a, &e)
}

@(private = "file")
acp_permission_ask :: proc(a: ^Acp, m: ^rpc.Message) {
	sid := tk_json.text(m.params, "sessionId")
	call := tk_json.get(m.params, "toolCall")
	perm := Acp_Permission{id = acp_id(a, "per"), rpc_id = m.id, session = strings.clone(sid, a.alloc), options = make([dynamic]Acp_Option, a.alloc)}
	for o in tk_json.array(m.params, "options") {
		append(&perm.options, Acp_Option{strings.clone(tk_json.text(o, "optionId"), a.alloc), strings.clone(tk_json.text(o, "kind"), a.alloc)})
	}
	append(&a.perms, perm)
	e: Ev
	ev_start(&e, "permission.asked", sid)
	tk_json.key(&e.w, "request"); tk_json.begin_object(&e.w)
	ev_text(&e, "id", perm.id)
	ev_text(&e, "sessionID", sid)
	kind := tk_json.text(call, "kind")
	ev_text(&e, "action", kind != "" ? kind : "tool")
	ev_text(&e, "message", tk_json.text(call, "title"))
	tk_json.key(&e.w, "resources"); tk_json.begin_array(&e.w)
	for l in tk_json.array(call, "locations") { tk_json.write_text(&e.w, tk_json.text(l, "path")) }
	if c := tk_json.text(call, "rawInput", "command"); c != "" { tk_json.write_text(&e.w, c) }
	tk_json.end_array(&e.w)
	tk_json.end_object(&e.w)
	ev_post(a, &e)
}

// A permission answered: the option of the kind chosen (Tower's once, always, reject), else cancelled.
@(private = "file")
acp_permission_answer :: proc(a: ^Acp, i: int, decision: string) {
	perm := a.perms[i]
	ordered_remove(&a.perms, i)
	want: []string
	switch decision {
	case "once":   want = {"allow_once", "allow_always"}
	case "always": want = {"allow_always", "allow_once"}
	case "reject": want = {"reject_once", "reject_always"}
	}
	option := ""
	find: for k in want { for o in perm.options { if o.kind == k { option = o.id; break find } } }
	if option == "" {
		rpc.reply(a.peer, perm.rpc_id, `{"outcome":{"outcome":"cancelled"}}`)
	} else {
		rpc.reply(a.peer, perm.rpc_id, fmt.tprintf(`{{"outcome":{{"outcome":"selected","optionId":%s}}}}`, tk_json.quote(option)))
	}
	e: Ev
	ev_start(&e, "permission.replied", perm.session)
	ev_text(&e, "id", perm.id)
	ev_post(a, &e)
}

////////////////////////////////
// The end, the sign-in

// The agent asks for a sign-in: the home page shows its command (agents.md, "Authentication").
@(private = "file")
acp_sign_in :: proc(a: ^Acp) {
	ui.post(&a.app.state, proc(data: rawptr, word: u64) {
		c := (^Conn)(data)
		if !world_enter(the_app, c) { return }
		the_app.link = .Agent_Sign_In
		world_leave(the_app, c)
	}, a.conn)
}

// It cannot go on: why, for the home page. Not ended yet (initialize failed): it is stopped.
@(private = "file")
acp_down :: proc(a: ^Acp, why: string, ended: bool) {
	a.up = false
	if !ended { rpc.stop(a.peer) }
	Down :: struct { conn: ^Conn, why: string }
	d := new(Down)
	d^ = {a.conn, strings.clone(why)}
	if !ui.post(&a.app.state, proc(data: rawptr, word: u64) {
		d := (^Down)(data)
		defer { delete(d.why); free(d) }
		c := d.conn
		if c.acp == nil { return }
		delete(c.acp.end_text)
		c.acp.end_text = strings.clone(d.why)
		if !world_enter(the_app, c) { return }
		if the_app.link != .Agent_Sign_In { the_app.link = .Agent_Ended }
		world_leave(the_app, c)
	}, d) { delete(d.why); free(d) }
}

@(private = "file")
acp_ended :: proc(a: ^Acp, end: rpc.End) {
	why := strings.trim_space(end.stderr)
	if why == "" { why = end.why }
	if why == "" { why = fmt.tprintf(i18n.tr("It ended (code %d)."), end.code) }
	for s in a.sessions {
		if s.busy { s.busy = false; ev_simple(a, "session.execution.failed", s.id) }
		for r in s.waiting { acp_finish(r, 502, acp_error_body(i18n.tr("The agent stopped"))) }
		clear(&s.waiting)
	}
	for perm in a.perms {
		e: Ev
		ev_start(&e, "permission.replied", perm.session)
		ev_text(&e, "id", perm.id)
		ev_post(a, &e)
	}
	clear(&a.perms)
	for f in a.forms {
		e: Ev
		ev_start(&e, "form.cancelled", f.session)
		ev_text(&e, "id", f.id)
		ev_post(a, &e)
	}
	clear(&a.forms)
	acp_down(a, why, true)
	conn_release_post(a.conn)   // (acp_start's hold, after every post above: none of them meets a freed connection)
}

////////////////////////////////
// Tower's requests (a connection's worker, or a test's thread)

@(private = "file")
acp_answer_now :: proc(r: ^Request, status: int, body: string) -> bool {
	r.status, r.ok = status, true
	r.resp = strings.clone(body)
	return true
}

@(private = "file")
acp_call :: proc(c: ^Conn, r: ^Request) -> bool {
	a := c.acp
	path, _, query := strings.partition(r.path, "?")
	// (the disk, outside the lock: a walk takes time, and the drains must not wait for it)
	if strings.has_prefix(path, "/api/fs/") && r.method == "GET" { if acp_files(a, r, path, query) { return true } }
	sync.lock(&a.lock)
	defer sync.unlock(&a.lock)
	if r.method == "GET" {
		switch path {
		case "/api/agent":   return acp_answer_now(r, 200, acp_agents_json(a))
		case "/api/model":   return acp_answer_now(r, 200, acp_models_json(a))
		case "/api/command": return acp_answer_now(r, 200, acp_commands_json(a))
		}
	}
	if !strings.has_prefix(path, "/api/session") { return acp_unsupported(a, r) }
	rest := strings.trim_prefix(strings.trim_prefix(path, "/api/session"), "/")
	parts := strings.split(rest, "/", context.temp_allocator)
	sid := parts[0]
	if !a.up { return acp_answer_now(r, 503, acp_error_body(i18n.tr("The agent is not running"))) }
	switch {
	case sid == "" && r.method == "GET":
		parent, children := "", false
		for pair in strings.split(query, "&", context.temp_allocator) {
			k, _, v := strings.partition(pair, "=")
			if k == "parentID" { parent, children = v, true }
		}
		return acp_answer_now(r, 200, acp_list(a, parent, children))
	case sid == "" && r.method == "POST":
		return acp_new(a, r)
	case sid == "active" && len(parts) == 1:
		b := strings.builder_make(context.temp_allocator)
		strings.write_string(&b, `{"data":{`)
		n := 0
		for s in a.sessions { if s.busy { fmt.sbprintf(&b, "%s%s:{{}}", n > 0 ? "," : "", tk_json.quote(s.id)); n += 1 } }
		strings.write_string(&b, "}}")
		return acp_answer_now(r, 200, strings.to_string(b))
	}
	s := acp_session(a, sid)
	if s == nil { return acp_answer_now(r, 404, acp_error_body(i18n.tr("No such session"))) }
	what := len(parts) > 1 ? parts[1] : ""
	switch {
	case what == "" && r.method == "GET":
		return acp_answer_now(r, 200, fmt.tprintf(`{{"data":%s}}`, acp_session_json(a, s)))
	case what == "message" && r.method == "GET":
		if strings.contains(query, "cursor=") { return acp_answer_now(r, 200, `{"data":[]}`) }   // (one page holds it all)
		if !s.loaded && a.load_session {
			append(&s.waiting, r)
			if !s.loading {
				s.loading = true
				params := fmt.tprintf(`{{"sessionId":%s,"cwd":%s,"mcpServers":[]}}`, tk_json.quote(s.id), tk_json.quote(acp_cwd(a, s.cwd)))
				if _, err := rpc.call(a.peer, "session/load", params, tag = u64(Tag.Load), user = s, timeout = ACP_CALL_TIMEOUT); err != .None {
					s.loading = false
					pop(&s.waiting)
					return acp_answer_now(r, 503, acp_error_body(i18n.tr("The agent is not running")))
				}
			}
			return false
		}
		return acp_answer_now(r, 200, acp_page(a, s))
	case what == "prompt" && r.method == "POST":
		v, _ := json.parse_string(r.body, allocator = context.temp_allocator)
		return acp_prompt(a, s, r, tk_json.text(v, "text"), tk_json.array(v, "files"))
	case what == "command" && r.method == "POST":
		// (ACP v1 runs a command from the prompt's text)
		v, _ := json.parse_string(r.body, allocator = context.temp_allocator)
		name, words := tk_json.text(v, "name"), tk_json.text(v, "text")
		return acp_prompt(a, s, r, words != "" ? fmt.tprintf("/%s %s", name, words) : fmt.tprintf("/%s", name), nil)
	case (what == "agent" || what == "model") && len(parts) == 2 && r.method == "POST":
		return acp_choose(a, s, r, what == "agent")
	case what == "interrupt" && r.method == "POST":
		rpc.notify(a.peer, "session/cancel", fmt.tprintf(`{{"sessionId":%s}}`, tk_json.quote(s.id)))
		// (v1: the client answers the pending permissions with cancelled, prompt-turn.mdx "Cancellation")
		for i := len(a.perms) - 1; i >= 0; i -= 1 { if a.perms[i].session == s.id { acp_permission_answer(a, i, "") } }
		for i := len(a.forms) - 1; i >= 0; i -= 1 { if a.forms[i].session == s.id { acp_form_answer(a, i, `{"action":"cancel"}`) } }
		return acp_answer_now(r, 200, "{}")
	case what == "form" && len(parts) == 2 && r.method == "GET":
		b := strings.builder_make(context.temp_allocator)
		strings.write_string(&b, `{"data":[`)
		n := 0
		for f in a.forms {
			if f.session != s.id { continue }
			if n > 0 { strings.write_byte(&b, ',') }
			strings.write_string(&b, f.json)
			n += 1
		}
		strings.write_string(&b, "]}")
		return acp_answer_now(r, 200, strings.to_string(b))
	case what == "form" && len(parts) >= 3 && (r.method == "DELETE" || (len(parts) == 4 && parts[3] == "reply" && r.method == "POST")):
		for f, i in a.forms {
			if f.id != parts[2] { continue }
			result := `{"action":"decline"}`
			if r.method == "POST" {
				v, _ := json.parse_string(r.body, allocator = context.temp_allocator)
				answer := tk_json.get(v, "answer")
				result = fmt.tprintf(`{{"action":"accept","content":%s}}`, answer != nil ? tk_json.to_text(answer) : "{}")
			}
			acp_form_answer(a, i, result)
			return acp_answer_now(r, 200, "{}")
		}
		return acp_answer_now(r, 404, acp_error_body(i18n.tr("That request was answered")))
	case what == "permission" && len(parts) == 2 && r.method == "GET":
		b := strings.builder_make(context.temp_allocator)
		strings.write_string(&b, `{"data":[`)
		n := 0
		for perm in a.perms {
			if perm.session != s.id { continue }
			fmt.sbprintf(&b, `%s{{"id":%s,"sessionID":%s}}`, n > 0 ? "," : "", tk_json.quote(perm.id), tk_json.quote(perm.session))
			n += 1
		}
		strings.write_string(&b, "]}")
		return acp_answer_now(r, 200, strings.to_string(b))
	case what == "permission" && len(parts) == 4 && parts[3] == "reply" && r.method == "POST":
		v, _ := json.parse_string(r.body, allocator = context.temp_allocator)
		for perm, i in a.perms {
			if perm.id == parts[2] { acp_permission_answer(a, i, tk_json.text(v, "decision")); return acp_answer_now(r, 200, "{}") }
		}
		return acp_answer_now(r, 404, acp_error_body(i18n.tr("That request was answered")))
	}
	return acp_unsupported(a, r)
}

// A path this connection has no answer for: counted (the caps test fails on it), refused.
@(private = "file")
acp_unsupported :: proc(a: ^Acp, r: ^Request) -> bool {
	a.unsupported += 1
	log.warnf("agent %s: no answer for %s %s", a.name, r.method, r.path)
	return acp_answer_now(r, 501, acp_error_body(i18n.tr("Not offered by this agent")))
}

// The folder a session runs in: the one asked, else the agent's, else the person's home (ACP wants it absolute). (Temp.)
@(private = "file")
acp_cwd :: proc(a: ^Acp, asked: string) -> string {
	if asked != "" { return asked }
	if a.folder != "" { return a.folder }
	home := os.get_env(ODIN_OS == .Windows ? "USERPROFILE" : "HOME", context.temp_allocator)
	return home != "" ? home : "."
}

@(private = "file")
acp_new :: proc(a: ^Acp, r: ^Request) -> bool {
	v, _ := json.parse_string(r.body, allocator = context.temp_allocator)
	cwd := acp_cwd(a, tk_json.text(v, "location", "directory"))
	n := new(Acp_New)
	n^ = {r, strings.clone(cwd)}
	params := fmt.tprintf(`{{"cwd":%s,"mcpServers":[]}}`, tk_json.quote(cwd))
	if _, err := rpc.call(a.peer, "session/new", params, tag = u64(Tag.New), user = n, timeout = ACP_CALL_TIMEOUT); err != .None {
		delete(n.cwd); free(n)
		return acp_answer_now(r, 503, acp_error_body(i18n.tr("The agent is not running")))
	}
	return false
}

// A prompt: its message shown at once, the run said, then session/prompt; the request is answered as soon as it went.
// `files`: the prompt's JSON's (attachments as data URLs, files named with @).
@(private = "file")
acp_prompt :: proc(a: ^Acp, s: ^Acp_Session, r: ^Request, text: string, files: json.Array) -> bool {
	// (the parent runs a sub-agent: the adapter refuses a prompt to it, agents.md "A child session is a sub-agent")
	if s.parent != "" { return acp_answer_now(r, 409, acp_error_body(i18n.tr("A sub-agent takes its work from its parent"))) }
	// (v1: one prompt at a time; Tower's own queue sends the next at the turn's end)
	if s.busy { return acp_answer_now(r, 409, acp_error_body(i18n.tr("The agent is still answering"))) }
	b := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&b, `{{"sessionId":%s,"prompt":[{{"type":"text","text":%s}}`, tk_json.quote(s.id), tk_json.quote(text))
	for f in files {
		uri, name := tk_json.text(f, "uri"), tk_json.text(f, "name")
		if tk_json.has(f, "mention") {
			// (a link is baseline in v1: the agent reads the file itself, it runs on this computer)
			fmt.sbprintf(&b, `,{{"type":"resource_link","uri":%s,"name":%s}}`, tk_json.quote(uri), tk_json.quote(name))
			continue
		}
		mime, data, is_data := acp_data_url(uri)
		switch {
		case is_data && strings.has_prefix(mime, "image/") && a.image:
			fmt.sbprintf(&b, `,{{"type":"image","mimeType":%s,"data":`, tk_json.quote(mime))
		case is_data && a.embedded:
			fmt.sbprintf(&b, `,{{"type":"resource","resource":{{"uri":%s,"mimeType":%s,"blob":`, tk_json.quote(strings.concatenate({"attachment:", name}, context.temp_allocator)), tk_json.quote(mime))
		case:
			return acp_answer_now(r, 415, acp_error_body(fmt.tprintf(i18n.tr("This agent does not take this file: %s"), name)))
		}
		tk_json.quote_into(&b, data)   // (megabytes: quoted once, into the params)
		strings.write_string(&b, a.image && strings.has_prefix(mime, "image/") ? "}" : "}}")
	}
	strings.write_string(&b, "]}")
	if _, err := rpc.call(a.peer, "session/prompt", strings.to_string(b), tag = u64(Tag.Prompt), user = s); err != .None {
		return acp_answer_now(r, 503, acp_error_body(i18n.tr("The agent is not running")))
	}
	acp_answer_close(a, s, "")
	id := acp_id(a, "msg")
	m := Acp_Message{id = id, user = true, created = now_epoch_ms(), text = make([dynamic]u8, a.alloc)}
	append(&m.text, text)
	if len(files) > 0 { m.files = strings.clone(tk_json.to_text(files), a.alloc) }
	append(&s.messages, m)
	if s.title == "" { s.title = strings.clone(first_line(text), a.alloc) }
	s.busy = true
	s.updated = now_epoch_ms()
	e: Ev
	ev_start(&e, "session.inbox.enqueued", s.id)
	ev_text(&e, "inboxID", id)
	tk_json.key(&e.w, "item"); tk_json.begin_object(&e.w)
	ev_text(&e, "type", "user")
	ev_text(&e, "delivery", "steer")
	tk_json.key(&e.w, "payload"); tk_json.begin_object(&e.w); ev_text(&e, "text", text)
	if m.files != "" { tk_json.key(&e.w, "files"); tk_json.write_raw(&e.w, m.files) }
	tk_json.end_object(&e.w)
	tk_json.end_object(&e.w)
	ev_post(a, &e)
	ev_simple(a, "session.execution.started", s.id)
	ev_simple(a, "session.updated", s.id)
	return acp_answer_now(r, 200, `{"data":{}}`)
}

@(private = "file")
acp_session_json :: proc(a: ^Acp, s: ^Acp_Session) -> string {
	b := strings.builder_make(context.temp_allocator)
	w := tk_json.writer_make(&b)
	tk_json.begin_object(&w)
	tk_json.key(&w, "id"); tk_json.write_text(&w, s.id)
	tk_json.key(&w, "title"); tk_json.write_text(&w, s.title)
	if s.parent != "" { tk_json.key(&w, "parentID"); tk_json.write_text(&w, s.parent) }
	tk_json.key(&w, "location"); tk_json.begin_object(&w); tk_json.key(&w, "directory"); tk_json.write_text(&w, s.cwd); tk_json.end_object(&w)
	tk_json.key(&w, "time"); tk_json.begin_object(&w)
	tk_json.key(&w, "created"); tk_json.write_number(&w, s.created)
	tk_json.key(&w, "updated"); tk_json.write_number(&w, s.updated)
	tk_json.end_object(&w)
	if mode := s.choices[.Mode].current; mode != "" { tk_json.key(&w, "agent"); tk_json.write_text(&w, mode) }
	if model := s.choices[.Model].current; model != "" { tk_json.key(&w, "model"); acp_model_json(&w, a, model, s.choices[.Effort].current) }
	tk_json.end_object(&w)
	return strings.to_string(b)
}

// The connection's catalogue as opencode's lists (model.odin agents_load, models_load, slash.odin slash_on_ok). (Temp.)
@(private = "file")
acp_agents_json :: proc(a: ^Acp) -> string {
	b := strings.builder_make(context.temp_allocator)
	w := tk_json.writer_make(&b)
	tk_json.begin_object(&w)
	tk_json.key(&w, "data"); tk_json.begin_array(&w)
	for v in a.catalog[.Mode] {
		tk_json.begin_object(&w)
		tk_json.key(&w, "id"); tk_json.write_text(&w, v.id)
		tk_json.key(&w, "name"); tk_json.write_text(&w, v.name)
		tk_json.key(&w, "description"); tk_json.write_text(&w, v.description)
		tk_json.key(&w, "mode"); tk_json.write_text(&w, "primary")
		tk_json.end_object(&w)
	}
	tk_json.end_array(&w)
	tk_json.end_object(&w)
	return strings.to_string(b)
}

@(private = "file")
acp_models_json :: proc(a: ^Acp) -> string {
	b := strings.builder_make(context.temp_allocator)
	w := tk_json.writer_make(&b)
	tk_json.begin_object(&w)
	tk_json.key(&w, "data"); tk_json.begin_array(&w)
	for v in a.catalog[.Model] {
		tk_json.begin_object(&w)
		tk_json.key(&w, "id"); tk_json.write_text(&w, v.id)
		tk_json.key(&w, "providerID"); tk_json.write_text(&w, a.name)
		tk_json.key(&w, "name"); tk_json.write_text(&w, v.name)
		// (ACP sets the level per session: each model has the session's levels)
		tk_json.key(&w, "variants"); tk_json.begin_array(&w)
		for e in a.catalog[.Effort] {
			if e.id == ACP_DEFAULT { continue }   // (the composer's own "default" is it: acp_choose)
			tk_json.begin_object(&w); tk_json.key(&w, "id"); tk_json.write_text(&w, e.id); tk_json.end_object(&w)
		}
		tk_json.end_array(&w)
		tk_json.end_object(&w)
	}
	tk_json.end_array(&w)
	tk_json.end_object(&w)
	return strings.to_string(b)
}

@(private = "file")
acp_commands_json :: proc(a: ^Acp) -> string {
	b := strings.builder_make(context.temp_allocator)
	w := tk_json.writer_make(&b)
	tk_json.begin_object(&w)
	tk_json.key(&w, "data"); tk_json.begin_array(&w)
	for v in a.commands {
		tk_json.begin_object(&w)
		tk_json.key(&w, "name"); tk_json.write_text(&w, v.id)
		tk_json.key(&w, "description"); tk_json.write_text(&w, v.description)
		tk_json.end_object(&w)
	}
	tk_json.end_array(&w)
	tk_json.end_object(&w)
	return strings.to_string(b)
}

// A data URL's type and base64 text; false: not a base64 data URL.
@(private = "file")
acp_data_url :: proc(uri: string) -> (mime, data: string, ok: bool) {
	if !strings.has_prefix(uri, "data:") { return }
	head, comma, rest := strings.partition(uri[len("data:"):], ",")
	if comma == "" { return }
	kind, _, encoding := strings.partition(head, ";")
	if encoding != "base64" { return }
	return kind, rest, true
}

// A mode, a model or a level asked (the composer's POST /agent and /model): each value that differs is the agent's method
// for it; the request is answered when the agent answered them all. A value the agent does not offer changes nothing.
@(private = "file")
acp_choose :: proc(a: ^Acp, s: ^Acp_Session, r: ^Request, agent: bool) -> bool {
	v, _ := json.parse_string(r.body, allocator = context.temp_allocator)
	wanted: [Acp_Setting]string
	if agent {
		wanted[.Mode] = tk_json.text(v, "agent")
	} else {
		wanted[.Model], wanted[.Effort] = tk_json.text(v, "model", "id"), variant_of(v)
		// (no variant is the model's default level: Claude's adapter names it "default")
		if wanted[.Effort] == "" { wanted[.Effort] = ACP_DEFAULT }
	}
	set := new(Acp_Set)
	set^ = {r = r, s = s}
	for setting in Acp_Setting {
		value := wanted[setting]
		c := &s.choices[setting]
		if value == "" || value == c.current { continue }
		offered := false
		for x in c.values { if x.id == value { offered = true; break } }
		if !offered { continue }
		method, params: string
		switch {
		case c.option != "":
			method = "session/set_config_option"
			params = fmt.tprintf(`{{"sessionId":%s,"configId":%s,"value":%s}}`, tk_json.quote(s.id), tk_json.quote(c.option), tk_json.quote(value))
		case setting == .Mode:
			method = "session/set_mode"
			params = fmt.tprintf(`{{"sessionId":%s,"modeId":%s}}`, tk_json.quote(s.id), tk_json.quote(value))
		case setting == .Model:
			method = "session/set_model"
			params = fmt.tprintf(`{{"sessionId":%s,"modelId":%s}}`, tk_json.quote(s.id), tk_json.quote(value))
		case:
			continue   // (a level is only ever a config option)
		}
		call := new(Acp_Set_Call)
		call^ = {set, setting, strings.clone(value)}
		if _, err := rpc.call(a.peer, method, params, tag = u64(Tag.Set), user = call, timeout = ACP_CALL_TIMEOUT); err != .None {
			delete(call.value)
			free(call)
			continue
		}
		set.left += 1
	}
	if set.left == 0 {
		free(set)
		return acp_answer_now(r, 200, "{}")
	}
	return false
}

// The @ list of a session's folder, from this computer's disk (agents.md, "Files with a prompt"): /api/fs/list gives a
// folder's entries, /api/fs/find the files whose path holds the words asked, the nearest first. False: not a path of these.
@(private = "file")
acp_files :: proc(a: ^Acp, r: ^Request, path, query: string) -> bool {
	dir, words := "", ""
	limit := MENTION_ROWS
	for pair in strings.split(query, "&", context.temp_allocator) {
		k, _, v := strings.partition(pair, "=")
		decoded, _ := net.percent_decode(v, context.temp_allocator)
		switch k {
		case "location[directory]": dir = decoded
		case "query":               words = strings.to_lower(decoded, context.temp_allocator)
		case "limit":               if n, ok := strconv.parse_int(decoded); ok && n > 0 { limit = n }
		}
	}
	if dir == "" { dir = acp_cwd(a, "") }
	b := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&b, `{{"location":{{"directory":%s}},"data":[`, tk_json.quote(dir))
	n := 0
	entry :: proc(b: ^strings.Builder, n: ^int, rel: string, folder: bool) {
		fmt.sbprintf(b, `%s{{"path":%s,"type":%s}}`, n^ > 0 ? "," : "", tk_json.quote(rel), folder ? `"directory"` : `"file"`)
		n^ += 1
	}
	switch path {
	case "/api/fs/list":
		entries, err := fsx.read_folder(dir, context.temp_allocator)
		if err != nil { return acp_answer_now(r, 404, acp_error_body(i18n.tr("No such folder"))) }
		for e in entries {
			if n == ACP_LIST_BOUND { break }
			if !e.hidden { entry(&b, &n, e.name, e.kind == .Directory) }
		}
	case "/api/fs/find":
		// (breadth first: the nearest files first; hidden folders and node_modules are not walked)
		queue := make([dynamic]string, context.temp_allocator)
		append(&queue, "")
		read := 0
		walk: for i := 0; i < len(queue) && read < ACP_FIND_BOUND; i += 1 {
			rel := queue[i]
			entries, err := fsx.read_folder(rel == "" ? dir : fsx.path_join(dir, rel), context.temp_allocator)
			if err != nil { continue }
			for e in entries {
				read += 1
				if e.hidden { continue }
				child := rel == "" ? e.name : strings.concatenate({rel, "/", e.name}, context.temp_allocator)
				if e.kind == .Directory {
					if e.name != "node_modules" { append(&queue, child) }
				} else if e.kind == .File && strings.contains(strings.to_lower(child, context.temp_allocator), words) {
					entry(&b, &n, child, false)
					if n == limit { break walk }
				}
			}
		}
	case:
		return false
	}
	strings.write_string(&b, "]}")
	return acp_answer_now(r, 200, strings.to_string(b))
}

// Every session, or the children of `parent` (opencode's list has them all: Tower draws the tree).
@(private = "file")
acp_list :: proc(a: ^Acp, parent: string, children: bool) -> string {
	b := strings.builder_make(context.temp_allocator)
	strings.write_string(&b, `{"data":[`)
	n := 0
	for s in a.sessions {
		if children && s.parent != parent { continue }
		if n > 0 { strings.write_byte(&b, ',') }
		strings.write_string(&b, acp_session_json(a, s))
		n += 1
	}
	strings.write_string(&b, "]}")
	return strings.to_string(b)
}

// Its messages as opencode's page (newest first), from what was kept. (Temp.)
acp_page :: proc(a: ^Acp, s: ^Acp_Session) -> string {
	b := strings.builder_make(context.temp_allocator)
	w := tk_json.writer_make(&b)
	tk_json.begin_object(&w)
	tk_json.key(&w, "data"); tk_json.begin_array(&w)
	#reverse for &m in s.messages {
		tk_json.begin_object(&w)
		tk_json.key(&w, "id"); tk_json.write_text(&w, m.id)
		tk_json.key(&w, "type"); tk_json.write_text(&w, m.user ? "user" : "assistant")
		tk_json.key(&w, "time"); tk_json.begin_object(&w)
		tk_json.key(&w, "created"); tk_json.write_number(&w, m.created)
		if m.completed > 0 { tk_json.key(&w, "completed"); tk_json.write_number(&w, m.completed) }
		tk_json.end_object(&w)
		if m.user {
			tk_json.key(&w, "text"); tk_json.write_text(&w, string(m.text[:]))
			if m.files != "" { tk_json.key(&w, "files"); tk_json.write_raw(&w, m.files) }
		} else {
			tk_json.key(&w, "finish"); tk_json.write_text(&w, m.finish)
			if m.agent != "" { tk_json.key(&w, "agent"); tk_json.write_text(&w, m.agent) }
			if m.model != "" { tk_json.key(&w, "model"); acp_model_json(&w, a, m.model, m.variant) }
			tk_json.key(&w, "content"); tk_json.begin_array(&w)
			for &p in m.parts { acp_part_json(&w, &p) }
			tk_json.end_array(&w)
		}
		tk_json.end_object(&w)
	}
	tk_json.end_array(&w)
	tk_json.end_object(&w)
	return strings.to_string(b)
}

@(private = "file")
acp_part_json :: proc(w: ^tk_json.Writer, p: ^Acp_Part) {
	tk_json.begin_object(w)
	defer tk_json.end_object(w)
	if p.kind != .Tool {
		tk_json.key(w, "type"); tk_json.write_text(w, p.kind == .Text ? "text" : "reasoning")
		tk_json.key(w, "text"); tk_json.write_text(w, string(p.text[:]))
		return
	}
	tk_json.key(w, "type"); tk_json.write_text(w, "tool")
	tk_json.key(w, "id"); tk_json.write_text(w, p.tool_id)
	tk_json.key(w, "name"); tk_json.write_text(w, p.name)
	tk_json.key(w, "state"); tk_json.begin_object(w)
	tk_json.key(w, "status"); tk_json.write_text(w, p.status)
	tk_json.key(w, "input"); tk_json.write_raw(w, p.input != "" ? p.input : "{}")
	if p.status == "error" {
		tk_json.key(w, "error"); tk_json.begin_object(w)
		tk_json.key(w, "message"); tk_json.write_text(w, p.output)
		tk_json.end_object(w)
	} else {
		tk_json.key(w, "content"); tk_json.begin_array(w)
		tk_json.begin_object(w)
		tk_json.key(w, "type"); tk_json.write_text(w, "text")
		tk_json.key(w, "text"); tk_json.write_text(w, p.output)
		tk_json.end_object(w)
		tk_json.end_array(w)
	}
	tk_json.end_object(w)
}
