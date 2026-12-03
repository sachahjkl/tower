// The dock under the conversation (permission requests, then the composer) and the composer: its text, its toolbar, the agent,
// the model and how hard it thinks, sending.
package tower

import "core:fmt"
import "core:math"
import "core:slice"
import "core:strings"
import "gt:platform"
import "gt:ui"
import tk_json "gt:json"
import lucide "gt:lucide"
import i18n "gt:i18n"

// The composer: its text and focus, what goes with the prompt, and what each session's composer keeps while another is shown.
Composer :: struct {
	area:        ui.Text_Edit,
	focused:     bool,
	focus_next:  bool,                    // the composer takes the focus at its next build
	edit_key:    ui.Key,                  // the editor's box: what a paste of its menu (ui.edit_menu) answers to
	history:     History,                 // Up and Down: the session's prompts (history.odin)
	mentions:    Mentions,                // @ (files.odin)
	slash_pick:  Slash_Pick,              // / (slash.odin)
	attachments: [dynamic]Attachment,     // what goes with the prompt (attachments.odin)
	attaching:   [dynamic]^Attach_Job,    // files being read and encoded for a composer, on threads (attach_done takes them out)
	fork_prompt: string,                  // the prompt a fork left out, for the composer of the new session (owned)
	drafts_seen: string,                  // the composer's text when drafts_track last looked (owned)
	model_label: Model_Label_Cache,       // what the model tool says (composer_model_label)
	hint:        struct { shown: bool, width: f32 },   // the keys' hint in this build, and its room when it last showed
}

// The model tool's label and name, found in the server's list when the model or the list changes, not at each frame.
// Fixed buffers: nothing to free with the pane.
Model_Label_Cache :: struct {
	key:     [MODEL_LABEL_CACHE_BYTES]u8,   // model_key of the model it was made for
	key_len: int,
	text:    [MODEL_LABEL_CACHE_BYTES]u8,   // model_label: "provider/name"
	text_len: int,
	name:    [MODEL_LABEL_CACHE_BYTES]u8,   // the name alone
	name_len: int,
	version: u64,                           // catalog_version it was made at
}

////////////////////////////////
// The dock: permission requests and the composer

dock :: proc(app: ^App, pane: ^Chat_Pane, em: f32, side, col: f32) {
	ui.next({width = ui.fill(), height = ui.children_sum(), axis = .X})
	if ui.row(id = "###dock") {
		ui.spacer(ui.px(side))
		ui.next({width = ui.px(col), height = ui.children_sum(), axis = .Y})
		if ui.column(id = "###dockcol") {
			is_main := pane == main_pane(app)   // (the activity is the main view's: chat-panes.md, Layer 2)
			goal_strip(app, pane, em)
			if is_main { activity_strip(app, em) }
			for &p in app.permissions {
				if p.session == pane.chat.id { permission_card(app, &p, em) }
			}
			forms_dock(app, pane, em)
			queue_list(app, pane, em)
			// (the free usage used up and nothing paid: nothing the composer sends could run)
			if free_limit_active(app) { free_limit_panel(app, em) } else { composer(app, pane, em) }
			if is_main { activity_tray(app, em) }
			ui.space(ui.SPACE_4)
		}
	}
}

