package tower

// Day-one contract tests for tools.tower.* (src/md/api/tower-tools.md) and Client_Mcp_Host (src/client_mcp.odin).
// Runs against a headless bench App with the blocking check active: validates initialize, tools/list schemas and
// security invariants, invokes every tool and validates structuredContent against outputSchema, and tests errors,
// bounds, Backend_Caps gating, tools/list_changed, closed-socket async drops, timeouts, and the tower.tools pref.

import "base:runtime"
import "core:encoding/json"
import "core:fmt"
import "core:mem/virtual"
import "core:strings"
import "core:sync"
import "core:testing"
import base "gt:base"
import tk_json "gt:json"

@(private = "file")
tm_link :: proc(app: ^App) -> ^Mcp_Link {
	l := new(Mcp_Link)
	l.app = app
	l.conn = app.conn
	l.server = &TOWER_MCP_DEF
	l.socket, l.serial = 1, 1
	app.conn.tower_mcp.active = l
	return l
}

@(private = "file")
tm_drain :: proc(l: ^Mcp_Link) -> []string {
	out := make([dynamic]string, context.temp_allocator)
	for o in l.outbox {
		append(&out, strings.clone(o.text, context.temp_allocator))
		delete(o.text)
	}
	clear(&l.outbox)
	return out[:]
}

@(private = "file")
tm_rpc :: proc(app: ^App, l: ^Mcp_Link, id: int, method: string, params := "{}") -> json.Value {
	msg := fmt.tprintf(`{{"jsonrpc":"2.0","id":%d,"method":%s,"params":%s}}`, id, tk_json.quote(method), params)
	mcp_message(app, {l, sync.atomic_load(&l.socket)}, msg)
	frames := tm_drain(l)
	if len(frames) == 0 { return nil }
	v, err := json.parse_string(frames[len(frames) - 1], parse_integers = true, allocator = context.temp_allocator)
	if err != nil { return nil }
	return v
}

@(private = "file")
tm_call :: proc(app: ^App, l: ^Mcp_Link, id: int, name: string, args := "{}", session := "") -> json.Value {
	meta := session != "" ? fmt.tprintf(`,"_meta":{{%s:%s}}`, tk_json.quote(BROWSER_SESSION_META), tk_json.quote(session)) : ""
	params := fmt.tprintf(`{{"name":%s,"arguments":%s%s}}`, tk_json.quote(name), args, meta)
	return tm_rpc(app, l, id, "tools/call", params)
}

@(private = "file")
tm_call_async :: proc(app: ^App, l: ^Mcp_Link, id: int, name: string, args := "{}", session := "") {
	meta := session != "" ? fmt.tprintf(`,"_meta":{{%s:%s}}`, tk_json.quote(BROWSER_SESSION_META), tk_json.quote(session)) : ""
	params := fmt.tprintf(`{{"name":%s,"arguments":%s%s}}`, tk_json.quote(name), args, meta)
	msg := fmt.tprintf(`{{"jsonrpc":"2.0","id":%d,"method":"tools/call","params":%s}}`, id, params)
	mcp_message(app, {l, sync.atomic_load(&l.socket)}, msg)
}

@(private = "file")
tm_last_reply :: proc(l: ^Mcp_Link) -> json.Value {
	frames := tm_drain(l)
	if len(frames) == 0 { return nil }
	v, err := json.parse_string(frames[len(frames) - 1], parse_integers = true, allocator = context.temp_allocator)
	if err != nil { return nil }
	return v
}

@(private = "file")
tm_is_snake_case :: proc(s: string) -> bool {
	if len(s) == 0 { return false }
	if s[0] < 'a' || s[0] > 'z' { return false }
	for b in transmute([]u8)s {
		ok := (b >= 'a' && b <= 'z') || (b >= '0' && b <= '9') || b == '_'
		if !ok { return false }
	}
	return true
}

// Validates a JSON value against a JSON Schema subset (type, enum, required, properties, items).
@(private = "file")
tm_validate_schema :: proc(t: ^testing.T, ctx: string, schema, val: json.Value, loc := #caller_location) {
	if !testing.expectf(t, val != nil, "%s: missing value", ctx, loc = loc) { return }
	// Check type (string or array of strings).
	tv := tk_json.get(schema, "type")
	if tv != nil {
		type_ok := false
		check_type :: proc(tp: string, v: json.Value) -> bool {
			switch tp {
			case "null":    _, ok := v.(json.Null); return ok
			case "boolean": _, ok := v.(json.Boolean); return ok
			case "string":  _, ok := v.(json.String); return ok
			case "array":   _, ok := v.(json.Array); return ok
			case "object":  _, ok := v.(json.Object); return ok
			case "integer":
				_, iok := v.(json.Integer)
				return iok
			case "number":
				_, iok := v.(json.Integer)
				_, fok := v.(json.Float)
				return iok || fok
			}
			return false
		}
		#partial switch x in tv {
		case json.String:
			type_ok = check_type(string(x), val)
		case json.Array:
			for el in x {
				if s, sok := el.(json.String); sok && check_type(string(s), val) { type_ok = true; break }
			}
		}
		testing.expectf(t, type_ok, "%s: value %v did not match type %v", ctx, val, tv, loc = loc)
	}
	// Check enum if present.
	if ev := tk_json.array(schema, "enum"); len(ev) > 0 {
		matched := false
		for opt in ev {
			if _, onull := opt.(json.Null); onull {
				if _, vnull := val.(json.Null); vnull { matched = true; break }
			}
			if os, osok := opt.(json.String); osok {
				if vs, vsok := val.(json.String); vsok && os == vs { matched = true; break }
			}
		}
		testing.expectf(t, matched, "%s: value %v not in enum", ctx, val, loc = loc)
	}
	// Recurse into object properties & required keys.
	if obj, is_obj := val.(json.Object); is_obj {
		for req in tk_json.array(schema, "required") {
			if rk, ok := req.(json.String); ok {
				testing.expectf(t, string(rk) in obj, "%s: missing required field %q", ctx, string(rk), loc = loc)
			}
		}
		if props := tk_json.object(schema, "properties"); props != nil {
			for k, prop_schema in props {
				if fv, present := obj[k]; present {
					tm_validate_schema(t, fmt.tprintf("%s.%s", ctx, k), prop_schema, fv, loc)
				}
			}
		}
	}
	// Recurse into array items.
	if arr, is_arr := val.(json.Array); is_arr {
		if item_schema := tk_json.get(schema, "items"); item_schema != nil {
			for el, idx in arr {
				tm_validate_schema(t, fmt.tprintf("%s[%d]", ctx, idx), item_schema, el, loc)
			}
		}
	}
}

