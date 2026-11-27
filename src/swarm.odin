// The swarm's model: the tree of a session, its sub-agents, their background jobs and what waits for the person, as plain
// values (src/md/features/swarm.md). The view reads only this; Tower's opencode state feeds it here (swarm_from_tower), and a
// backend-neutral agent model will feed it later in its place.
package tower

import "core:mem"
import "core:slice"
import "core:strings"

Swarm_Kind  :: enum u8 { Session, Subagent, Shell, Script, Image, Video, Wait }
Swarm_State :: enum u8 { Running, Waiting, Done, Failed, Cancelled }
// What a node is to its parent: a child session, a job it runs, a request it waits on.
Swarm_Edge_Kind :: enum u8 { Child, Job, Wait }

Swarm_Node :: struct {
	id:        string,            // a session's, a job's, a wait's
	parent:    int,               // its parent's index (-1: the root)
	edge:      Swarm_Edge_Kind,   // what it is to its parent
	depth:     int,
	kind:      Swarm_Kind,
	state:     Swarm_State,
	title:     string,
	agent, model: string,         // a session's
	label:     string,            // a job's or a wait's line under its title: its kind in a word, where it runs
	task:      string,            // what it was asked (a sub-agent's prompt)
	activity:  string,            // what it does now (its current tool and the head of its input)
	report:    string,            // what it handed back, or printed last
	started, ended: f64,          // epoch ms (ended 0: it goes on)
	cost, tokens_in, tokens_out: f64,
	tools:     int,               // tool calls seen
	waits:     int,               // the waits under it
	jobs:      int,               // its running jobs, when the level shows them as a count (no node of their own)
	shown:     bool,              // the session the main view shows
	read:      bool,              // its result was seen: a session's end viewed, a job's report or output shown (hide finished)
}

Swarm_Edge :: struct {
	from, to: int,   // node indices
	kind:     Swarm_Edge_Kind,
}

// The nodes depth-first from the root, the edges in the same order. Its strings are its allocator's.
Swarm :: struct {
	nodes: [dynamic]Swarm_Node,
	edges: [dynamic]Swarm_Edge,
}

// A node, its edge from its parent with it.
@(private = "file")
swarm_add :: proc(sw: ^Swarm, n: Swarm_Node) -> int {
	append(&sw.nodes, n)
	i := len(sw.nodes) - 1
	if n.parent >= 0 {
		append(&sw.edges, Swarm_Edge{n.parent, i, n.edge})
		if n.kind == .Wait { sw.nodes[n.parent].waits += 1 }
	}
	return i
}

////////////////////////////////
// From Tower's opencode state

// The deepest a tree is followed: a cycle in what the server says stops here.
SWARM_DEPTH_MAX :: 16

// The top of the tree of the session the main view shows: its topmost parent known.
swarm_root :: proc(app: ^App) -> string {
	c := &main_pane(app).chat
	if c.id == "" { return "" }
	id := c.id
	parent := c.have_self ? c.self.parent : ""
	if parent == "" { if s := find_session(app, id); s != nil { parent = s.parent } }
	for _ in 0 ..< SWARM_DEPTH_MAX {
		if parent == "" { break }
		p := find_session(app, parent)
		if p == nil { break }   // (a parent this client has not read: the tree starts below it)
		id, parent = p.id, p.parent
	}
	return id
}

// Whether `sid` is a session under `top` (by the list of sessions' parents).
swarm_descends :: proc(app: ^App, top, sid: string) -> bool {
	s := find_session(app, sid)
	for _ in 0 ..< SWARM_DEPTH_MAX {
		if s == nil || s.parent == "" { return false }
		if s.parent == top { return true }
		s = find_session(app, s.parent)
	}
	return false
}

// What a sub-agent's state is in the swarm's words.
@(private = "file")
swarm_state_of :: proc(s: Sub_State) -> Swarm_State {
	#partial switch s {
	case .Done:      return .Done
	case .Failed:    return .Failed
	case .Cancelled: return .Cancelled
	}
	return .Running
}

