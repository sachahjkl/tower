package tower

// The swarm (src/md/features/swarm.md): its model from a session's tree, made only on a change, its places kept as the tree
// grows; the view: a hover's card, a drill-down, a stop from the menu.

import "base:runtime"
import "core:encoding/json"
import "core:fmt"
import "core:strings"
import "core:os"
import "core:testing"
import "gt:config"
import "gt:png"
import "gt:render"
import "gt:ui"
import session "gt:testkit/session"
import "gt:testkit/unwatched"

// A session `s` with two sub-agents (k1 runs a shell, k2 is done), k1's own sub-agent g1 that waits on a permission, and a
// shell of s in the background.
@(private = "file")
SWARM_SESSIONS :: `{"data":[
	{"id":"s","title":"Port the loaders","agent":"build","model":{"id":"opus","providerID":"p"},"time":{"created":1000,"updated":9000}},
	{"id":"k1","title":"Read the formats","parentID":"s","agent":"explore","model":{"id":"sonnet","providerID":"p"},"time":{"created":2000,"updated":8000}},
	{"id":"k2","title":"Find the tests","parentID":"s","agent":"general","outcome":"completed","model":{"id":"sonnet","providerID":"p"},"time":{"created":3000,"updated":7000,"idle":7000}},
	{"id":"g1","title":"Check the PNG reader","parentID":"k1","agent":"general","time":{"created":4000,"updated":8500}}]}`

@(private = "file")
swarm_fixture :: proc(t: ^testing.T, app: ^App, open := false) {
	pane := main_pane(app)
	open_chat(app, "s")
	bench_clear(app)
	v, err := json.parse_string(SWARM_SESSIONS, allocator = context.temp_allocator)
	testing.expect(t, err == nil)
	sessions_load(app, v)
	kids, _ := json.parse_string(`{"data":[{"id":"k1","title":"Read the formats","parentID":"s","agent":"explore","time":{"created":2000}},{"id":"k2","title":"Find the tests","parentID":"s","agent":"general","outcome":"completed","time":{"created":3000,"idle":7000}}]}`, allocator = context.temp_allocator)
	children_load(app, pane, kids)
	set_busy(app, "s", true)
	set_busy(app, "k1", true)
	set_busy(app, "g1", true)
	append(&app.activity.jobs, Shell_Job{id = strings.clone("sh_1"), command = strings.clone("make test"), session = strings.clone("s"), status = .Running, background = true, started = 5000})
	app.activity.jobs_ver += 1
	append(&app.permissions, Permission{id = "per_1", session = "g1", action = "edit", message = "Edit src/png.odin"})
	marks_changed(app)
	app.swarm.open = open
	app.prefs.swarm_level = .Jobs
	bench_event(app, `{"type":"session.tool.input.started","data":{"sessionID":"k1","assistantMessageID":"a","id":"t1","name":"shell"}}`)
	bench_event(app, `{"type":"session.tool.called","data":{"sessionID":"k1","assistantMessageID":"a","id":"t1","input":{"command":"cargo build"}}}`)
	bench_event(app, `{"type":"session.tool.input.started","data":{"sessionID":"g1","assistantMessageID":"b","id":"t2","name":"read"}}`)
}

@(private = "file")
swarm_find :: proc(k: ^Swarm_Kept, id: string) -> int {
	for &n, i in k.model.nodes { if n.id == id { return i } }
	return -1
}

// The tree's nodes in depth-first order, each with its kind, state and edge; what a sub-agent does now; a deep one's activity
// while the view is open.
@(test)
the_swarm_of_a_session_is_its_tree :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := bench_new()
	swarm_fixture(t, app, open = true)
	k := swarm_sync(app, 16)
	Want :: struct { id: string, kind: Swarm_Kind, state: Swarm_State, parent: string, edge: Swarm_Edge_Kind }
	want := [?]Want{
		{"s", .Session, .Running, "", .Child},
		{"k1", .Subagent, .Running, "s", .Child},
		{"g1", .Subagent, .Waiting, "k1", .Child},
		{"per_1", .Wait, .Waiting, "g1", .Wait},
		{"k2", .Subagent, .Done, "s", .Child},
		{"sh_1", .Shell, .Running, "s", .Job},
	}
	nodes := k.model.nodes[:]
	if !testing.expectf(t, len(nodes) == len(want), "%d nodes", len(nodes)) { return }
	for w, i in want {
		n := nodes[i]
		testing.expectf(t, n.id == w.id && n.kind == w.kind && n.state == w.state, "node %d: %v %v %v, want %v", i, n.id, n.kind, n.state, w)
		parent := n.parent >= 0 ? nodes[n.parent].id : ""
		testing.expectf(t, parent == w.parent && (n.parent < 0 || n.edge == w.edge), "node %d's parent: %q by %v", i, parent, n.edge)
	}
	testing.expect_value(t, len(k.model.edges), len(want) - 1)
	testing.expect(t, nodes[0].shown, "the session shown")
	testing.expect_value(t, nodes[1].activity, "shell: cargo build")
	testing.expect_value(t, nodes[1].tools, 1)
	testing.expect_value(t, nodes[2].activity, "read")   // (a sub-agent of a sub-agent: followed while the view is open)
	testing.expect_value(t, nodes[2].waits, 1)
	testing.expect_value(t, nodes[1].agent, "explore")
	// the graph: a node each, a link each, the links by kind
	testing.expect_value(t, len(k.nodes), len(want))
	testing.expect_value(t, len(k.links), len(want) - 1)
	// (the body's lamp says the state: the widget draws no second one)
	testing.expect_value(t, k.nodes[5].state, ui.Graph_Node_State.Idle)
	testing.expect_value(t, k.nodes[1].title, "Read the formats")   // (the title in the widget's header: two lines there)
	testing.expect_value(t, k.nodes[1].subtitle, "explore")
	testing.expect_value(t, k.links[4].from_port, 1)   // (one out port a node: swarm.md, "The node's body: aligned")
	// the arrows' steps along the tree: nothing selected the root, then its first child, the next sibling, the parent
	swarm_step(app, .Child)
	testing.expect_value(t, swarm_selected(app).id, "s")
	swarm_step(app, .Child)
	testing.expect_value(t, swarm_selected(app).id, "k1")
	swarm_step(app, .After)
	testing.expect_value(t, swarm_selected(app).id, "k2")
	swarm_step(app, .Before)
	testing.expect_value(t, swarm_selected(app).id, "k1")
	swarm_step(app, .Child)
	testing.expect_value(t, swarm_selected(app).id, "g1")
	swarm_step(app, .Parent)
	testing.expect_value(t, swarm_selected(app).id, "k1")
	testing.expect(t, swarm_pane(app) != nil && swarm_pane(app).chat.id == "k1", "the pane follows the selection")
	swarm_free(app)
}

// Made again only when what it comes from moved: frames with nothing new read nothing.
@(test)
the_swarm_is_made_again_only_on_a_change :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := bench_new()
	swarm_fixture(t, app)
	_ = swarm_sync(app, 16)
	for _ in 0 ..< 50 { _ = swarm_sync(app, 16) }
	testing.expect_value(t, app.swarm.kept.computed, 1)
	// a text that streams in a sub-agent moves nothing the swarm shows
	bench_event(app, `{"type":"session.text.delta","data":{"sessionID":"k1","assistantMessageID":"a","ordinal":0,"delta":"x"}}`)
	bench_event(app, `{"type":"session.text.delta","data":{"sessionID":"k1","assistantMessageID":"a","ordinal":0,"delta":"y"}}`)
	_ = swarm_sync(app, 16)
	testing.expect_value(t, app.swarm.kept.computed, 2)   // (the first delta: its activity is "writing" now)
	_ = swarm_sync(app, 16)
	testing.expect_value(t, app.swarm.kept.computed, 2)
	// a wait answered: made again
	clear(&app.permissions)
	marks_changed(app)
	k := swarm_sync(app, 16)
	testing.expect_value(t, k.computed, 3)
	testing.expect_value(t, swarm_find(k, "per_1"), -1)
	testing.expect_value(t, k.model.nodes[swarm_find(k, "g1")].state, Swarm_State.Running)
	swarm_free(app)
}

