// Shared client-MCP host (src/md/api/tower-tools.md): manages one directory-following WebSocket link pool per
// registered Mcp_Server_Def (`preview` and `tower`), JSON-RPC 2.0 dispatch on the UI thread, serial-stamped outboxes,
// tools/list_changed notifications when Backend_Caps changes, and bounded async Mcp_Call tracking.
//
// Each link thread owns its WebSocket and outbox mutex; it never reads or mutates App. Incoming frames are posted to
// the UI thread via ui.post carrying Mcp_To{link, socket}. Replies tagged with a stale socket serial are dropped.
package tower

import "core:encoding/json"
import "core:fmt"
import "core:log"
import "core:strings"
import "core:sync"
@(require) import "core:thread"   // (only used under `when !ODIN_TEST`: -vet in tests requires @require)
import "core:time"
import tk_http "gt:http"
import tk_json "gt:json"
import "gt:ui"

MCP_CALL_TIMEOUT_S :: 15   // bounded deadline for async server-delegated MCP tool calls

Mcp_Link_State :: enum u8 {
	Waiting,   // no socket: the folder is not known yet, or the last attempt failed
	Open,
	Over,      // its thread ended
}

Mcp_Out :: struct {
	socket: u64,
	text:   string,   // (owned)
}

// The socket a message came by, where its answer goes.
Mcp_To :: struct {
	link:   ^Mcp_Link,
	socket: u64,
}

// A server's active link and parked folder links on a Conn.
Mcp_Pool :: struct {
	active: ^Mcp_Link,
	left:   [dynamic]^Mcp_Link,
}

// Descriptor for one client-MCP server (`preview` or `tower`) hosted on Client_Mcp_Host.
Mcp_Server_Def :: struct {
	name:         string,
	instructions: string,
	pref_on:      proc(app: ^App) -> bool,
	can_start:    proc(app: ^App) -> bool,
	pool:         proc(c: ^Conn) -> (active: ^^Mcp_Link, left: ^[dynamic]^Mcp_Link),
	list_tools:   proc(app: ^App) -> string,
	call_tool:    proc(app: ^App, to: Mcp_To, id, name: string, args: json.Value, session: string),
	has_calls:    proc(app: ^App, l: ^Mcp_Link) -> bool,
	calls_drop:   proc(app: ^App, to: Mcp_To),
}

// What the interface and a connection's thread share. (Never freed: a late post may still name it, and it is small.)
Mcp_Link :: struct {
	app:        ^App,
	ws:         Ws_Ops,
	conn:       ^Conn,
	server:     ^Mcp_Server_Def,   // nil defaults to PREVIEW_MCP_DEF for legacy Browser_Link structs in tests
	stop:       bool,              // (atomic) the preference was turned off or the link was retired
	state:      Mcp_Link_State,    // (atomic)
	socket:     u64,               // (atomic) serial of the open socket, 0: none
	serial:     u64,               // last serial given (owned by the link thread)
	lock:       sync.Mutex,        // guards dir, moved, outbox
	dir:        string,            // folder the tools are offered to (owned)
	moved:      u32,               // incremented when dir changes or link is renewed
	outbox:     [dynamic]Mcp_Out,
	caps_sent:  Backend_Caps,      // UI thread: Backend_Caps last advertised in tools/list on caps_sock
	caps_sock:  u64,               // UI thread: socket serial for caps_sent (0: not listed on current socket)
}

@(private = "file")
Mcp_Pump :: struct {
	link:   ^Mcp_Link,
	socket: u64,
	moved:  u32,
}

@(private = "file")
Mcp_Msg :: struct {
	to:   Mcp_To,
	text: string,
}

// Async server-delegated tool call kinds tracked by Client_Mcp_Host.
Mcp_Call_Kind :: enum u8 {
	Session_Rename,
	Session_Archive,
	Swarm_Stop,
	Swarm_Relaunch,
	Swarm_Launch,
	Term_Open,
}

Mcp_Call :: struct {
	req_id:    u64,             // matches Request.out for .Mcp_Request (0 if matched by out_id)
	out_id:    u64,             // matches Outgoing.id for Swarm_Launch (0 if matched by req_id)
	rpc_id:    string,          // JSON-RPC id as JSON text (owned)
	to:        Mcp_To,
	kind:      Mcp_Call_Kind,
	asked:     f64,             // ui.now_ms()
	target_id: string,          // sessionID or nodeID (owned)
	extra:     string,          // requested title / node kind / dir (owned)
	flag:      bool,            // closed / openSwarm / focus
}

