// Conversation detail levels and collapsible tool call groups (src/md/features/detail-levels.md): one setting
// (conversation.detail: compact, standard, full), its header toolbar menu and palette command, per-message cached
// grouping of consecutive routine tool calls, and the collapsible group timeline row.
package tower

import "core:fmt"
import "core:hash"
import "core:math"
import "core:strings"
import "gt:config"
import "gt:timefmt"
import "gt:ui"
import lucide "gt:lucide"
import i18n "gt:i18n"

Detail_Level :: enum u8 {
	Compact,
	Standard,
	Full,
}

DETAIL_NAMES := [Detail_Level]string{
	.Compact  = "compact",
	.Standard = "standard",
	.Full     = "full",
}

DETAIL_WORDS := [Detail_Level]string{
	.Compact  = i18n.later("Compact"),
	.Standard = i18n.later("Standard"),
	.Full     = i18n.later("Full"),
}

@(private = "file")
DETAIL_SHORT := [Detail_Level]string{
	.Compact  = i18n.later("compact"),
	.Standard = "",
	.Full     = i18n.later("full"),
}

DETAIL_DETAIL := [Detail_Level]string{
	.Compact  = i18n.later("routine tool calls in one row, reasoning folded"),
	.Standard = i18n.later("group consecutive routine tool calls"),
	.Full     = i18n.later("every tool call and reasoning block individually"),
}

// The id of the session header's detail menu.
DETAIL_MENU :: "detail_menu"

// Set the detail level's argument in the command palette.
DETAIL_ARGUMENTS := [?]config.Def{
	{name = "detail", title = i18n.later("Detail"), kind = .String},
}

detail_level_of :: proc(s: string) -> Detail_Level {
	switch s {
	case "compact": return .Compact
	case "full":    return .Full
	}
	return .Standard
}

detail_level_cycle :: proc(app: ^App) {
	next: Detail_Level
	switch app.prefs.detail {
	case .Compact:  next = .Standard
	case .Standard: next = .Full
	case .Full:     next = .Compact
	}
	pref_set(app, "conversation.detail", DETAIL_NAMES[next])
}

detail_initial :: proc(app: ^App, _: string) -> (string, bool) {
	return DETAIL_NAMES[app.prefs.detail], true
}

detail_choices :: proc(_: ^App, _: string) -> (labels, values: []string) {
	labels = make([]string, len(Detail_Level), context.temp_allocator)
	values = make([]string, len(Detail_Level), context.temp_allocator)
	for lvl, i in Detail_Level {
		labels[i] = i18n.tr(DETAIL_WORDS[lvl])
		values[i] = DETAIL_NAMES[lvl]
	}
	return
}

detail_take :: proc(app: ^App, values: []string) {
	if len(values) == 1 { pref_set(app, "conversation.detail", values[0]) }
}

// The detail selector in the session header's toolbar (features/bars.md): at Standard (default) a glyph that folds
// early; at Compact or Full its word stays longer so the reader sees the non-default mode.
detail_tool :: proc(app: ^App) {
	lvl := app.prefs.detail
	set := lvl != .Standard
	word := i18n.tr(DETAIL_WORDS[lvl])
	ui.toolbar_tool("detail", {
		label     = fmt.tprintf(i18n.tr("Detail: %s"), word),
		bar_label = i18n.tr(DETAIL_SHORT[lvl]),
		icon      = lucide.LAYERS_2,
		words     = set,
		priority  = set ? 2 : 0,
		menu      = DETAIL_MENU,
		command   = {id = "conversation.detail"},
		tip       = fmt.tprintf(i18n.tr("Detail: %s (%s)"), word, i18n.tr(DETAIL_DETAIL[lvl])),
	})
}

// The detail level menu, built after the header's bar: its tool opens it, in the bar or from the "…" menu.
detail_menu :: proc(app: ^App) {
	if ui.menu(DETAIL_MENU) {
		ui.menu_heading(i18n.tr("Conversation detail"))
		for lvl in Detail_Level {
			if ui.menu_item(i18n.tr(DETAIL_WORDS[lvl]), i18n.tr(DETAIL_DETAIL[lvl]), lvl == app.prefs.detail).clicked {
				pref_set(app, "conversation.detail", DETAIL_NAMES[lvl])
			}
		}
	}
}

////////////////////////////////
// Default open rules

reasoning_default_open :: proc(app: ^App) -> bool {
	if app.prefs.detail == .Compact { return false }
	return app.prefs.reasoning == "expanded"
}