// A model of `parents` (each node's parent index, -1 the root), depth-first: for the layouts, which read only its shape.
@(private = "file")
swarm_shape :: proc(parents: []int) -> (sw: Swarm) {
	sw.nodes = make([dynamic]Swarm_Node, context.temp_allocator)
	sw.edges = make([dynamic]Swarm_Edge, context.temp_allocator)
	for p, i in parents {
		d := p >= 0 ? sw.nodes[p].depth + 1 : 0
		append(&sw.nodes, Swarm_Node{id = fmt.tprintf("n%d", i), parent = p, depth = d, state = .Running})
		if p >= 0 { append(&sw.edges, Swarm_Edge{p, i, .Child}) }
	}
	return
}

// Auto (swarm.md, "The layouts"): a root with six sub-agents, wide as a tree, goes Right in a tall and narrow place and Down in a
// wide and short one (the bottom panel); a chain of six goes Down in a tall place.
@(test)
auto_picks_the_layout_that_fits_the_place :: proc(t: ^testing.T) {
	em := f32(16)
	star := swarm_shape({-1, 0, 0, 0, 0, 0, 0})
	chain := swarm_shape({-1, 0, 1, 2, 3, 4})
	testing.expect_value(t, swarm_auto(&star, em, {700, 1100}), Swarm_Layout.Right)
	testing.expect_value(t, swarm_auto(&star, em, {1700, 450}), Swarm_Layout.Down)
	testing.expect_value(t, swarm_auto(&chain, em, {700, 1500}), Swarm_Layout.Down)
	testing.expect_value(t, swarm_auto(&chain, em, {2000, 400}), Swarm_Layout.Right)
	// (a tree no tree layout shows whole: the grid of its nodes, when it does)
	wide := swarm_shape({-1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0})
	testing.expect_value(t, swarm_auto(&wide, em, {1300, 700}), Swarm_Layout.Grid)
}

// Each layout of a 12-node tree: no two nodes overlap, and its fit shows every node in a place large enough to read it whole.
@(test)
each_layout_shows_every_node_without_overlap :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := bench_new()
	swarm_fixture(t, app)
	more := strings.concatenate({SWARM_SESSIONS[:len(SWARM_SESSIONS) - 2], `,
		{"id":"k3","title":"Three","parentID":"s","time":{"created":5000}},{"id":"k4","title":"Four","parentID":"s","time":{"created":5100}},
		{"id":"g2","title":"G two","parentID":"k1","time":{"created":5200}},{"id":"g3","title":"G three","parentID":"k2","time":{"created":5300}},
		{"id":"h1","title":"H one","parentID":"g1","time":{"created":5400}},{"id":"k5","title":"Five","parentID":"s","time":{"created":5500}}]}`}, context.temp_allocator)
	v, _ := json.parse_string(more, allocator = context.temp_allocator)
	sessions_load(app, v)
	app.prefs.swarm_hide = false
	room := [2]f32{3400, 3000}   // (Radial takes a square: a ring per depth)
	app.swarm.room = room
	em := f32(16)
	for l in ([]Swarm_Layout{.Right, .Down, .Up, .Radial, .Grid}) {
		app.prefs.swarm_layout = l
		k := swarm_sync(app, em)
		testing.expect_value(t, k.layout, l)
		testing.expectf(t, len(k.nodes) == 12, "%v: %d nodes", l, len(k.nodes))
		view: ui.Graph_View
		view.scale, view.em = 1, em
		swarm_fit_view(&view, k, room)
		for &x, i in k.nodes {
			p := k.to[i]
			a := view.offset + p * view.zoom
			b := view.offset + (p + {x.width, k.heights[i]}) * view.zoom
			testing.expectf(t, a.x >= 0 && a.y >= 0 && b.x <= room.x && b.y <= room.y, "%v: node %d at %v..%v out of %v (zoom %v)", l, i, a, b, room, view.zoom)
			for j in i + 1 ..< len(k.nodes) {
				q := k.to[j]
				over := p.x < q.x + k.nodes[j].width && q.x < p.x + x.width && p.y < q.y + k.heights[j] && q.y < p.y + k.heights[i]
				testing.expectf(t, !over, "%v: nodes %d and %d overlap (%v, %v)", l, i, j, p, q)
			}
		}
	}
	swarm_free(app)
}

// The layout is made when the tree, the place or the choice changes, never at a frame where none did.
@(test)
the_layout_is_made_only_on_a_change :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := bench_new()
	swarm_fixture(t, app)
	app.swarm.room = {800, 600}
	k := swarm_sync(app, 16)
	made := k.computed
	for _ in 0 ..< 30 { _ = swarm_sync(app, 16) }
	testing.expect_value(t, k.computed, made)
	app.swarm.room = {803, 601}   // (by 8: no new place)
	_ = swarm_sync(app, 16)
	testing.expect_value(t, k.computed, made)
	app.swarm.room = {1400, 600}
	_ = swarm_sync(app, 16)
	testing.expect_value(t, k.computed, made + 1)
	app.prefs.swarm_layout = .Radial
	_ = swarm_sync(app, 16)
	testing.expect_value(t, k.computed, made + 2)
	testing.expect_value(t, k.layout, Swarm_Layout.Radial)
	swarm_free(app)
}

// Hide finished (swarm.md): an old read leaf goes; an old unread one stays until it is read; a finished parent of a running
// child stays; one finished 30 s ago stays; a job's report shown reads it; the count says how many; unchecked, all show.
@(test)
hide_finished_keeps_what_matters :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := bench_new()
	open_chat(app, "s")
	bench_clear(app)
	now := now_epoch_ms()
	old, recent := now - 3_600_000, now - 30_000
	list := fmt.tprintf(`{{"data":[
		{{"id":"s","title":"Root","time":{{"created":%f}}}},
		{{"id":"old_read","title":"Old read","parentID":"s","outcome":"completed","time":{{"created":%f,"idle":%f,"viewed":%f}}}},
		{{"id":"old_unread","title":"Old unread","parentID":"s","outcome":"completed","time":{{"created":%f,"idle":%f}}}},
		{{"id":"parent","title":"Finished parent","parentID":"s","outcome":"completed","time":{{"created":%f,"idle":%f,"viewed":%f}}}},
		{{"id":"child","title":"Running child","parentID":"parent","time":{{"created":%f}}}},
		{{"id":"recent","title":"Just finished","parentID":"s","outcome":"completed","time":{{"created":%f,"idle":%f,"viewed":%f}}}}]}}`,
		old - 1000, old - 900, old, old, old - 800, old, old - 700, old, old, old - 600, recent - 100, recent, recent)
	v, err := json.parse_string(list, allocator = context.temp_allocator)
	testing.expect(t, err == nil)
	sessions_load(app, v)
	set_busy(app, "child", true)
	append(&app.activity.jobs, Shell_Job{id = strings.clone("sh_old"), command = strings.clone("make"), session = strings.clone("s"), status = .Exited, has_exit = true, background = true, started = old - 500, ended = old})
	app.activity.jobs_ver += 1
	pref_set(app, "swarm.hide_finished", "true")
	pref_set(app, "swarm.hide_after", "5")
	pref_set(app, "swarm.level", "jobs")   // (the job as a node: hidden or kept by itself)
	shown :: proc(k: ^Swarm_Kept, id: string) -> bool { return swarm_find(k, id) >= 0 }
	k := swarm_sync(app, 16)
	testing.expect(t, shown(k, "s"), "the root")
	testing.expect(t, !shown(k, "old_read"), "an old leaf read: hidden")
	testing.expect(t, shown(k, "old_unread"), "an old leaf unread: news, kept")
	testing.expect(t, shown(k, "parent") && shown(k, "child"), "a finished parent of a running child: the path kept")
	testing.expect(t, shown(k, "recent"), "finished 30 s ago: kept")
	testing.expect(t, shown(k, "sh_old"), "a job whose output was not shown: kept")
	testing.expect_value(t, k.hidden, 1)
	testing.expect(t, k.next_hide > now && k.next_hide <= recent + 5 * 60_000 + 1, "made again when the recent one passes its time")
	// reading: the old unread one viewed, the job's output shown; both go
	if s := find_session(app, "old_unread"); s != nil { s.viewed = s.idle }
	marks_changed(app)
	swarm_select(app, k.nodes[swarm_find(k, "sh_old")].id)
	swarm_select(app, 0)   // (selected, it stays: the selection moves on)
	k = swarm_sync(app, 16)
	testing.expect(t, !shown(k, "old_unread"), "read once its time passed: hidden")
	testing.expect(t, !shown(k, "sh_old"), "a job's output shown: read, hidden")
	testing.expect_value(t, k.hidden, 3)
	// unchecked: every node
	pref_set(app, "swarm.hide_finished", "false")
	k = swarm_sync(app, 16)
	testing.expect_value(t, k.hidden, 0)
	testing.expect(t, shown(k, "old_read"), "all shown")
	swarm_free(app)
}