permission_card :: proc(app: ^App, p: ^Permission, em: f32) {
	if ui.card("", id = fmt.tprintf("###perm_%s", p.id), o = warm_card(ui.hue(.Yellow))) {
		ui.next({width = ui.fill(), height = ui.children_sum(), axis = .X, cross = .Center})
		if ui.row(.Center, id = "###r") {
			glyph(lucide.SHIELD, ui.hue(.Yellow), math.round(em * ICON_LARGE), em * 1.6)
			ui.space(ui.ICON_GAP)
			ui.next({width = ui.fill(), height = ui.children_sum(), axis = .Y})
			if ui.column() {
				text("a", fmt.tprintf(i18n.tr("Permission requested: %s"), p.action), ui.hue(.Yellow), ui.Style_Mod{font = app.mono_bold, font_size = math.round(em * FS_LABEL), height = ui.px(em * 1.5)}, ui.fill())
				detail := p.message != "" ? p.message : strings.join(p.resources, ", ", context.temp_allocator)
				text("d", detail, between("soft text", "hue_accent", 0.3), ui.Style_Mod{font = app.mono, font_size = math.round(em * FS_SMALL), height = ui.px(em * 1.4)}, ui.fill())
			}
			ui.space(ui.CONTROL_GAP)
			if ui.button("once", i18n.tr("Allow once"), lucide.CHECK, {intent = .Success, disabled = p.replying}).clicked { reply_permission(app, p, "once") }
			if p.savable {
				ui.space(ui.CONTROL_GAP)
				if ui.button("always", i18n.tr("Always"), o = {intent = .Success, disabled = p.replying}).clicked { reply_permission(app, p, "always") }
			}
			ui.space(ui.CONTROL_GAP)
			if ui.button("reject", i18n.tr("Reject"), lucide.X, {intent = .Danger, disabled = p.replying}).clicked { reply_permission(app, p, "reject") }
		}
	}
	ui.space(ui.ITEM_GAP)
}

COMPOSER_MAX_LINES   :: 12
COMPOSER_HINT_ROOM_EM :: 1   // the room before the keys' hint in the bar: a group's (toolbar.odin), rounded up
COMPOSER_BUTTON_W_EM :: 2.6