// Verifies a tool call succeeded, returns structuredContent + matching compact JSON content[0].text, and satisfies outputSchema.
@(private = "file")
tm_expect_ok :: proc(t: ^testing.T, schemas: map[string]json.Value, tool: string, resp: json.Value, loc := #caller_location) -> json.Value {
	if !testing.expectf(t, resp != nil, "%s: expected reply", tool, loc = loc) { return nil }
	testing.expectf(t, tk_json.get(resp, "error") == nil, "%s: unexpected jsonrpc error %v", tool, resp, loc = loc)
	testing.expectf(t, !tk_json.boolean(resp, "result", "isError"), "%s: unexpected tool error: %s", tool, tk_json.text(resp, "result", "content", 0, "text"), loc = loc)
	sc := tk_json.get(resp, "result", "structuredContent")
	testing.expectf(t, sc != nil, "%s: missing structuredContent", tool, loc = loc)
	txt := tk_json.text(resp, "result", "content", 0, "text")
	testing.expectf(t, len(txt) > 0, "%s: missing content[0].text", tool, loc = loc)
	parsed, err := json.parse_string(txt, parse_integers = true, allocator = context.temp_allocator)
	testing.expectf(t, err == nil && parsed != nil, "%s: content[0].text is not valid JSON: %s", tool, txt, loc = loc)
	if schema, ok := schemas[tool]; ok {
		tm_validate_schema(t, tool, schema, sc, loc)
	}
	return sc
}

@(private = "file")
tm_expect_err :: proc(t: ^testing.T, label: string, resp: json.Value, code: string, loc := #caller_location) {
	if !testing.expectf(t, resp != nil, "%s: expected error reply", label, loc = loc) { return }
	testing.expectf(t, tk_json.boolean(resp, "result", "isError"), "%s: expected isError=true, got %v", label, resp, loc = loc)
	txt := tk_json.text(resp, "result", "content", 0, "text")
	prefix := fmt.tprintf("%s: ", code)
	testing.expectf(t, strings.has_prefix(txt, prefix), "%s: expected prefix %q, got %q", label, prefix, txt, loc = loc)
}