// Swarm preferences persist: written to the preferences' file and read back (including manual layout and pane mode).
@(test)
the_swarm_preferences_persist :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := bench_new()
	pref_set(app, "swarm.layout", "manual")
	pref_set(app, "swarm.pane_mode", "overlap")
	pref_set(app, "swarm.hide_finished", "false")
	testing.expect_value(t, app.prefs.swarm_layout, Swarm_Layout.Manual)
	testing.expect_value(t, app.prefs.swarm_pane_mode, Swarm_Pane_Mode.Overlap)
	testing.expect(t, !app.prefs.swarm_hide)
	path := "build/swarm_prefs_test.txt"
	testing.expect(t, config.save_user(&app.cfg_prefs, path))
	again := config.prefs_make()
	prefs_register(&again)
	_, _ = config.load_file(&again, path, .User)
	testing.expect_value(t, config.string_of(&again, "swarm.layout"), "manual")
	testing.expect_value(t, config.string_of(&again, "swarm.pane_mode"), "overlap")
	testing.expect(t, !config.bool_of(&again, "swarm.hide_finished"))
	fresh := config.prefs_make()
	prefs_register(&fresh)
	testing.expect(t, config.bool_of(&fresh, "swarm.hide_finished"), "checked by default")
	testing.expect_value(t, config.string_of(&fresh, "swarm.layout"), "auto")
	testing.expect_value(t, config.string_of(&fresh, "swarm.pane_mode"), "side")
}

// The node of a session in the window: its centre on the screen.
@(private = "file")
swarm_node_at :: proc(app: ^App, id: string) -> [2]f32 {
	k := &app.swarm.kept
	i := swarm_find(k, id)
	if i < 0 { return {} }
	r := ui.graph_node_rect(&app.swarm.view, &k.nodes[i])
	a, b := ui.graph_to_screen(&app.swarm.view, r.min), ui.graph_to_screen(&app.swarm.view, r.max)
	return (a + b) * 0.5
}

// A tree under the bench's session, in the window: kid_a waits on a permission (its own kid_c runs), kid_b is done with a
// report, kid_d runs, a shell runs and one ended. Returns the root.
@(private = "file")
swarm_window_tree :: proc(t: ^testing.T, app: ^App) -> string {
	pane := main_pane(app)
	clear(&bench_sent)
	app.conn = bench_conn(app)   // (what the acts ask is seen)
	pref_set(app, "swarm.level", "jobs")   // (the jobs as nodes: these tests act on them)
	root := strings.clone(pane.chat.id)
	// (the sub-agents in the list of sessions too: the tree's root is found from the one shown)
	add :: proc(app: ^App, id, title, parent, agent, outcome: string, created: f64) {
		append(&app.sessions, Session_Info{id = id, title = title, parent = parent, agent = agent, model = "claude-sonnet-4", outcome = outcome, created = created, updated = created, idle = outcome != "" ? created + 60_000 : 0})
	}
	now := now_epoch_ms()
	add(app, "kid_a", "Read the image formats the loaders accept", root, "explore", "", now - 95_000)
	add(app, "kid_b", "Find the tests of the PNG decoder", root, "general", "completed", now - 180_000)
	add(app, "kid_c", "Check the PNG reader against the spec", "kid_a", "general", "", now - 40_000)
	add(app, "kid_d", "Write the Adam7 test", root, "build", "", now - 60_000)
	sessions_changed(app)
	kids := fmt.tprintf(`{{"data":[{{"id":"kid_a","title":"Read the image formats the loaders accept","parentID":"%s","agent":"explore","model":{{"id":"claude-sonnet-4"}},"time":{{"created":%f}}}},{{"id":"kid_b","title":"Find the tests of the PNG decoder","parentID":"%s","agent":"general","outcome":"completed","model":{{"id":"claude-sonnet-4"}},"time":{{"created":%f,"idle":%f}}}},{{"id":"kid_d","title":"Write the Adam7 test","parentID":"%s","agent":"build","model":{{"id":"claude-sonnet-4"}},"time":{{"created":%f}}}}]}}`, root, now - 95_000, root, now - 180_000, now - 120_000, root, now - 60_000)
	v, _ := json.parse_string(kids, allocator = context.temp_allocator)
	children_load(app, pane, v)
	// kid_b's report, as the parent got it
	append(&pane.chat.messages, Message{id = "rep_b", kind = .Synthetic, created = now - 120_000, sub_child = "kid_b", sub_state = "completed",
		text = "Found 12 tests of the PNG decoder in tests/png/: 9 read the sample images, 3 check the CRC. None covers interlaced images; the Adam7 path has no test."})
	subs_changed(&pane.chat)
	set_busy(app, "kid_a", true)
	set_busy(app, "kid_c", true)
	set_busy(app, "kid_d", true)
	append(&app.activity.jobs, Shell_Job{id = strings.clone("sh_7"), command = strings.clone("cargo test --all"), session = strings.clone(root), status = .Running, background = true, started = now - 30_000})
	append(&app.activity.jobs, Shell_Job{id = strings.clone("sh_8"), command = strings.clone("cargo build --release"), session = strings.clone(root), status = .Exited, has_exit = true, background = true, started = now - 300_000, ended = now - 240_000})
	app.activity.jobs_ver += 1
	append(&app.permissions, Permission{id = "per_7", session = "kid_a", action = "edit", message = "Edit src/png.odin"})
	marks_changed(app)
	bench_event(app, `{"type":"session.tool.input.started","data":{"sessionID":"kid_a","assistantMessageID":"a","id":"t1","name":"shell"}}`)
	bench_event(app, `{"type":"session.tool.called","data":{"sessionID":"kid_a","assistantMessageID":"a","id":"t1","input":{"command":"cargo build --release"}}}`)
	bench_event(app, `{"type":"session.tool.input.started","data":{"sessionID":"kid_d","assistantMessageID":"d","id":"t4","name":"edit"}}`)
	bench_event(app, `{"type":"session.tool.called","data":{"sessionID":"kid_d","assistantMessageID":"d","id":"t4","input":{"filePath":"tests/png/adam7_test.odin"}}}`)
	return root
}

