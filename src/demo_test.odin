package tower

// The pictures' server (demo.odin, src/md/infrastructure/demo-data.md): what the program asks when it connects and opens
// each session is answered, and each fixture is the JSON it stands for. A view that asks a new path fails here, not in a
// picture that shows an empty panel.

// (the demo is compiled for the tests and the pictures' build alone: `odin check` of a release reads this file too)
@(require) import "base:runtime"
@(require) import "core:encoding/json"
@(require) import "core:strings"
@(require) import "core:sync"
@(require) import "core:testing"
@(require) import tk_json "gt:json"

when TOWER_DEMO || ODIN_TEST {

@(test)
every_fixture_of_the_demo_reads :: proc(t: ^testing.T) {
	for r in DEMO_ROUTES {
		if r.answer != nil || !(strings.has_prefix(r.body, "{") || strings.has_prefix(r.body, "[")) { continue }
		_, err := json.parse_string(r.body, allocator = context.temp_allocator)
		testing.expectf(t, err == nil, "%s %s: %v", r.method, r.path, err)
	}
}

@(test)
the_demo_answers_what_the_program_asks :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := bench_new()
	app.conn = conn_make(app, {}, DEMO_TRANSPORT, 0, &bench_pool_ms, caps = DEMO_CAPS)
	append(&bench_conns, app.conn)
	sync.atomic_store(&demo_unanswered, 0)
	settle :: proc(app: ^App) { for _ in 0 ..< 8 { bench_pump(); bench_drain(app) } }

	app.link = .Connecting
	stream_up(app)
	settle(app)
	testing.expect_value(t, len(app.sessions), 11)
	testing.expect(t, len(app.models) > 0, "the models are read")

	v, _ := json.parse_string(DEMO_SESSIONS, allocator = context.temp_allocator)
	for it in tk_json.array(v, "data") {
		open_chat(app, tk_json.text(it, "id"))
		settle(app)
	}
	open_chat(app, DEMO_TOUR)
	settle(app)
	testing.expect(t, len(main_pane(app).chat.messages) > 0, "the tour has its conversation")
	testing.expect_value(t, sync.atomic_load(&demo_unanswered), 0)
}

// The routes match by segment: a session's messages are not its line of the list, a query picks its own route.
@(test)
a_demo_route_is_found_by_its_segments :: proc(t: ^testing.T) {
	testing.expect_value(t, demo_route("GET", "/api/session/ses_demo_tour/message?limit=50&order=desc").body, DEMO_ROUTES[5].body)
	testing.expect(t, demo_route("GET", "/api/session/ses_demo_tour").answer != nil, "a session is its line of the list")
	testing.expect(t, demo_route("GET", "/api/session/active").answer == nil, "active is not a session")
	testing.expect(t, demo_route("DELETE", "/api/session/ses_demo_tour") == nil, "nothing is deleted")
	status, body := demo_answer("GET", "/api/session?limit=200&parentID=ses_demo_tour")
	testing.expect_value(t, status, 200)
	testing.expect(t, strings.contains(body, "ses_demo_sub_parse") && !strings.contains(body, "ses_demo_work"), body)
}

}
