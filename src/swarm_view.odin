// The Swarm view (SWARM_VIEW): the tree of the session shown, its sub-agents, their jobs and what waits, as a live graph of the
// toolkit's (ui.node_graph), and under it the node selected or what runs. The model (swarm.odin) and the graph's nodes are made
// when what they come from changed, and kept; a frame draws them (src/md/features/swarm.md).
package tower

import "core:fmt"
import "core:hash"
import "core:math"
import "core:mem"
import "core:mem/virtual"
import "core:strings"
import "gt:host"
import "gt:ui"
import lucide "gt:lucide"
import i18n "gt:i18n"

// A node, in ems of the interface at the zoom 1 (graph units: ui.Graph_View.em): a card the panel's text reads in.
SWARM_NODE_W_EM  :: 17
SWARM_COL_GAP_EM :: 2.5   // between two columns: room for the links
SWARM_ROW_GAP_EM :: 1.2
SWARM_LINE_EM    :: 1.3   // a line of its title
SWARM_TITLE_EM   :: 2 * SWARM_LINE_EM + 0.1   // its title: two lines, its room held whatever its length (the layout counts it)
SWARM_STATE_EM   :: 1.5   // its lamp and its run time
SWARM_ACT_EM     :: 1.3   // its last activity
SWARM_BODY_EM    :: SWARM_TITLE_EM + 0.25 + SWARM_STATE_EM + SWARM_ACT_EM
SWARM_CARD_EM    :: 24    // the hover card at its widest, as the rail's
SWARM_CARD_H_EM  :: 8     // ... its height before it was ever measured
SWARM_TASK_RUNES :: 280   // what the card shows of a task
SWARM_MENU       :: "swarm_menu"
SWARM_FIT_MARGIN :: 24    // logical px around the tree when it opens
SWARM_ZOOM_LEAST :: 0.85  // the fit of the whole tree goes no smaller: under it a card's words read with effort
SWARM_ZOOM_TIGHT :: 0.8   // ... columns that tile the box, no smaller: one more column rather than zoom 1 with room over
// The graph's share of the panel's height; the detail under it takes the rest.
SWARM_GRAPH_LEAST :: 0.3
SWARM_GRAPH_MOST  :: 0.7

// What is made from the model, kept until one of its sources moves (swarm_sync).
Swarm_Kept :: struct {
	arena:    virtual.Arena,              // the model, the nodes, ports, links and index (made again at each make)
	model:    Swarm,
	made:     bool,
	at:       [9]u64,                     // what it was made at
	root:     string,                     // whose tree (owned)
	ids:      map[string]u64,             // a node's id in the graph, by its own: kept while the root is (keys owned)
	next_id:  u64,
	pos:      map[u64][2]f32,             // where each node is, graph units: kept while the root is (stable: swarm.md)
	nodes:    [dynamic]ui.Graph_Node,
	ports:    [dynamic]ui.Graph_Port,     // the nodes' inputs and outputs are slices of it
	links:    [dynamic]ui.Graph_Link,
	index:    map[u64]int,                // a graph node's model node
	heights:  []f32,                      // each node's height as the layout counts it, graph units
	lo, hi:   [2]f32,                     // the tree's bounds, graph units
	depths:   int,                        // its columns
	live:     [dynamic]int,               // the model's nodes that run or wait, in its order (the detail's list)
	em:       f32,                        // the em it was made at (the header asks with it: a view's window may differ)
	look:     Swarm_Look,                 // the colours it was made with
	computed: int,                        // times it was made (tests)
}

// The theme's colours a node takes: the session shown's header, a waiting one's, the others'. Given by the build (a test makes
// the model with none); a theme changed makes the graph again. The others' is quiet: the theme's accent, every header's by
// default, would mark none.
Swarm_Look :: struct { shown, waits, rest: Color }

swarm_look :: proc() -> Swarm_Look { return {ui.hue(.Accent), ui.hue(.Yellow), ui.theme_color("faint text")} }

Swarm_Hover_At :: struct { mouse, offset: [2]f32, zoom: f32, made: int, card: [2]f32 }

// The panel's state: whether it is open (the program's state is the truth: views.md), the graph's view, what the person chose.
Swarm_View :: struct {
	open:     bool,
	built:    bool,               // its view was built in this frame (build_ui clears it first)
	kept:     Swarm_Kept,
	view:     ui.Graph_View,
	selected: [dynamic]u64,
	fit_due:  bool,               // fit the view to the nodes at its next build (it opened, or the root changed)
	fit_w:    f32,                // the graph box's width at the last build while a fit waits (frame px)
	graph_h:  f32,                // the graph's height that shows the tree at its zoom, logical px (0: not known yet)
	minimap:  bool,               // shown: the tree does not fit the graph's box
	menu:     u64,                // the node of the menu open
	hover:    u64,                // the node under the pointer (0: none)
	hover_at: Swarm_Hover_At,     // what it and its card's place were found for: found again only when one of them moved
	card_top: f32,                // where the card goes (frame px): below its node, or above when below covers more
	card_x:   f32,
	card:     [2]f32,             // the card's size at its last build (frame px)
}

swarm_open :: proc(app: ^App) {
	app.swarm.open = true
	app.swarm.fit_due = true
	ui.view_open(&app.program_views, SWARM_VIEW, app, owner = &app.state)   // (one open comes forward: its tab in front)
	host.host_settle(&app.window)
}