tool_default_open :: proc(app: ^App, p: ^Part) -> bool {
	if app.prefs.detail == .Compact && tool_kind(p.tool_name) != .Edit { return false }
	return app.prefs.expand_tools
}

tool_group_default_open :: proc(app: ^App, grp: ^Tool_Group) -> bool {
	if grp.has_error { return true }
	if app.prefs.detail == .Compact { return false }
	return app.prefs.expand_tools
}

// Expansion key for group `group_idx` of message `msg_id` (remembered in App.expanded for the session).
tool_group_key :: proc(msg_id: string, group_idx: int) -> string {
	return fmt.tprintf("tg_%s_%d", msg_id, group_idx)
}

////////////////////////////////
// Cached per-message tool groups

TOOL_GROUP_NAMES_MAX    :: 4
TOOL_GROUP_SUBJECTS_MAX :: 3
TOOL_GROUP_SUBJECT_CHARS :: 28

Tool_Group :: struct {
	start, end: int,              // part indices in Message.parts: [start, end), end - start >= 2
	status:     Tool_Status,      // aggregate: Running > Pending > Error > Done > Unknown
	running:    bool,             // any tool is Running or Pending
	has_error:  bool,             // any tool is Error
	errors:     int,              // count of Error tools
	active_idx: int,              // index in Message.parts of the latest Running/Pending tool (-1: none)
	started_ms: f64,              // earliest non-zero started_ms
	ended_ms:   f64,              // latest non-zero ended_ms
	kinds:      [Tool_Kind]int,
	names:      [TOOL_GROUP_NAMES_MAX]string,   // distinct tool names (slices into Part.tool_name, no alloc)
	name_count: int,
	more_names: int,              // distinct tool names past TOOL_GROUP_NAMES_MAX
}

Tool_Groups :: struct {
	made:       bool,
	at_changes: u64,
	at_detail:  Detail_Level,
	parts_sig:  u64,
	items:      [dynamic]Tool_Group,   // allocated in Chat.alloc; reused via clear()
}

// Per-pane cache of each message's tool groups (lives in Conversation; its map and slices live in Chat.alloc and are
// dropped automatically when chat_reset advances Chat.gen).
Tool_Groups_Cache :: struct {
	chat_gen: u64,
	by_msg:   map[u64]Tool_Groups,
	computed: int,   // times any message's groups were rebuilt (tests)
}

// Whether part `p` can join a collapsible tool group under `detail`, and which category bucket it belongs to.
// Sub-agent cards, file-editing tools and tools with image results never group.
@(private = "file")
groupable_tool :: proc(p: ^Part, detail: Detail_Level) -> (bucket: u8, ok: bool) {
	if detail == .Full || !plain_tool(p) { return 0, false }
	k := tool_kind(p.tool_name)
	if k == .Edit || len(p.images) > 0 { return 0, false }
	if detail == .Compact { return 1, true }
	// Standard: exploration (read + search) groups together; shell, todo, other each group with consecutive same-category calls.
	switch k {
	case .Read, .Search: return 1, true
	case .Shell:         return 2, true
	case .Todo:          return 3, true
	case .Other:         return 4, true
	case .Edit:          return 0, false
	}
	return 0, false
}

// Cheap signature of what shapes a message's tool groups: ignores streaming text/reasoning deltas.
@(private = "file")
message_tools_sig :: proc(m: ^Message) -> u64 {
	h: u64 = 14695981039346656037
	mix :: proc(h: ^u64, v: u64) { h^ = (h^ ~ v) * 1099511628211 }
	mix(&h, u64(len(m.parts)))
	for &p in m.parts {
		mix(&h, u64(p.kind))
		if p.kind != .Tool { continue }
		mix(&h, hash.fnv64a(transmute([]u8)p.tool_name))
		mix(&h, u64(p.status))
		mix(&h, u64(len(p.images)))
		mix(&h, p.sub_agent != "" ? 1 : 0)
		mix(&h, transmute(u64)p.started_ms)
		mix(&h, transmute(u64)p.ended_ms)
		mix(&h, hash.fnv64a(transmute([]u8)p.subject))
	}
	return h
}