composer :: proc(app: ^App, pane: ^Chat_Pane, em: f32) {
	// Enter sends, Shift+Enter breaks the line (the editor itself breaks on Enter and commits on Ctrl+Enter). While a turn runs
	// one way queues and the other sends now: Enter and Ctrl+Enter, or in Ctrl+Enter mode Ctrl+Enter and Ctrl+Shift+Enter.
	submit, other, first := false, false, false
	keys := pane.composer.focused
	is_main := pane == main_pane(app)   // (the activity, and the keys typed with nothing focused, are the main view's)
	// (the tray's keys with the focus nowhere too: a click on one of its rows leaves it there)
	if is_main && app.activity.open && (pane.composer.focused || ui.focus_key() == 0) { activity_keys(app) }
	if keys { mention_keys(app, pane) }
	if keys { slash_keys(app, pane) }
	if keys { history_track(app, pane) }
	// (wherever the focus is: this Escape must not stop the run)
	if queue_editing(app, pane) && !overlay_open(app) && !history_browsing(app, pane) && !mention_takes_escape(app, pane) && ui.key_press(.Escape) { queue_edit_end(app, pane, .Cancel) }
	if pane.composer.focused && !app.prefs.ctrl_enter {   // (Ctrl+Enter mode: Enter breaks the line, the editor commits on Ctrl+Enter)
		if ui.key_press(.Return) { submit = true }
		if ui.key_press(.Return, {.Shift}) { area_insert(&pane.composer.area, "\n") }
	}
	if pane.composer.focused && app.prefs.ctrl_enter && ui.key_press(.Return, {.Ctrl, .Shift}) { submit, other = true, true }
	// Alt+Enter: queued first while a turn runs (queue_first_start), in either mode. Not while @ or / proposes: their Enter
	// takes a choice, and Alt+Enter is not one.
	if keys && !mention_shown(app, pane) && !slash_shown(app, pane) && ui.key_press(.Return, {.Alt}) { submit, first = true, true }
	ui.next({width = ui.fill(), height = ui.children_sum(), radius = 11 * ui.scale()})
	if ui.well("###composer_well", .Y, flags = {.Focus_Within, .Draw_Focus_Ring}) {
		// (its menu on all of it, the bar of its buttons and around the text too, after what is in it: an image keeps its own)
		card := ui.parent_box()
		defer ctx_check(app, card, .Composer, pane = pane)
		ui.space(ui.SPACE_2)
		escape_stop_banner(app, pane, em)
		queue_edit_banner(app, pane, em)
		mention_list(app, pane, em)
		slash_list(app, pane, em)
		attachments_row(app, pane, em)
		ui.next({width = ui.fill(), height = ui.children_sum(), axis = .X})
		if ui.row(id = "###edrow") {
			ui.space(ui.SPACE_1)
			if ui.tags("bare") {
				// Up and Down go through the history where they have nothing to move (the caret on the first line; going
				// through it, always); Down on the last line opens the tray of what runs. (Down moves the caret to the end
				// of the last line first: what tells is that it did not move.)
				down := false
				caret0 := pane.composer.area.cursor
				if keys && !(is_main && app.activity.open) {
					browsing := history_browsing(app, pane)
					if ui.key_pressed_peek(.Up) && (browsing || composer_on_first_line(app, pane)) {
						_ = ui.key_press(.Up)
						history_step(app, pane, 1)
					}
					if browsing {
						if ui.key_press(.Down) { history_step(app, pane, -1) }
						if ui.key_press(.Escape) { history_leave(app, pane, true) }
					} else {
						down = ui.key_pressed_peek(.Down)
					}
				}
				// Escape while a turn runs arms its stop, a second one stops it (escape_stop), and the composer keeps the
				// keyboard (one goes on writing what made one stop it); the editor would have let go of it. With nothing
				// running, Escape lets go of it, as everywhere.
				if pane.composer.focused && pane.chat.busy && !overlay_open(app) && !mention_takes_escape(app, pane) && !history_browsing(app, pane) && !queue_editing(app, pane) && ui.key_press(.Escape) {
					escape_stop(app, pane)
				}
				// typed with nothing focused (a click in the conversation took the keyboard away): the composer takes it. Not a
				// space (a focused button's), nor while a dialog is over the window or a box (the terminal) has the keyboard.
				if is_main && !overlay_open(app) && ui.focus_key() == 0 && typed_word(app) { ui.type_to_field(ui.key_from_string(ui.parent_box().key, "###composer")) }
				ui.next({width = ui.fill(), font_size = math.round(em * FS_BODY), text_pad = em * 0.5})
				// (own_menu: the menu is the whole card's, ctx_check below; it is ui.edit_menu on this area)
				// (a paste may give files or an image: the editor takes text, the composer attaches the rest, the toolkit's one
				// answer; Ctrl+V, Shift+Insert and its menu's Paste alike)
				res := ui.text_edit("###composer", &pane.composer.area, {placeholder = i18n.tr("Ask anything…"), wrap = true, auto_height = true, min_lines = 2, max_lines = COMPOSER_MAX_LINES, own_menu = true, paste = COMPOSER_PASTE})
				pane.composer.focused = res.focused
				pane.composer.edit_key = res.box.key
				if a, ok := ui.paste_answer(res.box.key, {.Files, .Image}); ok { composer_paste_take(app, pane, a) }
				mention_track(app, pane)
				slash_track(app, pane)
				if pane.composer.focus_next { ui.set_focus(res.box.key); pane.composer.focus_next = false }
				ctx_check(app, res.box, .Composer, pane = pane)
				if res.committed { submit, other = true, !app.prefs.ctrl_enter }
				if is_main && down && pane.composer.area.cursor == caret0 { activity_open(app) }
				if is_main && res.changed { activity_close(app) }   // (typing: what is written is what matters now)
				drafts_track(app, pane)   // (kept on disk a moment after it changes, however: typed, sent, put back)
			}
			ui.space(ui.SPACE_1)
		}
		// the bar: what goes with the prompt and who answers it, then Send (src/md/features/bars.md)
		if s, o := composer_bar(app, pane, em); s { submit, other = true, other || o }
	}
	if submit { submit_prompt(app, pane, other, first) }
}

