package tower

// The swarm (src/md/features/swarm.md): its model from a session's tree, made only on a change, its places kept as the tree
// grows; the view: a hover's card, a drill-down, a stop from the menu.

import "base:runtime"
import "core:encoding/json"
import "core:fmt"
import "core:strings"
import "core:testing"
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
	testing.expect_value(t, k.nodes[1].title, "explore")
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

// A new child takes a place of its own; the others keep theirs.
@(test)
a_new_node_of_the_swarm_moves_no_other :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := bench_new()
	swarm_fixture(t, app)
	em := f32(16)
	k := swarm_sync(app, em)
	before := make(map[string][2]f32, allocator = context.temp_allocator)
	for &n, i in k.model.nodes { before[n.id] = k.nodes[i].pos }
	// (a tidy tree: the root at its first child's row, a child a column right of its parent)
	testing.expect_value(t, before["s"].y, before["k1"].y)
	testing.expect(t, before["k1"].x > before["s"].x && before["g1"].x > before["k1"].x, "a column per depth")
	more := strings.concatenate({SWARM_SESSIONS[:len(SWARM_SESSIONS) - 2], `,{"id":"k3","title":"Write the notes","parentID":"s","agent":"general","time":{"created":6000,"updated":9500}}]}`}, context.temp_allocator)
	v, err := json.parse_string(more, allocator = context.temp_allocator)
	testing.expect(t, err == nil)
	sessions_load(app, v)
	k = swarm_sync(app, em)
	at := swarm_find(k, "k3")
	if !testing.expect(t, at >= 0, "the new child") { return }
	for &n, i in k.model.nodes {
		if p, ok := before[n.id]; ok { testing.expectf(t, k.nodes[i].pos == p, "%s kept its place: %v, was %v", n.id, k.nodes[i].pos, p) }
	}
	// (in its parent's children's column, under the lowest there: it covers none)
	view: ui.Graph_View
	view.em = em
	mine := ui.graph_node_rect(&view, &k.nodes[at])
	testing.expect_value(t, k.nodes[at].pos.x, before["k1"].x)
	for &gn, i in k.nodes {
		if i == at { continue }
		r := ui.graph_node_rect(&view, &gn)
		over := mine.min.x < r.max.x && r.min.x < mine.max.x && mine.min.y < r.max.y && r.min.y < mine.max.y
		testing.expectf(t, !over, "k3 %v over %s %v", mine, k.model.nodes[i].id, r)
	}
	swarm_free(app)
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
		testing.expectf(t, z >= SWARM_ZOOM_TIGHT - 0.001 && z <= 1.001, "a zoom that reads: %v", z)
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
		swarm_aligned(t, s)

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
			testing.expectf(t, !over, "the card over %q: %v, %v..%v", gn.title, tr, a, b)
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

// The node's body, aligned (swarm.md, "The node's body: aligned"): the title, the state line and the activity line at the
// same offsets from their node's top in every node, the body as tall as its content.
@(private = "file")
swarm_aligned :: proc(t: ^testing.T, s: ^session.Session) {
	em := ui.font_size()
	Offsets :: struct { title, state, act, below: f32 }
	first: Maybe(Offsets)
	seen := 0
	for i := 0; ; i += 1 {
		title := session.find(s, "swarm_title", i)
		if title == nil { break }
		node := title.parent != nil ? title.parent.parent : nil   // (the body, then the node)
		if node == nil { continue }
		state := session.find(s, "swarm_state", 0, node)
		act := session.find(s, "swarm_act", 0, node)
		if state == nil || act == nil { continue }
		o := Offsets{title.rect.min.y - node.rect.min.y, state.rect.min.y - node.rect.min.y, act.rect.min.y - node.rect.min.y, node.rect.max.y - act.rect.max.y}
		if f, ok := first.?; ok {
			testing.expectf(t, abs(o.title - f.title) <= 1 && abs(o.state - f.state) <= 1 && abs(o.act - f.act) <= 1, "node %d's parts at %v, the first's at %v", i, o, f)
		} else {
			first = o
		}
		// (under the activity, the widget's inset alone: no band of empty space)
		testing.expectf(t, o.below <= em * ui.SPACE_3 + 1, "node %d: %v px empty under its content", i, o.below)
		seen += 1
	}
	testing.expectf(t, seen >= 2, "nodes with a body in view: %d", seen)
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
		testing.expect(t, app.swarm.main && session.find(s, "swarm_main") != nil, "the main view")
		testing.expect(t, session.find(s, "chat") == nil, "the conversation is not built")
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
		testing.expect(t, !app.swarm.main && session.find(s, "chat") != nil, "Escape: the conversation")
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