// The view: the fit cuts no node at the box's sides and shows the root and what runs; the minimap only while some of the tree is
// out; under the graph, what runs, then the node selected with its report; a hover's card under or over its node, off the
// others and off the pointer; a right click's Stop interrupts that sub-agent; a double click opens it in the main view and the
// graph stays the same tree; Back returns.
@(test)
the_swarm_view_inspects_opens_and_stops :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		pane := main_pane(app)
		root := swarm_window_tree(t, app)
		swarm_open(app)
		session.wait_box(s, "swarm_graph")
		session.wait_until(s, proc(s: ^session.Session) -> bool { return !(^App)(s.user).swarm.fit_due }, "the graph fitted")
		session.frames(s, 3)
		k := &app.swarm.kept
		testing.expect_value(t, len(k.model.nodes), 8)
		area := session.get(s, "swarm_graph").rect
		// the fit: a readable zoom, no node cut by the box's sides, the root and the running sub-agent whole in view
		z := app.swarm.view.zoom
		testing.expectf(t, z <= 1.001, "zoom 1 at most: %v", z)
		out := false
		for &gn in k.nodes {
			r := ui.graph_node_rect(&app.swarm.view, &gn)
			a, b := ui.graph_to_screen(&app.swarm.view, r.min), ui.graph_to_screen(&app.swarm.view, r.max)
			// (whole with a margin, or wholly out: a node ending on the box's edge reads as cut)
			inside, outside := a.x >= area.min.x + 4 && b.x <= area.max.x - 4, b.x <= area.min.x || a.x >= area.max.x
			testing.expectf(t, inside || outside, "%q cut by the box's side: %v..%v in %v", gn.title, a.x, b.x, area)
			if !inside || a.y < area.min.y || b.y > area.max.y { out = true }
		}
		for id in ([]string{root, "kid_a"}) {
			i := swarm_find(k, id)
			r := ui.graph_node_rect(&app.swarm.view, &k.nodes[i])
			a, b := ui.graph_to_screen(&app.swarm.view, r.min), ui.graph_to_screen(&app.swarm.view, r.max)
			testing.expectf(t, a.x >= area.min.x && b.x <= area.max.x && a.y >= area.min.y && b.y <= area.max.y, "%s whole in view: %v %v in %v", id, a, b, area)
		}
		testing.expect_value(t, app.swarm.minimap, out)
		// (a node's text at the panel's size: its em at the zoom is at least SWARM_ZOOM_LEAST of the panel's)
		testing.expect(t, session.find(s, "swarm") != nil, "the header's button")
		// under the graph, with nothing selected: what runs and waits
		testing.expect(t, session.find(s, "swarm_lower") != nil && session.find_text(s, "Running now") != nil, "under the graph: what runs")
		testing.expect(t, session.get(s, "swarm_lower").rect.max.y - session.get(s, "swarm_lower").rect.min.y > ui.font_size() * 6, "it uses the height")
		swarm_aligned(t, s, app)

		// a click selects: its session under the graph, its composer
		session.click_at(s, swarm_node_at(app, "kid_b"))
		session.frames(s, 2)
		sp := swarm_pane(app)
		testing.expect(t, sp != nil && sp.chat.id == "kid_b", "the pane shows the node's session")
		testing.expect(t, session.find(s, "composer", within = session.get(s, "swarm_lower")) != nil, "its composer")
		session.move(s, {area.min.x + 4, area.max.y - 4})
		session.frames(s, 3)
		session.save_png(s, "swarm.png")


		// a hover: the card at once, under or over its node, on no other node, off the pointer
		at := swarm_node_at(app, "kid_a")
		session.move(s, at)
		session.frames(s, 3)
		in_card :: proc(s: ^session.Session, text: string) -> bool {
			tip := session.find(s, "tooltip")
			return tip != nil && tip.transparency < 1 && ui.box_find(s.state, "", text, 0, tip) != nil
		}
		tip := session.find(s, "tooltip")
		if !testing.expect(t, tip != nil && session.find(s, "swarm_card") != nil, "the card") { return }
		testing.expect(t, in_card(s, "shell: cargo build --release"), "what it does now")
		testing.expect(t, in_card(s, "1 tool call"), "its counts")
		tr := tip.rect
		testing.expectf(t, !(at.x >= tr.min.x && at.x <= tr.max.x && at.y >= tr.min.y && at.y <= tr.max.y), "the card off the pointer: %v, %v", tr, at)
		for &gn in k.nodes {
			r := ui.graph_node_rect(&app.swarm.view, &gn)
			a, b := ui.graph_to_screen(&app.swarm.view, r.min), ui.graph_to_screen(&app.swarm.view, r.max)
			over := tr.min.x < b.x && a.x < tr.max.x && tr.min.y < b.y && a.y < tr.max.y && b.x > area.min.x && a.x < area.max.x
			// (the toolkit's tooltip_near: off its own node, so off the pointer)
			if gn.id == app.swarm.hover { testing.expectf(t, !over, "the card over its node: %v, %v..%v", tr, a, b) }
		}
		session.save_png(s, "swarm-inspect.png")
		testing.expect(t, in_card(s, "Edit src/png.odin"), "what waits under it")

		// a right click: its acts; Stop interrupts it
		bench_clear(app)
		session.click_at(s, swarm_node_at(app, "kid_a"), .Right)
		session.frames(s, 2)
		testing.expect(t, session.find_text(s, "Open in a pane") != nil, "its menu")
		session.click_text(s, "Stop")
		session.frames(s, 2)
		testing.expect_value(t, bench_take(t, .Action).path, "/api/session/kid_a/interrupt")

		// a double click: the sub-agent in the main view; the graph the same tree, the shown one marked
		bench_clear(app)
		session.click_at(s, swarm_node_at(app, "kid_a"), count = 2)
		session.frames(s, 3)
		testing.expect_value(t, pane.chat.id, "kid_a")
		k = swarm_sync(app, k.em, k.look)
		testing.expect_value(t, k.root, root)
		testing.expect(t, k.model.nodes[swarm_find(k, "kid_a")].shown && !k.model.nodes[0].shown, "the shown one marked")
		go_back(app)
		session.frames(s, 3)
		testing.expect_value(t, pane.chat.id, root)
		swarm_close(app)
		session.frames(s, 2)
		swarm_free(app)
	})
}

// The node's body, aligned (swarm.md, "The node's body: aligned"), on the frame shown: in every node in view, the state line
// starts one inset (SWARM_INSET_EM) under the widget's header (a title of one or two lines and a subtitle), the activity line
// right under it, and the card ends one inset under the last line. No band of ports, no centring. (0.90.0's nodes had a
// row of ports between the header and the body, and an empty activity line at their end: both fail here.)
@(private = "file")
swarm_aligned :: proc(t: ^testing.T, s: ^session.Session, app: ^App) {
	em := ui.font_size() * app.swarm.view.zoom
	inset := em * SWARM_INSET_EM
	seen := 0
	for i := 0; ; i += 1 {
		state := session.find(s, "swarm_state", i)
		if state == nil { break }
		node := state.parent != nil ? state.parent.parent : nil
		if node == nil { continue }
		// (the widget's header: a subtitle and a title of one line, or of two)
		one, two := node.rect.min.y + em * 2.9, node.rect.min.y + em * (2.9 + 1.25)
		under := min(abs(state.rect.min.y - one - inset), abs(state.rect.min.y - two - inset))
		testing.expectf(t, under <= SWARM_SNAP_PX, "node %d: its state %v px off one inset under its header (header ends at %v or %v, state at %v)", i, under, one, two, state.rect.min.y)
		last := state
		if act := session.find(s, "swarm_act", 0, node); act != nil {
			testing.expectf(t, abs(act.rect.min.y - state.rect.max.y) <= 1, "node %d: its activity right under its state", i)
			last = act
		}
		end := node.rect.max.y - last.rect.max.y
		testing.expectf(t, abs(end - inset) <= SWARM_SNAP_PX, "node %d: %v px under its last line, the inset is %v", i, end, inset)
		seen += 1
	}
	testing.expectf(t, seen >= 2, "nodes with a body in view: %d", seen)
}