swarm_close :: proc(app: ^App) {
	app.swarm.open = false
	ui.view_close(&app.program_views, SWARM_VIEW)
	host.host_settle(&app.window)
}

// Shown, hidden. (Open, but under another tab: it comes up.)
swarm_toggle :: proc(app: ^App) {
	switch {
	case !app.swarm.open: swarm_open(app)
	case !view_seen(app, SWARM_VIEW, app.swarm.built):
		ui.view_open(&app.program_views, SWARM_VIEW, app, owner = &app.state)
		host.host_settle(&app.window)
	case: swarm_close(app)
	}
}

////////////////////////////////
// Made on a change

// The model and the graph of the tree of the session shown, made again only when what they come from moved; `em` the
// interface's em in graph units.
swarm_sync :: proc(app: ^App, em: f32, look := Swarm_Look{}) -> ^Swarm_Kept {
	k := &app.swarm.kept
	c := &main_pane(app).chat
	root := swarm_root(app)
	at := [9]u64{hash.fnv64a(transmute([]u8)root), app.cx.sessions_ver, app.cx.marks_ver, c.children_ver, c.subs_seq, c.live_ver, app.activity.jobs_ver, c.gen, u64(transmute(u32)em)}
	if k.made && k.at == at && k.look == look { return k }
	if !k.made || root != k.root {
		// (another tree: its places start over, and the view fits it)
		delete(k.root)
		k.root = strings.clone(root)
		for key in k.ids { delete(key) }
		clear(&k.ids)
		clear(&k.pos)
		app.swarm.fit_due = true
		clear(&app.swarm.selected)
	}
	a := arena_renew(&k.arena)
	swarm_from_tower(app, &k.model, root, a)
	k.look = look
	swarm_graph(k, em, a)
	k.made, k.at, k.em = true, at, em
	k.computed += 1
	// (the graph's height follows the tree as it grows, at the zoom the person has)
	if !app.swarm.fit_due { app.swarm.graph_h = (k.hi.y - k.lo.y) * ui.graph_zoom(&app.swarm.view) + 2 * SWARM_FIT_MARGIN }
	return k
}

swarm_free :: proc(app: ^App) {
	k := &app.swarm.kept
	virtual.arena_destroy(&k.arena)
	delete(k.root)
	for key in k.ids { delete(key) }
	delete(k.ids)
	delete(k.pos)
	delete(app.swarm.selected)
	k^ = {}
}

// A node's height, graph units, by the toolkit's shape of a node (its header, its rows of ports, its body of fixed height).
@(private = "file")
swarm_node_h :: proc(rows: int, em: f32) -> f32 {
	return em * (1.9 + 0.3 + f32(rows) * 1.55 + 0.3 + SWARM_BODY_EM + 0.4)
}

// The graph's nodes, ports and links from the model; the new nodes placed, the others where they were.
@(private = "file")
swarm_graph :: proc(k: ^Swarm_Kept, em: f32, a: mem.Allocator) {
	sw := &k.model
	n := len(sw.nodes)
	k.nodes = make([dynamic]ui.Graph_Node, 0, n, a)
	k.ports = make([dynamic]ui.Graph_Port, 0, n * 4, a)   // (all of them first: the nodes' slices point into it, it must not grow)
	k.links = make([dynamic]ui.Graph_Link, 0, len(sw.edges), a)
	k.index = make(map[u64]int, n, a)
	k.heights = make([]f32, n, a)
	k.live = make([dynamic]int, a)
	outs := make([]bit_set[Swarm_Edge_Kind], n, context.temp_allocator)
	for e in sw.edges { outs[e.from] += {e.kind} }
	gid := make([]u64, n, context.temp_allocator)
	rows := make([]int, n, context.temp_allocator)
	for &sn, i in sw.nodes {
		id, known := k.ids[sn.id]
		if !known {
			k.next_id += 1
			id = k.next_id
			k.ids[strings.clone(sn.id)] = id
		}
		gid[i] = id
		rows[i] = max(sn.parent >= 0 ? 1 : 0, card(outs[i]))
		k.heights[i] = swarm_node_h(rows[i], em)
		if swarm_live(sn.state) { append(&k.live, i) }
	}
	swarm_place(k, gid, rows, em)
	for &sn, i in sw.nodes {
		first := len(k.ports)
		if sn.parent >= 0 { append(&k.ports, ui.Graph_Port{id = 0, kind = u8(sn.edge), side = .In}) }
		middle := len(k.ports)
		for e in Swarm_Edge_Kind { if e in outs[i] { append(&k.ports, ui.Graph_Port{id = 1 + u32(e), kind = u8(e), side = .Out}) } }
		// (the header says what it is; the title, on two lines, is the body's: the widget's header has one)
		head := swarm_subtitle(&sn, a)
		if head == "" { head = swarm_kind_word(sn.kind) }
		append(&k.nodes, ui.Graph_Node{
			id = gid[i], title = head, icon = swarm_icon(sn.kind),
			color = sn.shown ? k.look.shown : sn.state == .Waiting ? k.look.waits : k.look.rest,
			pos = k.pos[gid[i]], width = em * SWARM_NODE_W_EM,
			inputs = k.ports[first:middle], outputs = k.ports[middle:len(k.ports)], state = swarm_graph_state(sn.state),
		})
		k.index[gid[i]] = i
	}
	for e in sw.edges { append(&k.links, ui.Graph_Link{gid[e.from], 1 + u32(e.kind), gid[e.to], 0}) }
	swarm_bounds(k)
}