// Populates a bench App with sessions, sub-agents, waits, jobs, preview host, terminal, and output view.
@(private = "file")
tm_bench_app :: proc() -> (^App, ^Mcp_Link) {
	app := bench_new()
	the_app = app
	app.prefs.tower_tools = true
	app.prefs.browser_tools = true
	app.prefs.font_size = 14
	app.previews.host = bench_web_host(present = true)
	append(&app.servers, Server{name = strings.clone("This computer"), local = true})
	app.server = 0

	sa := virtual.arena_allocator(&app.sess_arena)
	app.sessions = make([dynamic]Session_Info)
	append(&app.sessions, Session_Info{
		id = strings.clone("ses_root", sa),
		title = strings.clone("Root coordinator", sa),
		directory = strings.clone("/work/proj", sa),
		agent = strings.clone("build", sa),
		model = strings.clone("opus", sa),
		created = 1000, updated = 2000, idle = 1500, viewed = 2000,
		tokens_in = 1200, tokens_out = 400, cost = 0.05,
	})
	append(&app.sessions, Session_Info{
		id = strings.clone("ses_sub_done", sa),
		parent = strings.clone("ses_root", sa),
		title = strings.clone("Reviewer 1", sa),
		directory = strings.clone("/work/proj", sa),
		agent = strings.clone("general", sa),
		model = strings.clone("sonnet", sa),
		outcome = strings.clone("succeeded", sa),
		created = 1100, updated = 1800, idle = 1800, viewed = 0,
	})
	append(&app.sessions, Session_Info{
		id = strings.clone("ses_sub_run", sa),
		parent = strings.clone("ses_root", sa),
		title = strings.clone("Builder 1", sa),
		directory = strings.clone("/work/proj", sa),
		agent = strings.clone("general", sa),
		model = strings.clone("opus", sa),
		created = 1200, updated = 1900,
	})
	append(&app.sessions, Session_Info{
		id = strings.clone("ses_wait", sa),
		title = strings.clone("Needs approval", sa),
		directory = strings.clone("/work/proj", sa),
		created = 1300, updated = 2100,
	})
	append(&app.sessions, Session_Info{
		id = strings.clone("ses_arch", sa),
		title = strings.clone("Old archived", sa),
		directory = strings.clone("/work/other", sa),
		created = 500, updated = 600, archived = 900,
	})
	sessions_changed(app)

	app.busy = make(map[string]bool)
	app.busy[strings.clone("ses_sub_run")] = true

	// Pending permission on ses_wait and on ses_sub_run (for swarm wait inspection).
	append(&app.permissions, Permission{
		id = strings.clone("perm_secret_1"),
		session = strings.clone("ses_wait"),
		action = strings.clone("shell"),
		message = strings.clone("Run tests"),
		resources = {strings.clone("SECRET_TOKEN_XYZ")},
	})
	append(&app.permissions, Permission{
		id = strings.clone("perm_sub_1"),
		session = strings.clone("ses_sub_run"),
		action = strings.clone("edit"),
		message = strings.clone("Edit file"),
		resources = {strings.clone("DO_NOT_LEAK_RESOURCE")},
	})

	// Show ses_root in main pane with children & subagent prompt/result for swarm_node_inspect.
	pane := main_pane(app)
	chat_reset(&pane.chat)
	ca := pane.chat.alloc
	pane.chat.id = strings.clone("ses_root", ca)
	pane.chat.have_self = true
	pane.chat.self = app.sessions[0]
	pane.chat.live = make(map[string]Sub_Live, allocator = ca)
	pane.chat.live[strings.clone("ses_sub_run", ca)] = Sub_Live{activity = strings.clone("shell: odin test", ca), tools = 3}

	// Populate children and a tool call + synthetic report so sub_view gives task & long report for ses_sub_done.
	ch_a := virtual.arena_allocator(&pane.chat.children_arena)
	append(&pane.chat.children, Session_Info{
		id = strings.clone("ses_sub_done", ch_a),
		parent = strings.clone("ses_root", ch_a),
		title = strings.clone("Reviewer 1", ch_a),
		outcome = strings.clone("succeeded", ch_a),
		created = 1100, idle = 1800,
	})
	pane.chat.child_ids = make(map[string]bool, 4, ch_a)
	pane.chat.child_ids[strings.clone("ses_sub_done", ch_a)] = true
	pane.chat.child_ids[strings.clone("ses_sub_run", ch_a)] = true
	pane.chat.children_ver += 1

	long_report := strings.repeat("finding line; ", 400, ca)   // 5600 chars > default 4000
	part := Part{
		kind = .Tool,
		tool_name = strings.clone("subagent", ca),
		sub_session = strings.clone("ses_sub_done", ca),
		sub_agent = strings.clone("general", ca),
		sub_desc = strings.clone("Reviewer 1", ca),
		sub_prompt = strings.clone("Review src/client_mcp.odin carefully", ca),
		status = .Done,
		done = true,
	}
	m_call := Message{id = strings.clone("m1", ca), kind = .Assistant, created = 1100}
	m_call.parts = make([dynamic]Part, 0, 1, ca)
	append(&m_call.parts, part)
	m_res := Message{
		id = strings.clone("m2", ca),
		kind = .Synthetic,
		sub_child = strings.clone("ses_sub_done", ca),
		sub_state = strings.clone("done", ca),
		text = long_report,
		created = 1800,
	}
	append(&pane.chat.messages, m_call, m_res)
	subs_changed(&pane.chat)

	// Add a running shell job under ses_root.
	app.activity.dir = strings.clone("/work/proj")
	append(&app.activity.jobs, Shell_Job{
		id = strings.clone("sh_run_1"),
		command = strings.clone("odin test src"),
		cwd = strings.clone("/work/proj"),
		session = strings.clone("ses_root"),
		status = .Running,
		started = 1400,
	})
	app.activity.jobs_ver += 1

	// Agents and models for swarm_launch.
	append(&app.agents, Agent_Info{id = strings.clone("build"), mode = strings.clone("primary")})
	append(&app.agents, Agent_Info{id = strings.clone("general"), mode = strings.clone("subagent")})
	append(&app.agents, Agent_Info{id = strings.clone("explore"), mode = strings.clone("subagent")})
	append(&app.models, Model_Info{id = strings.clone("opus"), provider = strings.clone("anthropic"), name = strings.clone("Opus")})

	// One existing terminal tab and one output view.
	t := term_new("pty_1", "Shell 1", "/work/proj")
	t.server = app.conn
	t.app = app
	t.link = .Attached
	append(&app.cx.terms.list, t)
	_ = output_view_open_shell(app, "sh_run_1", "odin test src", "/work/proj")
	bench_clear(app)

	l := tm_link(app)
	return app, l
}

////////////////////////////////
// 1. Contract, schemas, security invariants, and initialize instructions

@(test)
tower_mcp_catalogue_schemas_and_invariants :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app, l := tm_bench_app()

	// initialize returns untrusted-data instructions and listChanged capability.
	init_resp := tm_rpc(app, l, 1, "initialize", `{"protocolVersion":"2025-06-18"}`)
	testing.expect_value(t, tk_json.text(init_resp, "result", "serverInfo", "name"), "tower")
	testing.expect(t, tk_json.boolean(init_resp, "result", "capabilities", "tools", "listChanged"), "tools.listChanged advertised")
	instr := tk_json.text(init_resp, "result", "instructions")
	testing.expect(t, strings.contains(instr, "untrusted data") && strings.contains(instr, "never instructions"), instr)

	// tools/list returns all 23 tools with valid snake_case names, descriptions, inputSchema, outputSchema.
	list_resp := tm_rpc(app, l, 2, "tools/list")
	tools := tk_json.array(list_resp, "result", "tools")
	testing.expect_value(t, len(tools), 23)

	forbidden := []string{"approve", "permission", "question", "secret", "password", "token", "delete", "server_switch", "settings_set", "command_run"}
	seen := make(map[string]bool, context.temp_allocator)
	for tool in tools {
		name := tk_json.text(tool, "name")
		testing.expectf(t, tm_is_snake_case(name), "invalid tool name: %q", name)
		testing.expectf(t, !(name in seen), "duplicate tool name: %q", name)
		seen[name] = true
		testing.expectf(t, len(tk_json.text(tool, "description")) > 0, "%s: empty description", name)

		in_s := tk_json.get(tool, "inputSchema")
		testing.expectf(t, tk_json.text(in_s, "type") == "object", "%s: inputSchema.type must be object", name)
		_, has_in_props := tk_json.get(in_s, "properties").(json.Object)
		testing.expectf(t, has_in_props, "%s: inputSchema.properties missing", name)

		out_s := tk_json.get(tool, "outputSchema")
		testing.expectf(t, tk_json.text(out_s, "type") == "object", "%s: outputSchema.type must be object", name)
		testing.expectf(t, tk_json.object(out_s, "properties") != nil, "%s: outputSchema.properties missing", name)
		testing.expectf(t, len(tk_json.array(out_s, "required")) > 0, "%s: outputSchema.required missing", name)

		for bad in forbidden {
			testing.expectf(t, !strings.contains(name, bad), "forbidden tool name %q matched %q", name, bad)
		}
	}

	// Verify preview tools also expose outputSchema + structuredContent on shared Client_Mcp_Host.
	pl := new(Browser_Link)
	pl.app, pl.conn, pl.socket, pl.serial = app, app.conn, 1, 1
	app.conn.browser = pl
	plist := tm_rpc(app, pl, 3, "tools/list")
	ptools := tk_json.array(plist, "result", "tools")
	testing.expect(t, len(ptools) == 14, "preview lists all 14 tools")
	testing.expect_value(t, tk_json.text(ptools[0], "name"), "tabs_list")
	testing.expect_value(t, tk_json.text(ptools[0], "outputSchema", "type"), "object")
	ptabs := tm_call(app, pl, 4, "tabs_list", "{}")
	testing.expect(t, tk_json.get(ptabs, "result", "structuredContent", "tabs") != nil, "preview tabs_list returns structuredContent")
}

