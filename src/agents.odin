// The agents' dialog (agents.md): an agent entry is a name, the command line that starts it, the folder its sessions
// start in. Presets fill the command for the agents Tower knows; each is looked for on the PATH on a chore (a stat per
// folder of the PATH: never on the interface's thread), and the dialog says which are not found.
package tower

import "core:fmt"
import "core:math"
import "core:os"
import "core:strings"
import "core:sync"
import tasks "gt:tasks"
import process "gt:process"
import "gt:ui"
import lucide "gt:lucide"
import i18n "gt:i18n"

Agent_Preset :: struct {
	label:   string,   // its name (a product's: not translated)
	program: string,   // the file the PATH must have
	command: string,   // the command line that starts it as an ACP agent
	login:   string,   // what a person runs in a terminal to sign in ("": the command line and --login)
	npx:     string,   // the command line through npx when the PATH has npx and not the program ("": none)
}

// (agents.md, "How each agent starts")
AGENT_PRESETS := [?]Agent_Preset{
	{label = "Antigravity", program = "agy", command = "agy acp", login = "agy acp --login"},
	{label = "Gemini CLI", program = "gemini", command = "gemini --acp", login = "gemini"},
	{label = "Claude Code", program = "claude-agent-acp", command = "claude-agent-acp", login = "claude", npx = "npx -y @agentclientprotocol/claude-agent-acp"},
	{label = "Codex", program = "codex-acp", command = "codex-acp", login = "codex login"},
}

Preset_Found :: enum u8 { Unknown, Found, Through_Npx, Missing }

// The command line a preset fills, given what the PATH has.
preset_command :: proc(p: Agent_Preset, found: Preset_Found) -> string { return found == .Through_Npx ? p.npx : p.command }

Agent_Edit :: struct {
	index:   int,   // the entry edited (-1: a new one)
	name, command, folder: ui.Line_Edit,
	found:   [len(AGENT_PRESETS)]Preset_Found,   // (atomic: a chore writes them)
	looking: bool,                               // (atomic) a look on the PATH is under way
}

agent_edit_open :: proc(app: ^App, i: int) {
	e := &app.agent_edit
	ui.view_open(&app.program_views, AGENT_VIEW, app)
	e.index = i
	if i >= 0 {
		s := app.servers[i]
		ui.line_edit_set(&e.name, s.name)
		ui.line_edit_set(&e.command, s.command)
		ui.line_edit_set(&e.folder, s.folder)
	} else {
		p := AGENT_PRESETS[0]
		ui.line_edit_set(&e.name, p.label)
		ui.line_edit_set(&e.command, p.command)
		ui.line_edit_set(&e.folder, "")
	}
	if !sync.atomic_load(&e.looking) {
		sync.atomic_store(&e.looking, true)
		tasks.add(&app.cx.chores, agent_presets_look, app)
	}
}

// (A chore.) Which presets the PATH has.
@(private = "file")
agent_presets_look :: proc(data: rawptr) {
	app := (^App)(data)
	e := &app.agent_edit
	path := os.get_env("PATH", context.temp_allocator)
	pathext := os.get_env("PATHEXT", context.temp_allocator)
	exists :: proc(path: string, user: rawptr) -> bool { return os.exists(path) }
	_, npx := process.resolve_command("npx", path, pathext, ODIN_OS == .Windows, exists, allocator = context.temp_allocator)
	for p, i in AGENT_PRESETS {
		_, ok := process.resolve_command(p.program, path, pathext, ODIN_OS == .Windows, exists, allocator = context.temp_allocator)
		found := ok ? Preset_Found.Found : .Missing
		if !ok && npx && p.npx != "" { found = .Through_Npx }
		sync.atomic_store(&e.found[i], found)
	}
	sync.atomic_store(&e.looking, false)
	free_all(context.temp_allocator)
	ui.post(&app.state, proc(data: rawptr, word: u64) {}, nil)   // (a frame: the dialog says what was found)
}

AGENT_VIEW_W_EM :: 36