// The composer's bar (src/md/features/bars.md): the toolkit's tool bar, each item's priority from how it is used. An item
// at its default is a glyph that folds first; one that is not shows its state in words and stays longer. Send and Stop
// are pinned. True: a hint's act asked to send (`other`: the way that is not Enter's).
@(private = "file")
composer_bar :: proc(app: ^App, pane: ^Chat_Pane, em: f32) -> (submit, other: bool) {
	// (the palette's commands act on the main view: only its composer's tools name them, and a name stated twice goes to the
	// last box built)
	named := pane == main_pane(app)
	command :: proc(named: bool, id: string) -> ui.Command { return named ? ui.Command{id = id} : {} }
	label, name := composer_model_label(app, pane)
	if label == "" { label, name = i18n.tr("default model"), i18n.tr("default model") }
	_, provider := shown_model(app, pane)
	agent := shown_agent(app, pane)
	if agent == "" { agent = COMPOSER_DEFAULT_AGENT }
	agent_set := agent != COMPOSER_DEFAULT_AGENT
	variants := composer_variants(app, pane)
	variant := shown_variant(app, pane)
	base, _ := model_speed_of(app, shown_model(app, pane))
	speeds := model_speeds(app, base, provider)
	mode := approval_shown(app, pane)
	id := fmt.tprintf("tools_%d", pane_index(app, pane))
	// The keys' hint shows only in room the bar had free in the last layout (its own room counted free). Folded by the
	// bar, it made the "…" button show over a menu with nothing in it: it has no item.
	hint := &pane.composer.hint
	hint.shown = false   // (the bar not laid out yet: its room is not known)
	if bar := ui.prev_box(fmt.tprintf("###%s", id)); bar != nil {
		free := bar.size.x - ui.natural_width(bar)
		group := ui.key_from_string(bar.key, "###tg_hint")
		for c := bar.first; c != nil; c = c.next {
			if c.key == group && c.size.x > 0 { free += hint.width }
		}
		hint.shown = free >= hint.width
	}
	ui.next({width = ui.fill(), height = ui.px(math.round(em * 2.8))})
	if ui.toolbar(id) {
		ui.space(ui.SPACE_1)
		if ui.toolbar_group("prompt", {title = i18n.tr("Prompt")}) {
			if caps_has(app, .Attachments) && ui.toolbar_tool("attach", {label = i18n.tr("Attach files"), icon = lucide.PAPERCLIP, command = command(named, "composer.attach"), tip = i18n.tr("Attach files: images, PDF, text  (or paste, or drop them here)")}) { attach_pick(app, pane) }
			// (the bar says the state in a word, the "…" menu's row says what it is too: a menu filters on its label)
			agent_label := fmt.tprintf(i18n.tr("Agent: %s"), agent)
			if caps_has(app, .Agents) && ui.toolbar_tool("agent", {label = agent_label, bar_label = agent, icon = lucide.BOT, words = agent_set, priority = agent_set ? 2 : 0, lit = chooser_shows(app, .Agents), tip = agent_label}) {
				chooser_toggle(app, pane, .Agents)
			}
			// (the bar: the name, as a person reads it, cut in its middle past a cap; the menu row and the tip: provider/name)
			shown := ui.elide(ui.top_style().font, ui.font_size(), name, math.round(em * COMPOSER_MODEL_MAX_EM), .Middle)
			if caps_has(app, .Models) && ui.toolbar_tool("model", {label = label, bar_label = shown, icon = lucide.CPU, words = true, priority = 4, lit = model_picker_shows(app, pane), command = command(named, "session.set_model"), tip = label}) {
				model_picker_toggle(app, pane)   // (for this pane: a panel's composer sets its own session's model)
			}
			if len(variants) > 0 && caps_has(app, .Models) {
				set := variant != ""
				word := set ? variant : i18n.tr("default")
				ui.toolbar_tool("variant", {label = fmt.tprintf(i18n.tr("Thinking: %s"), word), bar_label = word, icon = lucide.GAUGE, words = set, priority = set ? 2 : 0, menu = VARIANT_MENU, tip = fmt.tprintf(i18n.tr("How hard the model thinks: %s"), word)})
			}
			if caps_has(app, .Models) { speed_tool(app, pane, speeds) }
			if len(pane.chat.options) > 0 { session_options_tool(pane) }
			if pane.chat.id != "" && caps_has(app, .Approval) { approval_tool(app, mode) }   // (a session's: a new one has none yet)
		}
		if hint.shown {
			if ui.toolbar_group("hint", {priority = -1}) {
				s, o := composer_hint(app, pane, em)
				submit, other = submit || s, other || o
				// (with the group's room before it: what it takes from the bar)
				hint.width = ui.natural_width(ui.parent_box()) + math.round(em * COMPOSER_HINT_ROOM_EM)
			}
		}
		// (the panels beside Send: at the bar's end, an open one kept as long as a set choice, a closed one folded first)
		if ui.toolbar_group("panels", {title = i18n.tr("Panels"), end = true}) {
			if preview_available(app) && caps_has(app, .Browser) {
				if ui.toolbar_tool("preview_btn", {label = i18n.tr("Preview panel"), icon = lucide.GLOBE, shortcut = platform.key_text("Ctrl+Shift+B"), on = app.preview.open, priority = app.preview.open ? 2 : 0, command = command(named, "view.preview")}) { command_run(app, command_find("view.preview")) }
			}
			if caps_has(app, .Shells) && ui.toolbar_tool("terminal_btn", {label = i18n.tr("Terminal"), icon = lucide.SQUARE_TERMINAL, shortcut = platform.key_text("Ctrl+Shift+T"), on = app.cx.terms.open, priority = app.cx.terms.open ? 2 : 1, command = command(named, "view.terminal")}) { command_run(app, command_find("view.terminal")) }
		}
		if ui.toolbar_group("send", {pinned = true}) {
			if pane.chat.busy {
				if ui.toolbar_control("stop2", {label = i18n.tr("Stop")}) {
					if ui.button("stop2", icon = lucide.SQUARE, o = {intent = .Danger, face = .Raised, width = ui.px(math.round(em * COMPOSER_BUTTON_W_EM)), height = math.round(em * BUTTON_H_EM), tip = i18n.tr("Stop")}).clicked { stop_run(app, pane) }
				}
			}
			if ui.toolbar_control("send", {label = i18n.tr("Send")}) {
				if composer_send_button(app, pane, em) { submit = true }
			}
		}
		ui.space(ui.SPACE_1)
	}
	// (the tools' menus, built where they always are: a tool opens its own under itself, or as its row's submenu in "…")
	if len(variants) > 0 { variant_menu(app, pane, em, variants, variant) }
	speed_menu(app, pane, em, speeds)
	if len(pane.chat.options) > 0 { session_options_menu(app, pane, em) }
	if pane.chat.id != "" { approval_menu(app, pane, mode) }
	return
}