// The tree's bounds and its columns, from the places (made again when a node moves).
@(private = "file")
swarm_bounds :: proc(k: ^Swarm_Kept) {
	k.lo, k.hi, k.depths = {}, {}, 0
	for &gn, i in k.nodes {
		lo, hi := gn.pos, gn.pos + {gn.width, k.heights[i]}
		if i == 0 { k.lo, k.hi = lo, hi } else { k.lo, k.hi = {min(k.lo.x, lo.x), min(k.lo.y, lo.y)}, {max(k.hi.x, hi.x), max(k.hi.y, hi.y)} }
		k.depths = max(k.depths, k.model.nodes[i].depth + 1)
	}
}

// What the widget draws of a state: the body's lamp says it (swarm_body); the widget adds the red of a failure and the fade of
// a stop, and draws no second lamp.
swarm_graph_state :: proc(s: Swarm_State) -> ui.Graph_Node_State {
	#partial switch s {
	case .Failed:    return .Failed
	case .Cancelled: return .Skipped
	}
	return .Idle
}

// A node's header: a session's agent and model, a job's or a wait's kind and where it runs.
@(private = "file")
swarm_subtitle :: proc(n: ^Swarm_Node, a: mem.Allocator) -> string {
	if n.kind != .Session && n.kind != .Subagent { return n.label }
	switch {
	case n.agent != "" && n.model != "": return strings.concatenate({n.agent, " · ", short_model(n.model)}, a)
	case n.agent != "":                  return n.agent
	}
	return short_model(n.model)
}

swarm_icon :: proc(k: Swarm_Kind) -> string {
	switch k {
	case .Session:  return lucide.MESSAGE_SQUARE
	case .Subagent: return lucide.BOT
	case .Shell:    return lucide.SQUARE_TERMINAL
	case .Script:   return lucide.FILE
	case .Image:    return lucide.IMAGE
	case .Video:    return lucide.FILM
	case .Wait:     return lucide.SHIELD
	}
	return ""
}

// Where the new nodes go (swarm.md, "The layout"). With no place known: a tidy tree, left to right by depth, a leaf a row, a
// node at its first child's row. After: a new node goes in its column under the lowest node there, never above its parent,
// and nothing that has a place moves.
@(private = "file")
swarm_place :: proc(k: ^Swarm_Kept, gid: []u64, rows: []int, em: f32) {
	sw := &k.model
	n := len(sw.nodes)
	col := em * (SWARM_NODE_W_EM + SWARM_COL_GAP_EM)
	gap := em * SWARM_ROW_GAP_EM
	if len(k.pos) == 0 {
		kids := make([][dynamic]int, n, context.temp_allocator)
		for &sn, i in sw.nodes { if sn.parent >= 0 { append(&kids[sn.parent], i) } }
		cursor: f32
		place :: proc(k: ^Swarm_Kept, i: int, kids: [][dynamic]int, gid: []u64, col, gap: f32, cursor: ^f32) {
			sn := &k.model.nodes[i]
			y := cursor^
			for kid, j in kids[i] {
				place(k, kid, kids, gid, col, gap, cursor)
				if j == 0 { y = k.pos[gid[kid]].y }
			}
			k.pos[gid[i]] = {f32(sn.depth) * col, y}
			cursor^ = max(cursor^, y + k.heights[i] + gap)
		}
		if n > 0 { place(k, 0, kids, gid, col, gap, &cursor) }
		return
	}
	// (the lowest of each column, of the nodes that have a place)
	bottom := make(map[int]f32, allocator = context.temp_allocator)
	for &sn, i in sw.nodes {
		p, has := k.pos[gid[i]]
		if !has { continue }
		bottom[sn.depth] = max(bottom[sn.depth] or_else 0, p.y + k.heights[i] + gap)
	}
	for &sn, i in sw.nodes {
		if gid[i] in k.pos { continue }
		y := bottom[sn.depth] or_else 0
		if sn.parent >= 0 { y = max(y, k.pos[gid[sn.parent]].y) }
		k.pos[gid[i]] = {f32(sn.depth) * col, y}
		bottom[sn.depth] = y + k.heights[i] + gap
	}
}

