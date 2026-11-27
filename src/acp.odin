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
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:sync"
import "core:time"
import tk_json "gt:json"
import rpc "gt:rpc"
import tasks "gt:tasks"
import "gt:ui"
import i18n "gt:i18n"

ACP_PROTOCOL :: 1                     // v1 first (agents.md, "v1 first")
ACP_CALL_TIMEOUT :: 120 * time.Second  // initialize, a new session, a load, the list; never a prompt: a turn has no bound
ACP_DRAIN_BUDGET :: 256                // messages per drain: a burst is spread, the wake comes again
ACP_AUTH_REQUIRED :: -32000            // ACP's auth_required

@(private = "file")
Tag :: enum u64 { Initialize = 1, List, New, Load, Prompt }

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
	version:      string,
	sessions:     [dynamic]^Acp_Session,
	perms:        [dynamic]Acp_Permission,
	unsupported:  int,        // requests it had no answer for (the caps test reads it)
	made:         int,        // the ids it made
	// (the interface's thread only: what the home page says of it, set by posts)
	end_text:     string,     // (owned) why it ended: its last words on its standard error
}

// A session as the agent's connection knows it: the agent owns its history, this is what Tower saw of it in this run.
Acp_Session :: struct {
	id, cwd, title: string,
	created, updated: f64,
	busy:      bool,
	loaded:    bool,              // its messages are known (made here, or replayed by session/load)
	loading:   bool,              // a replay runs: what comes is history, no run is said
	waiting:   [dynamic]^Request, // pages asked during the replay
	messages:  [dynamic]Acp_Message,
	assistant: int,               // the open answer (-1: none)
	part:      int,               // its open text or thinking (-1: none)
}

