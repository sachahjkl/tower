package tower

// Launch a swarm (src/md/features/swarm-launch.md): the instruction a preset makes, the launch's requests and the swarm view
// it opens, the templates per server on the store's worker, /swarm's form, and a picture of the form.

import "base:runtime"
import "core:fmt"
import "core:strings"
import "core:testing"
import "gt:config"
import "gt:fsx"
import store "gt:store"
import "gt:ui"
import session "gt:testkit/session"
import "gt:testkit/unwatched"

// The Review preset with a model on its reviewers gives this text, word for word: the goal, the agents and their models, the
// counts, the limit at once, the subagent tool's fields, the reports and the synthesis.
@(test)
the_review_preset_makes_its_instruction :: proc(t: ^testing.T) {
	p := SWARM_PRESETS[0]
	roles := make([]Swarm_Role, len(p.roles), context.temp_allocator)
	copy(roles, p.roles)
	roles[0].model = "anthropic/claude-sonnet-5-5"
	got := swarm_instruction({goal = "  Review the parser's change.\n", roles = roles, parallel = p.parallel})
	want := "# Goal\n\nReview the parser's change.\n\n" +
		"# Your job\n\nYou are the coordinator of a team of sub-agents. Plan the work, give it to the sub-agents, check their reports and write the synthesis. Do not do the sub-agents' work yourself.\n\n" +
		"# Roles\n\n" +
		"1. Agent `general`, model `anthropic/claude-sonnet-5-5`, at most 3 sub-agents: Review the change for one concern each (correctness, design, tests); report each problem with its file and line.\n" +
		"2. Agent `general`, at most 1 sub-agent: Judge: after the reviewers, keep the problems that are real, rank them, and say what must change.\n" +
		"\n# Rules\n\n" +
		"- Split the goal into tasks. Give each task to one sub-agent of a role. Never start more sub-agents of a role than its number.\n" +
		"- Start a sub-agent with the `subagent` tool: `agent` is the role's agent, `model` the role's model when the role names one (else leave it out), `description` a label of 3 to 5 words, `prompt` the task.\n" +
		"- A sub-agent starts with no context: put in its prompt all it needs (the goal, the files, the constraints, what the others found).\n" +
		"- Run at most 3 sub-agents at the same time.\n" +
		"- Sub-agents run in the background. When the limit is reached, end your turn: a `<background-result kind=\"subagent\">` message comes when each one goes idle. Do not sleep or poll.\n" +
		"- A role whose mission needs the reports of another role starts after those reports are in.\n" +
		"- Sub-agents do not start sub-agents of their own.\n" +
		"- Tell each sub-agent to end with a short report: what it did, what it found, what is left.\n" +
		"\n# The end\n\nWhen every report is in, end with a synthesis for the person: the result, the decisions and why, what is left open.\n"
	testing.expect_value(t, got, want)
	// one at a time says so, in place of the limit
	one := swarm_instruction({goal = "x", roles = roles, parallel = 1})
	testing.expect(t, strings.contains(one, "- Run one sub-agent at a time: start the next one when the report of the previous one is in.\n"), one)
	testing.expect(t, !strings.contains(one, "at the same time"), one)
}

// A role's agent the server does not list, or one that cannot be a sub-agent (primary), is general; one it lists stays.
@(test)
a_role_without_its_agent_runs_as_general :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := bench_new()
	defer swarm_launch_free(app)
	agents_set(app, {{"build", "primary"}, {"general", "subagent"}, {"reviewer", "all"}})
	swarm_launch_open(app, "Find the slow query")
	swarm_launch_preset(app, 1)   // (Research then build: explore, then general)
	plan := swarm_launch_plan(app)
	testing.expect_value(t, plan.roles[0].agent, "general")
	testing.expect_value(t, plan.roles[1].agent, "general")
	testing.expect_value(t, swarm_role_agent(app, "build"), "general")
	testing.expect_value(t, swarm_role_agent(app, "reviewer"), "reviewer")
	agents_set(app, {{"explore", "subagent"}})
	testing.expect_value(t, swarm_launch_plan(app).roles[0].agent, "explore")
	// (the instruction follows the fields: made again when one changed)
	testing.expect(t, strings.contains(ui.text_edit_string(&app.swarm_launch.instruction), "Find the slow query"), "the goal in the instruction")
}

