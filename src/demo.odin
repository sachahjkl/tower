// The pictures' server (src/md/infrastructure/demo-data.md): a transport that answers every request from fixtures in
// memory, opencode v2's JSON in src/demo/. Only the pictures' build (-define:TOWER_DEMO=true) connects to it; the tests
// compile it to check it, a release has nothing of it.
package tower

// (@(require): a release build compiles none of what uses them, and -vet refuses an unused import)
@(require) import "core:encoding/json"
@(require) import "core:fmt"
@(require) import "core:log"
@(require) import "core:mem"
@(require) import "core:strings"
@(require) import "core:sync"
@(require) import tk_json "gt:json"
@(require) import "gt:ui"

TOWER_DEMO :: #config(TOWER_DEMO, false)

// (2026-11-27 14:00 UTC: the fixtures' times are set around it)
DEMO_NOW :: 1795788000000.0

when TOWER_DEMO || ODIN_TEST {

// What the demo feeds: all but what needs a socket (the terminals, the agents' browser tools) and the pairing.
DEMO_CAPS :: BACKEND_ALL - {.Shells, .Browser, .Pairing}

DEMO_TRANSPORT :: Transport{call = demo_call, fetch = demo_fetch, close = demo_close}

// The sessions the pictures show (src/demo/sessions.json).
DEMO_TOUR     :: "ses_demo_tour"
DEMO_WORK     :: "ses_demo_work"
DEMO_PINNED   :: [?]string{DEMO_TOUR, "ses_demo_release"}

// A request with no route: counted, for the demo test.
demo_unanswered: int

// An answer: `method` and `path` (a `*` segment is any one), `query` a part the query holds ("": any); its body, or
// what `answer` makes of the path (the answers made from the list of sessions).
Demo_Route :: struct {
	method, path, query: string,
	status: int,
	body:   string,
	answer: proc(path, query: string) -> string,
}

EMPTY_PAGE :: `{"data":[],"cursor":{"next":""}}`
EMPTY_LIST :: `{"data":[]}`
DEMO_SESSIONS :: #load("demo/sessions.json", string)

// First match wins: a route with a query before the same path without one.
@(rodata) DEMO_ROUTES := [?]Demo_Route{
	{"GET", "/api/session", "parentID=", 200, "", demo_children},
	{"GET", "/api/session", "", 200, DEMO_SESSIONS, nil},
	{"GET", "/api/session/active", "", 200, #load("demo/active.json", string), nil},
	{"GET", "/api/session/*", "", 200, "", demo_self},
	{"GET", "/api/session/*/message", "cursor=", 200, EMPTY_PAGE, nil},
	{"GET", "/api/session/ses_demo_tour/message", "", 200, #load("demo/tour.json", string), nil},
	{"GET", "/api/session/ses_demo_work/message", "", 200, #load("demo/work.json", string), nil},
	{"GET", "/api/session/ses_demo_release/message", "", 200, #load("demo/release.json", string), nil},
	{"GET", "/api/session/ses_demo_media/message", "", 200, #load("demo/media.json", string), nil},
	{"GET", "/api/session/ses_demo_sub_api/message", "", 200, #load("demo/sub_api.json", string), nil},
	{"GET", "/api/session/ses_demo_sub_parse/message", "", 200, #load("demo/sub_parse.json", string), nil},
	{"GET", "/api/session/ses_demo_sub_docs/message", "", 200, #load("demo/sub_docs.json", string), nil},
	{"GET", "/api/session/ses_demo_sub_fixture/message", "", 200, #load("demo/sub_fixture.json", string), nil},
	{"GET", "/api/session/*/message", "", 200, EMPTY_PAGE, nil},
	{"GET", "/api/session/*/context", "", 200, #load("demo/tour.json", string), nil},
	{"GET", "/api/session/ses_demo_sub_docs/permission", "", 200, #load("demo/permission_docs.json", string), nil},
	{"GET", "/api/session/*/permission", "", 200, EMPTY_LIST, nil},
	{"GET", "/api/session/ses_demo_release/form", "", 200, #load("demo/form_release.json", string), nil},
	{"GET", "/api/session/*/form", "", 200, EMPTY_LIST, nil},
	{"GET", "/api/session/*/inbox", "", 200, EMPTY_LIST, nil},
	{"GET", "/api/session/*/background", "", 200, EMPTY_LIST, nil},
	{"GET", "/api/agent", "", 200, #load("demo/agents.json", string), nil},
	{"GET", "/api/model", "", 200, #load("demo/models.json", string), nil},
	{"GET", "/api/command", "", 200, #load("demo/commands.json", string), nil},
	{"GET", "/api/info", "", 200, #load("demo/info.json", string), nil},
	{"GET", "/api/project", "", 200, #load("demo/projects.json", string), nil},
	{"GET", "/api/experimental/session/stats", "", 200, #load("demo/stats.json", string), nil},
	{"GET", "/api/experimental/automation", "", 200, #load("demo/automations.json", string), nil},
	{"GET", "/api/experimental/job", "", 200, EMPTY_LIST, nil},
	{"GET", "/api/integration", "", 200, #load("demo/integrations.json", string), nil},
	{"GET", "/api/credential", "", 200, EMPTY_LIST, nil},
	{"GET", "/api/shell", "", 200, EMPTY_LIST, nil},
	{"GET", "/api/fs/list", "", 200, #load("demo/fs_list.json", string), nil},
	{"GET", "/api/fs/find", "", 200, #load("demo/fs_find.json", string), nil},
	{"GET", "/api/fs/read/*", "", 200, #load("demo/README.md", string), nil},
	{"GET", "/api/experimental/artifacts", "", 200, EMPTY_LIST, nil},
	// (the settings' pages of the server: nothing configured)
	{"GET", "/api/config", "", 200, "[]", nil},
	{"GET", "/api/config/shell", "", 200, "[]", nil},
	{"GET", "/api/experimental/usage/limits", "", 200, `{"data":{}}`, nil},
	{"GET", "/api/mcp", "", 200, EMPTY_LIST, nil},
	{"GET", "/api/permission/saved", "", 200, EMPTY_LIST, nil},
	{"GET", "/api/provider", "", 200, EMPTY_LIST, nil},
	{"GET", "/api/skill", "", 200, EMPTY_LIST, nil},
	{"POST", "/api/rpc/opencode.goal/get", "", 200, `{"output":null}`, nil},
	{"GET", "/openapi.json", "", 200, `{"paths":{}}`, nil},   // (no experimental route: what needs one stays off)
}

// The route of a request (nil: none).
demo_route :: proc(method, path: string) -> ^Demo_Route {
	p, _, query := strings.partition(path, "?")
	segments := strings.split(p, "/", context.temp_allocator)
	for &r in DEMO_ROUTES {
		if r.method != method || (r.query != "" && !strings.contains(query, r.query)) { continue }
		want := strings.split(r.path, "/", context.temp_allocator)
		if len(want) != len(segments) { continue }
		same := true
		for w, i in want { if w != "*" && w != segments[i] { same = false; break } }
		if same { return &r }
	}
	return nil
}

// The answer to `method path`: its route's, else 404, counted and logged. (Temp.)
demo_answer :: proc(method, path: string) -> (status: int, body: string) {
	r := demo_route(method, path)
	if r == nil {
		sync.atomic_add(&demo_unanswered, 1)
		log.warnf("demo: no answer for %s %s", method, path)
		return 404, `{"message":"not in the demo"}`
	}
	if r.answer == nil { return r.status, r.body }
	p, _, query := strings.partition(path, "?")
	body = r.answer(p, query)
	return body == "" ? 404 : r.status, body
}

// The sessions of the list whose `key` is `value`, each as written there. (Temp.)
@(private = "file")
demo_sessions_where :: proc(key, value: string) -> [dynamic]string {
	out := make([dynamic]string, context.temp_allocator)
	v, err := json.parse_string(DEMO_SESSIONS, allocator = context.temp_allocator)
	if err != nil { return out }
	for it in tk_json.array(v, "data") {
		if tk_json.text(it, key) != value { continue }
		text, merr := json.marshal(it, allocator = context.temp_allocator)
		if merr == nil { append(&out, string(text)) }
	}
	return out
}

// GET /api/session/<id>: its line of the list.
@(private = "file")
demo_self :: proc(path, query: string) -> string {
	found := demo_sessions_where("id", path[strings.last_index_byte(path, '/') + 1:])
	return len(found) == 1 ? fmt.tprintf(`{{"data":%s}}`, found[0]) : ""
}

// GET /api/session?parentID=<id>: the sub-agents of a session.
@(private = "file")
demo_children :: proc(path, query: string) -> string {
	_, _, parent := strings.partition(query, "parentID=")
	if i := strings.index_byte(parent, '&'); i >= 0 { parent = parent[:i] }
	found := demo_sessions_where("parentID", parent)
	return fmt.tprintf(`{{"data":[%s]}}`, strings.join(found[:], ",", context.temp_allocator))
}

@(private = "file")
demo_call :: proc(c: ^Conn, r: ^Request) -> bool {
	status, body := demo_answer(r.method, r.path)
	r.status, r.ok = status, true
	r.resp = strings.clone(body)
	return true
}

@(private = "file")
demo_fetch :: proc(c: ^Conn, method, path, body: string, allocator: mem.Allocator) -> (status: int, resp: string, ok: bool) {
	st, b := demo_answer(method, path)
	return st, strings.clone(b, allocator), true
}

@(private = "file")
demo_close :: proc(c: ^Conn) {}

demo_conn_make :: proc(app: ^App) -> ^Conn {
	return conn_make(app, {}, DEMO_TRANSPORT, CONN_WORKERS, caps = DEMO_CAPS)
}

// (The interface's thread, the connection just made the App's.) Its pins, then the stream up, as an agent's connection
// says it: there is no stream to wait for.
demo_start :: proc(app: ^App, c: ^Conn) {
	pinned := DEMO_PINNED
	for id in pinned { session_pin(app, id, true) }
	ui.post(&app.state, proc(data: rawptr, word: u64) { if data == the_app.conn { stream_up(the_app) } }, c)
}

}