agent_view :: proc(v: ^ui.View, app: ^App) {
	e := &app.agent_edit
	em := ui.font_size()
	ui.view_title(v, e.index >= 0 ? i18n.tr("Edit the agent") : i18n.tr("Add an agent"))
	ui.space(ui.SPACE_4)
	// the presets: a click fills the name and the command
	ui.next({width = ui.fill(), height = ui.children_sum(), axis = .X})
	if ui.row(id = "###presets") {
		ui.space(ui.PAGE_MARGIN)
		ui.next({width = ui.fill(), height = ui.children_sum(), gap = {em * ui.SPACE_2, em * ui.SPACE_2}})
		if ui.flow({em * ui.SPACE_2, em * ui.SPACE_2}, "###pf") {
			command := strings.trim_space(ui.line_edit_string(&e.command))
			for p, i in AGENT_PRESETS {
				found := sync.atomic_load(&e.found[i])
				line := preset_command(p, found)
				label := found == .Missing ? fmt.tprintf(i18n.tr("%s (not found)"), p.label) : p.label
				sig := ui.button(p.program, ui.text_shown(label), lucide.BOT, {face = command == line ? .Toggled : .Raised, height = math.round(em * BUTTON_COMPACT_H_EM)})
				if sig.clicked {
					ui.line_edit_set(&e.name, p.label)
					ui.line_edit_set(&e.command, line)
				}
				if ui.hovered_for(sig) { if ui.tooltip() { ui.tooltip_text(line) } }
			}
			if ui.button("custom", i18n.tr("Custom"), lucide.PENCIL, {face = .Ghost, height = math.round(em * BUTTON_COMPACT_H_EM)}).clicked {
				ui.line_edit_set(&e.name, "")
				ui.line_edit_set(&e.command, "")
			}
		}
		ui.space(ui.PAGE_MARGIN)
	}
	ui.space(ui.SPACE_3)
	r1 := agent_field("###an", i18n.tr("Name"), "Antigravity", &e.name, em)
	r2 := agent_field("###ac", i18n.tr("Command"), "agy acp", &e.command, em)
	r3 := agent_field("###af", i18n.tr("Folder"), i18n.tr("your home folder"), &e.folder, em)
	ui.space(ui.SPACE_4)
	name := strings.trim_space(ui.line_edit_string(&e.name))
	command := strings.trim_space(ui.line_edit_string(&e.command))
	taken := false
	for s, i in app.servers { if s.name == name && i != e.index { taken = true } }
	valid := name != "" && command != "" && !taken
	save := r1.committed || r2.committed || r3.committed
	ui.next({width = ui.fill(), height = ui.children_sum(), axis = .X, cross = .Center})
	if ui.row(.Center) {
		ui.space(ui.PAGE_MARGIN)
		if e.index >= 0 {
			if ui.button("rm", i18n.tr("Remove"), lucide.TRASH_2, {intent = .Danger}).clicked {
				server_remove(app, e.index)
				ui.view_end(v, ui.VIEW_CANCELLED)
			}
		}
		ui.spacer(ui.fill())
		if taken { text("tk", i18n.tr("That name is taken"), ui.hue(.Red), ui.Style_Mod{font_size = math.round(em * FS_SMALL), height = ui.px(em * 1.5)}); ui.space(ui.SPACE_2) }
		if ui.button("cancel", i18n.tr("Cancel")).clicked { ui.view_end(v, ui.VIEW_CANCELLED) }
		ui.space(ui.CONTROL_GAP)
		if ui.button("ok", ui.text_shown(e.index >= 0 ? i18n.tr("Save and start") : i18n.tr("Add and start")), lucide.CHECK, {intent = .Success, disabled = !valid}).clicked { save = true }
		ui.space(ui.PAGE_MARGIN)
	}
	if save && valid {
		s := Server{name = strings.clone(name), command = strings.clone(command), folder = strings.clone(strings.trim_space(ui.line_edit_string(&e.folder)))}
		i := e.index
		if i >= 0 {
			roster_forget(app, app.servers[i].name)   // (another command is another agent: its rows come with its list)
			server_free(app.servers[i])
			app.servers[i] = s
		} else {
			append(&app.servers, s)
			i = len(app.servers) - 1
		}
		servers_save(app)
		ui.view_end(v, ui.VIEW_CANCELLED)
		server_connect(app, i, again = true)   // (another command: its live process goes)
	}
	ui.space(ui.SPACE_4)
}