// (the widget places a node's box at fractional edges, each snapped to a whole pixel on its own, and reads the body's
// height back from its snapped box: two pixels at most from the inset. gui_toolkit node_graph_draw.odin, the node's box
// next({fixed_x, fixed_y, fixed_w, fixed_h}): a toolkit request to snap the node and its body together)
@(private = "file")
SWARM_SNAP_PX :: 2

// A close look at two nodes, for the eye: the frame cropped to them.
@(private = "file")
swarm_crop :: proc(s: ^session.Session, app: ^App, a, b: string, name: string) {
	k := &app.swarm.kept
	lo, hi := [2]f32{max(f32), max(f32)}, [2]f32{0, 0}
	for id in ([]string{a, b}) {
		i := swarm_find(k, id)
		if i < 0 { continue }
		r := ui.graph_node_rect(&app.swarm.view, &k.nodes[i])
		p, q := ui.graph_to_screen(&app.swarm.view, r.min), ui.graph_to_screen(&app.swarm.view, r.max)
		lo, hi = {min(lo.x, p.x), min(lo.y, p.y)}, {max(hi.x, q.x), max(hi.y, q.y)}
	}
	// (the frame's pixels, the rectangle of the two nodes and a margin, as a PNG of the test's folder)
	px := render.read_pixels(s.renderer, context.temp_allocator)
	if px == nil { return }
	w, h := s.renderer.size.x, s.renderer.size.y
	x0, y0 := clamp(int(lo.x) - 12, 0, w), clamp(int(lo.y) - 12, 0, h)
	x1, y1 := clamp(int(hi.x) + 12, 0, w), clamp(int(hi.y) + 12, 0, h)
	if x1 <= x0 || y1 <= y0 { return }
	cut := make([]u8, (x1 - x0) * (y1 - y0) * 4, context.temp_allocator)
	for y in y0 ..< y1 { copy(cut[(y - y0) * (x1 - x0) * 4:][:(x1 - x0) * 4], px[(y * w + x0) * 4:][:(x1 - x0) * 4]) }
	data := png.encode(cut, x1 - x0, y1 - y0, .Fast, context.temp_allocator)
	_ = os.write_entire_file(session.out_path(s, name), data)
}

// A page of kid_d's conversation: its prompt, and an answer under way.
@(private = "file")
SWARM_KID_PAGE :: `{"data":[{"id":"a1","type":"assistant","agent":"build","model":{"id":"claude-sonnet-4","providerID":"p"},"time":{"created":1700000060000},"content":[{"type":"text","text":"The PNG reader decodes Adam7 in png_interlace.odin; no test reaches it. I am writing one with a 3×3 image in each of the seven passes."},{"type":"tool","id":"c1","name":"edit","state":{"status":"running","input":{"filePath":"tests/png/adam7_test.odin"}}}]},{"id":"u1","type":"user","text":"Write the Adam7 test for the PNG reader.","time":{"created":1700000000000}}],"cursor":{"next":""}}`

@(private = "file")
SWARM_KID_A_PAGE :: `{"data":[{"id":"a1","type":"assistant","agent":"explore","model":{"id":"claude-sonnet-4","providerID":"p"},"time":{"created":1700000060000},"content":[{"type":"text","text":"The loaders accept PNG, JPEG and WebP. The PNG path needs a fix in src/png.odin before the formats can be listed."}]},{"id":"u1","type":"user","text":"Read the image formats the loaders accept.","time":{"created":1700000000000}}],"cursor":{"next":""}}`

// The swarm as the main view (swarm.md, "The view", "Working from the swarm", "Keys"): it takes the conversation's place and
// gives it back with its pan, zoom and selection; a sub-agent selected shows its session under the graph, and a prompt typed
// there goes to that session; a wait is answered there; a shell shows its output; the arrows move the selection; Escape
// returns to the conversation; nothing is made again while nothing changes.
@(test)
the_swarm_as_the_main_view_works_on_a_session :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		pane := main_pane(app)
		root := swarm_window_tree(t, app)
		session.key(s, .W, {.Ctrl, .Shift})
		session.wait_box(s, "swarm_graph")
		session.wait_until(s, proc(s: ^session.Session) -> bool { return !(^App)(s.user).swarm.fit_due }, "the graph fitted")
		session.frames(s, 2)
		testing.expect(t, swarm_in_main(app), "the main view: the toolkit's main zone")
		// (the content laid out at no size, its state kept; the swarm in its place)
		chat := session.find(s, "chat")
		testing.expect(t, chat == nil || chat.rect.max.x - chat.rect.min.x < 1 || chat.rect.max.y - chat.rect.min.y < 1, "the conversation hidden under it")
		testing.expect(t, session.get(s, "swarm_body").rect.max.x - session.get(s, "swarm_body").rect.min.x > 900, "the swarm in its place")
		k := &app.swarm.kept
		made := k.computed
		session.frames(s, 10)
		testing.expect_value(t, k.computed, made)   // (frames with no change make nothing)

		// a sub-agent selected: its session under the graph, live; a prompt typed there goes to it
		bench_clear(app)
		swarm_select(app, k.nodes[swarm_find(k, "kid_d")].id)
		session.frames(s, 2)
		sp := swarm_pane(app)
		if !testing.expect(t, sp != nil && sp.chat.id == "kid_d", "the pane on kid_d") { return }
		bench_answer(app, bench_take(t, .Messages), 200, SWARM_KID_PAGE)
		session.wait_until(s, proc(s: ^session.Session) -> bool { return session.find_text(s, "Write the Adam7 test for the PNG reader.") != nil }, "its conversation")
		testing.expect_value(t, pane.chat.id, root)   // (the main view's session is not touched)
		sp.composer.focus_next = true
		session.wait_until(s, proc(s: ^session.Session) -> bool { return swarm_pane((^App)(s.user)).composer.focused }, "its composer focused")
		session.type_text(s, "Use a 1×1 image too")
		session.save_png(s, "swarm-main.png")
		bench_clear(app)
		session.key(s, .Return)
		sent := bench_take(t, .Prompt)
		testing.expect_value(t, sent.path, "/api/session/kid_d/prompt")
		// Escape in its composer: the keyboard back on the graph; Escape there: back to the conversation
		session.key(s, .Escape)
		session.frames(s, 2)
		testing.expect(t, ui.focus_key() == app.swarm.view.key || app.state.focus_key == app.swarm.view.key, "the graph has the keyboard")

		// the arrows move the selection along the tree: Left its parent (the root), Right the first child, Down the next
		session.key(s, .Left)
		session.frames(s, 1)
		testing.expect(t, len(app.swarm.selected) == 1 && app.swarm.selected[0] == k.nodes[0].id, "Left: the root")
		session.key(s, .Right)
		session.frames(s, 1)
		first_kid := k.model.nodes[k.index[app.swarm.selected[0]]].id
		testing.expect_value(t, first_kid, "kid_b")
		session.key(s, .Down)
		session.frames(s, 1)
		testing.expect_value(t, k.model.nodes[k.index[app.swarm.selected[0]]].id, "kid_a")

		// kid_a waits: the permission is answered in the pane
		session.frames(s, 2)
		sp = swarm_pane(app)
		testing.expect(t, sp != nil && sp.chat.id == "kid_a", "the pane on kid_a")
		bench_pump()
		for r, i in bench_sent {
			// (the page of kid_a's: the root's and kid_b's were asked as the arrows went by)
			if r.kind == .Messages && strings.contains(r.path, "/kid_a/") { ordered_remove(&bench_sent, i); bench_answer(app, r, 200, SWARM_KID_A_PAGE); break }
		}
		session.wait_until(s, proc(s: ^session.Session) -> bool { return session.find_text(s, "Read the image formats the loaders accept.") != nil }, "kid_a's conversation")
		lower := session.get(s, "swarm_lower")
		once := session.find(s, "once", within = lower)
		if !testing.expect(t, once != nil, "its permission in the pane") { return }
		bench_clear(app)
		session.click_at(s, session.center(once))
		session.frames(s, 2)
		testing.expect_value(t, bench_take(t, .Permission_Reply).path, "/api/session/kid_a/permission/per_7/reply")
		session.save_png(s, "swarm-main-wait.png")

		// a shell: its output under the graph, no session
		swarm_select(app, k.nodes[swarm_find(k, "sh_7")].id)
		session.frames(s, 3)
		testing.expect(t, swarm_pane(app) == nil, "no session pane for a job")
		testing.expect(t, output_view_find(app, "sh_7") != nil && session.find(s, "term_box", within = session.get(s, "swarm_lower")) != nil, "its output")

		// back to the conversation and to the swarm: the same pan, zoom and selection
		zoom, offset := app.swarm.view.zoom, app.swarm.view.offset
		chosen := app.swarm.selected[0]
		ui.set_focus(app.swarm.view.key)
		session.frames(s, 1)
		app.state.focus_key = app.swarm.view.key
		session.key(s, .Escape)
		session.frames(s, 3)
		chat = session.find(s, "chat")
		testing.expect(t, !swarm_in_main(app) && chat != nil && chat.rect.max.x - chat.rect.min.x > 100, "Escape: the conversation")
		session.key(s, .W, {.Ctrl, .Shift})
		session.wait_box(s, "swarm_graph")
		session.frames(s, 2)
		testing.expect(t, app.swarm.view.zoom == zoom && app.swarm.view.offset == offset, "the same pan and zoom")
		testing.expect(t, len(app.swarm.selected) == 1 && app.swarm.selected[0] == chosen, "the same selection")
		swarm_main_off(app)
		session.frames(s, 2)
		swarm_free(app)
	})
}

