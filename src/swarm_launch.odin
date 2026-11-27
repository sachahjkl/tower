// Launch a swarm (src/md/features/swarm-launch.md): /swarm and the palette open a form; its plan becomes the first prompt of
// a new coordinator session, which delegates with opencode's `subagent` tool; the swarm view then opens on it.
package tower

import "core:fmt"
import "core:math"
import "core:mem/virtual"
import "core:strings"
import tk_json "gt:json"
import store "gt:store"
import "gt:ui"
import lucide "gt:lucide"
import i18n "gt:i18n"

SWARM_LAUNCH_VIEW    :: "swarm_launch"
SWARM_TEMPLATES_FILE :: "swarm_templates.txt"
SWARM_ROLE_AGENT     :: "general"   // what a role is when the server lists no agent of its name (the decision of v1)
SWARM_MOST           :: 8           // the most a count or "at once" offers

// A role of a plan: an agent of the server, its model ("provider/id", "": the agent's), the most sub-agents of it, its mission.
Swarm_Role :: struct {
	agent, model, mission: string,
	count:                 int,
}

// What a launch is made of, plain values (the form's, a preset's): the instruction is made from it alone.
Swarm_Plan :: struct {
	goal:     string,
	roles:    []Swarm_Role,
	parallel: int,   // the most sub-agents at once
}

// A preset of the form's "Start from".
Swarm_Preset :: struct {
	name:     string,
	roles:    []Swarm_Role,
	parallel: int,
}

SWARM_PRESETS := [?]Swarm_Preset{
	{i18n.later("Review (3 reviewers + a judge)"), {
		{"general", "", "Review the change for one concern each (correctness, design, tests); report each problem with its file and line.", 3},
		{"general", "", "Judge: after the reviewers, keep the problems that are real, rank them, and say what must change.", 1},
	}, 3},
	{i18n.later("Research then build"), {
		{"explore", "", "Research: find the code, the documents and the constraints the goal touches; report facts with their paths.", 2},
		{"general", "", "Build: after the research, make the change, run the tests, and report what changed.", 1},
	}, 2},
	{i18n.later("Parallel fixes"), {
		{"general", "", "Fix one problem of the goal in its own files, run its tests, and report the change.", 4},
	}, 4},
}

////////////////////////////////
// The instruction

// The coordinator's first prompt: the goal, the roles, how to delegate with the subagent tool, the limits, the reports.
swarm_instruction :: proc(p: Swarm_Plan, allocator := context.temp_allocator) -> string {
	b := strings.builder_make(allocator)
	goal := strings.trim_space(p.goal)
	fmt.sbprintf(&b, "# Goal\n\n%s\n\n", goal != "" ? goal : "(none given: ask the person for it)")
	strings.write_string(&b, "# Your job\n\nYou are the coordinator of a team of sub-agents. Plan the work, give it to the sub-agents, check their reports and write the synthesis. Do not do the sub-agents' work yourself.\n\n")
	strings.write_string(&b, "# Roles\n\n")
	for r, i in p.roles {
		fmt.sbprintf(&b, "%d. Agent `%s`", i + 1, r.agent)
		if r.model != "" { fmt.sbprintf(&b, ", model `%s`", r.model) }
		n := max(r.count, 1)
		fmt.sbprintf(&b, ", at most %d sub-agent%s: %s\n", n, n == 1 ? "" : "s", strings.trim_space(r.mission))
	}
	strings.write_string(&b, "\n# Rules\n\n")
	strings.write_string(&b, "- Split the goal into tasks. Give each task to one sub-agent of a role. Never start more sub-agents of a role than its number.\n")
	strings.write_string(&b, "- Start a sub-agent with the `subagent` tool: `agent` is the role's agent, `model` the role's model when the role names one (else leave it out), `description` a label of 3 to 5 words, `prompt` the task.\n")
	strings.write_string(&b, "- A sub-agent starts with no context: put in its prompt all it needs (the goal, the files, the constraints, what the others found).\n")
	parallel := max(p.parallel, 1)
	if parallel == 1 {
		strings.write_string(&b, "- Run one sub-agent at a time: start the next one when the report of the previous one is in.\n")
	} else {
		fmt.sbprintf(&b, "- Run at most %d sub-agents at the same time.\n", parallel)
	}
	strings.write_string(&b, "- Sub-agents run in the background. When the limit is reached, end your turn: a `<background-result kind=\"subagent\">` message comes when each one goes idle. Do not sleep or poll.\n")
	strings.write_string(&b, "- A role whose mission needs the reports of another role starts after those reports are in.\n")
	strings.write_string(&b, "- Sub-agents do not start sub-agents of their own.\n")
	strings.write_string(&b, "- Tell each sub-agent to end with a short report: what it did, what it found, what is left.\n")
	strings.write_string(&b, "\n# The end\n\nWhen every report is in, end with a synthesis for the person: the result, the decisions and why, what is left open.\n")
	return strings.to_string(b)
}