// Launch: a new session with the approvals chosen, the coordinator's agent, its model, then the instruction as its prompt; the
// preferences of new sessions untouched; the form closed; the swarm view open in the main view on the new session.
@(test)
the_launch_makes_the_session_and_opens_the_swarm_on_it :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := bench_new()
	defer swarm_launch_free(app)
	main := main_pane(app)
	open_chat(app, "a")
	bench_clear(app)
	ui.text_edit_set(&main.composer.area, "/swarm Ship the release")
	submit_prompt(app, main)
	l := &app.swarm_launch
	testing.expect(t, ui.view_is_open(&app.program_views, SWARM_LAUNCH_VIEW), "the form open")
	put_text :: proc(s: ^string, v: string) { delete(s^); s^ = strings.clone(v) }
	put_text(&l.agent, "build"); put_text(&l.model, "opus"); put_text(&l.provider, "claude-agent"); put_text(&l.variant, "high")
	l.approval = .Allow_All
	swarm_launch_go(app)
	testing.expect(t, !ui.view_is_open(&app.program_views, SWARM_LAUNCH_VIEW), "the form closed")
	testing.expect_value(t, ui.text_edit_string(&main.composer.area), "")

	created := bench_take(t, .Created)
	testing.expect_value(t, created.method, "POST")
	testing.expect_value(t, created.path, "/api/session")
	testing.expect(t, strings.contains(created.body, `"permissions":[{"action":"*","resource":"*","effect":"allow"}]`), created.body)
	testing.expect_value(t, bench_count(.Prompt), 0)
	bench_answer(app, created, 200, `{"data":{"id":"s1"}}`)
	testing.expect_value(t, main.chat.id, "s1")
	// (asked for the main zone: no window builds here, so the view's machine is still opening; swarm_main_on alone asks for
	// the graph's keyboard)
	testing.expect(t, ui.view_is_open(&app.program_views, SWARM_VIEW) && app.swarm.focus_due, "the swarm asked in the main view")

	agent := bench_take(t, .Session_Agent)
	testing.expect_value(t, agent.path, "/api/session/s1/agent")
	testing.expect_value(t, agent.body, `{"agent":"build"}`)
	bench_answer(app, agent, 200, `{"data":{}}`)
	model := bench_take(t, .Session_Model)
	testing.expect_value(t, model.path, "/api/session/s1/model")
	testing.expect_value(t, model.body, `{"model":{"id":"opus","providerID":"claude-agent","variant":"high"}}`)
	bench_answer(app, model, 200, `{"data":{}}`)
	prompt := bench_take(t, .Prompt)
	testing.expect_value(t, prompt.path, "/api/session/s1/prompt")
	testing.expect(t, strings.has_prefix(prompt.body, `{"text":"# Goal\n\nShip the release\n\n`), prompt.body)
	testing.expect(t, strings.contains(prompt.body, "the `subagent` tool"), prompt.body)
	bench_answer(app, prompt, 200, `{"data":{}}`)
	testing.expect_value(t, len(app.cx.outgoing), 0)
	testing.expect_value(t, config.string_of(&app.cfg_prefs, "session.agent"), "")
	testing.expect_value(t, config.string_of(&app.cfg_prefs, "session.model"), "")
}

// /swarm opens the form with what follows it as the goal; the composer keeps its text until the launch (nothing sent, nothing lost
// on a cancel). On the home page too.
@(test)
slash_swarm_opens_the_form_with_the_goal :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := bench_new()
	defer swarm_launch_free(app)
	main := main_pane(app)
	ui.text_edit_set(&main.composer.area, "/swarm Fix the flaky tests\nin the parser")
	submit_prompt(app, main)
	testing.expect(t, ui.view_is_open(&app.program_views, SWARM_LAUNCH_VIEW), "the form open")
	testing.expect_value(t, ui.text_edit_string(&app.swarm_launch.goal), "Fix the flaky tests\nin the parser")
	testing.expect_value(t, ui.text_edit_string(&main.composer.area), "/swarm Fix the flaky tests\nin the parser")
	testing.expect_value(t, bench_count(.Created) + bench_count(.Prompt), 0)
	testing.expect(t, strings.has_prefix(ui.text_edit_string(&app.swarm_launch.instruction), "# Goal\n\nFix the flaky tests\nin the parser\n"), "the instruction made")
}