// On the frame shown, the move over: every node whole inside the graph's box (the widget's own rectangles: its measured
// bodies), no two overlapping.
@(private = "file")
swarm_shown_whole :: proc(t: ^testing.T, s: ^session.Session, app: ^App, l: Swarm_Layout) {
	k := &app.swarm.kept
	testing.expect(t, !k.moving, "the move is over")
	area := session.get(s, "swarm_graph").rect
	rects := make([dynamic]ui.Rect, context.temp_allocator)
	for &gn in k.nodes {
		r := ui.graph_node_rect(&app.swarm.view, &gn)
		append(&rects, ui.Rect{ui.graph_to_screen(&app.swarm.view, r.min), ui.graph_to_screen(&app.swarm.view, r.max)})
	}
	for r, i in rects {
		testing.expectf(t, r.min.x >= area.min.x && r.min.y >= area.min.y && r.max.x <= area.max.x && r.max.y <= area.max.y, "%v: %q cut by the box: %v in %v", l, k.nodes[i].title, r, area)
		for j in i + 1 ..< len(rects) {
			q := rects[j]
			testing.expectf(t, !(r.min.x < q.max.x && q.min.x < r.max.x && r.min.y < q.max.y && q.min.y < r.max.y), "%v: %q over %q", l, k.nodes[i].title, k.nodes[j].title)
		}
	}
	testing.expect(t, !app.swarm.minimap, "no minimap: the whole tree shows")
}

// The layouts and Hide finished in the window (swarm.md): the bar says Auto's choice; each layout chosen in the main view
// (pictures); old finished agents, read, hidden behind a count that shows them.
@(test)
the_swarm_layouts_and_hide_finished_in_the_window :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		root := swarm_window_tree(t, app)
		// five agents that ended an hour ago, read: Hide finished (checked by default) leaves them out
		now := now_epoch_ms()
		for i in 0 ..< 5 {
			at := now - 3_600_000 - f64(i) * 60_000
			append(&app.sessions, Session_Info{id = fmt.aprintf("old_%d", i), title = fmt.aprintf("An old agent %d", i), parent = root, agent = "general", outcome = "completed", created = at - 120_000, updated = at, idle = at, viewed = at})
		}
		sessions_changed(app)
		testing.expect(t, app.prefs.swarm_hide, "Hide finished is checked by default")
		session.key(s, .W, {.Ctrl, .Shift})
		session.wait_box(s, "swarm_graph")
		session.wait_until(s, proc(s: ^session.Session) -> bool { return !(^App)(s.user).swarm.fit_due }, "the graph fitted")
		session.frames(s, 3)
		k := &app.swarm.kept
		testing.expect_value(t, k.hidden, 5)
		testing.expect(t, session.find_text(s, "5 hidden") != nil, "the count, once")
		testing.expect(t, session.find_text(s, fmt.tprintf("Auto · %s", swarm_layout_label(k.layout))) != nil, "the bar says Auto's choice")
		session.save_png(s, "swarm-hidden.png")
		// each layout, chosen at full graph width (Bottom pane): the selection kept across them
		swarm_set_pane_mode(app, .Bottom)
		session.frames(s, 2)
		swarm_select(app, k.nodes[swarm_find(k, "kid_a")].id)
		chosen := app.swarm.selected[0]
		for l in ([]Swarm_Layout{.Right, .Down, .Up, .Radial, .Grid}) {
			pref_set(app, "swarm.layout", SWARM_LAYOUT_WORDS[l])
			session.frames(s, 2)   // (laid out at the next build: then it moves)
			session.wait_until(s, proc(s: ^session.Session) -> bool { a := (^App)(s.user); return !a.swarm.kept.moving && !a.swarm.fit_due }, "laid out and fitted")
			session.frames(s, 2)
			testing.expect_value(t, k.layout, l)
			testing.expect(t, len(app.swarm.selected) == 1 && app.swarm.selected[0] == chosen, "the selection kept")
			swarm_shown_whole(t, s, app, l)
			session.save_png(s, fmt.tprintf("swarm-layout-%s.png", SWARM_LAYOUT_WORDS[l]))
			swarm_aligned(t, s, app)
			if l == .Down { swarm_crop(s, app, "kid_b", "kid_a", "swarm-nodes-crop.png") }
		}
		pref_set(app, "swarm.layout", "auto")
		session.frames(s, 3)
		// the count shows them: the box unchecked
		session.click(s, "swarm_hidden")
		session.frames(s, 3)
		testing.expect(t, !app.prefs.swarm_hide, "unchecked")
		testing.expect_value(t, k.hidden, 0)
		testing.expect(t, swarm_find(k, "old_0") >= 0, "the old agents shown")
		pref_set(app, "swarm.hide_finished", "true")
		swarm_main_off(app)
		session.frames(s, 2)
		swarm_free(app)
	})
}