@(private = "file")
agent_field :: proc(id, label, hint: string, f: ^ui.Line_Edit, em: f32) -> ui.Edit_Result {
	res: ui.Edit_Result
	ui.next({width = ui.fill(), height = ui.children_sum(), axis = .X, cross = .Center})
	if ui.row(.Center, id = id) {
		ui.space(ui.PAGE_MARGIN)
		text("k", label, ui.theme_color("weak text"), ui.Style_Mod{font_size = math.round(em * FS_NOTE), height = ui.px(em * 1.5)}, ui.px(em * 6))
		ui.next({width = ui.fill(), height = ui.px(math.round(em * FIELD_H_EM)), axis = .X, cross = .Center})
		if ui.well("###w", .X) {
			if ui.tags("bare") {
				ui.next({width = ui.fill(), height = ui.pct(1), text_pad = em * 0.5})
				res = ui.line_edit("###e", f, {placeholder = hint})
			}
		}
		ui.space(ui.PAGE_MARGIN)
	}
	ui.space(ui.SPACE_2)
	return res
}

AGENT_END_LINES :: 8   // of what the agent said on its standard error before it ended

// The home page of an agent that cannot go on: why, and what to do (agents.md, "Authentication").
agent_home_card :: proc(app: ^App, em: f32) {
	c := app.conn
	if c == nil || c.acp == nil { return }
	a := c.acp
	#partial switch app.link {
	case .Connecting:
		info_line(app, "###h_link", i18n.tr("Starting the agent…"), em, ui.hue(.Yellow))
		return
	case .Retrying:
		info_line(app, "###h_link", i18n.tr("The agent stopped; restarting…"), em, ui.hue(.Yellow))
		if a.end_text != "" {
			ui.next({width = ui.fill(), font = app.mono, font_size = math.round(em * FS_SMALL), flags = {.Text_Wrap}, fg = ui.theme_color("weak text"), text_pad = 0})
			ui.paragraph(fmt.tprintf("%s###h_why", label_safe(last_lines(a.end_text, AGENT_END_LINES))))
		}
	case .Agent_Sign_In:
		info_line(app, "###h_link", i18n.tr("Sign in first: run this command in a terminal, then try again."), em, ui.hue(.Yellow))
		ui.next({width = ui.fill(), height = ui.children_sum(), axis = .X, cross = .Center})
		if ui.row(.Center, id = "###h_login") {
			text("cmd", a.login, ui.theme_color("bright text"), ui.Style_Mod{font = app.mono, font_size = math.round(em * FS_NOTE)})
			ui.space(ui.SPACE_2)
			if ui.button("copy", i18n.tr("Copy"), lucide.COPY, {face = .Ghost, height = math.round(em * BUTTON_COMPACT_H_EM)}).clicked { clip_set(a.login) }
			ui.spacer(ui.fill())
		}
	case .Agent_Ended:
		heading := a.suspended ? i18n.tr("The agent crashed 3 times and was suspended.") : i18n.tr("The agent stopped.")
		info_line(app, "###h_link", heading, em, ui.hue(.Red))
		if a.end_text != "" {
			ui.next({width = ui.fill(), font = app.mono, font_size = math.round(em * FS_SMALL), flags = {.Text_Wrap}, fg = ui.theme_color("weak text"), text_pad = 0})
			ui.paragraph(fmt.tprintf("%s###h_why", label_safe(last_lines(a.end_text, AGENT_END_LINES))))
		}
	case:
		return
	}
	ui.space(ui.SPACE_2)
	ui.next({width = ui.fill(), height = ui.children_sum(), axis = .X, cross = .Center})
	if ui.row(.Center, id = "###h_again") {
		if ui.button("again", i18n.tr("Try again"), lucide.REFRESH_CW).clicked { server_connect(app, app.server, again = true) }
		ui.spacer(ui.fill())
	}
}

// The last n lines of a text (a view of it).
last_lines :: proc(s: string, n: int) -> string {
	t := strings.trim_right_space(s)
	count := 0
	for i := len(t) - 1; i >= 0; i -= 1 {
		if t[i] != '\n' { continue }
		count += 1
		if count == n { return t[i + 1:] }
	}
	return t
}