// The tree under `root`, from what Tower read of the server, in `a` (sw's arrays and strings).
swarm_from_tower :: proc(app: ^App, sw: ^Swarm, root: string, a: mem.Allocator) {
	sw.nodes = make([dynamic]Swarm_Node, a)
	sw.edges = make([dynamic]Swarm_Edge, a)
	if root == "" { return }
	pane := main_pane(app)
	c := &pane.chat
	// (the children of each session: the list's, and the shown session's own list, which no limit cuts; oldest first, so that a
	// new one comes last)
	kids := make(map[string][dynamic]^Session_Info, allocator = context.temp_allocator)
	seen := make(map[string]bool, allocator = context.temp_allocator)
	note :: proc(kids: ^map[string][dynamic]^Session_Info, seen: ^map[string]bool, s: ^Session_Info) {
		if s.parent == "" || s.id in seen^ { return }
		seen[s.id] = true
		list := kids[s.parent] or_else make([dynamic]^Session_Info, context.temp_allocator)
		append(&list, s)
		kids[s.parent] = list
	}
	for &s in c.children { note(&kids, &seen, &s) }
	for &s in app.sessions { note(&kids, &seen, &s) }
	for _, list in kids { slice.sort_by(list[:], proc(x, y: ^Session_Info) -> bool { return x.created < y.created }) }
	b := Swarm_Build{app = app, pane = pane, sw = sw, a = a, kids = kids}
	swarm_session(&b, root, -1, 0)
}

@(private = "file")
Swarm_Build :: struct {
	app:  ^App,
	pane: ^Chat_Pane,
	sw:   ^Swarm,
	a:    mem.Allocator,
	kids: map[string][dynamic]^Session_Info,
	jobs_seen: map[string]bool,
}

// What Tower knows of a session.
@(private = "file")
swarm_info :: proc(app: ^App, c: ^Chat, id: string) -> ^Session_Info {
	if s := find_child(c, id); s != nil { return s }
	if c.have_self && c.self.id == id { return &c.self }
	return find_session(app, id)
}

// A session's node, then its waits, its sub-agents and its jobs under it.
@(private = "file")
swarm_session :: proc(b: ^Swarm_Build, id: string, parent, depth: int) {
	app, c, a := b.app, &b.pane.chat, b.a
	n := Swarm_Node{id = strings.clone(id, a), parent = parent, edge = .Child, depth = depth, kind = depth == 0 ? .Session : .Subagent, shown = id == c.id}
	s := swarm_info(app, c, id)
	busy := app.busy[id] or_else false
	n.state = .Done
	if s != nil {
		n.title, n.agent, n.model = strings.clone(s.title, a), strings.clone(s.agent, a), strings.clone(s.model, a)
		n.started = s.created
		n.cost, n.tokens_in, n.tokens_out = s.cost, s.tokens_in + s.cache_read, s.tokens_out
		if st, ok := state_of_word(s.outcome); ok { n.state = swarm_state_of(st) }
		if !busy && s.idle > 0 { n.ended = s.idle }
	}
	if busy { n.state, n.ended = .Running, 0 }
	if id == c.id {
		n.cost, n.tokens_in, n.tokens_out = c.cost, c.tokens_in + c.cache_read, c.tokens_out
	}
	if is_child(c, id) {
		// (the shown session's own sub-agent: its call says what it was asked, its report what it found)
		v := sub_view(app, b.pane, id)
		n.state = swarm_state_of(v.state)
		if n.title == "" { n.title = strings.clone(v.desc, a) }
		// (the task is what the title does not say already)
		task := v.prompt != "" ? v.prompt : v.desc
		if task != n.title { n.task = strings.clone(task, a) }
		if n.agent == "" { n.agent = strings.clone(v.agent, a) }
		if n.model == "" { n.model = strings.clone(v.model, a) }
		n.report = strings.clone(v.result, a)
		if v.started > 0 { n.started = v.started }
		n.ended = v.ended
	}
	if l, ok := c.live[id]; ok {
		if swarm_live(n.state) { n.activity = strings.clone(l.activity, a) }
		n.tools = l.tools
		if l.cost > 0 { n.cost, n.tokens_in, n.tokens_out = l.cost, l.tokens_in, l.tokens_out }
	}
	n.read = swarm_session_read(app, c, id, n.parent >= 0 ? b.sw.nodes[n.parent].id : "", n.ended)
	me := swarm_add(b.sw, n)
	// what waits on it: it waits
	for f in app.cx.forms {
		if f.session != id { continue }
		swarm_add(b.sw, {id = strings.clone(f.id, a), parent = me, edge = .Wait, depth = depth + 1, kind = .Wait, state = .Waiting,
			title = strings.clone(f.title, a), label = f.question ? "question" : "form"})
	}
	for p in app.permissions {
		if p.session != id { continue }
		swarm_add(b.sw, {id = strings.clone(p.id, a), parent = me, edge = .Wait, depth = depth + 1, kind = .Wait, state = .Waiting,
			title = strings.clone(p.message != "" ? p.message : p.action, a), label = "permission", report = strings.clone(strings.join(p.resources, "\n", context.temp_allocator), a)})
	}
	if b.sw.nodes[me].waits > 0 { b.sw.nodes[me].state = .Waiting }
	if depth < SWARM_DEPTH_MAX {
		if list, ok := b.kids[id]; ok { for k in list { swarm_session(b, k.id, me, depth + 1) } }
	}
	swarm_jobs(b, id, me, depth + 1)
}