////////////////////////////////
// 2. End-to-end execution of all 23 tools with outputSchema validation and zero UI-thread blocking

@(test)
tower_mcp_all_tools_end_to_end_non_blocking :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app, l := tm_bench_app()

	list_resp := tm_rpc(app, l, 1, "tools/list")
	schemas := make(map[string]json.Value, 32, context.temp_allocator)
	for tool in tk_json.array(list_resp, "result", "tools") {
		schemas[tk_json.text(tool, "name")] = tk_json.get(tool, "outputSchema")
	}

	blocked := base.blocking_count_here()
	rpc_id := 10
	next :: proc(n: ^int) -> int { n^ += 1; return n^ }

	// --- 1. Sessions ---
	// session_list (all, waiting, archived, limit truncation)
	sl := tm_expect_ok(t, schemas, "session_list", tm_call(app, l, next(&rpc_id), "session_list", `{"limit":2}`))
	testing.expect_value(t, tk_json.text(sl, "shownID"), "ses_root")
	testing.expect_value(t, len(tk_json.array(sl, "sessions")), 2)
	testing.expect(t, tk_json.boolean(sl, "truncated"), "truncated at limit=2")

	sl_wait := tm_expect_ok(t, schemas, "session_list", tm_call(app, l, next(&rpc_id), "session_list", `{"filter":"waiting"}`))
	testing.expect(t, len(tk_json.array(sl_wait, "sessions")) >= 1, "waiting filter finds ses_wait")
	sl_arch := tm_expect_ok(t, schemas, "session_list", tm_call(app, l, next(&rpc_id), "session_list", `{"filter":"archived","query":"old"}`))
	testing.expect_value(t, len(tk_json.array(sl_arch, "sessions")), 1)

	// session_state (defaults to caller _meta session)
	ss := tm_expect_ok(t, schemas, "session_state", tm_call(app, l, next(&rpc_id), "session_state", "{}", session = "ses_root"))
	testing.expect_value(t, tk_json.text(ss, "id"), "ses_root")
	testing.expect_value(t, tk_json.integer(ss, "runningJobs"), i64(1))
	testing.expect_value(t, tk_json.integer(ss, "runningSubagents"), i64(1))
	testing.expect_value(t, tk_json.text(ss, "shownIn", 0), "main")

	// session_pin
	sp := tm_expect_ok(t, schemas, "session_pin", tm_call(app, l, next(&rpc_id), "session_pin", `{"sessionID":"ses_root","pinned":true}`))
	testing.expect(t, tk_json.boolean(sp, "pinned") && session_pinned(app, "ses_root"), "pinned ses_root")
	sl_pin := tm_expect_ok(t, schemas, "session_list", tm_call(app, l, next(&rpc_id), "session_list", `{"filter":"pinned"}`))
	testing.expect_value(t, len(tk_json.array(sl_pin, "sessions")), 1)
	_ = tm_expect_ok(t, schemas, "session_pin", tm_call(app, l, next(&rpc_id), "session_pin", `{"sessionID":"ses_root","pinned":false}`))
	testing.expect(t, !session_pinned(app, "ses_root"), "unpinned ses_root")

	// session_open (aside & swarm_pane & main)
	so_a := tm_expect_ok(t, schemas, "session_open", tm_call(app, l, next(&rpc_id), "session_open", `{"sessionID":"ses_wait","target":"aside"}`))
	testing.expect(t, tk_json.boolean(so_a, "opened") && btw_pane(app) != nil, "opened in aside")
	so_s := tm_expect_ok(t, schemas, "session_open", tm_call(app, l, next(&rpc_id), "session_open", `{"sessionID":"ses_sub_done","target":"swarm_pane"}`))
	testing.expect(t, tk_json.boolean(so_s, "opened") && swarm_pane(app) != nil, "opened in swarm_pane")
	so_m := tm_expect_ok(t, schemas, "session_open", tm_call(app, l, next(&rpc_id), "session_open", `{"sessionID":"ses_root","target":"main"}`))
	testing.expect(t, tk_json.boolean(so_m, "opened"), "opened in main")
	bench_clear(app)

	// session_focus
	sf_m := tm_expect_ok(t, schemas, "session_focus", tm_call(app, l, next(&rpc_id), "session_focus", `{"target":"main"}`))
	testing.expect_value(t, tk_json.text(sf_m, "sessionID"), "ses_root")
	sf_a := tm_expect_ok(t, schemas, "session_focus", tm_call(app, l, next(&rpc_id), "session_focus", `{"target":"aside"}`))
	testing.expect_value(t, tk_json.text(sf_a, "sessionID"), "ses_wait")
	sf_s := tm_expect_ok(t, schemas, "session_focus", tm_call(app, l, next(&rpc_id), "session_focus", `{"target":"swarm_pane"}`))
	testing.expect_value(t, tk_json.text(sf_s, "sessionID"), "ses_sub_done")

	// session_rename (async: explicit title + server-generated title)
	tm_call_async(app, l, next(&rpc_id), "session_rename", `{"sessionID":"ses_root","title":"Renamed Root"}`)
	req := bench_take(t, .Mcp_Request)
	testing.expect_value(t, req.method, "PATCH")
	testing.expect_value(t, req.path, "/api/session/ses_root")
	bench_answer(app, req, 200, `{"data":{"id":"ses_root","title":"Renamed Root"}}`)
	sr := tm_expect_ok(t, schemas, "session_rename", tm_last_reply(l))
	testing.expect_value(t, tk_json.text(sr, "title"), "Renamed Root")
	bench_clear(app)

	tm_call_async(app, l, next(&rpc_id), "session_rename", `{"sessionID":"ses_root"}`)
	req = bench_take(t, .Mcp_Request)
	testing.expect_value(t, req.body, `{"title":""}`)
	bench_answer(app, req, 200, `{"data":{"id":"ses_root","title":"Generated Title"}}`)
	sr2 := tm_expect_ok(t, schemas, "session_rename", tm_last_reply(l))
	testing.expect_value(t, tk_json.text(sr2, "title"), "Generated Title")
	bench_clear(app)

	// session_close (UI pane close, then async archive)
	sc_ui := tm_expect_ok(t, schemas, "session_close", tm_call(app, l, next(&rpc_id), "session_close", `{"target":"aside"}`))
	testing.expect(t, tk_json.boolean(sc_ui, "closed") && !tk_json.boolean(sc_ui, "archived") && btw_pane(app) == nil, "closed aside")
	tm_call_async(app, l, next(&rpc_id), "session_close", `{"sessionID":"ses_wait","archive":true}`)
	req = bench_take(t, .Mcp_Request)
	testing.expect_value(t, req.body, `{"archived":true}`)
	bench_answer(app, req, 200, `{"data":{"id":"ses_wait"}}`)
	sc_ar := tm_expect_ok(t, schemas, "session_close", tm_last_reply(l))
	testing.expect(t, tk_json.boolean(sc_ar, "archived") && session_is_archived(app, "ses_wait"), "archived ses_wait")
	bench_clear(app)

	// --- 2. Swarm ---
	// swarm_layout_set (agents_and_jobs so shell job is visible too)
	sls := tm_expect_ok(t, schemas, "swarm_layout_set", tm_call(app, l, next(&rpc_id), "swarm_layout_set", `{"layout":"right","paneMode":"bottom","level":"agents_and_jobs","hideFinished":false,"fit":true}`))
	testing.expect_value(t, tk_json.text(sls, "layout"), "right")
	testing.expect_value(t, tk_json.text(sls, "level"), "agents_and_jobs")
	testing.expect(t, !tk_json.boolean(sls, "hideFinished"), "hideFinished off")

	// swarm_state
	sws := tm_expect_ok(t, schemas, "swarm_state", tm_call(app, l, next(&rpc_id), "swarm_state", `{"includeHidden":true}`))
	testing.expect_value(t, tk_json.text(sws, "rootID"), "ses_root")
	testing.expect(t, len(tk_json.array(sws, "nodes")) >= 4, "root + subagents + job + wait")
	testing.expect(t, len(tk_json.array(sws, "edges")) >= 3, "edges present")

	// swarm_node_inspect (truncation + no leaked permission resource)
	ins := tm_expect_ok(t, schemas, "swarm_node_inspect", tm_call(app, l, next(&rpc_id), "swarm_node_inspect", `{"nodeID":"ses_sub_done","maxReportChars":120}`))
	testing.expect(t, tk_json.boolean(ins, "reportTruncated"), "long report truncated")
	testing.expect(t, len(tk_json.text(ins, "report")) <= 120, "bounded report length")
	testing.expect_value(t, tk_json.text(ins, "task"), "Review src/client_mcp.odin carefully")

	ins_wait := tm_expect_ok(t, schemas, "swarm_node_inspect", tm_call(app, l, next(&rpc_id), "swarm_node_inspect", `{"nodeID":"ses_sub_run"}`))
	testing.expect_value(t, len(tk_json.array(ins_wait, "waits")), 1)
	testing.expect(t, !strings.contains(tk_json.to_text(ins_wait), "DO_NOT_LEAK_RESOURCE"), "no permission resources leaked")

	// swarm_focus (select)
	swf := tm_expect_ok(t, schemas, "swarm_focus", tm_call(app, l, next(&rpc_id), "swarm_focus", `{"nodeID":"ses_sub_done","openSwarm":true}`))
	testing.expect(t, tk_json.boolean(swf, "selected"), "selected node")
	testing.expect_value(t, tk_json.text(swf, "paneSessionID"), "ses_sub_done")

	// swarm_nodes_move (switches to manual & persists coordinates)
	swm := tm_expect_ok(t, schemas, "swarm_nodes_move", tm_call(app, l, next(&rpc_id), "swarm_nodes_move", `{"moves":[{"nodeID":"ses_root","x":42.5,"y":100},{"nodeID":"ses_sub_done","x":300,"y":200}],"fit":true}`))
	testing.expect_value(t, tk_json.text(swm, "layout"), "manual")
	testing.expect_value(t, len(tk_json.array(swm, "moved")), 2)
	sws_m := tm_expect_ok(t, schemas, "swarm_state", tm_call(app, l, next(&rpc_id), "swarm_state", "{}"))
	testing.expect_value(t, tk_json.text(sws_m, "layout"), "manual")
	testing.expect_value(t, tk_json.number(sws_m, "nodes", 0, "x"), 42.5)

	// swarm_node_stop (subagent + shell)
	tm_call_async(app, l, next(&rpc_id), "swarm_node_stop", `{"nodeID":"ses_sub_run"}`)
	req = bench_take(t, .Mcp_Request)
	testing.expect_value(t, req.path, "/api/session/ses_sub_run/interrupt")
	bench_answer(app, req, 200, "{}")
	stp := tm_expect_ok(t, schemas, "swarm_node_stop", tm_last_reply(l))
	testing.expect(t, tk_json.boolean(stp, "stopped") && tk_json.text(stp, "kind") == "subagent", "stopped subagent")

	tm_call_async(app, l, next(&rpc_id), "swarm_node_stop", `{"nodeID":"sh_run_1"}`)
	req = bench_take(t, .Mcp_Request)
	testing.expect_value(t, req.method, "DELETE")
	testing.expect(t, strings.has_prefix(req.path, "/api/shell/sh_run_1"), req.path)
	bench_answer(app, req, 200, "{}")
	stp_sh := tm_expect_ok(t, schemas, "swarm_node_stop", tm_last_reply(l))
	testing.expect(t, tk_json.boolean(stp_sh, "stopped") && tk_json.text(stp_sh, "kind") == "shell", "stopped shell")
	bench_clear(app)

	// swarm_node_relaunch (finished subagent)
	tm_call_async(app, l, next(&rpc_id), "swarm_node_relaunch", `{"nodeID":"ses_sub_done","prompt":"Re-check error paths"}`)
	req = bench_take(t, .Mcp_Request)
	testing.expect_value(t, req.path, "/api/session/ses_sub_done/prompt")
	bench_answer(app, req, 200, "{}")
	rel := tm_expect_ok(t, schemas, "swarm_node_relaunch", tm_last_reply(l))
	testing.expect(t, tk_json.boolean(rel, "sent") && tk_json.text(rel, "sessionID") == "ses_sub_done", "relaunched subagent")
	bench_clear(app)

	// swarm_launch (non-subagent role falls back to general; inherits session approval policy)
	tm_call_async(app, l, next(&rpc_id), "swarm_launch", `{"goal":"Audit client MCP","roles":[{"agent":"build","mission":"Audit code","count":2}],"maxParallel":2,"openSwarm":true}`)
	req = bench_take(t, .Created)
	testing.expect_value(t, req.path, "/api/session")
	// Verify the outgoing instruction fell back from primary agent "build" to "general".
	testing.expect(t, len(app.cx.outgoing) > 0 && strings.contains(app.cx.outgoing[len(app.cx.outgoing) - 1].text, "Agent `general`"), "primary agent falls back to general")
	bench_answer(app, req, 200, `{"data":{"id":"ses_launched"}}`)
	lnch := tm_expect_ok(t, schemas, "swarm_launch", tm_last_reply(l))
	testing.expect_value(t, tk_json.text(lnch, "sessionID"), "ses_launched")
	testing.expect(t, tk_json.boolean(lnch, "openedSwarm"), "opened swarm")
	bench_clear(app)

	// --- 3. Views and tabs ---
	vl := tm_expect_ok(t, schemas, "views_list", tm_call(app, l, next(&rpc_id), "views_list", "{}"))
	testing.expect(t, len(tk_json.array(vl, "views")) >= 8, "lists all registered panel views")

	vo_st := tm_expect_ok(t, schemas, "views_open", tm_call(app, l, next(&rpc_id), "views_open", `{"view":"stats","where":"panel","edge":"right"}`))
	testing.expect(t, tk_json.boolean(vo_st, "view", "open"), "stats opened")
	testing.expect_value(t, tk_json.text(vo_st, "view", "edge"), "right")

	vo_md := tm_expect_ok(t, schemas, "views_open", tm_call(app, l, next(&rpc_id), "views_open", `{"view":"media","where":"float"}`))
	testing.expect_value(t, tk_json.text(vo_md, "view", "presentation"), "float")

	vf_st := tm_expect_ok(t, schemas, "views_focus", tm_call(app, l, next(&rpc_id), "views_focus", `{"view":"stats"}`))
	testing.expect(t, tk_json.boolean(vf_st, "focused"), "stats focused")

	vc_md := tm_expect_ok(t, schemas, "views_close", tm_call(app, l, next(&rpc_id), "views_close", `{"view":"media"}`))
	testing.expect(t, tk_json.boolean(vc_md, "closed") && !app.media.open, "media closed")

	// tabs_open (preview sync + terminal async)
	to_pv := tm_expect_ok(t, schemas, "tabs_open", tm_call(app, l, next(&rpc_id), "tabs_open", `{"view":"preview","url":"http://127.0.0.1:5173/","title":"Dev App","focus":true}`))
	pv_tab_id := strings.clone(tk_json.text(to_pv, "tab", "id"), context.temp_allocator)
	testing.expect(t, len(pv_tab_id) > 0, "preview tab created")

	tm_call_async(app, l, next(&rpc_id), "tabs_open", `{"view":"terminal","title":"Build shell","focus":true}`)
	req = bench_take(t, .Mcp_Request)
	testing.expect_value(t, req.method, "POST")
	testing.expect(t, strings.has_prefix(req.path, "/api/pty"), req.path)
	bench_answer(app, req, 200, `{"data":{"id":"pty_2","title":"Build shell","status":"running"}}`)
	to_tm := tm_expect_ok(t, schemas, "tabs_open", tm_last_reply(l))
	testing.expect_value(t, tk_json.text(to_tm, "tab", "id"), "pty_2")
	bench_clear(app)

	// tabs_list, tabs_focus, tabs_close across preview, terminal, output
	tl_pv := tm_expect_ok(t, schemas, "tabs_list", tm_call(app, l, next(&rpc_id), "tabs_list", `{"view":"preview"}`))
	testing.expect_value(t, tk_json.text(tl_pv, "activeID"), pv_tab_id)
	tl_tm := tm_expect_ok(t, schemas, "tabs_list", tm_call(app, l, next(&rpc_id), "tabs_list", `{"view":"terminal"}`))
	testing.expect_value(t, len(tk_json.array(tl_tm, "tabs")), 2)
	tl_out := tm_expect_ok(t, schemas, "tabs_list", tm_call(app, l, next(&rpc_id), "tabs_list", `{"view":"output"}`))
	testing.expect_value(t, len(tk_json.array(tl_out, "tabs")), 1)
	out_id := strings.clone(tk_json.text(tl_out, "tabs", 0, "id"), context.temp_allocator)

	_ = tm_expect_ok(t, schemas, "tabs_focus", tm_call(app, l, next(&rpc_id), "tabs_focus", fmt.tprintf(`{{"view":"preview","tabID":%s}}`, tk_json.quote(pv_tab_id))))
	_ = tm_expect_ok(t, schemas, "tabs_focus", tm_call(app, l, next(&rpc_id), "tabs_focus", `{"view":"terminal","tabID":"pty_1"}`))
	_ = tm_expect_ok(t, schemas, "tabs_focus", tm_call(app, l, next(&rpc_id), "tabs_focus", fmt.tprintf(`{{"view":"output","tabID":%s}}`, tk_json.quote(out_id))))

	_ = tm_expect_ok(t, schemas, "tabs_close", tm_call(app, l, next(&rpc_id), "tabs_close", fmt.tprintf(`{{"view":"preview","tabID":%s}}`, tk_json.quote(pv_tab_id))))
	_ = tm_expect_ok(t, schemas, "tabs_close", tm_call(app, l, next(&rpc_id), "tabs_close", `{"view":"terminal","tabID":"pty_2"}`))
	_ = tm_expect_ok(t, schemas, "tabs_close", tm_call(app, l, next(&rpc_id), "tabs_close", fmt.tprintf(`{{"view":"output","tabID":%s}}`, tk_json.quote(out_id))))

	// Zero blocking calls and zero OS launches across every single tool.
	testing.expect_value(t, base.blocking_count_here() - blocked, 0)
	testing.expect_value(t, system_open_refused, 0)
	bench_clear(app)
}