// Levels (swarm.md, "Levels"): at Agents (the default) no job is a node, its session's activity counts its running ones; a job
// selected gives its selection to its session when the level leaves it out; Hide finished's count says nothing of the level;
// the preference persists.
@(test)
the_swarm_level_shows_agents_and_counts_their_jobs :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := bench_new()
	swarm_fixture(t, app)
	testing.expect_value(t, app.prefs.swarm_level, Swarm_Level.Jobs)   // (the fixture's)
	k := swarm_sync(app, 16)
	job := swarm_find(k, "sh_1")
	if !testing.expect(t, job >= 0, "at Agents and jobs: the shell is a node") { return }
	swarm_select(app, k.nodes[job].id)
	fresh := config.prefs_make()
	prefs_register(&fresh)
	testing.expect_value(t, config.string_of(&fresh, "swarm.level"), "agents")   // (the default)
	pref_set(app, "swarm.level", "agents")
	testing.expect_value(t, app.prefs.swarm_level, Swarm_Level.Agents)
	k = swarm_sync(app, 16)
	for &n in k.model.nodes { testing.expectf(t, n.edge != .Job, "no job node at Agents: %s", n.id) }
	testing.expect(t, swarm_find(k, "per_1") >= 0, "a wait stays: it is something to act on")
	root := &k.model.nodes[swarm_find(k, "s")]
	testing.expect_value(t, root.jobs, 1)
	testing.expect_value(t, swarm_activity(root), "1 command")
	testing.expect(t, len(app.swarm.selected) == 1 && app.swarm.selected[0] == k.nodes[swarm_find(k, "s")].id, "the job's selection went to its session")
	testing.expect_value(t, k.hidden, 0)   // (the level is a choice: nothing counted as hidden)
	path := "build/swarm_level_test.txt"
	testing.expect(t, config.save_user(&app.cfg_prefs, path))
	again := config.prefs_make()
	prefs_register(&again)
	_, _ = config.load_file(&again, path, .User)
	testing.expect_value(t, config.string_of(&again, "swarm.level"), "agents")
	swarm_free(app)
}

// Clicking nodes while an assistive technology reads the window (the accessibility tree made at each build's end): the
// swarm's model, made again at a click (the selection moved), must not free the strings the node boxes of this build named
// for it. Before the fix, the header's swarm_sync, built after the swarm in the main zone, made it again and freed them in
// the same frame: the accessibility pass read freed memory (SIGSEGV).
@(test)
clicking_nodes_keeps_their_names_for_the_accessibility_tree :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		_ = swarm_window_tree(t, app)
		ui.a11y_capture(&app.state, true)
		// (floating in the window: built with the frame, before the content, so the session's header asks the swarm again
		// in the same build, after a click changed the selection under the drawn graph. Docked, the header comes first:
		// the session's space is under it; views.md, Two dock spaces)
		swarm_open(app)
		ui.view_present(&app.program_views, SWARM_VIEW, .Internal)
		session.wait_box(s, "swarm_graph")
		session.wait_until(s, proc(s: ^session.Session) -> bool { return !(^App)(s.user).swarm.fit_due }, "the graph fitted")
		session.frames(s, 2)
		ids := []string{"kid_a", "kid_b", "kid_d", "kid_c", "per_7"}
		for round in 0 ..< 6 {
			for id in ids {
				at := swarm_node_at(app, id)
				if at == {} { continue }
				session.click_at(s, at)
				session.frames(s, 1)
			}
			_ = round
		}
		testing.expect(t, ui.a11y_active(&app.state), "the accessibility tree was made")
		testing.expectf(t, app.swarm.kept.computed > 10, "the model made again at the clicks: %d", app.swarm.kept.computed)
		// (never in the build that drew the graph from the last make: its boxes name that make's strings until the build's end)
		testing.expect_value(t, app.swarm.kept.renewed_drawn, 0)
		testing.expect(t, app.swarm.kept.deferred > 0, "the clicks' makes waited for the next build")
		swarm_close(app)
		session.frames(s, 2)
		swarm_free(app)
	})
}

// Saves the current offscreen renderer frame directly to an absolute PNG path (for visual inspection).
@(private = "file")
swarm_save_png_abs :: proc(s: ^session.Session, path: string) {
	px := render.read_pixels(s.renderer, context.temp_allocator)
	if px == nil { return }
	data := png.encode(px, s.renderer.size.x, s.renderer.size.y, .Fast, context.temp_allocator)
	_ = os.write_entire_file(path, data)
}

// Manual layout mode (swarm.md, "The layouts"): dragging a node switches to Manual, seeds manual_pos, preserves exact
// coordinates across rebuilds and panel resizes, places newly arrived children without moving existing nodes, validates
// swarm_move_nodes, and selecting Down leaves Manual.
@(test)
manual_layout_keeps_dragged_positions_across_rebuilds_and_resizes :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		root := swarm_window_tree(t, app)
		session.key(s, .W, {.Ctrl, .Shift})
		session.wait_box(s, "swarm_graph")
		session.wait_until(s, proc(s: ^session.Session) -> bool { return !(^App)(s.user).swarm.fit_due }, "the graph fitted")
		session.frames(s, 3)

		k := &app.swarm.kept
		testing.expect(t, app.prefs.swarm_layout != .Manual, "starts outside Manual")
		ia, ib := swarm_find(k, "kid_a"), swarm_find(k, "kid_b")
		if !testing.expect(t, ia >= 0 && ib >= 0, "kid_a and kid_b present") { return }
		pos_a0, pos_b0 := k.nodes[ia].pos, k.nodes[ib].pos

		// Pointer-drag kid_a by (110, 75) screen px: node_graph emits Graph_Moved -> switches to Manual.
		from := swarm_node_at(app, "kid_a")
		to := from + {110, 75}
		session.move(s, from)
		session.event(s, {kind = .Mouse_Press, button = .Left, pos = from})
		session.frames(s, 1)
		session.event(s, {kind = .Mouse_Move, pos = to, buttons = {.Left}})
		session.frames(s, 1)
		session.event(s, {kind = .Mouse_Release, button = .Left, pos = to})
		session.frames(s, 3)

		testing.expect_value(t, app.prefs.swarm_layout, Swarm_Layout.Manual)
		testing.expect_value(t, k.layout, Swarm_Layout.Manual)
		dragged_a, has_a := k.manual_pos["kid_a"]
		kept_b, has_b := k.manual_pos["kid_b"]
		testing.expect(t, has_a && has_b, "manual_pos seeded for all nodes")
		testing.expectf(t, dragged_a.x > pos_a0.x + 20 && dragged_a.y > pos_a0.y + 10, "kid_a moved from %v to %v", pos_a0, dragged_a)
		testing.expect_value(t, kept_b, pos_b0)

		// Rebuilding the tree and resizing the panel never overwrite manual coordinates.
		marks_changed(app)
		app.swarm.room = {1480, 880}
		session.frames(s, 3)
		testing.expect_value(t, k.nodes[swarm_find(k, "kid_a")].pos, dragged_a)
		testing.expect_value(t, k.nodes[swarm_find(k, "kid_b")].pos, pos_b0)

		// Adding a new child places it without moving any existing node and stores its position in manual_pos.
		now := now_epoch_ms()
		append(&app.sessions, Session_Info{id = "kid_e", title = "Verify the checksums", parent = root, agent = "general", model = "claude-sonnet-4", created = now - 5_000, updated = now})
		sessions_changed(app)
		set_busy(app, "kid_e", true)
		marks_changed(app)
		session.frames(s, 3)
		ie := swarm_find(k, "kid_e")
		if !testing.expect(t, ie >= 0, "new child kid_e added") { return }
		testing.expect_value(t, k.nodes[swarm_find(k, "kid_a")].pos, dragged_a)
		testing.expect_value(t, k.nodes[swarm_find(k, "kid_b")].pos, pos_b0)
		pos_e, has_e := k.manual_pos["kid_e"]
		testing.expect(t, has_e && k.nodes[ie].pos == pos_e, "new child saved in manual_pos")
		// No overlap with any existing node.
		for &gn, j in k.nodes {
			if j == ie { continue }
			over := pos_e.x < gn.pos.x + gn.width && gn.pos.x < pos_e.x + k.nodes[ie].width && pos_e.y < gn.pos.y + k.heights[j] && gn.pos.y < pos_e.y + k.heights[ie]
			testing.expectf(t, !over, "kid_e at %v overlaps %s at %v", pos_e, k.model.nodes[j].id, gn.pos)
		}

		// Helper swarm_move_nodes places nodes explicitly and rejects NaN.
		nan := f32(0)
		nan = nan / nan
		testing.expect_value(t, swarm_move_nodes(app, {{id = "kid_b", pos = {nan, 10}}}), 0)
		testing.expect_value(t, swarm_move_nodes(app, {{id = "kid_b", pos = {420, 260}}}), 1)
		session.frames(s, 2)
		testing.expect_value(t, k.nodes[swarm_find(k, "kid_b")].pos, [2]f32{420, 260})

		// Selecting Down explicitly leaves Manual and lays nodes out in Down.
		swarm_set_layout(app, .Down)
		session.frames(s, 2)
		session.wait_until(s, proc(s: ^session.Session) -> bool { a := (^App)(s.user); return !a.swarm.kept.moving && !a.swarm.fit_due }, "Down layout settled")
		testing.expect_value(t, app.prefs.swarm_layout, Swarm_Layout.Down)
		testing.expect_value(t, k.layout, Swarm_Layout.Down)

		swarm_main_off(app)
		session.frames(s, 2)
		swarm_free(app)
	})
}