@(private = "file")
SESSION_OPTIONS_MENU :: "session_options_menu"

// Extra ACP session config options (model_config, sandbox, booleans): shown only when the session announces them.
@(private = "file")
session_options_tool :: proc(pane: ^Chat_Pane) {
	ui.toolbar_tool("agent_opts", {label = i18n.tr("Agent options"), icon = lucide.SLIDERS_HORIZONTAL, priority = 0, menu = SESSION_OPTIONS_MENU, tip = i18n.tr("Agent session options")})
}

@(private = "file")
session_options_menu :: proc(app: ^App, pane: ^Chat_Pane, em: f32) {
	if ui.menu(SESSION_OPTIONS_MENU, em * 18) {
		for opt, i in pane.chat.options {
			if opt.is_bool {
				on := opt.current == "true"
				if ui.menu_item(fmt.tprintf("%s###opt_%d", label_safe(opt.name), i), "", on).clicked {
					choose_session_option(app, pane, opt.id, on ? "false" : "true", true)
				}
			} else if ui.menu_submenu(fmt.tprintf("%s###opt_%d", label_safe(opt.name), i)) {
				for val, j in opt.values {
					lbl := val.name != "" ? val.name : val.id
					if ui.menu_item(fmt.tprintf("%s###opt_%d_%d", label_safe(lbl), i, j), "", val.id == opt.current).clicked {
						choose_session_option(app, pane, opt.id, val.id, false)
					}
				}
			}
		}
	}
}

