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
SWARM_SIB_GAP_EM :: 1.5   // Down and Up: between two siblings
SWARM_LEVEL_GAP_EM :: 2.5 // Down and Up: between two depths, room for the links between the bottom and top ports
SWARM_ANIM_MS    :: 260   // a change of layout: the nodes move to their new places
SWARM_BAR_EM     :: 2.4   // the view's bar: the layout, Hide finished
SWARM_GRID_MARGIN :: 1.25 // Auto: the grid shows this many times the nodes of the best tree, or the tree is kept
SWARM_STATE_EM   :: 1.5   // its lamp and its run time
SWARM_ACT_EM     :: 1.3   // its last activity
SWARM_BODY_EM    :: SWARM_STATE_EM + SWARM_ACT_EM
// The widget's header with a title of two lines and a subtitle, its pads (gui_toolkit node_graph.odin: GRAPH_HEADER_SUB_EM,
// GRAPH_TITLE_LINE_EM, GRAPH_PAD_EM): the most a node's header takes, which the layouts count for every node.
SWARM_HEADER_EM  :: 2.9 + 1.25
SWARM_PAD_EM     :: 0.55
// The body's inset under the header and over the card's end, the same both ways (swarm.md, "The node's body: aligned"): the
// widget leaves half a pad above and below the body (node_graph.odin GRAPH_BODY_GAP_PAD); the body adds the rest.
SWARM_INSET_EM   :: ui.SPACE_2
SWARM_TOP_ADD_EM :: SWARM_INSET_EM - SWARM_PAD_EM * 0.5
SWARM_END_ADD_EM :: SWARM_INSET_EM - SWARM_PAD_EM * 0.5
SWARM_CARD_EM    :: 24    // the hover card at its widest, as the rail's
SWARM_CARD_H_EM  :: 8     // ... its height before it was ever measured
SWARM_TASK_RUNES :: 280   // what the card shows of a task
SWARM_MENU       :: "swarm_menu"
SWARM_FIT_MARGIN :: 24    // logical px around the tree when it opens
SWARM_ZOOM_LEAST :: 0.85  // the fit of the whole tree goes no smaller: under it a card's words read with effort
// The session pane: its share of the room when it first opens, its least sizes (side, bottom, overlap drawer).
SWARM_PANE_SHARE       :: 0.45
SWARM_PANE_LEAST_EM    :: 8
SWARM_SIDE_SHARE       :: 0.38
SWARM_SIDE_LEAST_EM    :: 18
SWARM_GRAPH_MIN_EM     :: 16
SWARM_MINI_BAR_EM      :: 2.1
SWARM_DRAWER_SHADOW_PX :: 10

// What is made from the model, kept until one of its sources moves (swarm_sync).
Swarm_Kept :: struct {
	arena:    virtual.Arena,              // the model, the nodes, ports, links and index (made again at each make)
	model:    Swarm,                      // the nodes shown (hide finished left the others out)
	made:     bool,
	at:       Swarm_At,                   // what it was made at
	root:     string,                     // whose tree (owned)
	ids:        map[string]u64,           // a node's id in the graph, by its own: kept while the root is (keys owned)
	next_id:    u64,
	pos:        map[u64][2]f32,           // where each node is now, graph units (a move starts from there)
	manual_pos: map[string][2]f32,        // saved coordinates per nodeID in Manual layout (keys owned; kept while the root is)
	manual_dir: ui.Graph_Direction,       // port direction kept when entering Manual so links do not jump
	manual_up:  bool,                     // reversed child->parent links kept when entering Manual from Up
	from:     map[u64][2]f32,             // ... and where it was before the last layout, while it moves
	to:       [][2]f32,                   // the last layout's places, by node (arena)
	moving:   bool,                       // the nodes move to their new places
	move_ms:  f64,                        // ... since then (ui.now_ms)
	nodes:    [dynamic]ui.Graph_Node,
	ports:    [dynamic]ui.Graph_Port,     // the nodes' inputs and outputs are slices of it
	links:    [dynamic]ui.Graph_Link,
	index:    map[u64]int,                // a graph node's model node
	heights:  []f32,                      // each node's height as the layout counts it, graph units
	lo, hi:   [2]f32,                     // the tree's bounds, graph units
	depths:   int,                        // its depths
	live:     [dynamic]int,               // the model's nodes that run or wait, in its order (the list under the graph)
	layout:   Swarm_Layout,               // the layout made (Auto's choice)
	direction: ui.Graph_Direction,        // its ports: on the sides, or the top and the bottom (Down, Up)
	looks:    [dynamic]ui.Graph_Link_Look, // by link: its kind's (arena)
	hidden:   int,                        // the nodes hide finished left out
	next_hide: f64,                       // when the next node kept for its recent end passes its time (epoch ms; 0: none)
	em:       f32,                        // the em it was made at (the header asks with it: a view's window may differ)
	look:     Swarm_Look,                 // the colours it was made with
	computed: int,                        // times it was made (tests)
	renewed_drawn: int,                   // made again in the build that drew the graph from the last make (tests: must stay 0)
	deferred: int,                        // makes put off to the next build for that reason (tests)
}

// What the model and its layout are made from: when one of these moves, they are made again.
Swarm_At :: struct {
	root:                                     u64,
	sessions, marks, children, subs, live, jobs, gen: u64,
	em:                                       f32,
	look:                                     Swarm_Look,
	layout:                                   Swarm_Layout,   // the person's choice
	level:                                    Swarm_Level,
	hide:                                     bool,
	hide_min:                                 int,
	room:                                     [2]f32,         // the graph's place, logical px, by 8
	sel, read:                                u64,            // the selection, the results read
}

// What the swarm shows (swarm.md, "Levels"): the agents and what waits on them, or the jobs too.
Swarm_Level :: enum u8 { Agents, Jobs }

SWARM_LEVEL_WORDS := [Swarm_Level]string{.Agents = "agents", .Jobs = "jobs"}

swarm_level_of :: proc(word: string) -> Swarm_Level { return word == "jobs" ? .Jobs : .Agents }

// The layouts (swarm.md, "The layouts"). Auto is a choice, never a layout made.
Swarm_Layout :: enum u8 { Auto, Right, Down, Up, Radial, Grid, Manual }

SWARM_LAYOUT_WORDS := [Swarm_Layout]string{.Auto = "auto", .Right = "right", .Down = "down", .Up = "up", .Radial = "radial", .Grid = "grid", .Manual = "manual"}

swarm_layout_of :: proc(word: string) -> Swarm_Layout {
	for w, l in SWARM_LAYOUT_WORDS { if w == word { return l } }
	return .Auto
}

swarm_layout_label :: proc(l: Swarm_Layout) -> string {
	switch l {
	case .Auto:   return i18n.tr("Auto")
	case .Right:  return i18n.tr("Right")
	case .Down:   return i18n.tr("Down")
	case .Up:     return i18n.tr("Up")
	case .Radial: return i18n.tr("Radial")
	case .Grid:   return i18n.tr("Grid")
	case .Manual: return i18n.tr("Manual")
	}
	return ""
}

swarm_layout_icon :: proc(l: Swarm_Layout) -> string {
	switch l {
	case .Auto:   return lucide.LAYOUT_DASHBOARD
	case .Right:  return lucide.LAYOUT_ARROW_RIGHT
	case .Down:   return lucide.LAYOUT_ARROW_DOWN
	case .Up:     return lucide.ARROW_UP
	case .Radial: return lucide.ORBIT
	case .Grid:   return lucide.LAYOUT_GRID
	case .Manual: return lucide.MOVE
	}
	return ""
}

// Where the focused agent's session pane sits relative to the graph (swarm.md, "Working from the swarm").
Swarm_Pane_Mode :: enum u8 { Side, Bottom, Overlap }

SWARM_PANE_MODE_WORDS := [Swarm_Pane_Mode]string{.Side = "side", .Bottom = "bottom", .Overlap = "overlap"}

swarm_pane_mode_of :: proc(word: string) -> Swarm_Pane_Mode {
	for w, m in SWARM_PANE_MODE_WORDS { if w == word { return m } }
	return .Side
}

swarm_pane_mode_label :: proc(m: Swarm_Pane_Mode) -> string {
	switch m {
	case .Side:    return i18n.tr("Side by side")
	case .Bottom:  return i18n.tr("Top and bottom")
	case .Overlap: return i18n.tr("Overlay drawer")
	}
	return ""
}

swarm_pane_mode_icon :: proc(m: Swarm_Pane_Mode) -> string {
	switch m {
	case .Side:    return lucide.PANEL_RIGHT
	case .Bottom:  return lucide.PANEL_BOTTOM
	case .Overlap: return lucide.LAYERS_2
	}
	return ""
}

// One node move for swarm_move_nodes (graph units, keyed by nodeID).
Swarm_Node_Move :: struct {
	id:  string,
	pos: [2]f32,
}

// The theme's colours a node takes: the session shown's header, a waiting one's, the others'. Given by the build (a test makes
// the model with none); a theme changed makes the graph again. The others' is quiet: the theme's accent, every header's by
// default, would mark none.
Swarm_Look :: struct { shown, waits, rest: Color }