// The agent a role runs as: its own if the server lists it as one a sub-agent can be (not "primary"), else general. With no
// list read yet, as it is: the server decides.
swarm_role_agent :: proc(app: ^App, agent: string) -> string {
	if len(app.agents) == 0 { return agent != "" ? agent : SWARM_ROLE_AGENT }
	for a in app.agents { if a.id == agent && a.mode != "primary" { return agent } }
	return SWARM_ROLE_AGENT
}

////////////////////////////////
// The form's state

Swarm_Launch_Role :: struct {
	agent, model: string,   // (owned) model: "provider/id", "" the agent's
	count:        int,
	mission:      ui.Line_Edit,
}

Swarm_Launch :: struct {
	goal:        ui.Text_Edit,
	instruction: ui.Text_Edit,
	edited:      bool,   // the person changed the instruction: it is no longer made from the fields
	stale:       bool,   // a field changed: the instruction is made again before the next build shows it
	shown:       bool,   // the fold "Instruction" open
	agent:       string, // the coordinator (owned)
	model, provider, variant: string,   // (owned) "": the server's default
	roles:       [dynamic]Swarm_Launch_Role,
	parallel:    int,
	approval:    Approval,
	from:        int,   // "Start from": the preset or template shown
	naming:      bool,  // "Save as template" asks its name
	name:        ui.Line_Edit,
	// the composer the goal came from (its pane + 1, 0: none) and its text then (owned): emptied at the launch, if unchanged
	composer:    int,
	composer_text: string,
	// the dropdowns' lists, made again when the server's agents or models change (catalog_version + 1; in lists_arena)
	lists_ver:   u64,
	lists_arena: virtual.Arena,
	coord_agents, role_agents, model_labels, model_keys: []string,
	// the templates in the palette (`>`): its version moves with each save and each server
	source:        ui.Palette_Source,
	templates_ver: u64,
}

@(private = "file")
put :: proc(s: ^string, value: string) {
	old := s^
	s^ = strings.clone(value)   // (before the delete: value may be the old string)
	delete(old)
}

@(private = "file")
roles_clear :: proc(l: ^Swarm_Launch) {
	for &r in l.roles { delete(r.agent); delete(r.model); ui.line_edit_destroy(&r.mission) }
	clear(&l.roles)
}

@(private = "file")
role_add :: proc(l: ^Swarm_Launch, r: Swarm_Role) {
	append(&l.roles, Swarm_Launch_Role{agent = strings.clone(r.agent), model = strings.clone(r.model), count = clamp(r.count, 1, SWARM_MOST)})
	ui.line_edit_set(&l.roles[len(l.roles) - 1].mission, r.mission)
	l.stale = true
}