Acp_Message :: struct {
	id:        string,
	user:      bool,
	text:      [dynamic]u8,       // a user's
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

// A session/new on its way: the request it answers, the folder asked.
@(private = "file")
Acp_New :: struct { r: ^Request, cwd: string }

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
	params := fmt.tprintf(`{{"protocolVersion":%d,"clientCapabilities":{{"fs":{{"readTextFile":false,"writeTextFile":false}},"terminal":false}},"clientInfo":{{"name":"Tower","version":%s}}}}`, ACP_PROTOCOL, tk_json.quote(APP_VERSION))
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
	for p in AGENT_PRESETS { if p.program == program && p.login != "" { return strings.clone(p.login) } }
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
		ui.post(&a.app.state, proc(data: rawptr, word: u64) { if data == the_app.conn { stream_up(the_app) } }, a.conn)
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
		acp_finish(n.r, 200, fmt.tprintf(`{{"data":{{"id":%s}}}}`, tk_json.quote(id)))
		ev_simple(a, "session.created", id)
	case .Load:
		s := (^Acp_Session)(m.user)
		acp_answer_close(a, s, "")
		s.loading = false
		s.loaded = m.ok
		for r in s.waiting {
			if m.ok { acp_finish(r, 200, acp_page(s)) } else { acp_finish(r, 502, acp_error_body(acp_failure(m))) }
		}
		clear(&s.waiting)
	case .Prompt:
		acp_turn_end(a, (^Acp_Session)(m.user), m)
	}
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
	append(&s.messages, Acp_Message{id = mid, created = now_epoch_ms(), parts = make([dynamic]Acp_Part, a.alloc)})
	s.assistant = len(s.messages) - 1
	if !s.loading {
		e: Ev
		ev_start(&e, "session.step.started", s.id)
		ev_text(&e, "assistantMessageID", mid)
		ev_text(&e, "agent", a.name)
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

// A call's input as Tower's views read it: the agent's rawInput, with the keys they need that ACP gives elsewhere (the
// path of its first location, a diff's texts, a command's title). (Temp.)
@(private = "file")
acp_tool_input :: proc(update: json.Value, name: string) -> string {
	b := strings.builder_make(context.temp_allocator)
	w := tk_json.writer_make(&b)
	tk_json.begin_object(&w)
	raw := tk_json.object(update, "rawInput")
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
		name := tk_json.text(u, "name")
		if name == "" { name = acp_tool_name(tk_json.text(u, "kind"), tk_json.text(u, "title")) }
		append(&m.parts, Acp_Part{kind = .Tool, tool_id = strings.clone(id, a.alloc), name = strings.clone(name, a.alloc), status = "running"})
		p = &m.parts[len(m.parts) - 1]
	}
	if fresh || tk_json.has(u, "rawInput") || len(tk_json.array(u, "content")) > 0 || tk_json.has(u, "locations") {
		p.input = strings.clone(acp_tool_input(u, p.name), a.alloc)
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
	s := acp_session(a, tk_json.text(params, "sessionId"))
	if s == nil { return }   // (a session this connection never named: a sub-agent's, later)
	u := tk_json.get(params, "update")
	mid := tk_json.text(u, "messageId")
	switch tk_json.text(u, "sessionUpdate") {
	case "agent_message_chunk": if t := tk_json.text(u, "content", "text"); t != "" { acp_text(a, s, .Text, t, mid) }
	case "agent_thought_chunk": if t := tk_json.text(u, "content", "text"); t != "" { acp_text(a, s, .Reasoning, t, mid) }
	case "user_message_chunk":  if s.loading { acp_user_text(a, s, tk_json.text(u, "content", "text"), mid) }
	case "tool_call":           acp_tool(a, s, u, true)
	case "tool_call_update":    acp_tool(a, s, u, false)
	case "plan":                acp_plan(a, s, u)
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
	if m.method != "session/request_permission" {
		// (no fs/*, no terminal/*: not advertised, agents.md "Tower serves no fs and no terminal")
		rpc.reply_error(a.peer, m.id, rpc.METHOD_NOT_FOUND, "not offered by this client")
		return
	}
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
		if c := (^Conn)(data); c == the_app.conn { the_app.link = .Agent_Sign_In }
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
		if c == the_app.conn && the_app.link != .Agent_Sign_In { the_app.link = .Agent_Ended }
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
	sync.lock(&a.lock)
	defer sync.unlock(&a.lock)
	path, _, query := strings.partition(r.path, "?")
	if !strings.has_prefix(path, "/api/session") { return acp_unsupported(a, r) }
	rest := strings.trim_prefix(strings.trim_prefix(path, "/api/session"), "/")
	parts := strings.split(rest, "/", context.temp_allocator)
	sid := parts[0]
	if !a.up { return acp_answer_now(r, 503, acp_error_body(i18n.tr("The agent is not running"))) }
	switch {
	case sid == "" && r.method == "GET":
		if strings.contains(query, "parentID") { return acp_answer_now(r, 200, `{"data":[]}`) }   // (no sub-agents yet)
		return acp_answer_now(r, 200, acp_list(a))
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
		return acp_answer_now(r, 200, fmt.tprintf(`{{"data":%s}}`, acp_session_json(s)))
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
		return acp_answer_now(r, 200, acp_page(s))
	case what == "prompt" && r.method == "POST":
		return acp_prompt(a, s, r)
	case what == "interrupt" && r.method == "POST":
		rpc.notify(a.peer, "session/cancel", fmt.tprintf(`{{"sessionId":%s}}`, tk_json.quote(s.id)))
		// (v1: the client answers the pending permissions with cancelled, prompt-turn.mdx "Cancellation")
		for i := len(a.perms) - 1; i >= 0; i -= 1 { if a.perms[i].session == s.id { acp_permission_answer(a, i, "") } }
		return acp_answer_now(r, 200, "{}")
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
@(private = "file")
acp_prompt :: proc(a: ^Acp, s: ^Acp_Session, r: ^Request) -> bool {
	v, _ := json.parse_string(r.body, allocator = context.temp_allocator)
	text := tk_json.text(v, "text")
	// (v1: one prompt at a time; Tower's own queue sends the next at the turn's end)
	if s.busy { return acp_answer_now(r, 409, acp_error_body(i18n.tr("The agent is still answering"))) }
	params := fmt.tprintf(`{{"sessionId":%s,"prompt":[{{"type":"text","text":%s}}]}}`, tk_json.quote(s.id), tk_json.quote(text))
	if _, err := rpc.call(a.peer, "session/prompt", params, tag = u64(Tag.Prompt), user = s); err != .None {
		return acp_answer_now(r, 503, acp_error_body(i18n.tr("The agent is not running")))
	}
	acp_answer_close(a, s, "")
	id := acp_id(a, "msg")
	m := Acp_Message{id = id, user = true, created = now_epoch_ms(), text = make([dynamic]u8, a.alloc)}
	append(&m.text, text)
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
	tk_json.key(&e.w, "payload"); tk_json.begin_object(&e.w); ev_text(&e, "text", text); tk_json.end_object(&e.w)
	tk_json.end_object(&e.w)
	ev_post(a, &e)
	ev_simple(a, "session.execution.started", s.id)
	ev_simple(a, "session.updated", s.id)
	return acp_answer_now(r, 200, `{"data":{}}`)
}

@(private = "file")
acp_session_json :: proc(s: ^Acp_Session) -> string {
	return fmt.tprintf(`{{"id":%s,"title":%s,"location":{{"directory":%s}},"time":{{"created":%f,"updated":%f}}}}`,
		tk_json.quote(s.id), tk_json.quote(s.title), tk_json.quote(s.cwd), s.created, s.updated)
}

@(private = "file")
acp_list :: proc(a: ^Acp) -> string {
	b := strings.builder_make(context.temp_allocator)
	strings.write_string(&b, `{"data":[`)
	for s, i in a.sessions {
		if i > 0 { strings.write_byte(&b, ',') }
		strings.write_string(&b, acp_session_json(s))
	}
	strings.write_string(&b, "]}")
	return strings.to_string(b)
}

// Its messages as opencode's page (newest first), from what was kept. (Temp.)
acp_page :: proc(s: ^Acp_Session) -> string {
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
		} else {
			tk_json.key(&w, "finish"); tk_json.write_text(&w, m.finish)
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