swarm_look :: proc() -> Swarm_Look { return {ui.hue(.Accent), ui.hue(.Yellow), ui.theme_color("faint text")} }

// The view as the last fit left it: a view still there was not moved by the person, and the next layout fits it again.
Swarm_Fit_At :: struct { offset: [2]f32, zoom: f32 }

// The panel's state: whether it is open (the program's state is the truth: views.md), the graph's view, what the person chose.
Swarm_View :: struct {
	open:     bool,
	built:    bool,               // its view was built in this frame (build_ui clears it first)
	kept:     Swarm_Kept,
	view:     ui.Graph_View,
	selected: [dynamic]u64,
	sel_ver:  u64,                // moves with the selection (hide finished keeps the node selected)
	level_parent: map[u64]u64,    // a job the level leaves out: its session (a selected job gives it its selection)
	drawn_state: ^ui.State,       // the window state and its build where the graph was last given the model's nodes
	drawn_build: u64,
	read:     map[string]bool,    // the jobs whose report or output was shown (keys owned): their result is read
	read_ver: u64,
	room:     [2]f32,             // the graph's box at the last layout, logical px (0: not laid out yet)
	fit_due:  bool,               // fit the view to the nodes at its next build
	fit:      Swarm_Fit_At,       // the view the last fit left (fitted: there was one)
	fitted:   bool,
	fit_w:    f32,                // the graph box's width at the last build while a fit waits (frame px)
	focus_due: bool,              // give the graph the keyboard at its next build (it became the main view)
	pane:     int,                // the slot of the pane under the graph (0: none)
	split:    ui.Pane,            // the pane's height (the toolkit's split)
	output:   string,             // the shell whose output shows under the graph (owned; "": none)
	minimap:  bool,               // shown: the tree does not fit the graph's box
	menu:     u64,                // the node of the menu open
	hover:    u64,                // the node under the pointer (0: none)
	corner:   ui.Corner,          // the minimap's: the one that covers the fewest nodes (swarm_minimap)
	corner_at: [3]f32,            // the view it was chosen for (offset, zoom), and the make (swarm_minimap)
	corner_of: int,
}

// In a panel (or where its view was put, but not the main zone): from the main zone it goes home.
swarm_open :: proc(app: ^App) {
	app.swarm.open = true
	if swarm_in_main(app) { ui.view_reattach(&app.program_views, SWARM_VIEW) } else { ui.view_open(&app.program_views, SWARM_VIEW, app, owner = &app.state) }   // (one open comes forward: its tab in front)
	host.host_settle(&app.window)
}

swarm_close :: proc(app: ^App) {
	app.swarm.open = false
	ui.view_close(&app.program_views, SWARM_VIEW)
	swarm_left(app)
	host.host_settle(&app.window)
}

// Whether the swarm's view is in the main zone (the toolkit's: in place of the conversation).
swarm_in_main :: proc(app: ^App) -> bool {
	id, _, ok := ui.views_main(&app.program_views)
	return ok && id == SWARM_VIEW
}

// The swarm takes the conversation's place (the toolkit's main zone: ui.view_show_main), the keyboard on the graph. Its view is
// one: from a panel it moves there.
swarm_main_on :: proc(app: ^App) {
	sv := &app.swarm
	ui.view_show_main(&app.program_views, SWARM_VIEW, app, owner = &app.state)
	sv.open, sv.focus_due = true, true
	host.host_settle(&app.window)
}

// Back to the conversation, its composer with the keyboard: the view closes, the content comes back; the graph's pan, zoom
// and selection stay for the next time.
swarm_main_off :: proc(app: ^App) {
	swarm_close(app)
	main_pane(app).composer.focus_next = true
}

swarm_main_toggle :: proc(app: ^App) { if swarm_in_main(app) { swarm_main_off(app) } else { swarm_main_on(app) } }