// The view at its opening (swarm.md, "The fit"), in a graph box `room` logical px wide. The whole tree when it reads at
// SWARM_ZOOM_LEAST or more (zoom 1 at most, centred across). Else whole columns that tile the box: `c` columns at the zoom that
// makes them its width, a half gutter at each side, so that the next column starts past the box's edge and none is cut; zoom 1
// at most. From the root's column, or from the first that runs when none of those runs. Returns the graph's height that shows
// those columns, logical px.
swarm_fit :: proc(view: ^ui.Graph_View, k: ^Swarm_Kept, room: f32) -> f32 {
	m := f32(SWARM_FIT_MARGIN)
	col := k.em * (SWARM_NODE_W_EM + SWARM_COL_GAP_EM)
	gutter := k.em * SWARM_COL_GAP_EM
	total := max(k.depths, 1)
	whole := f32(total) * col - gutter
	z := min(1, max(room - 2 * m, 1) / whole)
	cols, first := total, 0
	left := (room - whole * z) * 0.5
	if z < SWARM_ZOOM_LEAST {
		tile :: proc(room, col: f32, c: int) -> f32 { return room / (f32(c) * col) }
		cols = 1
		for c := 2; c < total && tile(room, col, c) >= SWARM_ZOOM_LEAST; c += 1 { cols = c }
		z = tile(room, col, cols)
		// (columns that fit at 1 with room over: one more, if that still reads)
		if z > 1 && cols < total && tile(room, col, cols + 1) >= SWARM_ZOOM_TIGHT { cols += 1; z = tile(room, col, cols) }
		z = min(z, 1)
		left = (room - f32(cols) * col * z) * 0.5 + gutter * z * 0.5
		// (what runs, in view: the root's columns unless none of what runs is in them)
		seen, nearest := len(k.live) == 0, -1
		for i in k.live {
			d := k.model.nodes[i].depth
			if d < cols { seen = true }
			if nearest < 0 || d < nearest { nearest = d }
		}
		if !seen { first = min(nearest, total - cols) }
		// (zoom 1 with room over: the last column shown ends half a gutter from the box's right edge, the next starts past
		// it, the room over goes left of the first; from the root's column nothing is there. From a deeper one, the column
		// before may show its edge)
		if z == 1 && first == 0 { left = room - f32(cols) * col + gutter * 0.5 }
	}
	top := max(f32)
	bottom := -max(f32)
	for &gn, i in k.nodes {
		d := k.model.nodes[i].depth
		if d < first || d >= first + cols { continue }
		top, bottom = min(top, gn.pos.y), max(bottom, gn.pos.y + k.heights[i])
	}
	if top > bottom { top, bottom = 0, 0 }
	view.zoom, view.zoom_to = z, 0
	view.offset = {left - f32(first) * col * z, m - top * z}
	return (bottom - top) * z + 2 * m
}

////////////////////////////////
// The view

// The header's tool: the panel, while the tree has more than the session (features/bars.md).
swarm_tool :: proc(app: ^App, pane: ^Chat_Pane) {
	if pane != main_pane(app) || pane.chat.id == "" { return }
	k := &app.swarm.kept
	k = swarm_sync(app, k.made ? k.em : ui.font_size() / max(ui.scale(), 0.01), swarm_look())
	if len(k.model.nodes) < 2 { return }
	if ui.toolbar_tool("swarm", {label = i18n.tr("Swarm"), icon = lucide.NETWORK, priority = 1, on = app.swarm.open, command = {id = "swarm.open"}}) { swarm_toggle(app) }
}

// The panel's view: the graph, as tall as the tree asks within its share, and under it the detail.
swarm_view :: proc(v: ^ui.View, app: ^App) {
	sv := &app.swarm
	sv.built = true
	em := ui.font_size()
	sc := max(ui.scale(), 0.01)
	k := swarm_sync(app, em / sc, swarm_look())
	if len(k.model.nodes) == 0 {
		ui.empty_state("swarm_empty", {icon = lucide.NETWORK, title = i18n.tr("No session shown"), note = i18n.tr("The sub-agents, jobs and requests of a session come here.")})
		return
	}
	if sv.fit_due && sv.view.size.x > 0 && abs(sv.view.size.x - sv.fit_w) < 0.5 {
		sv.graph_h = swarm_fit(&sv.view, k, sv.view.size.x / sc)
		sv.fit_due, sv.fit_w = false, 0
		animate(app)   // (the box takes its height at the next build)
	} else if sv.fit_due {
		// (the box's width as laid out, the same two builds in a row: a panel that opens glides to its width)
		sv.fit_w = sv.view.size.x
		animate(app)
	}
	// (the minimap while some of the tree is out of the box: two corners compared, by the last layout)
	if sv.view.size.x > 0 {
		a, b := ui.graph_to_screen(&sv.view, k.lo), ui.graph_to_screen(&sv.view, k.hi)
		o, s := sv.view.origin, sv.view.origin + sv.view.size
		sv.minimap = a.x < o.x - 1 || a.y < o.y - 1 || b.x > s.x + 1 || b.y > s.y + 1
	}
	room := ui.view_room(v).y
	h := sv.graph_h > 0 ? sv.graph_h * sc : room * SWARM_GRAPH_MOST
	h = clamp(h, room * SWARM_GRAPH_LEAST, room * SWARM_GRAPH_MOST)
	// (by Swarm_Edge_Kind: a child, a job, a wait)
	colors := [3]Color{ui.hue(.Accent), ui.hue(.Green), ui.hue(.Yellow)}
	ui.next({width = ui.fill(), height = ui.px(math.round(h))})
	events := ui.node_graph("###swarm_graph", &sv.view, k.nodes[:], k.links[:], sv.selected[:], {
		user = app, kind_colors = colors[:], icon_font = app.icons, minimap = sv.minimap, body = swarm_body,
		can_link = proc(_: rawptr, _: ui.Graph_Link) -> bool { return false },   // (a view of what runs: no link is drawn by hand)
	})
	for e in events {
		#partial switch x in e {
		case ui.Graph_Moved:
			// (a place the person gives is kept: the layout places only new nodes)
			for id in x.nodes {
				if i, ok := k.index[id]; ok { k.nodes[i].pos += x.delta; k.pos[id] = k.nodes[i].pos }
			}
			swarm_bounds(k)
		case ui.Graph_Selected:
			clear(&sv.selected)
			append(&sv.selected, ..x.nodes)
		case ui.Graph_Opened:
			swarm_act_open(app, x.node)
		case ui.Graph_Context:
			if x.node != 0 {
				sv.menu = x.node
				ui.menu_open(SWARM_MENU, ui.mouse_pos())
			}
		}
	}
	if ui.focus_key() == sv.view.key && len(sv.selected) == 1 && ui.key_press(.Return) { swarm_act_open(app, sv.selected[0]) }
	swarm_hover(app, k, em)
	swarm_detail(app, k, em)
}