swarm_launch_free :: proc(app: ^App) {
	l := &app.swarm_launch
	roles_clear(l)
	delete(l.roles)
	ui.text_edit_destroy(&l.goal)
	ui.text_edit_destroy(&l.instruction)
	ui.line_edit_destroy(&l.name)
	delete(l.agent); delete(l.model); delete(l.provider); delete(l.variant); delete(l.composer_text)
	virtual.arena_destroy(&l.lists_arena)
	l^ = {}
}

// The plan the fields say now (temp), the roles' agents as the server has them (swarm_role_agent).
swarm_launch_plan :: proc(app: ^App) -> Swarm_Plan {
	l := &app.swarm_launch
	roles := make([]Swarm_Role, len(l.roles), context.temp_allocator)
	for &r, i in l.roles {
		roles[i] = {swarm_role_agent(app, r.agent), r.model, strings.trim_space(ui.line_edit_string(&r.mission)), r.count}
	}
	return {ui.text_edit_string(&l.goal), roles, l.parallel}
}

// The instruction made again from the fields, unless the person wrote their own.
swarm_launch_refresh :: proc(app: ^App) {
	l := &app.swarm_launch
	if !l.stale { return }
	l.stale = false
	if l.edited { return }
	ui.text_edit_set(&l.instruction, swarm_instruction(swarm_launch_plan(app)))
}

// A preset: its roles and its rules; the goal, the coordinator and the approvals stay.
swarm_launch_preset :: proc(app: ^App, i: int) {
	l := &app.swarm_launch
	p := SWARM_PRESETS[i]
	roles_clear(l)
	for r in p.roles { role_add(l, r) }
	l.parallel, l.from, l.stale = p.parallel, i, true
}

// The form opened on `goal` (the composer's text, `pane` its composer: nil none), at the first preset, the coordinator the
// main view's composer's, the approvals its session's.
swarm_launch_open :: proc(app: ^App, goal: string, pane: ^Chat_Pane = nil) {
	l := &app.swarm_launch
	from := main_pane(app)
	ui.text_edit_set(&l.goal, goal)
	put(&l.agent, shown_agent(app, from))
	model, provider := shown_model(app, from)
	put(&l.model, model); put(&l.provider, provider); put(&l.variant, shown_variant(app, from))
	l.approval = from.chat.id != "" ? approval_shown(app, from) : app.prefs.new_sessions
	if l.approval == .Custom { l.approval = .Configured }   // (its rules are the session's: a new one cannot take them by name)
	l.edited, l.naming, l.shown = false, false, false
	swarm_launch_preset(app, 0)
	l.composer = pane != nil ? pane_index(app, pane) + 1 : 0
	put(&l.composer_text, pane != nil ? ui.text_edit_string(&pane.composer.area) : "")
	swarm_launch_refresh(app)
	ui.view_open(&app.program_views, SWARM_LAUNCH_VIEW, app, owner = &app.state)
}

// The palette's "Launch a swarm": the goal is what the main composer holds ("/swarm" before it or not).
swarm_launch_from_composer :: proc(app: ^App) {
	pane := main_pane(app)
	t := strings.trim_space(ui.text_edit_string(&pane.composer.area))
	if name, rest, ok := slash_split(t); ok && name == "swarm" { t = rest }
	swarm_launch_open(app, t, t != "" ? pane : nil)
}

////////////////////////////////
// Launch

// A new session in the folder shown, its approvals, the coordinator's agent and model, the instruction as its first prompt;
// the swarm view opens on it when it is made (outgoing_created). The form closes; the composer's /swarm goes.
swarm_launch_go :: proc(app: ^App) {
	l := &app.swarm_launch
	swarm_launch_refresh(app)
	text := strings.trim_space(ui.text_edit_string(&l.instruction))
	if text == "" || !online(app) { return }
	pane := main_pane(app)
	dir := pane.chat.new_dir
	if s := find_session(app, pane.chat.id); s != nil { dir = s.directory }
	outgoing_launch(app, pane, text, dir, new_session_body(app, dir, l.approval), {agent = l.agent, model = l.model, provider = l.provider, variant = l.variant, swarm = true})
	if l.composer > 0 && l.composer <= len(app.panes) {
		c := &app.panes[l.composer - 1].composer
		if ui.text_edit_string(&c.area) == l.composer_text { ui.text_edit_set(&c.area, "") }
	}
	l.composer = 0
	ui.view_close(&app.program_views, SWARM_LAUNCH_VIEW)
}