Client_Mcp_Host :: struct {
	calls:   [dynamic]Mcp_Call,
	next_id: u64,
}

@(private = "file")
mcp_link_def :: proc(l: ^Mcp_Link) -> ^Mcp_Server_Def {
	if l != nil && l.server != nil { return l.server }
	return &PREVIEW_MCP_DEF
}

////////////////////////////////
// Link thread & folder tracking

mcp_link_follow :: proc(l: ^Mcp_Link, dir: string) {
	if dir == "" { return }
	sync.lock(&l.lock)
	defer sync.unlock(&l.lock)
	if dir == l.dir { return }
	delete(l.dir)
	l.dir = strings.clone(dir)
	l.moved += 1
}

mcp_link_target :: proc(l: ^Mcp_Link) -> (path: string, moved: u32) {
	def := mcp_link_def(l)
	sync.lock(&l.lock)
	defer sync.unlock(&l.lock)
	return fmt.aprintf(
		"/api/experimental/client-mcp?name=%s%s",
		def.name,
		l.dir != "" ? fmt.tprintf("&location%%5Bdirectory%%5D=%s", tk_http.component_encode(l.dir, context.temp_allocator)) : "",
	), l.moved
}

mcp_link_moved :: proc(l: ^Mcp_Link, since: u32) -> bool {
	sync.lock(&l.lock)
	defer sync.unlock(&l.lock)
	return l.moved != since
}

@(private = "file")
mcp_link_knows :: proc(l: ^Mcp_Link) -> bool {
	sync.lock(&l.lock)
	defer sync.unlock(&l.lock)
	return l.dir != ""
}

@(private = "file")
mcp_link_over :: proc(l: ^Mcp_Link) -> bool {
	return sync.atomic_load(&l.stop) || conn_stopped(l.conn)
}

@(private = "file")
mcp_link_flush :: proc(l: ^Mcp_Link, ws: ^tk_http.Socket, socket: u64) {
	sync.lock(&l.lock)
	batch := l.outbox
	l.outbox = {}
	sync.unlock(&l.lock)
	for o in batch {
		if o.socket == socket { _ = l.ws.send(ws, transmute([]u8)o.text) }
		delete(o.text)
	}
	delete(batch)
}

mcp_link_thread :: proc(l: ^Mcp_Link) {
	app := l.app
	for !mcp_link_over(l) {
		for _ in 0 ..< BROWSER_DIR_WAITS {
			if mcp_link_knows(l) || mcp_link_over(l) { break }
			time.sleep(BROWSER_DIR_WAIT_MS * time.Millisecond)
		}
		path, moved := mcp_link_target(l)
		ws := l.ws.open(&l.conn.http, path)
		delete(path)
		free_all(context.temp_allocator)
		if ws == nil {
			for _ in 0 ..< BROWSER_RETRY_S * 1000 / BROWSER_DIR_WAIT_MS {
				if mcp_link_over(l) { break }
				time.sleep(BROWSER_DIR_WAIT_MS * time.Millisecond)
			}
			continue
		}
		l.serial += 1
		socket := l.serial
		sync.atomic_store(&l.socket, socket)
		sync.atomic_store(&l.state, Mcp_Link_State.Open)
		pump := Mcp_Pump{l, socket, moved}
		ws_pump(
			l.ws,
			ws,
			BROWSER_READ_MS * time.Millisecond,
			&pump,
			proc(p: ^Mcp_Pump) -> bool { return !mcp_link_over(p.link) && !mcp_link_moved(p.link, p.moved) },
			proc(p: ^Mcp_Pump, ws: ^tk_http.Socket) { mcp_link_flush(p.link, ws, p.socket) },
			proc(p: ^Mcp_Pump, text: string) {
				m := new(Mcp_Msg)
				m^ = {{p.link, p.socket}, strings.clone(text)}
				if !ui.post(&p.link.app.state, on_client_mcp_msg, m) { delete(m.text); free(m) }
			},
		)
		sync.atomic_store(&l.socket, 0)
		mcp_link_flush(l, ws, socket)
		sync.atomic_store(&l.state, Mcp_Link_State.Waiting)
		l.ws.close(ws)
		m := new(Mcp_Msg)
		m^ = {to = {l, socket}}
		if !ui.post(&app.state, on_client_mcp_closed, m) { free(m) }
		time.sleep(BROWSER_REOPEN_MS * time.Millisecond)
	}
	sync.atomic_store(&l.state, Mcp_Link_State.Over)
	conn_release_post(l.conn)
}