// A node's body: its title on two lines at most, its lamp and its run time, its last activity. Built only for the nodes in
// view, at the graph's zoom (`em`); each part holds its height, so that the layout's count of it is right.
@(private = "file")
swarm_body :: proc(user: rawptr, node: u64, em: f32) {
	app := (^App)(user)
	k := &app.swarm.kept
	i, ok := k.index[node]
	if !ok { return }
	n := &k.model.nodes[i]
	title := n.title != "" ? n.title : i18n.tr("Untitled")
	ui.next({width = ui.fill(), height = ui.px(math.round(em * SWARM_TITLE_EM)), axis = .Y})
	if ui.parent(ui.build_box({.Clip}, "###swarm_title")) {
		ui.next({width = ui.fill(), font = ui.styled_face(app.font, true, false), fg = ui.theme_color("bright text"), text_pad = 0})
		ui.rich_paragraph("###t", {{text = title}}, max_lines = 2, line_height = math.round(em * SWARM_LINE_EM), selectable = false)
	}
	ui.space(0.25)
	ui.next({width = ui.fill(), height = ui.px(math.round(em * SWARM_STATE_EM)), axis = .X, cross = .Center})
	if ui.parent(ui.build_box({}, "###swarm_state")) {
		swarm_lamp(n, math.round(em * 0.8))
		ui.space(ui.SPACE_2)
		ui.next({width = ui.fill(), height = ui.fill(), fg = ui.theme_color("weak text"), font_size = math.round(em * FS_SMALL), text_pad = 0})
		ui.build_box({.Draw_Text}, fmt.tprintf("%s###w", label_safe(swarm_state_words(n))))
	}
	ui.next({width = ui.fill(), height = ui.px(math.round(em * SWARM_ACT_EM)), fg = ui.theme_color("faint text"), font_size = math.round(em * FS_CAPTION), text_pad = 0})
	ui.build_box({.Draw_Text}, fmt.tprintf("%s###swarm_act", label_safe(n.activity)))
}

// A node's lamp: what runs breathes yellow, what waits breathes in the accent (the hue of a wait elsewhere); what ended, its
// sign (state_mark).
@(private = "file")
swarm_lamp :: proc(n: ^Swarm_Node, size: f32) {
	switch n.state {
	case .Waiting:
		lamp("###lamp", ui.hue(.Accent), 1, pulse = true, size = size)
		animate(the_app)
	case .Running:   state_mark("###lamp", .Running, size)
	case .Done:      state_mark("###lamp", .Done, size)
	case .Failed:    state_mark("###lamp", .Failed, size)
	case .Cancelled: state_mark("###lamp", .Cancelled, size)
	}
}

// The node under the pointer, found again only when the pointer, the view or the graph moved; its card at once (as the
// rail's), under the node or over it, whichever covers fewer of the others, never on the pointer (which is on the node).
@(private = "file")
swarm_hover :: proc(app: ^App, k: ^Swarm_Kept, em: f32) {
	sv := &app.swarm
	area := ui.box_from_key(sv.view.key)
	if area == nil || !ui.pointer_on(area) || sv.view.gesture != nil || ui.menu_is_open(SWARM_MENU) {
		sv.hover = 0
		sv.hover_at.made = -1
		return
	}
	m := ui.mouse_pos()
	card := sv.card != {} ? sv.card : [2]f32{em * SWARM_CARD_EM, em * SWARM_CARD_H_EM}
	at := Swarm_Hover_At{m, sv.view.offset, sv.view.zoom, k.computed, card}
	if at != sv.hover_at {
		sv.hover_at = at
		sv.hover = 0
		p := ui.graph_from_screen(&sv.view, m)
		for &gn in k.nodes {
			r := ui.graph_node_rect(&sv.view, &gn)
			if p.x >= r.min.x && p.x < r.max.x && p.y >= r.min.y && p.y < r.max.y { sv.hover = gn.id }
		}
		if sv.hover != 0 { swarm_card_place(app, k, card, em) }
	}
	if sv.hover == 0 { return }
	i, ok := k.index[sv.hover]
	if !ok { return }
	// (the toolkit's card beside a box: a box whose right edge is the card's left less its gap, whose middle is the card's)
	gap := em * 0.5
	mid := sv.card_top + card.y * 0.5
	if ui.tooltip_beside({{sv.card_x - gap - 1, mid}, {sv.card_x - gap, mid}}) { swarm_card(app, k, i, em) }
}