////////////////////////////////
// Templates: swarm_templates.txt, "<server> <name>" → the plan as JSON (pins_server's key; written by the store's worker)

// The templates of the server connected, by name (temp, in the store's order).
swarm_templates :: proc(app: ^App) -> []string {
	server := pins_server(app)
	out := make([dynamic]string, context.temp_allocator)
	if server == "" { return out[:] }
	prefix := fmt.tprintf("%s ", server)
	for e in store.list(&app.stores.swarm_templates) {
		if name := strings.trim_prefix(e.key, prefix); len(name) < len(e.key) && name != "" { append(&out, name) }
	}
	return out[:]
}

// The form's coordinator, roles and rules, kept as `name` for this server (not the goal). False: no server, no name.
swarm_template_save :: proc(app: ^App, typed: string) -> bool {
	l := &app.swarm_launch
	server := pins_server(app)
	name := strings.trim_space(typed)
	if server == "" || name == "" { return false }
	b := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&b, `{{"agent":%s,"model":%s,"provider":%s,"variant":%s,"parallel":%d,"approval":%d,"roles":[`,
		tk_json.quote(l.agent), tk_json.quote(l.model), tk_json.quote(l.provider), tk_json.quote(l.variant), l.parallel, int(l.approval))
	for &r, i in l.roles {
		if i > 0 { strings.write_byte(&b, ',') }
		fmt.sbprintf(&b, `{{"agent":%s,"model":%s,"count":%d,"mission":%s}}`, tk_json.quote(r.agent), tk_json.quote(r.model), r.count, tk_json.quote(ui.line_edit_string(&r.mission)))
	}
	strings.write_string(&b, "]}")
	if !store.set(&app.stores.swarm_templates, fmt.tprintf("%s %s", server, name), strings.to_string(b)) { return false }
	l.templates_ver += 1
	return true
}

// Template `name` of this server into the form; false: none of that name.
swarm_template_load :: proc(app: ^App, name: string) -> bool {
	l := &app.swarm_launch
	text, ok := store.get(&app.stores.swarm_templates, fmt.tprintf("%s %s", pins_server(app), name))
	if !ok { return false }
	v := json_of_own(app, "swarm template", text)
	if v == nil { return false }
	put(&l.agent, tk_json.text(v, "agent")); put(&l.model, tk_json.text(v, "model"))
	put(&l.provider, tk_json.text(v, "provider")); put(&l.variant, tk_json.text(v, "variant"))
	l.parallel = clamp(int(tk_json.number(v, "parallel")), 1, SWARM_MOST)
	if a := int(tk_json.number(v, "approval")); a >= 0 && a < len(Approval) && Approval(a) != .Custom { l.approval = Approval(a) }
	roles_clear(l)
	for r in tk_json.array(v, "roles") {
		role_add(l, {tk_json.text(r, "agent"), tk_json.text(r, "model"), tk_json.text(r, "mission"), int(tk_json.number(r, "count"))})
	}
	for n, i in swarm_templates(app) { if n == name { l.from = len(SWARM_PRESETS) + i } }
	l.stale = true
	return true
}

// The palette's templates, under `>`: "Swarm: <name>" opens the form with it.
swarm_templates_source_add :: proc(app: ^App) {
	l := &app.swarm_launch
	l.source = {
		name = "swarm_template", title = i18n.later("Swarm templates"), prefix = .Commands, plain = true, remember = true,
		enter = i18n.later("Open"), read = templates_read, act = templates_act, user = app,
		// (a save, or another server: another list)
		poll = proc(_: ^ui.Command_Palette, src: ^ui.Palette_Source) { app := (^App)(src.user); src.version = app.swarm_launch.templates_ver * 64 + u64(app.server + 2) },
	}
	ui.palette_add(&app.palette.pal, &l.source)
}