choose_session_option :: proc(app: ^App, pane: ^Chat_Pane, id, value: string, is_bool: bool) {
	if pane.chat.id == "" { return }
	body := is_bool ? fmt.tprintf(`{{"id":%s,"value":%s,"boolean":true}}`, tk_json.quote(id), value == "true" ? "true" : "false") : fmt.tprintf(`{{"id":%s,"value":%s}}`, tk_json.quote(id), tk_json.quote(value))
	request(app, .Action, "POST", fmt.tprintf("/api/session/%s/option", pane.chat.id), body, tag = pane.chat.id, pane = pane)
}

// The agent a session has when none is chosen: its tool says it as a glyph (features/bars.md).
COMPOSER_DEFAULT_AGENT :: "build"

// The id of the menu of how hard the model thinks.
@(private = "file")
VARIANT_MENU :: "variant_menu"

// The thinking variants of the model shown (none: the model has none, or it is the server's default).
@(private = "file")
composer_variants :: proc(app: ^App, pane: ^Chat_Pane) -> []string {
	model, provider := shown_model(app, pane)
	return model_variants(app, model, provider)
}

@(private = "file")
variant_menu :: proc(app: ^App, pane: ^Chat_Pane, em: f32, variants: []string, current: string) {
	if ui.menu(VARIANT_MENU, em * 12) {
		if ui.menu_item(fmt.tprintf("%s###v_default", i18n.tr("default")), "", current == "").clicked { choose_variant(app, pane, "") }
		for v, i in variants {
			if ui.menu_item(fmt.tprintf("%s###v%d", label_safe(v), i), "", v == current).clicked { choose_variant(app, pane, v) }
		}
	}
}

// The keys' hint, in the bar only (its group folds first and is in no menu: what it says, the keys do). True: one of its
// acts asked to send.
@(private = "file")
composer_hint :: proc(app: ^App, pane: ^Chat_Pane, em: f32) -> (submit, other: bool) {
	style := ui.Style_Mod{font = app.mono, font_size = math.round(em * FS_CAPTION)}
	faint := ui.theme_color("faint text")
	if composer_held(app, pane) {
		// (a panel waiting for its fork says it on its prompt: btw_pending_prompt)
		if !pane_forking(pane) { text("hint", attaching(app, pane) ? i18n.tr("reading the attachment…") : i18n.tr("starting the session…"), faint, style) }
	} else if history_browsing(app, pane) {
		text("hint", fmt.tprintf(i18n.tr("history %d/%d   ·   "), pane.composer.history.at, len(pane.composer.history.view)), faint, style)
		if hint_action("###hist_back", i18n.tr("Esc  back to your text"), em, app.mono) { history_leave(app, pane, true) }
	} else if queue_editing(app, pane) {
		if hint_action("###h_save", app.prefs.ctrl_enter ? i18n.tr("Ctrl+Enter  save") : i18n.tr("Enter  save"), em, app.mono, intent = .Success) { submit = true }
	} else if as := composer_send_as(app, pane); as != .Idle {
		// (each says what it does, and does it)
		first, second := as == .Queue ? i18n.tr("queue") : i18n.tr("steer"), as == .Queue ? i18n.tr("steer") : i18n.tr("queue")
		if hint_action("###h_first", fmt.tprintf("%s  %s", platform.key_text(app.prefs.ctrl_enter ? "Ctrl+Enter" : "Enter"), first), em, app.mono) { submit = true }
		text("h_dot", "   ·   ", faint, style)
		if hint_action("###h_second", fmt.tprintf("%s  %s", platform.key_text(app.prefs.ctrl_enter ? "Ctrl+Shift+Enter" : "Ctrl+Enter"), second), em, app.mono) { submit, other = true, true }
	} else {
		text("hint", app.prefs.ctrl_enter ? i18n.tr("Ctrl+Enter  send   ·   Enter  new line") : i18n.tr("Enter  send   ·   Shift+Enter  new line"), faint, style)
	}
	return
}