// Where the hovered node's card goes: under it, over it, or beside it, whichever covers the least of the nodes in view.
@(private = "file")
swarm_card_place :: proc(app: ^App, k: ^Swarm_Kept, card: [2]f32, em: f32) {
	sv := &app.swarm
	gn := &k.nodes[k.index[sv.hover]]
	r := ui.graph_node_rect(&sv.view, gn)
	a, b := ui.graph_to_screen(&sv.view, r.min), ui.graph_to_screen(&sv.view, r.max)
	gap := em * 0.5
	win := built_state(app).window_size
	x := clamp(a.x, gap, max(win.x - card.x - gap, gap))
	// (how much of the nodes in view it covers; out of the window it cannot go)
	score :: proc(sv: ^Swarm_View, k: ^Swarm_Kept, self: u64, c: ui.Rect, win: [2]f32) -> f32 {
		n: f32 = c.min.y < 0 || c.max.y > win.y || c.min.x < 0 || c.max.x > win.x ? max(f32) * 0.5 : 0
		lo, hi := sv.view.origin, sv.view.origin + sv.view.size
		for &o in k.nodes {
			if o.id == self { continue }
			q := ui.graph_node_rect(&sv.view, &o)
			oa, ob := ui.graph_to_screen(&sv.view, q.min), ui.graph_to_screen(&sv.view, q.max)
			if ob.x <= lo.x || oa.x >= hi.x || ob.y <= lo.y || oa.y >= hi.y { continue }
			n += max(min(c.max.x, ob.x) - max(c.min.x, oa.x), 0) * max(min(c.max.y, ob.y) - max(c.min.y, oa.y), 0)
		}
		return n
	}
	// (under, over, then beside, at its top or its bottom: a node between its siblings has them under and over it, and its
	// parent's column or its children's beside)
	places := [6]ui.Rect{
		{{x, b.y + gap}, {x + card.x, b.y + gap + card.y}},
		{{x, a.y - gap - card.y}, {x + card.x, a.y - gap}},
		{{a.x - gap - card.x, b.y - card.y}, {a.x - gap, b.y}},
		{{a.x - gap - card.x, a.y}, {a.x - gap, a.y + card.y}},
		{{b.x + gap, b.y - card.y}, {b.x + gap + card.x, b.y}},
		{{b.x + gap, a.y}, {b.x + gap + card.x, a.y + card.y}},
	}
	best, least := 0, max(f32)
	for p, i in places {
		if n := score(sv, k, sv.hover, p, win); n < least { best, least = i, n }
	}
	sv.card_x, sv.card_top = places[best].min.x, places[best].min.y
}

// The card of a node: what the node does not say. Its task, what it does now, its counts, what waits under it.
@(private = "file")
swarm_card :: proc(app: ^App, k: ^Swarm_Kept, i: int, em: f32) {
	n := &k.model.nodes[i]
	inner := math.round(em * (SWARM_CARD_EM - 2 * ui.SPACE_3))
	small := math.round(em * FS_SMALL)
	weak := ui.theme_color("weak text")
	face := ui.top_style().font
	if ui.style({text_pad = 0}) {
		ui.next({width = ui.children_sum(), height = ui.children_sum(), axis = .X})
		cb := ui.build_box({}, "###swarm_card")
		// (its size, as last laid out: where it goes is found with it)
		if sz := cb.rect.max - cb.rect.min; sz.x > 0 { app.swarm.card = sz }
		if ui.parent(cb) {
			ui.space(ui.SPACE_3)
			ui.next({width = ui.children_sum(), height = ui.children_sum(), axis = .Y})
			if ui.parent(ui.build_box({}, "###lines")) {
				ui.space(ui.SPACE_2)
				label :: proc(id, s: string, small: f32, weak: Color) {
					if ui.style({fg = weak, font_size = small}) { swarm_card_text(s, id) }
				}
				if n.task != "" {
					label("task_l", n.kind == .Shell ? i18n.tr("Command") : i18n.tr("Task"), small, weak)
					task := n.task
					if len(task) > SWARM_TASK_RUNES { task = fmt.tprintf("%s…", ellipsize(task, SWARM_TASK_RUNES)) }
					ui.next({width = ui.px(inner)})
					ui.paragraph(fmt.tprintf("%s###task", label_safe(task)), selectable = false)
					ui.space(ui.SPACE_2)
				}
				if n.activity != "" {
					label("now_l", i18n.tr("Now"), small, weak)
					swarm_card_text(ui.elide(face, ui.font_size(), n.activity, inner), "now")
					ui.space(ui.SPACE_2)
				}
				if counts := swarm_counts(n); counts != "" {
					if ui.style({fg = weak, font_size = small}) { swarm_card_text(counts, "counts") }
					ui.space(ui.SPACE_2)
				}
				for j in i + 1 ..= i + n.waits {
					if j >= len(k.model.nodes) { break }
					w := &k.model.nodes[j]
					ui.next({width = ui.children_sum(), height = ui.children_sum(), axis = .X, cross = .Center})
					if ui.parent(ui.build_box({}, fmt.tprintf("###wait%d", j))) {
						glyph(lucide.SHIELD, ui.hue(.Yellow), math.round(em * ICON_SMALL), math.round(em * 1.1))
						ui.space(ui.SPACE_1)
						swarm_card_text(ui.elide(face, ui.font_size(), w.title, inner - em * 1.4), "wait")
					}
					ui.space(ui.SPACE_1)
				}
				if n.task == "" && n.activity == "" && swarm_counts(n) == "" && n.waits == 0 {
					label("none", swarm_state_words(n), small, weak)
				}
				ui.space(ui.SPACE_1)
			}
			ui.space(ui.SPACE_3)
		}
	}
}

// A line of the card, as wide as its text.
@(private = "file")
swarm_card_text :: proc(text, id: string) {
	ui.next({width = ui.text_size(), height = ui.text_size()})
	ui.build_box({.Draw_Text, .No_Text_Trunc}, fmt.tprintf("%s###%s", label_safe(text), id))
}