@(private = "file")
mcp_link_start :: proc(app: ^App, def: ^Mcp_Server_Def) -> ^Mcp_Link {
	l := new(Mcp_Link)
	l.app, l.ws, l.conn, l.server = app, WS_OPS, app.conn, def
	when !ODIN_TEST {
		conn_hold(app.conn)
		thread.create_and_start_with_poly_data(l, mcp_link_thread, self_cleanup = true)
	}
	return l
}

@(private = "file")
mcp_link_end :: proc(app: ^App, def: ^Mcp_Server_Def, l: ^Mcp_Link) {
	sync.atomic_store(&l.stop, true)
	if def.calls_drop != nil { def.calls_drop(app, {link = l}) }
}

@(private = "file")
mcp_dir_busy :: proc(app: ^App, dir: string) -> bool {
	if dir == "" { return false }
	for id, on in app.busy {
		if !on { continue }
		if s := find_session(app, id); s != nil && s.directory == dir { return true }
	}
	return false
}

@(private = "file")
mcp_link_check_caps :: proc(app: ^App, l: ^Mcp_Link) {
	if l == nil || app.conn == nil { return }
	sock := sync.atomic_load(&l.socket)
	if sock != 0 && l.caps_sock == sock && l.caps_sent != app.conn.caps {
		l.caps_sent = app.conn.caps
		mcp_send({l, sock}, `{"jsonrpc":"2.0","method":"notifications/tools/list_changed"}`)
	}
}

mcp_pool_follow :: proc(app: ^App, def: ^Mcp_Server_Def) {
	c := app.conn
	if c == nil { return }
	active, left := def.pool(c)
	switch {
	case active^ == nil:
		if def.can_start(app) { active^ = mcp_link_start(app, def) }
	case !def.pref_on(app):
		mcp_link_end(app, def, active^)
		active^ = nil
		for l in left^ { mcp_link_end(app, def, l) }
		clear(left)
	}
	if active^ == nil { return }

	dir := chat_dir(app)
	l := active^
	if dir != "" && dir != l.dir {
		parked := -1
		for x, i in left^ { if x.dir == dir { parked = i } }
		has_any := def.has_calls != nil && def.has_calls(app, l)
		switch {
		case l.dir != "" && mcp_dir_busy(app, l.dir):
			append(left, l)
			active^ = nil
			if parked >= 0 {
				active^ = left^[parked]
				ordered_remove(left, parked)
			} else {
				active^ = mcp_link_start(app, def)
				mcp_link_follow(active^, dir)
			}
		case parked >= 0 && !has_any:
			mcp_link_end(app, def, l)
			active^ = left^[parked]
			ordered_remove(left, parked)
		case !has_any:
			mcp_link_follow(l, dir)
		}
	}
	#reverse for x, i in left^ {
		if mcp_dir_busy(app, x.dir) || (def.has_calls != nil && def.has_calls(app, x)) { continue }
		mcp_link_end(app, def, x)
		ordered_remove(left, i)
	}
	mcp_link_check_caps(app, active^)
	for x in left^ { mcp_link_check_caps(app, x) }
}

mcp_pool_renew :: proc(c: ^Conn, def: ^Mcp_Server_Def) {
	if c == nil { return }
	active, left := def.pool(c)
	renew :: proc(l: ^Mcp_Link) {
		sync.mutex_guard(&l.lock)
		l.moved += 1
	}
	if active^ != nil { renew(active^) }
	for l in left^ { renew(l) }
}

mcp_pool_stop :: proc(c: ^Conn, def: ^Mcp_Server_Def) {
	if c == nil { return }
	active, left := def.pool(c)
	if active^ != nil { sync.atomic_store(&active^.stop, true) }
	for l in left^ { sync.atomic_store(&l.stop, true) }
}

// Emits notifications/tools/list_changed on every open link whose advertised Backend_Caps differs from app.conn.caps.
mcp_notify_tools_changed :: proc(app: ^App) {
	c := app.conn
	if c == nil { return }
	for def in client_mcp_servers() {
		active, left := def.pool(c)
		mcp_link_check_caps(app, active^)
		for l in left^ { mcp_link_check_caps(app, l) }
	}
}

////////////////////////////////
// Sending & JSON-RPC 2.0 dispatch