// Swarm pane modes (swarm.md, "Working from the swarm"): Side (default, graph left of session pane), Bottom (pane below
// graph), and Overlap (graph full width, drawer overlapping graph's right side without shrinking it, dismissed by × or
// Escape). Also tests extracting a focused session to Aside (BTW_VIEW) and saves screenshots for visual inspection.
@(test)
swarm_pane_modes_side_bottom_and_overlap :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		_ = swarm_window_tree(t, app)
		testing.expect_value(t, app.prefs.swarm_pane_mode, Swarm_Pane_Mode.Side)

		session.key(s, .W, {.Ctrl, .Shift})
		session.wait_box(s, "swarm_graph")
		session.wait_until(s, proc(s: ^session.Session) -> bool { return !(^App)(s.user).swarm.fit_due }, "the graph fitted")
		session.frames(s, 3)

		// Default Side mode: graph on the left, session pane on the right.
		k := &app.swarm.kept
		bench_clear(app)
		swarm_select(app, k.nodes[swarm_find(k, "kid_d")].id)
		session.frames(s, 2)
		bench_answer(app, bench_take(t, .Messages), 200, SWARM_KID_PAGE)
		session.wait_until(s, proc(s: ^session.Session) -> bool { return session.find_text(s, "Write the Adam7 test for the PNG reader.") != nil }, "kid_d conversation in side pane")
		session.frames(s, 3)

		gr := session.get(s, "swarm_graph").rect
		pr := session.get(s, "swarm_lower").rect
		testing.expectf(t, gr.max.x <= pr.min.x + 2, "Side mode: graph (%v) left of pane (%v)", gr, pr)
		testing.expectf(t, pr.max.x - pr.min.x > 200, "Side mode: pane has readable width: %v", pr)
		swarm_aligned(t, s, app)
		swarm_save_png_abs(s, "/tmp/disk/ocn-work/swarm-side.png")

		// Extract focused session to Aside (BTW_VIEW) from the mini-bar.
		session.click(s, "swarm_extract_aside")
		session.frames(s, 3)
		testing.expect(t, btw_pane(app) != nil && btw_pane(app).chat.id == "kid_d", "extracted session opened in Aside")
		btw_close(app)
		session.frames(s, 2)

		// Switch to Bottom mode via the bar button: session pane below graph.
		session.click(s, "swarm_pane_bottom")
		session.frames(s, 3)
		testing.expect_value(t, app.prefs.swarm_pane_mode, Swarm_Pane_Mode.Bottom)
		gr = session.get(s, "swarm_graph").rect
		pr = session.get(s, "swarm_lower").rect
		testing.expectf(t, gr.max.y <= pr.min.y + 2, "Bottom mode: graph (%v) above pane (%v)", gr, pr)

		// Switch to Overlap mode via the bar button: graph fills 100% width; drawer overlaps right side without shrinking graph.
		session.click(s, "swarm_pane_overlap")
		session.frames(s, 3)
		testing.expect_value(t, app.prefs.swarm_pane_mode, Swarm_Pane_Mode.Overlap)

		// Clear selection: drawer hidden, graph at full body width.
		swarm_select(app, 0)
		session.frames(s, 3)
		testing.expect(t, session.find(s, "swarm_lower") == nil, "Overlap with nothing selected: drawer hidden")
		body_r := session.get(s, "swarm_body").rect
		gr_full := session.get(s, "swarm_graph").rect
		full_w := gr_full.max.x - gr_full.min.x
		testing.expectf(t, abs(full_w - (body_r.max.x - body_r.min.x)) <= 2, "Overlap: graph fills body width (%v vs %v)", full_w, body_r.max.x - body_r.min.x)

		// Select kid_d: drawer opens over graph's right side, graph width unchanged.
		bench_clear(app)
		swarm_select(app, k.nodes[swarm_find(k, "kid_d")].id)
		session.frames(s, 2)
		bench_answer(app, bench_take(t, .Messages), 200, SWARM_KID_PAGE)
		session.wait_until(s, proc(s: ^session.Session) -> bool { return session.find_text(s, "Write the Adam7 test for the PNG reader.") != nil }, "kid_d conversation in overlap drawer")
		session.frames(s, 3)

		gr_open := session.get(s, "swarm_graph").rect
		dr := session.get(s, "swarm_lower").rect
		testing.expectf(t, abs((gr_open.max.x - gr_open.min.x) - full_w) <= 2, "Overlap: graph did not shrink when drawer opened (%v vs %v)", gr_open.max.x - gr_open.min.x, full_w)
		testing.expectf(t, dr.min.x > gr_open.min.x + 100 && dr.max.x <= gr_open.max.x + 1 && dr.min.y >= gr_open.min.y && dr.max.y <= gr_open.max.y + 1, "Overlap: drawer (%v) overlaps graph's right side (%v)", dr, gr_open)
		swarm_save_png_abs(s, "/tmp/disk/ocn-work/swarm-overlap.png")

		// Close button (×) dismisses the drawer while keeping graph full width.
		session.click(s, "swarm_drawer_close")
		session.frames(s, 3)
		testing.expect(t, session.find(s, "swarm_lower") == nil, "drawer closed by × button")
		testing.expect(t, swarm_selected(app) == nil, "selection cleared on drawer close")
		testing.expect(t, swarm_in_main(app), "Swarm stays open")

		// Escape also dismisses the drawer without leaving Swarm.
		swarm_select(app, k.nodes[swarm_find(k, "kid_a")].id)
		session.frames(s, 2)
		testing.expect(t, session.find(s, "swarm_lower") != nil, "drawer opened for kid_a")
		ui.set_focus(app.swarm.view.key)
		session.frames(s, 1)
		app.state.focus_key = app.swarm.view.key
		session.key(s, .Escape)
		session.frames(s, 3)
		testing.expect(t, session.find(s, "swarm_lower") == nil, "drawer dismissed by Escape")
		testing.expect(t, swarm_in_main(app), "Escape dismissed drawer, stayed in Swarm")

		swarm_set_pane_mode(app, .Side)
		swarm_main_off(app)
		session.frames(s, 2)
		swarm_free(app)
	})
}