// Its tool calls, tokens and cost, those known ("" none).
@(private = "file")
swarm_counts :: proc(n: ^Swarm_Node) -> string {
	parts := make([dynamic]string, 0, 3, context.temp_allocator)
	if n.tools > 0 { append(&parts, fmt.tprintf(i18n.tr(n.tools, "%d tool call", "%d tool calls"), n.tools)) }
	if n.tokens_in + n.tokens_out > 0 { append(&parts, fmt.tprintf(i18n.tr("%s in · %s out"), kfmt(n.tokens_in), kfmt(n.tokens_out))) }
	if n.cost > 0 { append(&parts, dollars(n.cost)) }
	return strings.join(parts[:], " · ", context.temp_allocator)
}

// A state in words, with how long.
@(private = "file")
swarm_state_words :: proc(n: ^Swarm_Node) -> string {
	word: string
	switch n.state {
	case .Running:   word = i18n.tr("Running")
	case .Waiting:   word = i18n.tr("Waits for you")
	case .Done:      word = i18n.tr("Done")
	case .Failed:    word = i18n.tr("Failed")
	case .Cancelled: word = i18n.tr("Stopped")
	}
	if n.started > 0 { return fmt.tprintf("%s · %s", word, duration_text(n.started, n.ended > 0 ? n.ended : now_epoch_ms())) }
	return word
}

// Under the graph: the node selected, its state and what it said (a report, an output's tail, a request's words); with none,
// what runs and waits now, a row each, a click selects it.
@(private = "file")
swarm_detail :: proc(app: ^App, k: ^Swarm_Kept, em: f32) {
	sv := &app.swarm
	edge_line("###swarm_detail_edge")
	ui.next({width = ui.fill(), height = ui.fill(), axis = .Y})
	// (its rows in the block of ui.parent: its end is deferred to that block's)
	if ui.parent(ui.build_box({}, "###swarm_detail")) {
		ui.space(ui.SPACE_3)
		if len(sv.selected) == 1 && sv.selected[0] in k.index {
			swarm_detail_node(app, &k.model.nodes[k.index[sv.selected[0]]], em)
		} else {
			swarm_running(app, k, em)
		}
	}
}

// What runs and waits now, a row each; a click selects it.
@(private = "file")
swarm_running :: proc(app: ^App, k: ^Swarm_Kept, em: f32) {
	sv := &app.swarm
	section_label("swarm_running", i18n.tr("Running now"), em)
	ui.space(ui.SPACE_1)
	if len(k.live) == 0 {
		ui.next({width = ui.fill(), height = ui.children_sum(), axis = .X})
		if ui.parent(ui.build_box({}, "###swarm_none")) {
			ui.space(ui.PAGE_MARGIN)
			text("t", i18n.tr("Nothing runs now."), ui.theme_color("faint text"), ui.Style_Mod{font_size = math.round(em * FS_NOTE), height = ui.px(math.round(em * 1.3))})
		}
		return
	}
	ui.next({width = ui.fill(), height = ui.fill()})
	if ui.scroll_y("###swarm_live") {
		for i in k.live {
			n := &k.model.nodes[i]
			ui.next({width = ui.fill(), height = ui.px(math.round(em * 2.6)), axis = .X, cross = .Center, cursor = .Hand})
			ui.a11y({role = .Button, name = n.title})
			b := ui.build_box({.Clickable}, fmt.tprintf("###swarm_live_%d", i))
			b.custom = row_hover_draw
			if ui.signal(b).clicked {
				clear(&sv.selected)
				for id, j in k.index { if j == i { append(&sv.selected, id) } }
			}
			if ui.parent(b) {
				ui.space(ui.PAGE_MARGIN)
				swarm_lamp(n, math.round(em * 0.8))
				ui.space(ui.SPACE_2)
				ui.next({width = ui.fill(), height = ui.children_sum(), axis = .Y})
				if ui.column() {
					text("n", n.title, ui.theme_color("text"), ui.Style_Mod{font_size = math.round(em * FS_NOTE), height = ui.px(math.round(em * 1.3))}, ui.fill())
					text("w", n.activity != "" ? n.activity : swarm_subtitle(n, context.temp_allocator), ui.theme_color("faint text"), ui.Style_Mod{font_size = math.round(em * FS_CAPTION), height = ui.px(math.round(em * 1.1))}, ui.fill())
				}
				ui.space(ui.SPACE_2)
				if n.started > 0 { text("d", duration_text(n.started, now_epoch_ms()), ui.theme_color("faint text"), ui.Style_Mod{font = app.mono, font_size = math.round(em * FS_CAPTION)}) }
				ui.space(ui.PAGE_MARGIN)
			}
		}
	}
}