// Whether a session's result was read (swarm.md, "Hide finished"): its end viewed (in the main view, the swarm's pane, another
// client), or its parent viewed after it ended (its report is in the parent's conversation). Nothing known of it: read, as
// nothing would ever say it.
@(private = "file")
swarm_session_read :: proc(app: ^App, c: ^Chat, id, parent: string, ended: f64) -> bool {
	seen :: proc(s: ^Session_Info) -> bool { return s.idle <= 0 || s.viewed >= s.idle }
	s, k := find_session(app, id), find_child(c, id)
	if s == nil && k == nil { return true }
	if (s != nil && seen(s)) || (k != nil && seen(k)) { return true }
	if p := find_session(app, parent); p != nil && ended > 0 && p.viewed >= ended { return true }
	return false
}

// A state that goes on.
swarm_live :: proc(s: Swarm_State) -> bool { return s == .Running || s == .Waiting }

// The background jobs of session `id`: its shells, its scripts and generations that run, and those its reports say ended.
@(private = "file")
swarm_jobs :: proc(b: ^Swarm_Build, id: string, me, depth: int) {
	app, c, a := b.app, &b.pane.chat, b.a
	act := &app.activity
	if b.jobs_seen == nil { b.jobs_seen = make(map[string]bool, allocator = context.temp_allocator) }
	job :: proc(b: ^Swarm_Build, n: Swarm_Node) {
		if n.id in b.jobs_seen { return }
		b.jobs_seen[n.id] = true
		swarm_add(b.sw, n)
	}
	for &j in act.jobs {
		owner := j.session != "" ? j.session : c.id   // (one that names no session is the shown session's)
		if owner != id || job_in_script(app, &j) { continue }
		st: Swarm_State = .Running
		switch j.status {
		case .Running:          st = .Running
		case .Killed, .Timeout: st = .Cancelled
		case .Exited:           st = j.has_exit && j.exit != 0 ? .Failed : .Done
		}
		job(b, {id = strings.clone(j.id, a), parent = me, edge = .Job, depth = depth, kind = .Shell, state = st,
			title = strings.clone(first_line(j.command), a), label = j.cwd != "" ? strings.clone(strings.concatenate({"shell · ", base_name(j.cwd)}, context.temp_allocator), a) : "shell",
			task = strings.clone(j.command, a), report = strings.clone(plain_output(string(j.tail[:])), a), started = j.started, ended = j.ended, read = j.id in app.swarm.read})
	}
	gen :: proc(b: ^Swarm_Build, s: Moved_Script, id, owner_default: string, me, depth: int, a: mem.Allocator) {
		owner := s.session != "" ? s.session : owner_default
		if owner != id { return }
		kind: Swarm_Kind = s.kind == .Image ? .Image : s.kind == .Video ? .Video : .Script
		job(b, {id = strings.clone(s.id, a), parent = me, edge = .Job, depth = depth, kind = kind, state = .Running,
			title = strings.clone(s.title, a), label = swarm_kind_word(kind), started = s.started})
	}
	for s in act.scripts { gen(b, s, id, c.id, me, depth, a) }
	for s in act.gens { gen(b, s, id, c.id, me, depth, a) }
	if id != c.id { return }
	// (what ended: the reports in its conversation, the newest first so that the last word on a job wins)
	#reverse for &m in c.messages {
		for &r in m.jobs {
			kind: Swarm_Kind
			switch r.kind {
			case .Subagent: continue
			case .Shell:    kind = .Shell
			case .Script:   kind = .Script
			case .Image:    kind = .Image
			case .Video:    kind = .Video
			}
			title := r.command != "" ? first_line(r.command) : r.description
			if title == "" { title = swarm_kind_word(kind) }
			job(b, {id = strings.clone(r.id, a), parent = me, edge = .Job, depth = depth, kind = kind, state = swarm_state_of(r.state),
				title = strings.clone(title, a), label = swarm_kind_word(kind), task = strings.clone(r.command, a), report = strings.clone(r.body, a), ended = m.created, read = r.id in app.swarm.read})
		}
	}
}

// A kind in a word (not translated: the agent's place on a card says the same of a session).
swarm_kind_word :: proc(k: Swarm_Kind) -> string {
	switch k {
	case .Session:  return "session"
	case .Subagent: return "sub-agent"
	case .Shell:    return "shell"
	case .Script:   return "script"
	case .Image:    return "image"
	case .Video:    return "video"
	case .Wait:     return "wait"
	}
	return ""
}