// Cached tool groups for message `m` in `pane` under `detail`. Returns nil when no groups can exist (Full mode or
// fewer than 2 parts). Never loops over other messages, and does zero work on steady frames.
message_tool_groups :: proc(pane: ^Chat_Pane, m: ^Message, detail: Detail_Level) -> ^Tool_Groups {
	if detail == .Full || len(m.parts) < 2 { return nil }
	c := &pane.chat
	cache := &pane.conversation.tool_groups
	alloc := c.alloc.procedure != nil ? c.alloc : context.allocator
	if cache.chat_gen != c.gen || cache.by_msg.allocator.procedure == nil {
		cache.chat_gen = c.gen
		cache.by_msg = make(map[u64]Tool_Groups, allocator = alloc)
	}
	key := m.id != "" ? hash.fnv64a(transmute([]u8)m.id) : u64(uintptr(m))
	entry, found := &cache.by_msg[key]
	if found && entry.made && entry.at_changes == c.changes && entry.at_detail == detail { return entry }

	sig := message_tools_sig(m)
	if found && entry.made && entry.at_detail == detail && entry.parts_sig == sig {
		entry.at_changes = c.changes
		return entry
	}
	if !found {
		cache.by_msg[key] = {}
		entry = &cache.by_msg[key]
	}
	if entry.items.allocator.procedure == nil { entry.items = make([dynamic]Tool_Group, alloc) }
	clear(&entry.items)
	build_tool_groups(m, detail, &entry.items)
	entry.made = true
	entry.at_changes = c.changes
	entry.at_detail = detail
	entry.parts_sig = sig
	cache.computed += 1
	return entry
}

// Builds consecutive runs of 2+ groupable tool calls in `m.parts` into `out`.
@(private = "file")
build_tool_groups :: proc(m: ^Message, detail: Detail_Level, out: ^[dynamic]Tool_Group) {
	n := len(m.parts)
	i := 0
	for i < n {
		bucket, ok := groupable_tool(&m.parts[i], detail)
		if !ok {
			i += 1
			continue
		}
		j := i + 1
		for j < n {
			b2, ok2 := groupable_tool(&m.parts[j], detail)
			if !ok2 || b2 != bucket { break }
			j += 1
		}
		if j - i >= 2 {
			grp := Tool_Group{start = i, end = j, active_idx = -1, status = .Unknown}
			has_running, has_pending, has_done := false, false, false
			for k in i ..< j {
				p := &m.parts[k]
				grp.kinds[tool_kind(p.tool_name)] += 1
				switch p.status {
				case .Running: has_running = true; grp.active_idx = k
				case .Pending: has_pending = true; if !has_running { grp.active_idx = k }
				case .Error:   grp.has_error = true; grp.errors += 1
				case .Done:    has_done = true
				case .Unknown:
				}
				if p.started_ms > 0 && (grp.started_ms == 0 || p.started_ms < grp.started_ms) { grp.started_ms = p.started_ms }
				if p.ended_ms > grp.ended_ms { grp.ended_ms = p.ended_ms }
				name := p.tool_name != "" ? p.tool_name : "tool"
				seen := false
				for ni in 0 ..< grp.name_count { if grp.names[ni] == name { seen = true; break } }
				if !seen {
					if grp.name_count < TOOL_GROUP_NAMES_MAX {
						grp.names[grp.name_count] = name
						grp.name_count += 1
					} else {
						grp.more_names += 1
					}
				}
			}
			grp.running = has_running || has_pending
			switch {
			case has_running:   grp.status = .Running
			case has_pending:   grp.status = .Pending
			case grp.has_error: grp.status = .Error
			case has_done:      grp.status = .Done
			case:               grp.status = .Unknown
			}
			append(out, grp)
		}
		i = j
	}
}

////////////////////////////////
// Tool group UI

@(private = "file")
tool_group_icon :: proc(grp: ^Tool_Group) -> string {
	kind_count := 0
	only: Tool_Kind
	for k in Tool_Kind {
		if grp.kinds[k] > 0 {
			kind_count += 1
			only = k
		}
	}
	if kind_count == 1 {
		switch only {
		case .Read:   return lucide.FILE
		case .Search: return lucide.SEARCH
		case .Shell:  return lucide.SQUARE_TERMINAL
		case .Todo:   return lucide.LIST
		case .Other:  if grp.name_count == 1 && grp.more_names == 0 { return tool_icon(grp.names[0]) }
		case .Edit:
		}
	}
	return lucide.LAYERS_2
}

@(private = "file")
tool_group_subject_short :: proc(p: ^Part) -> string {
	if p.subject == "" { return "" }
	if tool_kind(p.tool_name) == .Read { return base_name(p.subject) }
	return ellipsize(first_line(p.subject), TOOL_GROUP_SUBJECT_CHARS)
}