@(private = "file")
templates_read :: proc(p: ^ui.Command_Palette, src: ^ui.Palette_Source, q: ui.Palette_Question) {
	app := (^App)(src.user)
	a: ui.Palette_Answer
	al := ui.palette_answer_allocator(&a)
	names := swarm_templates(app)
	a.items = make([]ui.Palette_Item, len(names), al)
	for n, i in names {
		a.items[i] = ui.palette_item_clone({id = n, title = fmt.tprintf(i18n.tr("Swarm: %s"), n), icon = lucide.NETWORK, group = i18n.tr("Swarm templates")}, al)
	}
	ui.palette_answer(q, &a)
}

@(private = "file")
templates_act :: proc(p: ^ui.Command_Palette, src: ^ui.Palette_Source, c: ui.Palette_Choice) {
	app := (^App)(src.user)
	swarm_launch_from_composer(app)
	swarm_template_load(app, c.id)
	swarm_launch_refresh(app)
}

////////////////////////////////
// The form

// The dropdowns' lists, made when the server's catalog changed, not at each build.
@(private = "file")
lists_keep :: proc(app: ^App) {
	l := &app.swarm_launch
	if l.lists_ver == app.cx.catalog_version + 1 { return }
	l.lists_ver = app.cx.catalog_version + 1
	a := arena_renew(&l.lists_arena)
	coord := make([dynamic]string, a)
	roles := make([dynamic]string, a)
	for g in app.agents {
		if g.mode != "subagent" { append(&coord, strings.clone(g.id, a)) }
		if g.mode != "primary" { append(&roles, strings.clone(g.id, a)) }
	}
	l.coord_agents, l.role_agents = coord[:], roles[:]
	l.model_labels = make([]string, len(app.models) + 1, a)
	l.model_keys = make([]string, len(app.models) + 1, a)
	for m, i in app.models {
		l.model_labels[i + 1] = strings.clone(model_label(m), a)
		l.model_keys[i + 1] = strings.clone(model_key(m.provider, m.id), a)
	}
}

// `list` with `value` in it: a value the server does not list (a template of another server) shows as itself, chosen.
@(private = "file")
with_value :: proc(list: []string, value: string) -> (items: []string, at: int) {
	for s, i in list { if s == value { return list, i } }
	if value == "" { return list, -1 }
	return append_one(list, value), len(list)
}

@(private = "file")
append_one :: proc(list: []string, s: string) -> []string {
	out := make([]string, len(list) + 1, context.temp_allocator)
	copy(out, list)
	out[len(list)] = s
	return out
}

@(private = "file")
COUNTS := [SWARM_MOST]string{"1", "2", "3", "4", "5", "6", "7", "8"}

// A dropdown of the models: the first item says what no choice means.
@(private = "file")
model_dropdown :: proc(id: string, l: ^Swarm_Launch, key: string, none: string) -> (chosen: string, changed: bool) {
	labels := make([]string, len(l.model_labels), context.temp_allocator)
	copy(labels, l.model_labels)
	labels[0] = none
	keys := l.model_keys
	at := 0
	for k, i in keys { if i > 0 && k == key { at = i } }
	if at == 0 && key != "" {   // (one the server does not list: itself)
		labels = append_one(labels, key)
		keys = append_one(keys, key)
		at = len(keys) - 1
	}
	if ui.dropdown(id, labels, &at) { return keys[at], true }
	return key, false
}

// "provider/id" ("" none), and back.
@(private = "file")
model_ref :: proc(provider, model: string) -> string { return model == "" ? "" : model_key(provider, model) }

@(private = "file")
split_model_ref :: proc(key: string) -> (provider, model: string) {
	if i := strings.index_byte(key, '/'); i >= 0 { return key[:i], key[i + 1:] }
	return "", key
}