// Send, or what it does while that is not what it usually does (Save, Queue, Steer). Narrow, its glyph alone says it.
@(private = "file")
composer_send_button :: proc(app: ^App, pane: ^Chat_Pane, em: f32) -> bool {
	empty := len(strings.trim_space(ui.text_edit_string(&pane.composer.area))) == 0 && len(pane.composer.attachments) == 0
	label, icon, intent := "", lucide.SEND_HORIZONAL, ui.Intent.Primary
	if queue_editing(app, pane) {
		label, icon, intent = i18n.tr("Save"), lucide.CHECK, .Success
	} else {
		switch composer_send_as(app, pane) {
		case .Idle:
		case .Queue: label, icon = i18n.tr("Queue"), lucide.LIST
		case .Steer: label, icon = i18n.tr("Steer"), lucide.SHIP_WHEEL
		}
	}
	if pane.conversation.column_w <= em * QUEUE_WORDS_MIN_EM { label = "" }
	width: ui.Size = label == "" ? ui.px(math.round(em * COMPOSER_BUTTON_W_EM)) : {}
	return ui.button("send", ui.text_shown(label), icon, {intent = intent, width = width, height = math.round(em * BUTTON_H_EM), disabled = empty || !online(app) || composer_held(app, pane)}).clicked
}

// The label of the model shown for `pane` (model_label) and its name alone, "" with none; a model the server does not
// list (gone, or before its list comes) says its provider and id, and its id. Looked up in the list only when the model
// or the list changed.
composer_model_label :: proc(app: ^App, pane: ^Chat_Pane) -> (label, name: string) {
	model, provider := shown_model(app, pane)
	if model == "" { return "", "" }
	c := &pane.composer.model_label
	key := model_key(provider, model)
	if c.version == app.cx.catalog_version + 1 && string(c.key[:c.key_len]) == key { return string(c.text[:c.text_len]), string(c.name[:c.name_len]) }
	label, name = key, model
	base, _ := model_speed_of(app, model, provider)   // (a speed is its model's: the speed's tool says it)
	for m in app.models {
		if m.id == base && m.provider == provider { label, name = model_label(m), m.name != "" ? m.name : m.id; break }
	}
	if len(key) <= len(c.key) && len(label) <= len(c.text) && len(name) <= len(c.name) {
		c.key_len, c.text_len, c.name_len, c.version = copy(c.key[:], key), copy(c.text[:], label), copy(c.name[:], name), app.cx.catalog_version + 1
	}
	return
}

// The reader picks one, in the chooser of the composer's button or under `#` in the palette: the session shown takes it, and it stands until that session's end.
choose_agent :: proc(app: ^App, pane: ^Chat_Pane, agent: string) {
	c := &pane.chat
	if c.id != "" { switch_agent(app, c.id, agent) }
	c.chose_agent = strings.clone(agent, c.alloc)
	choice_remember(app, pane)
}

// (the variant stays when the new model has it too: "high" on one model is "high" on the next)
choose_model :: proc(app: ^App, pane: ^Chat_Pane, m: Model_Info) {
	c := &pane.chat
	variant := shown_variant(app, pane)
	if !slice.contains(model_variants(app, m.id, m.provider), variant) { variant = "" }
	variant = strings.clone(variant, c.alloc)
	if c.id != "" { switch_model(app, c.id, m.id, m.provider, variant) }
	c.chose_model, c.chose_provider, c.chose_variant = strings.clone(m.id, c.alloc), strings.clone(m.provider, c.alloc), variant
	choice_remember(app, pane)
}

// How hard the model shown thinks, picked in the composer's menu ("": the model's default). It goes with the model.
choose_variant :: proc(app: ^App, pane: ^Chat_Pane, variant: string) {
	c := &pane.chat
	model, provider := shown_model(app, pane)
	if model == "" { return }   // (the server's default model: its variants are not known)
	model, provider = strings.clone(model, c.alloc), strings.clone(provider, c.alloc)
	if c.id != "" { switch_model(app, c.id, model, provider, variant) }
	c.chose_model, c.chose_provider, c.chose_variant = model, provider, strings.clone(variant, c.alloc)
	choice_remember(app, pane)
}