@(private = "file")
tool_group_summary :: proc(grp: ^Tool_Group, m: ^Message, detail: Detail_Level) -> (label, sub: string) {
	count := grp.end - grp.start
	if detail == .Compact {
		label = fmt.tprintf(i18n.tr(count, "%d tool call", "%d tool calls"), count)
		if grp.running && grp.active_idx >= 0 {
			ap := &m.parts[grp.active_idx]
			short := tool_group_subject_short(ap)
			sub = short != "" ? fmt.tprintf("%s  %s", ap.tool_name, short) : ap.tool_name
			return
		}
		b := strings.builder_make(context.temp_allocator)
		for i in 0 ..< grp.name_count {
			if i > 0 { strings.write_string(&b, ", ") }
			strings.write_string(&b, grp.names[i])
		}
		if grp.more_names > 0 { fmt.sbprintf(&b, ", +%d", grp.more_names) }
		sub = strings.to_string(b)
		return
	}

	// Standard: category breakdown ("3 reads · 2 searches", "4 reads", "2 shells").
	parts := make([dynamic]string, context.temp_allocator)
	if n := grp.kinds[.Read];   n > 0 { append(&parts, fmt.tprintf(i18n.tr(n, "%d read", "%d reads"), n)) }
	if n := grp.kinds[.Search]; n > 0 { append(&parts, fmt.tprintf(i18n.tr(n, "%d search", "%d searches"), n)) }
	if n := grp.kinds[.Shell];  n > 0 { append(&parts, fmt.tprintf(i18n.tr(n, "%d shell", "%d shells"), n)) }
	if n := grp.kinds[.Todo];   n > 0 { append(&parts, fmt.tprintf(i18n.tr(n, "%d todo", "%d todos"), n)) }
	if n := grp.kinds[.Other];  n > 0 {
		if grp.name_count == 1 && grp.more_names == 0 && grp.names[0] != "" {
			append(&parts, fmt.tprintf("%d %s", n, grp.names[0]))
		} else {
			append(&parts, fmt.tprintf(i18n.tr(n, "%d tool", "%d tools"), n))
		}
	}
	label = len(parts) > 0 ? strings.join(parts[:], " · ", context.temp_allocator) : fmt.tprintf(i18n.tr(count, "%d tool", "%d tools"), count)

	if grp.running && grp.active_idx >= 0 {
		ap := &m.parts[grp.active_idx]
		short := tool_group_subject_short(ap)
		sub = short != "" ? fmt.tprintf("%s  %s", ap.tool_name, short) : ap.tool_name
		return
	}

	// Short preview of up to TOOL_GROUP_SUBJECTS_MAX distinct targets.
	preview := make([dynamic]string, context.temp_allocator)
	more := false
	for k in grp.start ..< grp.end {
		s := tool_group_subject_short(&m.parts[k])
		if s == "" { continue }
		seen := false
		for existing in preview { if existing == s { seen = true; break } }
		if seen { continue }
		if len(preview) < TOOL_GROUP_SUBJECTS_MAX {
			append(&preview, s)
		} else {
			more = true
			break
		}
	}
	if len(preview) > 0 {
		joined := strings.join(preview[:], ", ", context.temp_allocator)
		sub = more ? fmt.tprintf("%s, …", joined) : joined
	}
	return
}

@(private = "file")
tool_group_elapsed :: proc(grp: ^Tool_Group, now: f64) -> string {
	end := grp.running ? now : grp.ended_ms
	if grp.started_ms <= 0 || end <= 0 { return "" }
	return elapsed_text(grp.started_ms, end)
}

@(private = "file")
tool_group_when :: proc(grp: ^Tool_Group, now: f64, clock24: bool) -> string {
	o := timefmt.Clock_Options{hours12 = !clock24, seconds = true}
	off := timefmt.local_offset_minutes()
	start := timefmt.moment(grp.started_ms, now, off, o)
	if grp.running { return fmt.tprintf(i18n.tr("Started %s, running"), start) }
	if grp.ended_ms <= 0 { return fmt.tprintf(i18n.tr("Started %s"), start) }
	return fmt.tprintf(i18n.tr("Started %s, ended %s"), start, timefmt.moment(grp.ended_ms, now, off, o))
}