// Templates are per server, in the store: a save shows on its server only, the store's worker writes the file, a load puts the
// roles and the rules back (not the goal).
@(test)
templates_are_kept_per_server_by_the_store :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := bench_new()
	defer swarm_launch_free(app)
	append(&app.servers, Server{name = "home", url = "http://home:4096"}, Server{name = "work", url = "http://work:4096"})
	app.server = 0
	dir := fmt.tprintf("%s/tower_swarm_templates", fsx.temp_dir(context.temp_allocator))
	fsx.remove_tree(dir)
	fsx.make_dirs(dir)
	defer fsx.remove_tree(dir)
	path := fmt.tprintf("%s/%s", dir, SWARM_TEMPLATES_FILE)
	store.open(&app.stores.swarm_templates, path)
	defer store.close(&app.stores.swarm_templates)

	l := &app.swarm_launch
	swarm_launch_open(app, "a goal that is not kept")
	swarm_launch_preset(app, 2)
	l.parallel = 2
	testing.expect(t, swarm_template_save(app, "  fixes  "), "saved")
	testing.expect_value(t, len(swarm_templates(app)), 1)
	testing.expect_value(t, swarm_templates(app)[0], "fixes")
	app.server = 1
	testing.expect_value(t, len(swarm_templates(app)), 0)
	testing.expect(t, !swarm_template_load(app, "fixes"), "not on another server")
	app.server = 0

	// the worker writes it: the file has it, the next start reads it
	store.flush(&app.stores.swarm_templates)
	again: store.Store
	store.open(&again, path)
	text, ok := store.get(&again, "http://home:4096 fixes")
	store.close(&again)
	testing.expect(t, ok && strings.contains(text, `"parallel":2`) && !strings.contains(text, "not kept"), text)

	swarm_launch_preset(app, 0)
	testing.expect(t, swarm_template_load(app, "fixes"), "loaded")
	testing.expect_value(t, len(l.roles), 1)
	testing.expect_value(t, l.roles[0].count, 4)
	testing.expect_value(t, l.parallel, 2)
	testing.expect_value(t, l.from, len(SWARM_PRESETS))
	testing.expect_value(t, ui.text_edit_string(&l.goal), "a goal that is not kept")
}

// The form in the window with the Review preset and its instruction open, wide then narrow, measured on the frame shown: every
// row's control starts at one x and is left of the scroll bar's gutter; each label's top is its control's; the scroll area ends
// above the footer. The pictures: build/session/bench_app/swarm-launch.png, swarm-launch-narrow.png.
@(test)
the_launch_form_is_one_grid :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		agents_set(app, {{"build", "primary"}, {"plan", "primary"}, {"general", "subagent"}, {"explore", "subagent"}})
		swarm_launch_open(app, "Review the change to the session list: the new sort, its cache and its tests.")
		app.swarm_launch.shown = true
		session.frames(s, 8)
		for words in ([]string{"Start from", "Goal", "Coordinator", "Roles", "At once", "Approvals", "Instruction", "Launch", "Save as template"}) {
			testing.expectf(t, session.find_text(s, words) != nil, "the form says %q", words)
		}
		form_measured(t, s)
		session.save_png(s, "swarm-launch.png")
		session.resize(s, {760, BENCH_SIZE.y})
		session.frames(s, 8)
		form_measured(t, s)
		session.save_png(s, "swarm-launch-narrow.png")
	})
}

@(private = "file")
form_measured :: proc(t: ^testing.T, s: ^session.Session) {
	scroll := session.get(s, "sl_scroll")
	footer := session.get(s, "sl_footer")
	if scroll == nil || footer == nil { return }
	testing.expectf(t, scroll.rect.max.y <= footer.rect.min.y + 0.5, "the scroll area above the footer: %v, %v", scroll.rect, footer.rect)
	gutter := f32(9) * ui.scale()   // (the thin bar: the bench's)
	x: f32 = -1
	for id in ([]string{"gr_from", "gr_goal", "gr_coord", "gr_roles", "gr_parallel", "gr_approval", "gr_instr"}) {
		row := session.get(s, id)
		if row == nil { continue }
		label, ctl := session.get(s, "lbl", within = row), session.get(s, "ctl", within = row)
		if label == nil || ctl == nil || ctl.first == nil { continue }
		first := ctl.first
		if x < 0 { x = first.rect.min.x }
		testing.expectf(t, abs(first.rect.min.x - x) <= 1, "%s: its control at x %v, the grid's %v", id, first.rect.min.x, x)
		testing.expectf(t, abs(label.rect.min.y - first.rect.min.y) <= 2, "%s: its label's top %v, its control's %v", id, label.rect.min.y, first.rect.min.y)
		testing.expectf(t, ctl.rect.max.x <= scroll.rect.max.x - gutter - 4, "%s: its controls end at %v, the bar's gutter at %v", id, ctl.rect.max.x, scroll.rect.max.x - gutter)
		testing.expectf(t, label.rect.max.x < first.rect.min.x, "%s: the label before its control", id)
	}
	testing.expect(t, x > 0, "the rows found")
}

// The server's agents, as GET /api/agent gives them (id, mode).
@(private = "file")
agents_set :: proc(app: ^App, list: [][2]string) {
	agents_clear(app)
	for a in list { append(&app.agents, Agent_Info{id = strings.clone(a[0]), name = strings.clone(a[0]), description = strings.clone(""), mode = strings.clone(a[1])}) }
	app.swarm_launch.stale = true
}