// The agent and the model chosen last: what a new session starts with, from one run of the program to the next.
@(private = "file")
choice_remember :: proc(app: ^App, pane: ^Chat_Pane) {
	model, provider := shown_model(app, pane)
	agent := strings.clone(shown_agent(app, pane), context.temp_allocator)
	model, provider = strings.clone(model, context.temp_allocator), strings.clone(provider, context.temp_allocator)
	pref_set(app, "session.agent", agent)
	pref_set(app, "session.model", model)
	pref_set(app, "session.provider", provider)
	pref_set(app, "session.variant", strings.clone(shown_variant(app, pane), context.temp_allocator))
}

// The caret is on the first line the composer shows, wrapped or not (as last drawn).
composer_on_first_line :: proc(app: ^App, pane: ^Chat_Pane) -> bool {
	a := &pane.composer.area
	if len(a.buf) == 0 { return true }
	caret, _, ok := ui.text_edit_caret_rect(a)
	b := ui.prev_box("###composer")
	if !ok || b == nil { return false }
	return a.scroll.y < 1 && caret.min.y - b.rect.min.y < b.text_pad + (caret.max.y - caret.min.y) * 0.75
}

area_insert :: proc(a: ^ui.Text_Edit, s: string) {
	lo, hi := min(a.cursor, a.mark), max(a.cursor, a.mark)
	remove_range(&a.buf, lo, hi)
	inject_at(&a.buf, lo, ..transmute([]u8)s)
	a.cursor = lo + len(s)
	a.mark = a.cursor
}

// A prompt that did not reach the server comes back to the composer, ahead of what was typed since.
prompt_restore :: proc(app: ^App, pane: ^Chat_Pane, text: string) {
	if text == "" { return }   // (an image alone)
	typed := ui.text_edit_string(&pane.composer.area)
	ui.text_edit_set(&pane.composer.area, strings.trim_space(typed) == "" ? text : fmt.tprintf("%s\n%s", text, typed))
}

// Enter, or Send. While the session it would go to is starting it stays in the composer: nothing is lost, the button says it. While a
// turn runs `other` is the way that is not Enter's (composer_send_as); what is being edited goes back where it was, whichever.
// `first` (Alt+Enter): while a turn runs it is queued first (queue_first_start); otherwise it is Enter.
submit_prompt :: proc(app: ^App, pane: ^Chat_Pane, other := false, first := false) {
	t := strings.clone(strings.trim_space(ui.text_edit_string(&pane.composer.area)), context.temp_allocator)
	empty := t == "" && len(pane.composer.attachments) == 0
	// (the other way, nothing written, while a run works: the first queued prompt is steered into it, as opencode 2.3.0's
	// desktop does)
	if empty && other && !first && pane.chat.busy && caps_has(app, .Queue) && !queue_editing(app, pane) { queue_steer_first(app, pane); return }
	if empty || !online(app) || composer_held(app, pane) { return }
	history_leave(app, pane, false)
	if queue_editing(app, pane) { queue_edit_commit(app, pane, t); return }
	// (a command of this program, before the server's: slash.odin CLIENT_COMMANDS)
	if client_command_run(app, pane, t) { return }
	if first && composer_send_as(app, pane) != .Idle {
		fields := send_as_fields(.Queue)
		// (a command is not a prompt the inbox can admit again: it goes queued, where it falls)
		if !slash_send(app, pane, t, fields) {
			outgoing_composer(app, pane, t, pane.chat.new_dir, fields)
			queue_first_await(app, pane, app.cx.outgoing_last)
		}
		ui.text_edit_set(&pane.composer.area, "")
		return
	}
	as := composer_send_as(app, pane, other)
	fields := send_as_fields(as)
	if pane.chat.id == "" || !slash_send(app, pane, t, fields) { outgoing_composer(app, pane, t, pane.chat.new_dir, fields) }
	ui.text_edit_set(&pane.composer.area, "")
	if as == .Idle { chat_scroll_event(pane, Scroll_Signal.Go_Bottom) }   // (what waits shows over the composer: the conversation stays where it is)
}

// A character typed this build that is not a space.
@(private = "file")
typed_word :: proc(app: ^App) -> bool {
	for r in app.state.typed { if r > ' ' && r != 0x7f { return true } }
	return false
}