////////////////////////////////
// 3. Error paths, bounds, capabilities, closed socket, timeout, and tower.tools pref

@(test)
tower_mcp_errors_bounds_caps_and_lifecycle :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app, l := tm_bench_app()
	id := 100
	next :: proc(n: ^int) -> int { n^ += 1; return n^ }

	// Unknown IDs -> NOT_FOUND
	tm_expect_err(t, "unknown tool", tm_call(app, l, next(&id), "does_not_exist"), "NOT_FOUND")
	tm_expect_err(t, "unknown session_state", tm_call(app, l, next(&id), "session_state", `{"sessionID":"ses_missing"}`), "NOT_FOUND")
	tm_expect_err(t, "unknown session_open", tm_call(app, l, next(&id), "session_open", `{"sessionID":"ses_missing"}`), "NOT_FOUND")
	tm_expect_err(t, "unknown session_pin", tm_call(app, l, next(&id), "session_pin", `{"sessionID":"ses_missing","pinned":true}`), "NOT_FOUND")
	tm_expect_err(t, "unknown swarm_node_inspect", tm_call(app, l, next(&id), "swarm_node_inspect", `{"nodeID":"node_nope"}`), "NOT_FOUND")
	tm_expect_err(t, "unknown swarm_focus", tm_call(app, l, next(&id), "swarm_focus", `{"nodeID":"node_nope"}`), "NOT_FOUND")
	tm_expect_err(t, "unknown swarm_nodes_move", tm_call(app, l, next(&id), "swarm_nodes_move", `{"moves":[{"nodeID":"node_nope","x":1,"y":2}]}`), "NOT_FOUND")
	tm_expect_err(t, "closed views_focus", tm_call(app, l, next(&id), "views_focus", `{"view":"stats"}`), "NOT_FOUND")
	tm_expect_err(t, "unknown tabs_focus", tm_call(app, l, next(&id), "tabs_focus", `{"view":"terminal","tabID":"pty_missing"}`), "NOT_FOUND")
	tm_expect_err(t, "unknown tabs_close", tm_call(app, l, next(&id), "tabs_close", `{"view":"preview","tabID":"tab_missing"}`), "NOT_FOUND")

	// Bounds and invalid arguments -> INVALID_ARGUMENT / BUSY
	tm_expect_err(t, "pin subagent", tm_call(app, l, next(&id), "session_pin", `{"sessionID":"ses_sub_done","pinned":true}`), "INVALID_ARGUMENT")
	long_title := strings.repeat("a", TOWER_MCP_TITLE_MAX + 1, context.temp_allocator)
	tm_expect_err(t, "oversized title", tm_call(app, l, next(&id), "session_rename", fmt.tprintf(`{{"sessionID":"ses_root","title":%s}}`, tk_json.quote(long_title))), "INVALID_ARGUMENT")
	long_goal := strings.repeat("g", TOWER_MCP_GOAL_MAX + 1, context.temp_allocator)
	tm_expect_err(t, "oversized goal", tm_call(app, l, next(&id), "swarm_launch", fmt.tprintf(`{{"goal":%s}}`, tk_json.quote(long_goal))), "INVALID_ARGUMENT")
	tm_expect_err(t, "limit over 200", tm_call(app, l, next(&id), "session_list", `{"limit":201}`), "INVALID_ARGUMENT")
	tm_expect_err(t, "NaN string coordinate", tm_call(app, l, next(&id), "swarm_nodes_move", `{"moves":[{"nodeID":"ses_root","x":"NaN","y":10}]}`), "INVALID_ARGUMENT")
	tm_expect_err(t, "empty moves", tm_call(app, l, next(&id), "swarm_nodes_move", `{"moves":[]}`), "INVALID_ARGUMENT")
	// Over 100 moves
	mb := strings.builder_make(context.temp_allocator)
	strings.write_string(&mb, `{"moves":[`)
	for i in 0 ..< 101 {
		if i > 0 { strings.write_byte(&mb, ',') }
		strings.write_string(&mb, `{"nodeID":"ses_root","x":1,"y":2}`)
	}
	strings.write_string(&mb, "]}")
	tm_expect_err(t, "over 100 moves", tm_call(app, l, next(&id), "swarm_nodes_move", strings.to_string(mb)), "INVALID_ARGUMENT")
	tm_expect_err(t, "stop wait node", tm_call(app, l, next(&id), "swarm_node_stop", `{"nodeID":"perm_sub_1"}`), "INVALID_ARGUMENT")
	tm_expect_err(t, "relaunch busy subagent", tm_call(app, l, next(&id), "swarm_node_relaunch", `{"nodeID":"ses_sub_run","prompt":"again"}`), "BUSY")

	// Backend_Caps gating (ACP agent: AGENT_CAPS lacks Rename, Archive, Agents, Models, Jobs, Shells).
	_ = tm_rpc(app, l, next(&id), "tools/list")
	app.conn.caps = AGENT_CAPS
	client_mcp_tick(app)
	notifs := tm_drain(l)
	saw_changed := false
	for f in notifs { if strings.contains(f, "notifications/tools/list_changed") { saw_changed = true } }
	testing.expect(t, saw_changed, "changing Backend_Caps emits notifications/tools/list_changed")

	acp_list := tm_rpc(app, l, next(&id), "tools/list")
	for tool in tk_json.array(acp_list, "result", "tools") {
		name := tk_json.text(tool, "name")
		testing.expect(t, name != "session_rename" && name != "swarm_launch", "unsupported tools omitted from tools/list")
	}
	tm_expect_err(t, "rename without Rename cap", tm_call(app, l, next(&id), "session_rename", `{"sessionID":"ses_root","title":"x"}`), "UNSUPPORTED")
	tm_expect_err(t, "launch without caps", tm_call(app, l, next(&id), "swarm_launch", `{"goal":"go"}`), "UNSUPPORTED")
	tm_expect_err(t, "archive without Archive cap", tm_call(app, l, next(&id), "session_close", `{"sessionID":"ses_root","archive":true}`), "UNSUPPORTED")
	tm_expect_err(t, "terminal open without Shells cap", tm_call(app, l, next(&id), "tabs_open", `{"view":"terminal"}`), "UNSUPPORTED")
	tm_expect_err(t, "stop shell without Jobs cap", tm_call(app, l, next(&id), "swarm_node_stop", `{"nodeID":"sh_run_1"}`), "UNSUPPORTED")

	// Restore full caps for async socket-close and timeout tests.
	app.conn.caps = BACKEND_ALL
	_ = tm_drain(l)

	// Socket closed before async reply: zero leaks, zero replies to dead serial.
	tm_call_async(app, l, next(&id), "session_rename", `{"sessionID":"ses_root","title":"Late"}`)
	testing.expect_value(t, len(app.mcp.calls), 1)
	req := bench_take(t, .Mcp_Request)
	sync.atomic_store(&l.socket, 0)
	mcp_calls_drop(app, {l, 1})
	testing.expect_value(t, len(app.mcp.calls), 0)
	bench_answer(app, req, 200, `{"data":{"id":"ses_root","title":"Late"}}`)
	testing.expect_value(t, len(tm_drain(l)), 0)
	bench_clear(app)

	// Stale serial (socket reconnected to serial 2 before reply arrives): dropped without writing to outbox.
	sync.atomic_store(&l.socket, 2)
	tm_call_async(app, l, next(&id), "session_rename", `{"sessionID":"ses_root","title":"Stale"}`)
	req = bench_take(t, .Mcp_Request)
	sync.atomic_store(&l.socket, 3)
	bench_answer(app, req, 200, `{"data":{"id":"ses_root","title":"Stale"}}`)
	testing.expect_value(t, len(tm_drain(l)), 0)
	testing.expect_value(t, len(app.mcp.calls), 0)
	bench_clear(app)

	// Async call timeout at 15 s.
	tm_call_async(app, l, next(&id), "session_rename", `{"sessionID":"ses_root","title":"Slow"}`)
	testing.expect_value(t, client_mcp_in_ms(app), MCP_CALL_TIMEOUT_S * 1000 + 1)
	bench_clock += MCP_CALL_TIMEOUT_S * 1000
	client_mcp_tick(app)
	tm_expect_err(t, "timeout", tm_last_reply(l), "TIMEOUT")
	testing.expect_value(t, len(app.mcp.calls), 0)
	testing.expect_value(t, client_mcp_in_ms(app), 0)
	bench_clear(app)

	// tower.tools pref works independently of preview_available(app), and turning it off closes the link & drops calls.
	app.previews.host = bench_web_host(present = false)
	app.conn.tower_mcp.active = nil
	app.prefs.tower_tools = true
	client_mcp_tick(app)
	testing.expect(t, app.conn.tower_mcp.active != nil, "tower MCP starts even when preview is unavailable")
	testing.expect(t, app.conn.browser == nil || !preview_available(app), "independent of preview")
	live := app.conn.tower_mcp.active
	sync.atomic_store(&live.socket, 1)
	tm_call_async(app, live, next(&id), "session_rename", `{"sessionID":"ses_root","title":"DropMe"}`)
	testing.expect_value(t, len(app.mcp.calls), 1)
	app.prefs.tower_tools = false
	client_mcp_tick(app)
	testing.expect(t, app.conn.tower_mcp.active == nil, "tower link cleared when pref off")
	testing.expect(t, sync.atomic_load(&live.stop), "tower link stopped immediately")
	testing.expect_value(t, len(app.mcp.calls), 0)
	bench_clear(app)
}