// The swarm is shown nowhere: its pane and its output go (they come back with the selection when it shows again).
swarm_left :: proc(app: ^App) {
	swarm_pane_close(app)
	swarm_output_release(app)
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

// The graph's place before it was ever laid out (a test, the header before the view): logical px.
SWARM_ROOM_DEFAULT :: [2]f32{1000, 600}

// The model and the graph of the tree of the session shown, made again only when what they come from moved; `em` the
// interface's em in graph units.
swarm_sync :: proc(app: ^App, em: f32, look := Swarm_Look{}) -> ^Swarm_Kept {
	sv := &app.swarm
	k := &sv.kept
	c := &main_pane(app).chat
	root := swarm_root(app)
	room := sv.room.x > 0 && sv.room.y > 0 ? sv.room : SWARM_ROOM_DEFAULT
	room = {math.round(room.x / 8) * 8, math.round(room.y / 8) * 8}
	// (in Manual mode, resizing the panel never changes node coordinates or triggers a rebuild)
	if app.prefs.swarm_layout == .Manual && k.made { room = k.at.room }
	at := Swarm_At{
		root = hash.fnv64a(transmute([]u8)root), sessions = app.cx.sessions_ver, marks = app.cx.marks_ver, children = c.children_ver,
		subs = c.subs_seq, live = c.live_ver, jobs = app.activity.jobs_ver, gen = c.gen, em = em, look = look,
		layout = app.prefs.swarm_layout, level = app.prefs.swarm_level, hide = app.prefs.swarm_hide, hide_min = app.prefs.swarm_hide_min, room = room,
		sel = sv.sel_ver, read = sv.read_ver,
	}
	// (a node kept for its recent end passes its time: the one comparison a frame makes)
	if k.made && k.at == at && (k.next_hide == 0 || now_epoch_ms() < k.next_hide) { return k }
	// (the graph drew this build from the last make: its node boxes name that make's strings, which the accessibility pass
	// reads at the build's end (gui_toolkit node_graph_draw.odin, the node's a11y_default with n.title and n.subtitle, not
	// copied). The make waits for the next build, which makes it before it draws: a click's selection, the header's
	// swarm_tool after the panel, never free them under it)
	st := built_state(app)
	if k.made && sv.drawn_state == st && sv.drawn_build == st.build_index {
		k.deferred += 1
		return k
	}
	if !k.made || root != k.root {
		// (another tree: its places start over, and the view fits it)
		delete(k.root)
		k.root = strings.clone(root)
		for key in k.ids { delete(key) }
		clear(&k.ids)
		clear(&k.pos)
		swarm_manual_clear(k)
		sv.fit_due, sv.fitted = true, false
		clear(&sv.selected)
		swarm_left(app)
	}
	if k.made && sv.drawn_state == st && sv.drawn_build == st.build_index { k.renewed_drawn += 1 }
	a := arena_renew(&k.arena)
	full: Swarm
	swarm_from_tower(app, &full, root, a)
	leveled := swarm_level_filter(app, &full, a)
	k.model, k.hidden, k.next_hide = swarm_visible(app, &leveled, a)
	k.look = look
	before := k.layout
	swarm_graph(k, em, room, app.prefs.swarm_layout, animations_on(app), a)
	k.made, k.at, k.em = true, at, em
	k.computed += 1
	// (a selected node the level left out: its parent is selected; swarm.md, "Levels")
	if len(sv.selected) == 1 && sv.selected[0] not_in k.index {
		if p, ok := sv.level_parent[sv.selected[0]]; ok && p in k.index { sv.selected[0] = p; sv.sel_ver += 1; at.sel = sv.sel_ver; k.at = at }
	}
	// (a view the person has not moved since the last fit is fitted to the new layout; theirs stays; Manual keeps the camera)
	if k.layout != .Manual && sv.fitted && !sv.fit_due && (sv.view.offset == sv.fit.offset && sv.view.zoom == sv.fit.zoom || k.layout != before) { sv.fit_due = true }
	return k
}

swarm_free :: proc(app: ^App) {
	swarm_left(app)
	sv := &app.swarm
	k := &sv.kept
	virtual.arena_destroy(&k.arena)
	delete(k.root)
	for key in k.ids { delete(key) }
	delete(k.ids)
	delete(k.pos)
	delete(k.from)
	swarm_manual_clear(k)
	delete(k.manual_pos)
	delete(sv.level_parent)
	sv.level_parent = {}
	delete(sv.selected)
	for key in sv.read { delete(key) }
	delete(sv.read)
	k^ = {}
	sv.selected, sv.read = {}, {}
}

@(private = "file")
swarm_manual_clear :: proc(k: ^Swarm_Kept) {
	for key in k.manual_pos { delete(key) }
	clear(&k.manual_pos)
}

@(private = "file")
swarm_manual_put :: proc(k: ^Swarm_Kept, id: string, pos: [2]f32) {
	if id == "" { return }
	if _, ok := k.manual_pos[id]; ok {
		k.manual_pos[id] = pos
	} else {
		k.manual_pos[strings.clone(id)] = pos
	}
}

// Transitions into .Manual from the current displayed positions: seeds manual_pos, keeps port direction, stops layout
// animation, and persists swarm.layout = "manual".
@(private = "file")
swarm_enter_manual :: proc(app: ^App) {
	k := &app.swarm.kept
	if k.layout != .Manual {
		swarm_manual_clear(k)
		if k.made {
			k.manual_dir = k.direction
			k.manual_up = k.layout == .Up
			for &sn, i in k.model.nodes {
				if i < len(k.nodes) { swarm_manual_put(k, sn.id, k.nodes[i].pos) }
			}
		}
		k.layout = .Manual
		k.moving = false
	}
	if app.prefs.swarm_layout != .Manual { pref_set(app, "swarm.layout", "manual") }
}

// Safe fallback em when called outside a UI build (e.g. MCP tool or unit test).
@(private = "file")
swarm_default_em :: proc(app: ^App) -> f32 {
	if app.swarm.kept.em > 0 { return app.swarm.kept.em }
	if app.prefs.font_size > 0 { return app.prefs.font_size }
	return 16
}

// Switches the swarm layout mode (for the bar menu, settings, and MCP tools). Entering Manual seeds manual_pos from the
// current displayed positions; leaving Manual runs and animates the new layout.
swarm_set_layout :: proc(app: ^App, layout: Swarm_Layout, fit := false) {
	if layout == .Manual {
		swarm_enter_manual(app)
	} else {
		pref_set(app, "swarm.layout", SWARM_LAYOUT_WORDS[layout])
	}
	if fit { app.swarm.fit_due = true }
}

// Places nodes at explicit graph coordinates, switching layout to Manual automatically. Rejects NaN/Inf coordinates.
// Returns the number of valid moves applied.
swarm_move_nodes :: proc(app: ^App, moves: []Swarm_Node_Move, fit := false) -> (applied: int) {
	valid := false
	for m in moves {
		if m.id != "" && !math.is_nan(m.pos.x) && !math.is_nan(m.pos.y) && !math.is_inf(m.pos.x, 0) && !math.is_inf(m.pos.y, 0) {
			valid = true
			break
		}
	}
	if !valid { return 0 }
	k := &app.swarm.kept
	if !k.made { k = swarm_sync(app, swarm_default_em(app), k.look) }
	swarm_enter_manual(app)
	for m in moves {
		if m.id == "" || math.is_nan(m.pos.x) || math.is_nan(m.pos.y) || math.is_inf(m.pos.x, 0) || math.is_inf(m.pos.y, 0) { continue }
		swarm_manual_put(k, m.id, m.pos)
		if gid, ok := k.ids[m.id]; ok {
			if i, iok := k.index[gid]; iok {
				k.nodes[i].pos = m.pos
				k.pos[gid] = m.pos
				k.to[i] = m.pos
			}
		}
		applied += 1
	}
	swarm_bounds(k)
	if fit { app.swarm.fit_due = true }
	return applied
}

// Switches the swarm session pane mode (Side, Bottom, Overlap) and persists swarm.pane_mode.
swarm_set_pane_mode :: proc(app: ^App, mode: Swarm_Pane_Mode) {
	pref_set(app, "swarm.pane_mode", SWARM_PANE_MODE_WORDS[mode])
}

// A job's result was shown (selected in the swarm, opened in the activity tray): read (swarm.md, "Hide finished").
swarm_mark_read :: proc(app: ^App, id: string) {
	sv := &app.swarm
	if id == "" || id in sv.read { return }
	sv.read[strings.clone(id)] = true
	sv.read_ver += 1
}

// What the bar's level shows (swarm.md, "Levels"): at Agents, the sessions and the sub-agents and what waits on them, a job
// no node but a count on its session (its running ones); at Agents and jobs, every node. Notes each job's parent, so that a
// job selected and left out gives its selection to it.
swarm_level_filter :: proc(app: ^App, full: ^Swarm, a: mem.Allocator) -> (out: Swarm) {
	if app.prefs.swarm_level == .Jobs { return full^ }
	sv := &app.swarm
	clear(&sv.level_parent)
	n := len(full.nodes)
	at := make([]int, n, context.temp_allocator)
	out.nodes = make([dynamic]Swarm_Node, 0, n, a)
	out.edges = make([dynamic]Swarm_Edge, 0, n, a)
	for &x, i in full.nodes {
		if x.edge == .Job && x.parent >= 0 {
			p := at[x.parent]
			if x.state == .Running { out.nodes[p].jobs += 1 }
			if gid, ok := sv.kept.ids[x.id]; ok { if pg, pok := sv.kept.ids[full.nodes[x.parent].id]; pok { sv.level_parent[gid] = pg } }
			continue
		}
		y := x
		if x.parent >= 0 { y.parent = at[x.parent] }
		at[i] = len(out.nodes)
		append(&out.nodes, y)
		if y.parent >= 0 { append(&out.edges, Swarm_Edge{y.parent, at[i], y.edge}) }
	}
	return
}

// The nodes "Hide finished" keeps (swarm.md): the root, what runs or waits, the selected one, what is unread, what ended less
// than swarm.hide_after ago, and every node above a kept one. Returns them as a model, how many it left out, and when the next
// node kept for its recent end passes its time (0: none).
swarm_visible :: proc(app: ^App, full: ^Swarm, a: mem.Allocator) -> (out: Swarm, hidden: int, next: f64) {
	if !app.prefs.swarm_hide { return full^, 0, 0 }
	sv := &app.swarm
	n := len(full.nodes)
	selected := make(map[string]bool, allocator = context.temp_allocator)
	for key, gid in sv.kept.ids { for x in sv.selected { if x == gid { selected[key] = true } } }
	now := now_epoch_ms()
	after := f64(max(app.prefs.swarm_hide_min, 0)) * 60_000
	keep := make([]bool, n, context.temp_allocator)
	for &x, i in full.nodes {
		switch {
		case i == 0, swarm_live(x.state), x.id in selected, !x.read:
			keep[i] = true
		case x.ended > 0 && now - x.ended < after:
			keep[i] = true
			if t := x.ended + after; next == 0 || t < next { next = t }
		}
	}
	// (a parent comes before its children, depth-first: from the end, every kept node keeps its parent)
	for i := n - 1; i > 0; i -= 1 { if keep[i] { keep[full.nodes[i].parent] = true } }
	at := make([]int, n, context.temp_allocator)
	out.nodes = make([dynamic]Swarm_Node, 0, n, a)
	out.edges = make([dynamic]Swarm_Edge, 0, n, a)
	for &x, i in full.nodes {
		if !keep[i] { hidden += 1; continue }
		y := x
		y.waits = 0
		if x.parent >= 0 { y.parent = at[x.parent] }
		at[i] = len(out.nodes)
		append(&out.nodes, y)
		if y.parent >= 0 {
			append(&out.edges, Swarm_Edge{y.parent, at[i], y.edge})
			if y.kind == .Wait { out.nodes[y.parent].waits += 1 }
		}
	}
	return
}

// A node's height at most, graph units, by the toolkit's shape of a node: its header (a title of two lines, a subtitle), its
// body under it (the ports are on its edges, beside the body: gui_toolkit 0.365), its pads. A title of one line makes it
// shorter: the layouts place every node in this room.
swarm_node_h :: proc(em: f32) -> f32 {
	return em * (SWARM_HEADER_EM + 2 * SWARM_INSET_EM + SWARM_BODY_EM)
}

// The graph's nodes, ports and links from the model, laid out by `choice` (Auto: swarm_auto) in a place of `room`; the nodes
// move from where they were when `move`.
@(private = "file")
swarm_graph :: proc(k: ^Swarm_Kept, em: f32, room: [2]f32, choice: Swarm_Layout, move: bool, a: mem.Allocator) {
	sw := &k.model
	n := len(sw.nodes)
	k.nodes = make([dynamic]ui.Graph_Node, 0, n, a)
	k.ports = make([dynamic]ui.Graph_Port, 0, n * 2, a)   // (all of them first: the nodes' slices point into it, it must not grow)
	k.links = make([dynamic]ui.Graph_Link, 0, len(sw.edges), a)
	k.index = make(map[u64]int, n, a)
	k.heights = make([]f32, n, a)
	k.live = make([dynamic]int, a)
	k.to = make([][2]f32, n, a)
	gid := make([]u64, n, context.temp_allocator)
	has_kids := make([]bool, n, context.temp_allocator)
	for e in sw.edges { has_kids[e.from] = true }
	for &sn, i in sw.nodes {
		id, known := k.ids[sn.id]
		if !known {
			k.next_id += 1
			id = k.next_id
			k.ids[strings.clone(sn.id)] = id
		}
		gid[i] = id
		k.heights[i] = swarm_node_h(em)   // (one in port, one out port: every node the same size; swarm.md)
		if swarm_live(sn.state) { append(&k.live, i) }
	}
	before := k.layout
	up := false
	if choice == .Manual {
		// (transitioning into Manual via Settings or debug panel: seed from the previous layout's positions)
		if before != .Manual {
			swarm_manual_clear(k)
			k.manual_dir = k.direction
			k.manual_up = before == .Up
			for &sn, i in sw.nodes {
				if p, ok := k.pos[gid[i]]; ok { swarm_manual_put(k, sn.id, p) }
			}
		}
		k.layout = .Manual
		swarm_manual_layout(k, em, room, k.to)
		clear(&k.from)
		k.moving = false
		clear(&k.pos)
		for i in 0 ..< n { k.pos[gid[i]] = k.to[i] }
		k.direction = k.manual_dir
		up = k.manual_up
	} else {
		k.layout = choice == .Auto ? swarm_auto(sw, em, room) : choice
		swarm_layout(sw, k.layout, em, room, k.to)
		// (the move: from where each node was to its new place; a new node is at its place at once)
		clear(&k.from)
		k.moving = false
		for i in 0 ..< n {
			if p, ok := k.pos[gid[i]]; ok && move {
				k.from[gid[i]] = p
				if p != k.to[i] { k.moving = true }
			}
		}
		clear(&k.pos)
		for i in 0 ..< n { k.pos[gid[i]] = k.to[i] }
		k.move_ms = ui.now_ms()
		// (Down and Up: ports on the top and bottom edges. Up's links go from a child's bottom down to its parent's top: the out port
		// is the child's, so no link climbs back over its node)
		k.direction = k.layout == .Down || k.layout == .Up ? .Down : .Right
		up = k.layout == .Up
	}
	for &sn, i in sw.nodes {
		first := len(k.ports)
		toward_parent, toward_kids := sn.parent >= 0, has_kids[i]
		if up { toward_parent, toward_kids = has_kids[i], sn.parent >= 0 }
		if toward_parent { append(&k.ports, ui.Graph_Port{id = 0, side = .In}) }
		middle := len(k.ports)
		if toward_kids { append(&k.ports, ui.Graph_Port{id = 1, side = .Out}) }
		// (the title in the widget's header, on two lines; the agent and the model, or a job's or a wait's kind, under it)
		head := swarm_subtitle(&sn, a)
		if head == "" { head = swarm_kind_word(sn.kind) }
		title := sn.title != "" ? sn.title : i18n.tr("Untitled")
		at := k.to[i]
		if p, ok := k.from[gid[i]]; ok && k.moving { at = p }
		append(&k.nodes, ui.Graph_Node{
			id = gid[i], title = title, subtitle = head, icon = swarm_icon(sn.kind),
			color = sn.shown ? k.look.shown : sn.state == .Waiting ? k.look.waits : k.look.rest,
			pos = at, width = em * SWARM_NODE_W_EM,
			inputs = k.ports[first:middle], outputs = k.ports[middle:len(k.ports)], state = swarm_graph_state(sn.state),
		})
		k.index[gid[i]] = i
	}
	// (a look per link by its kind: a child solid in the accent, a job dashed in the success hue, a wait dotted in the
	// warning hue; swarm.md)
	k.looks = make([dynamic]ui.Graph_Link_Look, 0, len(sw.edges), a)
	for e in sw.edges {
		append(&k.links, up ? ui.Graph_Link{gid[e.to], 1, gid[e.from], 0} : ui.Graph_Link{gid[e.from], 1, gid[e.to], 0})
		append(&k.looks, SWARM_LINK_LOOKS[e.kind])
	}
	swarm_bounds(k)
}

SWARM_LINK_LOOKS := [Swarm_Edge_Kind]ui.Graph_Link_Look{
	.Child = {intent = .Primary, dash = .Solid},
	.Job   = {intent = .Success, dash = .Dashed},
	.Wait  = {intent = .Warning, dash = .Dotted},
}

// The minimap while some of the tree is out of the box (two corners compared), in the corner that covers the fewest nodes: chosen
// again only when the view or the graph moved.
@(private = "file")
swarm_minimap :: proc(app: ^App, k: ^Swarm_Kept) {
	sv := &app.swarm
	if sv.view.size.x <= 0 { return }
	a, b := ui.graph_to_screen(&sv.view, k.lo), ui.graph_to_screen(&sv.view, k.hi)
	o, e := sv.view.origin, sv.view.origin + sv.view.size
	sv.minimap = a.x < o.x - 1 || a.y < o.y - 1 || b.x > e.x + 1 || b.y > e.y + 1
	at := [3]f32{sv.view.offset.x, sv.view.offset.y, sv.view.zoom}
	if !sv.minimap || (at == sv.corner_at && sv.corner_of == k.computed) { return }
	sv.corner_at, sv.corner_of = at, k.computed
	// (the toolkit's size: a quarter of the area's width, 100 to 200 px)
	sc := max(sv.view.scale, 0.01)
	w := clamp(sv.view.size.x / sc * 0.25, 100, 200) * sc
	size := [2]f32{w, w * 0.65}
	best, least := ui.Corner.Bottom_Right, max(int)
	for c in ([]ui.Corner{.Bottom_Right, .Top_Right, .Bottom_Left, .Top_Left}) {
		x := c == .Top_Right || c == .Bottom_Right ? e.x - size.x : o.x
		y := c == .Bottom_Left || c == .Bottom_Right ? e.y - size.y : o.y
		n := 0
		for &gn in k.nodes {
			r := ui.graph_node_rect(&sv.view, &gn)
			p, q := ui.graph_to_screen(&sv.view, r.min), ui.graph_to_screen(&sv.view, r.max)
			if p.x < x + size.x && x < q.x && p.y < y + size.y && y < q.y { n += 1 }
		}
		if n < least { best, least = c, n }
	}
	sv.corner = best
}

// The nodes' places while they move, eased (swarm.md: only while they move is a node's place set per frame).
@(private = "file")
swarm_move :: proc(app: ^App, k: ^Swarm_Kept) {
	if !k.moving { return }
	t := f32(clamp((ui.now_ms() - k.move_ms) / SWARM_ANIM_MS, 0, 1))
	e := 1 - (1 - t) * (1 - t) * (1 - t)
	for &gn, i in k.nodes {
		if p, ok := k.from[gn.id]; ok { gn.pos = p + (k.to[i] - p) * e } else { gn.pos = k.to[i] }
	}
	if t >= 1 { k.moving = false } else { animate(app) }
}

// The tree's bounds and its depths, from the places the layout gave (made again when the person moves a node).
@(private = "file")
swarm_bounds :: proc(k: ^Swarm_Kept) {
	k.lo, k.hi, k.depths = {}, {}, 0
	for &gn, i in k.nodes {
		p := k.moving ? k.to[i] : gn.pos
		lo, hi := p, p + {gn.width, k.heights[i]}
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

// The places of `sw`'s nodes in layout `kind` (swarm.md, "The layouts"), into `out`, graph units, the tree's top left at 0.
// Every node has the same size. `room`: the place, logical px (Grid wraps at its width).
swarm_layout :: proc(sw: ^Swarm, kind: Swarm_Layout, em: f32, room: [2]f32, out: [][2]f32) {
	n := len(sw.nodes)
	if n == 0 { return }
	w, h := em * SWARM_NODE_W_EM, swarm_node_h(em)
	kids := make([][dynamic]int, n, context.temp_allocator)
	for &x in kids { x = make([dynamic]int, context.temp_allocator) }
	for &sn, i in sw.nodes { if sn.parent >= 0 { append(&kids[sn.parent], i) } }
	switch kind {
	case .Auto, .Right:
		col, pitch := w + em * SWARM_COL_GAP_EM, h + em * SWARM_ROW_GAP_EM
		cursor: f32
		place :: proc(sw: ^Swarm, i: int, kids: [][dynamic]int, out: [][2]f32, col, pitch: f32, cursor: ^f32) {
			y := cursor^
			for kid, j in kids[i] {
				place(sw, kid, kids, out, col, pitch, cursor)
				if j == 0 { y = out[kid].y }
			}
			out[i] = {f32(sw.nodes[i].depth) * col, y}
			cursor^ = max(cursor^, y + pitch)
		}
		place(sw, 0, kids, out, col, pitch, &cursor)
	case .Down, .Up:
		across, level := w + em * SWARM_SIB_GAP_EM, h + em * SWARM_LEVEL_GAP_EM
		cursor: f32
		place :: proc(sw: ^Swarm, i: int, kids: [][dynamic]int, out: [][2]f32, across, level: f32, cursor: ^f32, up: bool) {
			x := cursor^
			if len(kids[i]) == 0 {
				cursor^ += across
			} else {
				for kid in kids[i] { place(sw, kid, kids, out, across, level, cursor, up) }
				x = (out[kids[i][0]].x + out[kids[i][len(kids[i]) - 1]].x) * 0.5
			}
			d := f32(sw.nodes[i].depth) * level
			out[i] = {x, up ? -d : d}
		}
		place(sw, 0, kids, out, across, level, &cursor, kind == .Up)
	case .Radial:
		leaves := make([]int, n, context.temp_allocator)
		for i := n - 1; i >= 0; i -= 1 {
			if len(kids[i]) == 0 { leaves[i] = 1 }
			if p := sw.nodes[i].parent; p >= 0 { leaves[p] += leaves[i] }
		}
		total := max(leaves[0], 1)
		// (rings are ellipses in the boxes' proportion, in units of a box and its gap: two places a unit apart in the
		// proportion's space are a box apart across or down. Rings √2 units apart; neighbours on the first ring too, at the
		// angle of a leaf: swarm.md)
		gap := em * SWARM_ROW_GAP_EM
		unit := [2]f32{w + gap, h + gap}
		t1 := f32(math.SQRT_TWO)
		if total >= 2 { t1 = max(t1, 1 / (math.SQRT_TWO * math.sin(math.PI / f32(total)))) }
		place :: proc(sw: ^Swarm, i: int, kids: [][dynamic]int, leaves: []int, out: [][2]f32, from, span, t1: f32, unit: [2]f32, w, h: f32) {
			mid := from + span * 0.5
			t := sw.nodes[i].depth == 0 ? 0 : t1 + f32(sw.nodes[i].depth - 1) * math.SQRT_TWO
			out[i] = {t * unit.x * math.cos(mid) - w * 0.5, t * unit.y * math.sin(mid) - h * 0.5}
			at := from
			for kid in kids[i] {
				part := span * f32(leaves[kid]) / f32(max(leaves[i], 1))
				place(sw, kid, kids, leaves, out, at, part, t1, unit, w, h)
				at += part
			}
		}
		place(sw, 0, kids, leaves, out, -math.PI * 0.5, 2 * math.PI, t1, unit, w, h)
	case .Grid:
		gx, gy := em * SWARM_COL_GAP_EM, em * SWARM_LEVEL_GAP_EM
		cols := max(1, int((room.x - 2 * SWARM_FIT_MARGIN + gx) / (w + gx)))
		for i in 0 ..< n { out[i] = {f32(i % cols) * (w + gx), f32(i / cols) * (h + gy)} }
	case .Manual:
		// (Manual positions come from Swarm_Kept.manual_pos via swarm_manual_layout; direct calls fall back to Right)
		swarm_layout(sw, .Right, em, room, out)
		return
	}
	lo := out[0]
	for p in out { lo = {min(lo.x, p.x), min(lo.y, p.y)} }
	for &p in out { p -= lo }
}

// Places nodes in Manual mode (swarm.md, "The layouts"): preserves every node saved in k.manual_pos, seeds from swarm_auto
// if none is saved yet, and places newly arrived nodes neatly beside/below their parent without moving existing nodes.
@(private = "file")
swarm_manual_layout :: proc(k: ^Swarm_Kept, em: f32, room: [2]f32, out: [][2]f32) {
	sw := &k.model
	n := len(sw.nodes)
	if n == 0 { return }
	placed := make([]bool, n, context.temp_allocator)
	any_known := false
	for &sn, i in sw.nodes {
		if p, ok := k.manual_pos[sn.id]; ok {
			out[i] = p
			placed[i] = true
			any_known = true
		}
	}
	if !any_known {
		// (cold start in Manual with no saved positions: seed from Auto and keep those coordinates)
		seed := swarm_auto(sw, em, room)
		swarm_layout(sw, seed, em, room, out)
		k.manual_dir = seed == .Down || seed == .Up ? .Down : .Right
		k.manual_up = seed == .Up
		for &sn, i in sw.nodes { swarm_manual_put(k, sn.id, out[i]) }
		return
	}
	w, h := em * SWARM_NODE_W_EM, swarm_node_h(em)
	pad := em * 0.5
	overlaps :: proc(cand: [2]f32, out: [][2]f32, placed: []bool, w, h, pad: f32) -> bool {
		for p, j in out {
			if !placed[j] { continue }
			if cand.x < p.x + w + pad && p.x < cand.x + w + pad && cand.y < p.y + h + pad && p.y < cand.y + h + pad { return true }
		}
		return false
	}
	// (depth-first order guarantees a node's parent is already placed before its children)
	for &sn, i in sw.nodes {
		if placed[i] { continue }
		cand, step: [2]f32
		if sn.parent >= 0 && placed[sn.parent] {
			pp := out[sn.parent]
			if k.manual_dir == .Down {
				dy := h + em * SWARM_LEVEL_GAP_EM
				cand = {pp.x, k.manual_up ? pp.y - dy : pp.y + dy}
				step = {w + em * SWARM_SIB_GAP_EM, 0}
			} else {
				cand = {pp.x + w + em * SWARM_COL_GAP_EM, pp.y}
				step = {0, h + em * SWARM_ROW_GAP_EM}
			}
		} else {
			cand = {0, 0}
			step = {0, h + em * SWARM_ROW_GAP_EM}
		}
		for overlaps(cand, out, placed, w, h, pad) { cand += step }
		out[i] = cand
		placed[i] = true
		swarm_manual_put(k, sn.id, cand)
	}
}

// The layout Auto picks for `sw` in a place of `room` (swarm.md): of Right, Down, Radial and Grid, the one that shows the whole
// tree at the largest zoom when one reads at SWARM_ZOOM_LEAST; else the one that shows the most nodes at that zoom. Ties go in
// that order.
swarm_auto :: proc(sw: ^Swarm, em: f32, room: [2]f32) -> Swarm_Layout {
	n := len(sw.nodes)
	if n <= 1 { return .Right }
	w, h := em * SWARM_NODE_W_EM, swarm_node_h(em)
	inner := [2]f32{max(room.x - 2 * SWARM_FIT_MARGIN, 1), max(room.y - 2 * SWARM_FIT_MARGIN, 1)}
	best, best_whole, best_score := Swarm_Layout.Right, false, f32(-1)
	tmp := make([][2]f32, n, context.temp_allocator)
	for kind in ([]Swarm_Layout{.Right, .Down, .Radial, .Grid}) {
		// (the grid's links cross: it is chosen only when no tree layout shows the whole tree)
		if kind == .Grid && best_whole { break }
		swarm_layout(sw, kind, em, room, tmp)
		size := [2]f32{w, h}
		for p in tmp { size = {max(size.x, p.x + w), max(size.y, p.y + h)} }
		z := min(1, inner.x / size.x, inner.y / size.y)
		whole := z >= SWARM_ZOOM_LEAST
		score := whole ? z : f32(n) * min(1, inner.x / (size.x * SWARM_ZOOM_LEAST)) * min(1, inner.y / (size.y * SWARM_ZOOM_LEAST))
		// (the grid must show a quarter more nodes than the best tree: a tree reads as one)
		need := kind == .Grid ? best_score * SWARM_GRID_MARGIN : best_score + 1e-4
		if (whole && !best_whole) || (whole == best_whole && score > need) { best, best_whole, best_score = kind, whole, score }
	}
	return best
}

// The view fitted to the layout in a box of `room` logical px (swarm.md, "The fit"): the whole tree, centred, at zoom 1 at
// most. No node cut by the box's edges: a tree too large to read whole is read smaller (Auto's choice avoids it).
swarm_fit_view :: proc(view: ^ui.Graph_View, k: ^Swarm_Kept, room: [2]f32) {
	m := f32(SWARM_FIT_MARGIN)
	if len(k.nodes) == 0 { return }
	size := k.hi - k.lo
	z := min(1, (room.x - 2 * m) / max(size.x, 1), (room.y - 2 * m) / max(size.y, 1))
	z = max(z, ui.GRAPH_ZOOM_MIN)
	view.zoom, view.zoom_to = z, 0
	view.offset = room * 0.5 - (k.lo + k.hi) * 0.5 * z
}

////////////////////////////////
// The view

// The header's tool: the swarm as the main view, while the tree has more than the session (features/bars.md).
swarm_tool :: proc(app: ^App, pane: ^Chat_Pane) {
	if pane != main_pane(app) || pane.chat.id == "" { return }
	k := &app.swarm.kept
	k = swarm_sync(app, k.made ? k.em : ui.font_size() / max(ui.scale(), 0.01), swarm_look())
	if len(k.model.nodes) < 2 { return }
	if ui.toolbar_tool("swarm", {label = i18n.tr("Swarm"), icon = lucide.NETWORK, priority = 1, on = app.swarm.open, command = {id = "swarm.open"}}) { swarm_main_toggle(app) }
}

// The panel's view.
swarm_view :: proc(v: ^ui.View, app: ^App) {
	app.swarm.built = true
	swarm_area(app, ui.font_size())
}

// The swarm where it is built, the panel or the main view (swarm.md, "The view: two places, one build"): the graph, the
// toolkit's split, the pane of the node selected.
swarm_area :: proc(app: ^App, em: f32) {
	sv := &app.swarm
	sc := max(ui.scale(), 0.01)
	// (the place the layout fills: the graph's box as last laid out)
	if sv.view.size.x > 0 && sv.view.size.y > 0 { sv.room = sv.view.size / sc }
	k := swarm_sync(app, em / sc, swarm_look())
	if len(k.model.nodes) == 0 {
		ui.empty_state("swarm_empty", {icon = lucide.NETWORK, title = i18n.tr("No session shown"), note = i18n.tr("The sub-agents, jobs and requests of a session come here.")})
		return
	}
	swarm_move(app, k)
	if k.next_hide > 0 { ui.wake_within(built_state(app), max(int(k.next_hide - now_epoch_ms()) + 50, 1)) }
	if sv.fit_due && sv.view.size.x > 0 && abs(sv.view.size.x - sv.fit_w) < 0.5 {
		swarm_fit_view(&sv.view, k, sv.view.size / sc)
		sv.fit_due, sv.fit_w = false, 0
		sv.fit, sv.fitted = {sv.view.offset, sv.view.zoom}, true
	} else if sv.fit_due {
		// (the box's width as laid out, the same two builds in a row: a panel that opens glides to its width)
		sv.fit_w = sv.view.size.x
		animate(app)
	}
	swarm_minimap(app, k)
	swarm_pane_follow(app)
	swarm_keys(app, k)
	room := ui.parent_box().rect
	em_lo := em / sc
	room_w := (room.max.x - room.min.x) / sc
	room_h := (room.max.y - room.min.y) / sc
	body_h := max(room_h - em_lo * SWARM_BAR_EM, 0)
	swarm_bar(app, k, em)
	ui.hline(ui.fill())
	mode := app.prefs.swarm_pane_mode
	body_axis: ui.Axis = mode == .Side ? .X : .Y
	ui.next({width = ui.fill(), height = ui.fill(), axis = body_axis})
	body := ui.build_box({.Clip}, "###swarm_body")
	if ui.parent(body) {
		colors := [1]Color{ui.hue(.Accent)}
		sv.drawn_state = built_state(app)
		sv.drawn_build = sv.drawn_state.build_index
		ui.next({width = ui.fill(), height = ui.fill()})
		events := ui.node_graph("###swarm_graph", &sv.view, k.nodes[:], k.links[:], sv.selected[:], {
			user = app, kind_colors = colors[:], icon_font = app.icons, body = swarm_body,
			minimap = {show = sv.minimap, corner = sv.corner}, direction = k.direction, link_looks = k.looks[:],
			can_link = proc(_: rawptr, _: ui.Graph_Link) -> bool { return false },   // (a view of what runs: no link is drawn by hand)
		})
		if sv.focus_due && sv.view.key != 0 { ui.set_focus(sv.view.key); sv.focus_due = false }
		for e in events {
			#partial switch x in e {
			case ui.Graph_Moved:
				// (dragging a node switches to Manual and freezes every node's coordinates in manual_pos)
				swarm_enter_manual(app)
				for id in x.nodes {
					if i, ok := k.index[id]; ok {
						k.nodes[i].pos += x.delta
						k.pos[id] = k.nodes[i].pos
						k.to[i] = k.nodes[i].pos
						swarm_manual_put(k, k.model.nodes[i].id, k.nodes[i].pos)
					}
				}
				swarm_bounds(k)
			case ui.Graph_Selected:
				clear(&sv.selected)
				append(&sv.selected, ..x.nodes)
				sv.sel_ver += 1
				swarm_pane_follow(app)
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
		switch mode {
		case .Side:
			r := ui.pane_split("###swarm_split", .X, &sv.split, {
				side = .After, total = room_w, default_size = room_w * SWARM_SIDE_SHARE,
				min_size = em_lo * SWARM_SIDE_LEAST_EM, min_other = em_lo * SWARM_GRAPH_MIN_EM,
				collapsible = true, title = i18n.tr("Session"),
			})
			if r.size > 0 {
				ui.next({width = ui.px(math.round(r.size * sc)), height = ui.fill(), axis = .Y})
				if ui.column(id = "###swarm_lower") { swarm_lower(app, k, em) }
			}
		case .Bottom:
			r := ui.pane_split("###swarm_split", .Y, &sv.split, {
				side = .After, total = body_h, default_size = body_h * SWARM_PANE_SHARE,
				min_size = em_lo * SWARM_PANE_LEAST_EM, min_other = em_lo * SWARM_PANE_LEAST_EM,
				collapsible = true, title = i18n.tr("Session"),
			})
			if r.size > 0 {
				ui.next({width = ui.fill(), height = ui.px(math.round(r.size * sc)), axis = .Y})
				if ui.column(id = "###swarm_lower") { swarm_lower(app, k, em) }
			}
		case .Overlap:
			if swarm_selected(app) != nil {
				bw := body.rect.max.x - body.rect.min.x
				bh := body.rect.max.y - body.rect.min.y
				if bw <= 0 { bw = room_w * sc }
				if bh <= 0 { bh = body_h * sc }
				dw_lo := sv.split.size[.X] > 0 ? sv.split.size[.X] : room_w * SWARM_SIDE_SHARE
				dw_lo = clamp(dw_lo, em_lo * SWARM_SIDE_LEAST_EM, max(em_lo * SWARM_SIDE_LEAST_EM, room_w * 0.65))
				margin := math.round(em * ui.SPACE_2)
				dw := math.round(min(dw_lo * sc, max(bw - margin * 2, 0)))
				dh := max(bh - 2 * margin, 0)
				dx := max(bw - dw - margin, margin)
				bg := ui.theme_color("background")
				ui.next({
					fixed_x = dx, fixed_y = margin,
					width = ui.px(dw), height = ui.px(dh),
					axis = .Y, bg = bg, border = ui.theme_color("border"),
					radius = math.round(em * ui.shape_of(.Card)),
				})
				drawer := ui.build_box({.Clickable, .Press_Stop, .Draw_Background, .Draw_Border, .Draw_Shadow, .Plate, .Clip}, "###swarm_lower")
				drawer.plate = ui.frame_new(ui.Plate_Look)
				drawer.plate^ = {top = bg, bottom = bg, border = ui.theme_color("border"), shadow = SWARM_DRAWER_SHADOW_PX}
				if ui.parent(drawer) { swarm_lower(app, k, em) }
			}
		}
	}
}

SWARM_LAYOUT_MENU :: "swarm_layout_menu"

// The view's bar (swarm.md, "The layouts", "Hide finished"): level, layout, Hide finished, and the session pane mode selector.
@(private = "file")
swarm_bar :: proc(app: ^App, k: ^Swarm_Kept, em: f32) {
	ui.next({width = ui.fill(), height = ui.px(math.round(em * SWARM_BAR_EM)), axis = .X, cross = .Center})
	if ui.row(id = "###swarm_bar") {
		ui.space(ui.SPACE_2)
		level := int(app.prefs.swarm_level)
		levels := []string{i18n.tr("Agents"), i18n.tr("Agents and jobs")}
		if ui.segmented("swarm_level", levels, &level) { pref_set(app, "swarm.level", SWARM_LEVEL_WORDS[Swarm_Level(level)]) }
		ui.space(ui.SPACE_3)
		choice := app.prefs.swarm_layout
		// (Auto says what it chose, once: "Auto · Down")
		word := choice == .Auto ? fmt.tprintf("%s · %s", swarm_layout_label(.Auto), swarm_layout_label(k.layout)) : swarm_layout_label(choice)
		sig := ui.button("swarm_layout", word, swarm_layout_icon(k.layout), {face = .Ghost})
		if sig.clicked { ui.menu_open(SWARM_LAYOUT_MENU, sig.box.rect, sig.box.key) }
		ui.space(ui.SPACE_3)
		hide := app.prefs.swarm_hide
		if ui.checkbox("swarm_hide", i18n.tr("Hide finished"), &hide) { pref_set(app, "swarm.hide_finished", hide ? "true" : "false") }
		if app.prefs.swarm_hide && k.hidden > 0 {
			ui.space(ui.SPACE_2)
			// (a click shows them: the box unchecked)
			if ui.button("swarm_hidden", fmt.tprintf(i18n.tr(k.hidden, "%d hidden", "%d hidden"), k.hidden), o = {face = .Ghost}).clicked { pref_set(app, "swarm.hide_finished", "false") }
		}
		ui.spacer(ui.fill())
		// Compact pane-mode switcher: Side by side, Top and bottom, Overlay drawer.
		btn := math.round(em * BUTTON_COMPACT_H_EM)
		ids := [Swarm_Pane_Mode]string{.Side = "swarm_pane_side", .Bottom = "swarm_pane_bottom", .Overlap = "swarm_pane_overlap"}
		for m in Swarm_Pane_Mode {
			active := app.prefs.swarm_pane_mode == m
			ui.next({width = ui.px(btn), height = ui.px(btn)})
			ic: Maybe(Color) = active ? ui.hue(.Accent) : nil
			if ui.button(ids[m], icon = swarm_pane_mode_icon(m), o = {face = active ? .Toggled : .Ghost, tip = swarm_pane_mode_label(m), icon_color = ic}).clicked {
				swarm_set_pane_mode(app, m)
			}
			if m != .Overlap { ui.space(ui.SPACE_1) }
		}
		ui.space(ui.SPACE_2)
	}
}

// The layouts' menu, at the end of the window's build as the node's (window_overlays).
@(private = "file")
swarm_layout_menu :: proc(app: ^App, em: f32) {
	if !ui.menu_is_open(SWARM_LAYOUT_MENU) { return }
	if ui.menu(SWARM_LAYOUT_MENU, em * 12) {
		for l in Swarm_Layout {
			if ui.menu_item(swarm_layout_label(l), "", app.prefs.swarm_layout == l, icon = swarm_layout_icon(l)).clicked { swarm_set_layout(app, l) }
		}
	}
}

// Whether box is ancestor or a child inside it (for checking focus inside the Overlap drawer).
@(private = "file")
swarm_box_within :: proc(box, ancestor: ^ui.Box) -> bool {
	if box == nil || ancestor == nil { return false }
	for p := box; p != nil; p = p.parent { if p == ancestor { return true } }
	return false
}

// The keys of the swarm (swarm.md, "Keys"), taken before the widget's and the pane's own.
@(private = "file")
swarm_keys :: proc(app: ^App, k: ^Swarm_Kept) {
	sv := &app.swarm
	pane := swarm_pane(app)
	mode := app.prefs.swarm_pane_mode
	drawer_open := mode == .Overlap && swarm_selected(app) != nil
	if sv.view.key != 0 && ui.focus_key() == sv.view.key {
		if ui.key_press(.Escape) {
			if drawer_open { swarm_select(app, 0); return }
			// (the widget's Escape clears the selection: in the main view it goes back to the conversation, the selection kept)
			if swarm_in_main(app) { swarm_main_off(app); return }
		}
		if ui.key_press(.Left)  { swarm_step(app, .Parent) }
		if ui.key_press(.Right) { swarm_step(app, .Child) }
		if ui.key_press(.Up)    { swarm_step(app, .Before) }
		if ui.key_press(.Down)  { swarm_step(app, .After) }
		if pane != nil && ui.key_press(.Tab) { pane.composer.focus_next = true }
	}
	if pane != nil && pane.composer.focused && !overlay_open(app) && !mention_takes_escape(app, pane) {
		if ui.key_press(.Escape) {
			ui.set_focus(sv.view.key)
			if drawer_open { swarm_select(app, 0) }
		} else if ui.key_press(.Tab) {
			ui.set_focus(sv.view.key)
		}
	}
	// (Overlap: Escape while focus is elsewhere in the drawer, or unfocused in the main view, dismisses the drawer)
	if drawer_open && !overlay_open(app) && ui.focus_key() != sv.view.key && (pane == nil || !pane.composer.focused) {
		fk := ui.focus_key()
		in_drawer := fk != 0 && swarm_box_within(built_state(app).boxes[fk] or_else nil, ui.prev_box("###swarm_lower"))
		if (in_drawer || (fk == 0 && swarm_in_main(app))) && ui.key_press(.Escape) {
			swarm_select(app, 0)
			if sv.view.key != 0 { ui.set_focus(sv.view.key) }
		}
	}
}

// A node's body: its lamp and its run time, its last activity (the title is the widget's header's, on two lines), between
// two equal insets. Built only for the nodes in view, at the graph's zoom (`em`).
@(private = "file")
swarm_body :: proc(user: rawptr, node: u64, em: f32) {
	app := (^App)(user)
	k := &app.swarm.kept
	i, ok := k.index[node]
	if !ok { return }
	n := &k.model.nodes[i]
	// (top-down from the inset, nothing centred: the state, then what it does now when it says something, then the inset)
	// (exact lengths, not rounded: the widget's insets are not, and the two add up to the inset. The body's whole height a
	// whole number of pixels: the widget reads it back from its box, which snaps, and adds its pad to it)
	act := swarm_activity(n)
	top, state_h, act_h := em * SWARM_TOP_ADD_EM, math.round(em * SWARM_STATE_EM), act != "" ? math.round(em * SWARM_ACT_EM) : 0
	end := math.round(top + state_h + act_h + em * SWARM_END_ADD_EM) - (top + state_h + act_h)
	ui.spacer(ui.px(top), exact = true)
	ui.next({width = ui.fill(), height = ui.px(state_h), axis = .X, cross = .Center})
	if ui.parent(ui.build_box({}, "###swarm_state")) {
		swarm_lamp(n, math.round(em * 0.8))
		ui.space(ui.SPACE_2)
		ui.next({width = ui.fill(), height = ui.fill(), fg = ui.theme_color("weak text"), font_size = math.round(em * FS_SMALL), text_pad = 0})
		ui.build_box({.Draw_Text}, fmt.tprintf("%s###w", label_safe(swarm_state_words(n))))
	}
	if act != "" {
		ui.next({width = ui.fill(), height = ui.px(act_h), fg = ui.theme_color("faint text"), font_size = math.round(em * FS_CAPTION), text_pad = 0})
		ui.build_box({.Draw_Text}, fmt.tprintf("%s###swarm_act", label_safe(act)))
	}
	ui.spacer(ui.px(end), exact = true)
}

// What a node does now, in a line: its activity, and at the Agents level its running jobs as a count ("2 commands").
swarm_activity :: proc(n: ^Swarm_Node) -> string {
	if n.jobs == 0 { return n.activity }
	count := fmt.tprintf(i18n.tr(n.jobs, "%d command", "%d commands"), n.jobs)
	return n.activity != "" ? fmt.tprintf("%s · %s", n.activity, count) : count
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

// The card of the node under the pointer (the widget's hover_node), at once as the rail's, about the node (ui.tooltip_near:
// the side that covers the least of it).
@(private = "file")
swarm_hover :: proc(app: ^App, k: ^Swarm_Kept, em: f32) {
	sv := &app.swarm
	sv.hover = sv.view.gesture == nil && !ui.menu_is_open(SWARM_MENU) ? sv.view.hover_node : 0
	if sv.hover == 0 { return }
	i, ok := k.index[sv.hover]
	if !ok { return }
	r := ui.graph_node_rect(&sv.view, &k.nodes[i])
	if ui.tooltip_near({ui.graph_to_screen(&sv.view, r.min), ui.graph_to_screen(&sv.view, r.max)}) { swarm_card(app, k, i, em) }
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

// Slim mini-bar above the focused node's pane: its elided title, extract actions (side panel / main view / output), and a
// close button in Overlap mode.
@(private = "file")
swarm_pane_bar :: proc(app: ^App, n: ^Swarm_Node, em: f32) -> (closed: bool) {
	btn := math.round(em * BUTTON_COMPACT_H_EM)
	ui.next({width = ui.fill(), height = ui.px(math.round(em * SWARM_MINI_BAR_EM)), axis = .X, cross = .Center})
	if ui.row(id = "###swarm_pane_bar") {
		ui.space(ui.SPACE_3)
		title := n.title != "" ? n.title : i18n.tr("Untitled")
		text("t", title, ui.theme_color("weak text"), ui.Style_Mod{font_size = math.round(em * FS_SMALL), height = ui.px(math.round(em * 1.3))}, ui.fill())
		ui.space(ui.SPACE_2)
		sid := swarm_pane_session(app)
		if sid != "" {
			ui.next({width = ui.px(btn), height = ui.px(btn)})
			if ui.button("swarm_extract_aside", icon = lucide.PANEL_RIGHT_OPEN, o = {face = .Ghost, tip = i18n.tr("Open in side panel")}).clicked {
				btw_open(app, sid)
			}
			if sid != main_pane(app).chat.id {
				ui.space(ui.SPACE_1)
				ui.next({width = ui.px(btn), height = ui.px(btn)})
				if ui.button("swarm_extract_main", icon = lucide.MAXIMIZE_2, o = {face = .Ghost, tip = i18n.tr("Open in the main view")}).clicked {
					drill_down(app, sid)
					if swarm_in_main(app) { swarm_main_off(app) }
				}
			}
		} else if n.kind == .Shell {
			ui.next({width = ui.px(btn), height = ui.px(btn)})
			if ui.button("swarm_extract_output", icon = lucide.EXTERNAL_LINK, o = {face = .Ghost, tip = i18n.tr("Show the output")}).clicked {
				output_view_open_shell(app, n.id, n.task, app.activity.dir)
			}
		}
		if app.prefs.swarm_pane_mode == .Overlap {
			ui.space(ui.SPACE_1)
			ui.next({width = ui.px(btn), height = ui.px(btn)})
			if ui.button("swarm_drawer_close", icon = lucide.X, o = {face = .Ghost, tip = i18n.tr("Close")}).clicked {
				swarm_select(app, 0)
				if app.swarm.view.key != 0 { ui.set_focus(app.swarm.view.key) }
				closed = true
			}
		}
		ui.space(ui.SPACE_2)
	}
	ui.hline(ui.fill())
	return closed
}

// Beside, under, or over the graph: what the node selected is (swarm.md, "Working from the swarm"): a session's conversation,
// a shell's output, another job's report; with none, what runs and waits now.
@(private = "file")
swarm_lower :: proc(app: ^App, k: ^Swarm_Kept, em: f32) {
	n := swarm_selected(app)
	if n != nil {
		if swarm_pane_bar(app, n, em) { return }
	}
	if pane := swarm_pane(app); pane != nil {
		// (the same conversation as the main view's and /btw's: its messages, its waits, its composer)
		conversation(app, pane, em, ui.parent_box().rect.max.x - ui.parent_box().rect.min.x)
		return
	}
	if n != nil && n.kind == .Shell {
		if v := output_view_find(app, n.id); v != nil { output_view_body(app, v, em) }
		return
	}
	if n != nil {
		ui.next({width = ui.fill(), height = ui.fill()})
		if ui.scroll_y("###swarm_report") {
			ui.space(ui.SPACE_3)
			ui.next({width = ui.fill(), height = ui.children_sum(), axis = .X})
			if ui.row(id = "###swarm_report_row") {
				ui.space(ui.PAGE_MARGIN)
				report := n.report != "" ? n.report : swarm_live(n.state) ? i18n.tr("Its report comes when it ends.") : i18n.tr("Its report is in its own session.")
				ui.next({width = ui.fill(), font_size = math.round(em * FS_NOTE)})
				ui.paragraph(fmt.tprintf("%s###swarm_report_text", label_safe(report)))
				ui.space(ui.PAGE_MARGIN)
			}
		}
		return
	}
	ui.space(ui.SPACE_3)
	section_label("swarm_running", i18n.tr("Running now"), em)
	ui.space(ui.SPACE_1)
	if len(k.live) == 0 {
		ui.next({width = ui.fill(), height = ui.children_sum(), axis = .X})
		if ui.row(id = "###swarm_none") {
			ui.space(ui.PAGE_MARGIN)
			text("t", i18n.tr("Nothing runs now."), ui.theme_color("faint text"), ui.Style_Mod{font_size = math.round(em * FS_NOTE), height = ui.px(math.round(em * 1.3))})
		}
		return
	}
	ui.next({width = ui.fill(), height = ui.fill()})
	if ui.scroll_y("###swarm_live") {
		for i in k.live {
			m := &k.model.nodes[i]
			ui.next({width = ui.fill(), height = ui.px(math.round(em * 2.6)), axis = .X, cross = .Center, cursor = .Hand})
			ui.a11y({role = .Button, name = m.title})
			b := ui.build_box({.Clickable}, fmt.tprintf("###swarm_live_%d", i))
			b.custom = row_hover_draw
			if ui.signal(b).clicked { swarm_select(app, k.nodes[i].id) }
			if ui.parent(b) {
				ui.space(ui.PAGE_MARGIN)
				swarm_lamp(m, math.round(em * 0.8))
				ui.space(ui.SPACE_2)
				ui.next({width = ui.fill(), height = ui.children_sum(), axis = .Y})
				if ui.column() {
					text("n", m.title, ui.theme_color("text"), ui.Style_Mod{font_size = math.round(em * FS_NOTE), height = ui.px(math.round(em * 1.3))}, ui.fill())
					text("w", m.activity != "" ? m.activity : swarm_subtitle(m, context.temp_allocator), ui.theme_color("faint text"), ui.Style_Mod{font_size = math.round(em * FS_CAPTION), height = ui.px(math.round(em * 1.1))}, ui.fill())
				}
				ui.space(ui.SPACE_2)
				if m.started > 0 { text("d", duration_text(m.started, now_epoch_ms()), ui.theme_color("faint text"), ui.Style_Mod{font = app.mono, font_size = math.round(em * FS_CAPTION), height = ui.px(math.round(em * 1.1))}) }
				ui.space(ui.PAGE_MARGIN)
			}
		}
	}
}

////////////////////////////////
// The selection and the pane

// The node selected alone (nil: none, or several).
swarm_selected :: proc(app: ^App) -> ^Swarm_Node {
	sv := &app.swarm
	k := &sv.kept
	if len(sv.selected) != 1 { return nil }
	i, ok := k.index[sv.selected[0]]
	return ok ? &k.model.nodes[i] : nil
}

// The one door of a selection made by Tower (the arrows, a row of the list): the graph shows it, the pane follows.
swarm_select :: proc(app: ^App, node: u64) {
	sv := &app.swarm
	clear(&sv.selected)
	if node != 0 { append(&sv.selected, node) }
	sv.sel_ver += 1
	swarm_pane_follow(app)
}

// The pane under the graph (nil: none).
swarm_pane :: proc(app: ^App) -> ^Chat_Pane {
	sv := &app.swarm
	if sv.pane == 0 || !app.panes[sv.pane].shown { return nil }
	return &app.panes[sv.pane]
}

// The session whose conversation the pane shows for the selection ("": none): a session's own, a wait's session's.
@(private = "file")
swarm_pane_session :: proc(app: ^App) -> string {
	n := swarm_selected(app)
	if n == nil { return "" }
	#partial switch n.kind {
	case .Session, .Subagent: return n.id
	case .Wait:               return app.swarm.kept.model.nodes[n.parent].id
	}
	return ""
}

// The pane and the output shown follow the selection: what is already shown stays (no reading again); asked at each build
// of the swarm, it costs two lookups when nothing changed.
swarm_pane_follow :: proc(app: ^App) {
	sv := &app.swarm
	sid := swarm_pane_session(app)
	if sid == "" {
		swarm_pane_close(app)
	} else {
		pane := swarm_pane(app)
		if pane == nil {
			pane = pane_free(app)
			if pane == nil { return }   // (every slot taken: the main view, /btw's, and one more)
			sv.pane = pane_index(app, pane)
		}
		pane_show(app, pane, sid)
	}
	n := swarm_selected(app)
	// (a job's report or output shows under the graph: its result is read)
	if n != nil && n.kind != .Session && n.kind != .Subagent && n.kind != .Wait && !swarm_live(n.state) { swarm_mark_read(app, n.id) }
	shell := n != nil && n.kind == .Shell ? n.id : ""
	if shell != sv.output {
		swarm_output_release(app)
		if shell != "" {
			sv.output = strings.clone(shell)
			_ = output_view_embed(app, n.id, n.task, app.activity.dir)
		}
	}
}

// The pane closes (the swarm left, the selection is no session): its slot is free, its composer's text in its draft.
swarm_pane_close :: proc(app: ^App) {
	sv := &app.swarm
	if pane := swarm_pane(app); pane != nil { pane_close(app, pane) }
	sv.pane = 0
}

// The output shown under the graph goes, unless its own view shows it too.
@(private = "file")
swarm_output_release :: proc(app: ^App) {
	sv := &app.swarm
	if sv.output == "" { return }
	if v := output_view_find(app, sv.output); v != nil && !ui.view_is_open(&app.program_views, OUTPUT_VIEW, v.name) { output_view_close(app, v) }
	delete(sv.output)
	sv.output = ""
}

// What the arrows do on the graph.
Swarm_Step :: enum u8 { Parent, Child, Before, After }

// The selection moves along the tree: its parent, its first child, its sibling before or after. Nothing selected: the root.
swarm_step :: proc(app: ^App, step: Swarm_Step) {
	k := &app.swarm.kept
	if len(k.nodes) == 0 { return }
	n := swarm_selected(app)
	if n == nil { swarm_select(app, k.nodes[0].id); return }
	i := k.index[app.swarm.selected[0]]
	to := -1
	switch step {
	case .Parent: to = n.parent
	case .Child:
		for j in i + 1 ..< len(k.model.nodes) { if k.model.nodes[j].parent == i { to = j; break } }
	case .Before:
		for j := i - 1; j >= 0; j -= 1 { if k.model.nodes[j].parent == n.parent { to = j; break } }
	case .After:
		for j in i + 1 ..< len(k.model.nodes) { if k.model.nodes[j].parent == n.parent { to = j; break } }
	}
	if to >= 0 { swarm_select(app, k.nodes[to].id) }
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
	swarm_layout_menu(app, em)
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

////////////////////////////////
// Thin hooks for tools.tower.swarm_* (src/tower_mcp.odin)
// MERGE(t093-swarm2): wire pane_mode and .Manual layout / manual_pos directly after merging t093-swarm2.

swarm_mcp_pane_mode :: proc(app: ^App) -> string {
	return "bottom"
}

swarm_mcp_set_pane_mode :: proc(app: ^App, mode: string) -> bool {
	return mode == "bottom"
}

swarm_mcp_move_nodes :: proc(app: ^App, ids: []string, coords: [][2]f32, fit: bool) {
	sv := &app.swarm
	k := &sv.kept
	k.moving = false
	for id, j in ids {
		gid, ok := k.ids[id]
		if !ok { continue }
		i, iok := k.index[gid]
		if !iok { continue }
		k.nodes[i].pos = coords[j]
		k.pos[gid] = coords[j]
		k.to[i] = coords[j]
	}
	swarm_bounds(k)
	if fit { swarm_mcp_fit(app) }
}

swarm_mcp_fit :: proc(app: ^App) {
	sv := &app.swarm
	sv.fit_due = true
	if sv.view.size.x > 0 && sv.view.size.y > 0 {
		sc := max(ui.scale(), 0.01)
		swarm_fit_view(&sv.view, &sv.kept, sv.view.size / sc)
		sv.fit_due = false
		sv.fit, sv.fitted = {sv.view.offset, sv.view.zoom}, true
	}
}