mcp_send :: proc(to: Mcp_To, text: string) -> bool {
	l := to.link
	if l == nil || sync.atomic_load(&l.socket) != to.socket {
		log.warn("client_mcp: an answer for a socket gone was dropped")
		return false
	}
	sync.lock(&l.lock)
	append(&l.outbox, Mcp_Out{to.socket, strings.clone(text)})
	sync.unlock(&l.lock)
	return true
}

mcp_reply :: proc(to: Mcp_To, id, result: string) -> bool {
	return mcp_send(to, fmt.tprintf(`{{"jsonrpc":"2.0","id":%s,"result":%s}}`, id, result))
}

mcp_reply_text :: proc(to: Mcp_To, id, s: string, is_error := false) -> bool {
	return mcp_reply(to, id, fmt.tprintf(`{{"content":[{{"type":"text","text":%s}}],"isError":%v}}`, tk_json.quote(s), is_error))
}

mcp_reply_structured :: proc(to: Mcp_To, id, json_obj: string) -> bool {
	return mcp_reply(
		to,
		id,
		fmt.tprintf(`{{"content":[{{"type":"text","text":%s}}],"structuredContent":%s,"isError":false}}`, tk_json.quote(json_obj), json_obj),
	)
}

mcp_reply_error :: proc(to: Mcp_To, id, code, message: string) -> bool {
	return mcp_reply_text(to, id, fmt.tprintf("%s: %s", code, message), is_error = true)
}

// Handles one JSON-RPC 2.0 frame on `to`. Messages for a stale connection, stopped link or stale serial are dropped.
mcp_message :: proc(app: ^App, to: Mcp_To, text: string) {
	if app.conn == nil || to.link == nil || to.link.conn != app.conn || sync.atomic_load(&to.link.stop) || sync.atomic_load(&to.link.socket) != to.socket {
		return
	}
	v, err := json.parse_string(text, parse_integers = true, allocator = context.temp_allocator)
	if err != nil { return }
	method := tk_json.text(v, "method")
	idv := tk_json.get(v, "id")
	if idv == nil { return }   // notification
	id := tk_json.to_text(idv, "")
	def := mcp_link_def(to.link)
	switch method {
	case "initialize":
		version := tk_json.text(v, "params", "protocolVersion")
		if version == "" { version = BROWSER_PROTOCOL }
		if def.instructions != "" {
			mcp_reply(
				to,
				id,
				fmt.tprintf(
					`{{"protocolVersion":%s,"capabilities":{{"tools":{{"listChanged":true}}}},"serverInfo":{{"name":"tower","version":%s}},"instructions":%s}}`,
					tk_json.quote(version),
					tk_json.quote(APP_VERSION),
					tk_json.quote(def.instructions),
				),
			)
		} else {
			mcp_reply(
				to,
				id,
				fmt.tprintf(
					`{{"protocolVersion":%s,"capabilities":{{"tools":{{"listChanged":true}}}},"serverInfo":{{"name":"tower","version":%s}}}}`,
					tk_json.quote(version),
					tk_json.quote(APP_VERSION),
				),
			)
		}
	case "ping":
		mcp_reply(to, id, "{}")
	case "tools/list":
		to.link.caps_sent = app.conn.caps
		to.link.caps_sock = to.socket
		mcp_reply(to, id, fmt.tprintf(`{{"tools":%s}}`, def.list_tools(app)))
		log.infof("%s: tools listed for %s", def.name, to.link.dir)
	case "tools/call":
		def.call_tool(app, to, id, tk_json.text(v, "params", "name"), tk_json.get(v, "params", "arguments"), tk_json.text(v, "params", "_meta", BROWSER_SESSION_META))
	case:
		mcp_send(to, fmt.tprintf(`{{"jsonrpc":"2.0","id":%s,"error":{{"code":-32601,"message":"method not found"}}}}`, id))
	}
}

@(private = "file")
on_client_mcp_msg :: proc(data: rawptr, word: u64) {
	m := (^Mcp_Msg)(data)
	defer { delete(m.text); free(m) }
	mcp_message(the_app, m.to, m.text)
}

@(private = "file")
on_client_mcp_closed :: proc(data: rawptr, word: u64) {
	m := (^Mcp_Msg)(data)
	defer free(m)
	def := mcp_link_def(m.to.link)
	if def.calls_drop != nil { def.calls_drop(the_app, m.to) }
}

////////////////////////////////
// Bounded async Mcp_Call table (15 s timeout)

mcp_call_free :: proc(c: Mcp_Call) {
	delete(c.rpc_id)
	delete(c.target_id)
	delete(c.extra)
}