// A collapsible group of consecutive routine tool calls on the timeline: its header sits on the shared rail with the
// group's aggregate status mark, summary, error count and elapsed time; expanded, its individual tool rows render below
// it under the rail.
tool_group_part :: proc(app: ^App, pane: ^Chat_Pane, m: ^Message, grp: ^Tool_Group, group_idx: int, em: f32, above := false, below := false) {
	gkey := tool_group_key(m.id, group_idx)
	def_open := tool_group_default_open(app, grp)
	open := part_open(app, gkey, def_open)
	head_h := math.round(em * 2.0)
	if grp.running { animate(app) }
	label, sub := tool_group_summary(grp, m, app.prefs.detail)

	ui.next({width = ui.fill(), height = ui.children_sum(), axis = .X})
	if ui.row(id = fmt.tprintf("###%s", gkey)) {
		ui.next({width = ui.px(math.round(em * 1.5)), height = ui.px(head_h)})
		gb := ui.build_box({}, "###rail")
		rd := ui.frame_new(Rail_Draw)
		rd^ = {grp.status, above, below || open, head_h}
		gb.custom = rail_draw
		gb.custom_user = rd

		ui.next({width = ui.fill(), height = ui.children_sum(), axis = .Y})
		if ui.column(id = "###col") {
			ui.next({width = ui.fill(), height = ui.px(head_h), axis = .X, cross = .Center, cursor = .Hand})
			ui.a11y({role = .Button, name = sub != "" ? fmt.tprintf("%s · %s", label, sub) : label})
			hb := ui.build_box({.Clickable, .Focusable}, fmt.tprintf("###tgh_%s_%d", m.id, group_idx))
			hb.custom = part_head_draw
			hs := ui.signal(hb)
			if hs.clicked { part_toggle(app, pane, gkey, hb, def_open) }
			if ui.parent(hb) {
				ui.space(ui.SPACE_2)
				icon_col := grp.has_error ? ui.hue(.Red) : grp.running ? ui.hue(.Yellow) : ui.theme_color("faint text")
				label_col := grp.has_error ? ui.theme_color("bad text") : grp.running ? ui.theme_color("text") : ui.theme_color("weak text")
				glyph(tool_group_icon(grp), icon_col, math.round(em * ICON_REGULAR))
				ui.space(ui.SPACE_1)
				text("nm", label, label_col, ui.Style_Mod{font = app.mono_bold, font_size = math.round(em * FS_NOTE)})
				ui.space(ui.SPACE_2)
				if !open && sub != "" {
					sub_col := grp.running ? ui.theme_color("soft text") : ui.theme_color("faint text")
					text("sj", sub, sub_col, ui.Style_Mod{font = app.mono, font_size = math.round(em * FS_SMALL)}, ui.fill())
				} else {
					ui.spacer(ui.fill())
				}
				ui.space(ui.SPACE_2)
				if grp.has_error {
					text("err", fmt.tprintf(i18n.tr(grp.errors, "%d error", "%d errors"), grp.errors), ui.theme_color("bad text"), ui.Style_Mod{font = app.mono_bold, font_size = math.round(em * FS_CAPTION)})
					ui.space(ui.SPACE_2)
				}
				if took := tool_group_elapsed(grp, now_epoch_ms()); took != "" {
					ui.next({width = ui.text_size(0), height = ui.pct(1), fg = grp.running ? ui.theme_color("soft text") : ui.theme_color("faint text"), font = app.mono, font_size = math.round(em * FS_CAPTION), text_pad = 0})
					tk := ui.signal(ui.build_box({.Draw_Text, .Clickable}, fmt.tprintf("%s###tk", took)))
					if tk.clicked { part_toggle(app, pane, gkey, hb, def_open) }
					if ui.hovered_for(tk) { if ui.tooltip() { ui.tooltip_text(tool_group_when(grp, now_epoch_ms(), app.prefs.clock24)) } }
					ui.space(ui.SPACE_2)
				}
				glyph(open ? lucide.CHEVRON_DOWN : lucide.CHEVRON_RIGHT, ui.theme_color("faint text"), math.round(em * ICON_TINY))
				ui.space(ui.ICON_GAP)
			}
			if open {
				for j in grp.start ..< grp.end {
					p := &m.parts[j]
					pid := fmt.tprintf("%s_%d", m.id, j)
					tool_part(app, pane, p, pid, em, j > grp.start, j + 1 < grp.end)
					ctx_check(app, ui.prev_box(fmt.tprintf("###tp_%s", pid)), .Tool, m.id, j, pane = pane)
				}
			}
		}
	}
	if !below { ui.space(ui.SPACE_2) }
}