swarm_launch_view :: proc(v: ^ui.View, app: ^App) {
	l := &app.swarm_launch
	em := ui.font_size()
	lists_keep(app)
	swarm_launch_refresh(app)
	go := false
	// (the roles and the instruction grow: the body scrolls between the title and the buttons, which stay in sight)
	ui.next({width = ui.fill(), height = ui.fill()})
	if ui.scroll_y("###sl_scroll") { if ui.dialog_body("swarm_launch_body") {
		// Start from: the presets, then this server's templates
		templates := swarm_templates(app)
		starts := make([]string, len(SWARM_PRESETS) + len(templates), context.temp_allocator)
		for p, i in SWARM_PRESETS { starts[i] = i18n.tr(p.name) }
		for n, i in templates { starts[len(SWARM_PRESETS) + i] = n }
		if ui.form_row(i18n.tr("Start from")) {
			if ui.dropdown("###sl_from", starts, &l.from) {
				if l.from < len(SWARM_PRESETS) { swarm_launch_preset(app, l.from) } else { swarm_template_load(app, templates[l.from - len(SWARM_PRESETS)]) }
			}
		}
		ui.space(ui.SPACE_2)
		if ui.form_row(i18n.tr("Goal")) {
			ui.next({width = ui.fill(), height = ui.children_sum()})
			if ui.well("###sl_goal_w") {
				if ui.tags("bare") {
					ui.next({width = ui.fill(), text_pad = em * 0.5})
					if ui.text_edit("###sl_goal", &l.goal, {placeholder = i18n.tr("What the swarm must reach"), wrap = true, auto_height = true, min_lines = 3, max_lines = 8}).changed { l.stale = true }
				}
			}
		}
		ui.space(ui.SPACE_2)
		if ui.form_row(i18n.tr("Coordinator")) {
			ui.next({width = ui.fill(), height = ui.children_sum(), axis = .X, cross = .Center})
			if ui.row(.Center, id = "###sl_coord") {
				items, at := with_value(l.coord_agents, l.agent)
				ui.next({width = ui.px(math.round(em * 9)), height = ui.px(ui.control_height())})
				if ui.dropdown("###sl_coord_agent", items, &at) { put(&l.agent, items[at]); l.stale = true }
				ui.space(ui.SPACE_2)
				ui.next({width = ui.fill(), height = ui.px(ui.control_height())})
				if key, changed := model_dropdown("###sl_coord_model", l, model_ref(l.provider, l.model), i18n.tr("The server's default")); changed {
					provider, model := split_model_ref(key)
					put(&l.provider, provider); put(&l.model, model); put(&l.variant, "")
				}
			}
		}
		ui.space(ui.SPACE_3)
		section_label("sl_roles", i18n.tr("ROLES"), em)
		remove := -1
		for &r, i in l.roles {
			ui.next({width = ui.fill(), height = ui.children_sum(), axis = .X, cross = .Center})
			if ui.row(.Center, id = fmt.tprintf("###sl_role_%d", i)) {
				list := len(l.role_agents) > 0 ? l.role_agents : []string{SWARM_ROLE_AGENT}
				items, at := with_value(list, r.agent)
				ui.next({width = ui.px(math.round(em * 9)), height = ui.px(ui.control_height())})
				if ui.dropdown("###agent", items, &at) { put(&r.agent, items[at]); l.stale = true }
				ui.space(ui.SPACE_2)
				ui.next({width = ui.fill(), height = ui.px(ui.control_height())})
				if key, changed := model_dropdown("###model", l, r.model, i18n.tr("The agent's model")); changed { put(&r.model, key); l.stale = true }
				ui.space(ui.SPACE_2)
				count := r.count - 1
				ui.next({height = ui.px(ui.control_height())})
				if ui.dropdown("###count", COUNTS[:], &count) { r.count = count + 1; l.stale = true }
				ui.space(ui.SPACE_1)
				if ui.button("###rm", "", lucide.X, {face = .Ghost, tip = i18n.tr("Remove this role"), disabled = len(l.roles) == 1}).clicked { remove = i }
			}
			ui.space(ui.SPACE_1)
			if field_line(fmt.tprintf("###sl_mission_%d", i), &r.mission, i18n.tr("Its mission, in one sentence"), em).changed { l.stale = true }
			ui.space(ui.SPACE_2)
		}
		if remove >= 0 {
			r := &l.roles[remove]
			delete(r.agent); delete(r.model); ui.line_edit_destroy(&r.mission)
			ordered_remove(&l.roles, remove)
			l.stale = true
		}
		if ui.button("sl_add", i18n.tr("Add a role"), lucide.PLUS, {face = .Ghost}).clicked { role_add(l, {SWARM_ROLE_AGENT, "", "", 1}) }
		ui.space(ui.SPACE_3)
		if ui.form_row(i18n.tr("At once")) {
			at := l.parallel - 1
			ui.next({width = ui.px(math.round(em * 5)), height = ui.px(ui.control_height())})
			if ui.dropdown("###sl_parallel", COUNTS[:], &at) { l.parallel = at + 1; l.stale = true }
		}
		ui.space(ui.SPACE_2)
		if ui.form_row(i18n.tr("Approvals")) {
			words := [?]string{i18n.tr(APPROVAL_WORDS[.Configured]), i18n.tr(APPROVAL_WORDS[.Allow_Edits]), i18n.tr(APPROVAL_WORDS[.Allow_All]), i18n.tr(APPROVAL_WORDS[.Ask_All])}
			at := int(l.approval)
			if ui.dropdown("###sl_approval", words[:], &at) { l.approval = Approval(at) }
		}
		ui.space(ui.SPACE_3)
		// the fold: the text that goes, editable
		if ui.button("sl_fold", i18n.tr("Instruction"), l.shown ? lucide.CHEVRON_DOWN : lucide.CHEVRON_RIGHT, {face = .Ghost, left = true}).clicked { l.shown = !l.shown }
		if l.shown {
			ui.space(ui.SPACE_1)
			ui.next({width = ui.fill(), height = ui.children_sum()})
			if ui.well("###sl_instr_w") {
				if ui.tags("bare") {
					ui.next({width = ui.fill(), font = app.mono, text_pad = em * 0.5})
					if ui.text_edit("###sl_instr", &l.instruction, {wrap = true, auto_height = true, min_lines = 6, max_lines = 12}).changed { l.edited = true }
				}
			}
			if l.edited {
				ui.space(ui.SPACE_1)
				if ui.button("sl_regen", i18n.tr("Generate again"), lucide.REFRESH_CW, {face = .Ghost}).clicked { l.edited, l.stale = false, true }
			}
		}
	} }
	if ui.dialog_buttons("swarm_launch_buttons") {
		if l.naming {
			ui.next({width = ui.px(math.round(em * 14)), height = ui.children_sum()})
			if ui.column(id = "###sl_name_box") {
				res := field_line("###sl_name", &l.name, i18n.tr("Template name"), em)
				if res.committed && swarm_template_save(app, ui.line_edit_string(&l.name)) { l.naming = false; ui.line_edit_clear(&l.name) }
				if res.cancelled { l.naming = false }
			}
		} else if pins_server(app) != "" {
			if ui.button("sl_save", i18n.tr("Save as template"), lucide.SAVE, {face = .Ghost}).clicked { l.naming = true }
		}
		if ui.button("sl_cancel", i18n.tr("Cancel")).clicked { ui.view_end(v, ui.VIEW_CANCELLED) }
		if ui.button("sl_go", i18n.tr("Launch"), lucide.NETWORK, {intent = .Primary, disabled = !online(app)}).clicked { go = true }
	}
	if go { swarm_launch_go(app) }
}