mcp_call_begin_req :: proc(app: ^App, to: Mcp_To, rpc_id: string, kind: Mcp_Call_Kind, target_id := "", extra := "", flag := false) -> u64 {
	app.mcp.next_id += 1
	id := app.mcp.next_id
	append(&app.mcp.calls, Mcp_Call{
		req_id = id,
		rpc_id = strings.clone(rpc_id),
		to = to,
		kind = kind,
		asked = ui.now_ms(),
		target_id = strings.clone(target_id),
		extra = strings.clone(extra),
		flag = flag,
	})
	return id
}

mcp_call_begin_out :: proc(app: ^App, to: Mcp_To, rpc_id: string, kind: Mcp_Call_Kind, out_id: u64, target_id := "", extra := "", flag := false) {
	append(&app.mcp.calls, Mcp_Call{
		out_id = out_id,
		rpc_id = strings.clone(rpc_id),
		to = to,
		kind = kind,
		asked = ui.now_ms(),
		target_id = strings.clone(target_id),
		extra = strings.clone(extra),
		flag = flag,
	})
}

mcp_call_take_req :: proc(app: ^App, req_id: u64) -> (c: Mcp_Call, ok: bool) {
	if req_id == 0 { return }
	for it, i in app.mcp.calls {
		if it.req_id == req_id {
			ordered_remove(&app.mcp.calls, i)
			return it, true
		}
	}
	return
}

mcp_call_take_out :: proc(app: ^App, out_id: u64) -> (c: Mcp_Call, ok: bool) {
	if out_id == 0 { return }
	for it, i in app.mcp.calls {
		if it.out_id == out_id {
			ordered_remove(&app.mcp.calls, i)
			return it, true
		}
	}
	return
}

mcp_calls_has :: proc(app: ^App, l: ^Mcp_Link) -> bool {
	for c in app.mcp.calls { if c.to.link == l { return true } }
	return false
}

mcp_calls_drop :: proc(app: ^App, to: Mcp_To) {
	for i := len(app.mcp.calls) - 1; i >= 0; i -= 1 {
		c := app.mcp.calls[i]
		if c.to.link != to.link || (to.socket != 0 && c.to.socket != to.socket) { continue }
		ordered_remove(&app.mcp.calls, i)
		mcp_call_free(c)
	}
}

mcp_calls_forget :: proc(app: ^App) {
	for c in app.mcp.calls { mcp_call_free(c) }
	clear(&app.mcp.calls)
}

mcp_calls_tick :: proc(app: ^App) {
	now := ui.now_ms()
	for i := len(app.mcp.calls) - 1; i >= 0; i -= 1 {
		c := app.mcp.calls[i]
		if now - c.asked < MCP_CALL_TIMEOUT_S * 1000 { continue }
		ordered_remove(&app.mcp.calls, i)
		mcp_reply_error(c.to, c.rpc_id, "TIMEOUT", "the server did not answer in time")
		mcp_call_free(c)
	}
}

mcp_calls_in_ms :: proc(app: ^App) -> int {
	soonest := 0
	now := ui.now_ms()
	for c in app.mcp.calls {
		ms := max(int(c.asked + MCP_CALL_TIMEOUT_S * 1000 - now) + 1, 1)
		soonest = soonest == 0 ? ms : min(soonest, ms)
	}
	return soonest
}

////////////////////////////////
// Host-wide lifecycle (called from main.odin, net.odin, servers.odin)

client_mcp_servers :: proc() -> [2]^Mcp_Server_Def {
	return {&PREVIEW_MCP_DEF, &TOWER_MCP_DEF}
}

client_mcp_tick :: proc(app: ^App) {
	browser_tick(app)
	tower_mcp_tick(app)
}

client_mcp_in_ms :: proc(app: ^App) -> int {
	a, b := browser_in_ms(app), mcp_calls_in_ms(app)
	if a == 0 { return b }
	if b == 0 { return a }
	return min(a, b)
}

client_mcp_renew :: proc(app: ^App) {
	c := app.conn
	if c == nil { return }
	for def in client_mcp_servers() { mcp_pool_renew(c, def) }
}

client_mcp_forget :: proc(app: ^App) {
	mcp_calls_forget(app)
	tower_mcp_forget(app)
}

client_mcp_stop :: proc(app: ^App) {
	c := app.conn
	if c == nil { return }
	for def in client_mcp_servers() { mcp_pool_stop(c, def) }
}