// The detail of the node selected: its title, its state, its report.
@(private = "file")
swarm_detail_node :: proc(app: ^App, n: ^Swarm_Node, em: f32) {
	ui.next({width = ui.fill(), height = ui.children_sum(), axis = .X, cross = .Center})
	if ui.parent(ui.build_box({}, "###swarm_detail_head")) {
		ui.space(ui.PAGE_MARGIN)
		glyph(swarm_icon(n.kind), ui.theme_color("weak text"), math.round(em * ICON_REGULAR))
		ui.space(ui.SPACE_2)
		text("title", n.title != "" ? n.title : i18n.tr("Untitled"), ui.theme_color("bright text"), ui.Style_Mod{font = ui.styled_face(app.font, true, false), height = ui.px(math.round(em * 1.5))}, ui.fill())
		ui.space(ui.PAGE_MARGIN)
	}
	ui.next({width = ui.fill(), height = ui.children_sum(), axis = .X, cross = .Center})
	if ui.parent(ui.build_box({}, "###swarm_detail_state")) {
		ui.space(ui.PAGE_MARGIN)
		swarm_lamp(n, math.round(em * 0.7))
		ui.space(ui.SPACE_2)
		text("state", swarm_state_words(n), ui.theme_color("weak text"), ui.Style_Mod{font_size = math.round(em * FS_SMALL), height = ui.px(math.round(em * 1.3))}, ui.fill())
		ui.space(ui.PAGE_MARGIN)
	}
	ui.space(ui.SPACE_2)
	ui.next({width = ui.fill(), height = ui.fill()})
	if ui.scroll_y("###swarm_report") {
		ui.next({width = ui.fill(), height = ui.children_sum(), axis = .X})
		if ui.parent(ui.build_box({}, "###swarm_report_row")) {
			ui.space(ui.PAGE_MARGIN)
			report := n.report
			if report == "" {
				switch {
				case n.kind == .Wait:     report = i18n.tr("Open its session to answer.")
				case swarm_live(n.state): report = i18n.tr("Its report comes when it ends.")
				case:                     report = i18n.tr("Its report is in its own session.")
				}
			}
			// (an output in the mono face; the rest in the panel's)
			ui.next({width = ui.fill(), font = report == n.report && n.kind == .Shell ? app.mono : ui.top_style().font, font_size = math.round(em * FS_NOTE)})
			ui.paragraph(fmt.tprintf("%s###swarm_report_text", label_safe(report)))
			ui.space(ui.PAGE_MARGIN)
		}
		ui.space(ui.SPACE_2)
	}
}

////////////////////////////////
// What a node does

// A double click or Enter: a session opens in the main view (Back returns), a shell's output opens, a wait opens its session.
swarm_act_open :: proc(app: ^App, node: u64) {
	k := &app.swarm.kept
	i, ok := k.index[node]
	if !ok { return }
	n := &k.model.nodes[i]
	#partial switch n.kind {
	case .Session, .Subagent: if !n.shown { drill_down(app, n.id) }
	case .Shell:              output_view_open_shell(app, n.id, n.task, app.activity.dir)
	case .Wait:
		if p := &k.model.nodes[n.parent]; !p.shown { drill_down(app, p.id) }
	}
}

// Its menu (a right click): the acts that exist already, for what it is. Built at the end of its window's build
// (window_overlays), over all the window holds: built in the panel, it would be a part of the panel's column.
swarm_menu :: proc(app: ^App, em: f32) {
	if !ui.menu_is_open(SWARM_MENU) { return }
	// (its rows in the block of ui.menu: its end is deferred to that block's)
	if ui.menu(SWARM_MENU, em * 18) {
		k := &app.swarm.kept
		if i, ok := k.index[app.swarm.menu]; ok {
			swarm_menu_items(app, &k.model.nodes[i], &k.model)
		} else {
			ui.menu_close()
		}
	}
}

@(private = "file")
swarm_menu_items :: proc(app: ^App, n: ^Swarm_Node, model: ^Swarm) {
	live := swarm_live(n.state)
	switch n.kind {
	case .Session, .Subagent:
		if !n.shown && ui.menu_item(i18n.tr("Open"), icon = lucide.ARROW_RIGHT).clicked { drill_down(app, n.id) }
		if ui.menu_item(i18n.tr("Open in a pane"), icon = lucide.MESSAGE_CIRCLE).clicked { btw_open(app, n.id) }
		if live {
			if ui.menu_item(i18n.tr("Push the running command to the background"), icon = lucide.SEND_TO_BACK).clicked { background_session(app, n.id) }
			if ui.menu_item(i18n.tr("Stop"), icon = lucide.SQUARE).clicked { interrupt_session(app, n.id) }
		}
	case .Shell:
		if ui.menu_item(i18n.tr("Show the output"), icon = lucide.SQUARE_TERMINAL).clicked { output_view_open_shell(app, n.id, n.task, app.activity.dir) }
		if live && ui.menu_item(i18n.tr("Stop"), icon = lucide.SQUARE).clicked {
			q := location_query(app.activity.dir)
			request(app, .Action, "DELETE", fmt.tprintf("/api/shell/%s%s%s", n.id, q != "" ? "?" : "", q), tag = n.id)
			activity_poke(app)
		}
	case .Script, .Image, .Video:
		if live && ui.menu_item(i18n.tr("Stop"), icon = lucide.SQUARE).clicked {
			request(app, .Action, "POST", fmt.tprintf("/api/experimental/job/%s/cancel", n.id), tag = n.id)
			activity_poke(app)
		}
	case .Wait:
		for &p in app.permissions {
			if p.id != n.id { continue }
			if ui.menu_item(i18n.tr("Allow once"), icon = lucide.CHECK, disabled = p.replying).clicked { reply_permission(app, &p, "once") }
			if ui.menu_item(i18n.tr("Reject"), icon = lucide.X, disabled = p.replying).clicked { reply_permission(app, &p, "reject") }
		}
		if s := &model.nodes[n.parent]; !s.shown && ui.menu_item(i18n.tr("Answer in its session"), icon = lucide.ARROW_RIGHT).clicked { drill_down(app, s.id) }
	}
	ui.menu_separator()
	if ui.menu_item(i18n.tr("Copy the ID"), icon = lucide.HASH).clicked { clip_set(n.id) }
}
