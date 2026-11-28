// Conversation detail levels and collapsible tool call groups (src/md/features/detail-levels.md).
package tower

import "base:runtime"
import "core:encoding/json"
import "core:fmt"
import "core:strings"
import "core:testing"
import "gt:config"
import "gt:ui"
import session "gt:testkit/session"
import "gt:testkit/unwatched"

// Helper: loads a single custom page JSON into main_pane(app) and settles the view.
@(private = "file")
detail_load_page :: proc(t: ^testing.T, app: ^App, s: ^session.Session, body: string) {
	pane := main_pane(app)
	chat_reset(&pane.chat)
	pane.chat.id = strings.clone("ses_detail", pane.chat.alloc)
	pane.chat.loaded = true
	v, err := json.parse_string(body, allocator = context.temp_allocator)
	testing.expectf(t, err == nil, "parse page: %v", err)
	chat_load(app, pane, v, false)
	chat_scroll_event(pane, Scroll_Signal.Snap)
	session.frames(s, 6)
}

// 1x1 valid PNG (base64) for testing image-bearing tool calls that must stay visible outside groups.
@(private = "file")
DETAIL_PNG_B64 :: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="

// Consecutive routine tool calls group cleanly in Compact and Standard, keep edits/images individual, and stay
// individual in Full; Compact also folds reasoning even when conversation.reasoning is expanded.
@(test)
detail_levels_group_tools_by_level :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		pane := main_pane(app)

		page, _ := strings.replace_all(`{"data":[` +
			`{"id":"m1_a","type":"assistant","agent":"build","model":{"id":"claude-model","providerID":"anthropic"},"finish":"stop","time":{"created":1700000010000,"completed":1700000020000},"content":[` +
			`{"type":"reasoning","text":"Checking the files and running tests before editing."},` +
			`{"type":"tool","id":"t_r1","name":"read","state":{"status":"completed","input":{"filePath":"src/conversation.odin"},"content":[{"type":"text","text":"1: package tower"}]},"time":{"created":1700000010100,"completed":1700000010300}},` +
			`{"type":"tool","id":"t_r2","name":"read","state":{"status":"completed","input":{"filePath":"src/message_parts.odin"},"content":[{"type":"text","text":"1: package tower"}]},"time":{"created":1700000010300,"completed":1700000010500}},` +
			`{"type":"tool","id":"t_g1","name":"grep","state":{"status":"completed","input":{"pattern":"part_open"},"content":[{"type":"text","text":"src/message_parts.odin:14: part_open"}]},"time":{"created":1700000010500,"completed":1700000010700}},` +
			`{"type":"tool","id":"t_g2","name":"glob","state":{"status":"completed","input":{"pattern":"src/*.odin"},"content":[{"type":"text","text":"src/conversation.odin"}]},"time":{"created":1700000010700,"completed":1700000010900}},` +
			`{"type":"tool","id":"t_s1","name":"shell","state":{"status":"completed","input":{"command":"odin check src"},"content":[{"type":"text","text":"ok"}]},"time":{"created":1700000011000,"completed":1700000011500}},` +
			`{"type":"tool","id":"t_s2","name":"shell","state":{"status":"completed","input":{"command":"odin test src"},"content":[{"type":"text","text":"all passed"}]},"time":{"created":1700000011500,"completed":1700000012000}},` +
			`{"type":"tool","id":"t_ed","name":"edit","state":{"status":"completed","input":{"filePath":"src/settings.odin","oldString":"old_line","newString":"new_line"},"content":[{"type":"text","text":"edited"}]},"time":{"created":1700000012100,"completed":1700000012200}},` +
			`{"type":"tool","id":"t_r3","name":"read","state":{"status":"completed","input":{"filePath":"src/chrome.odin"},"content":[{"type":"text","text":"1: package tower"}]},"time":{"created":1700000012300,"completed":1700000012400}},` +
			`{"type":"tool","id":"t_img","name":"screenshot","state":{"status":"completed","input":{},"content":[{"type":"file","mime":"image/png","name":"shot.png","uri":"data:image/png;base64,__PNG__"}]},"time":{"created":1700000012500,"completed":1700000012600}},` +
			`{"type":"text","text":"Updated the setting and verified all checks."}` +
			`]},` +
			`{"id":"m1_u","type":"user","text":"Inspect the files and update the setting.","time":{"created":1700000009000}}` +
			`],"cursor":{"next":""}}`, "__PNG__", DETAIL_PNG_B64, context.temp_allocator)
		detail_load_page(t, app, s, page)
		m := find_message(&pane.chat, "m1_a")
		if !testing.expect(t, m != nil, "assistant message loaded") { return }

		// Standard (default): exploration [1..5) and shells [5..7) form two groups; edit [7], standalone read [8], image [9] stay individual.
		testing.expect_value(t, app.prefs.detail, Detail_Level.Standard)
		gs := message_tool_groups(pane, m, .Standard)
		testing.expect(t, gs != nil && len(gs.items) == 2, "Standard: 2 tool groups")
		if gs != nil && len(gs.items) == 2 {
			testing.expect(t, gs.items[0].start == 1 && gs.items[0].end == 5, "group 0: reads + searches")
			testing.expect(t, gs.items[1].start == 5 && gs.items[1].end == 7, "group 1: shells")
		}
		testing.expect(t, session.find(s, "tgh_m1_a_0") != nil && session.find(s, "tgh_m1_a_1") != nil, "Standard: both group headers built")
		testing.expect(t, session.find_text(s, "2 reads · 2 searches") != nil, "Standard: group 0 breakdown")
		testing.expect(t, session.find_text(s, "2 shells") != nil, "Standard: group 1 breakdown")
		testing.expect(t, session.find(s, "tp_m1_a_1") == nil && session.find(s, "tp_m1_a_5") == nil, "Standard: grouped children collapsed")
		testing.expect(t, session.find(s, "tp_m1_a_7") != nil, "Standard: edit stays individual")
		testing.expect(t, session.find(s, "tp_m1_a_8") != nil, "Standard: single standalone read stays individual")
		testing.expect(t, session.find(s, "tp_m1_a_9") != nil, "Standard: image-bearing tool stays individual")

		// Compact: all 6 routine tools [1..7) merge into one summary group; reasoning stays folded even when conversation.reasoning == "expanded".
		pref_set(app, "conversation.reasoning", "expanded")
		pref_set(app, "conversation.detail", "compact")
		session.frames(s, 4)
		gc := message_tool_groups(pane, m, .Compact)
		testing.expect(t, gc != nil && len(gc.items) == 1, "Compact: 1 merged routine group")
		if gc != nil && len(gc.items) == 1 {
			testing.expect(t, gc.items[0].start == 1 && gc.items[0].end == 7, "Compact: parts 1..7 merged")
		}
		testing.expect(t, session.find(s, "tgh_m1_a_0") != nil && session.find(s, "tgh_m1_a_1") == nil, "Compact: one group header")
		testing.expect(t, session.find_text(s, "6 tool calls") != nil, "Compact: total count shown")
		testing.expect(t, session.find_text(s, "read, grep, glob, shell") != nil, "Compact: tool names shown")
		testing.expect(t, session.find(s, "rb_m1_a_0") == nil, "Compact: reasoning stays folded even when reasoning=expanded")
		testing.expect(t, session.find(s, "tp_m1_a_7") != nil && session.find(s, "tp_m1_a_9") != nil, "Compact: edit and image stay visible")

		// Full: zero grouping, every tool call and expanded reasoning rendered individually.
		pref_set(app, "conversation.detail", "full")
		session.frames(s, 4)
		testing.expect(t, message_tool_groups(pane, m, .Full) == nil, "Full: no grouping")
		testing.expect(t, session.find(s, "tgh_m1_a_0") == nil, "Full: no group headers")
		testing.expect(t, session.find(s, "rb_m1_a_0") != nil, "Full: reasoning respects expanded preference")
		for k in 1 ..= 9 {
			testing.expectf(t, session.find(s, fmt.tprintf("tp_m1_a_%d", k)) != nil, "Full: tool %d individual", k)
		}
	})
}

// Clicking a group header expands its individual tool rows in place and clicking again collapses them; also captures
// the visual screenshot showing a collapsed group alongside an expanded group and an edit diff.
@(test)
clicking_a_tool_group_header_expands_and_collapses :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)

		page := `{"data":[` +
			`{"id":"m2_a","type":"assistant","agent":"build","model":{"id":"claude-sonnet-4","providerID":"anthropic"},"finish":"stop","cost":0.02,"tokens":{"input":2400,"output":420,"reasoning":0,"cache":{"read":12000}},"time":{"created":1700000110000,"completed":1700000125000},"content":[` +
			`{"type":"reasoning","text":"Read the conversation renderer and part components before designing the grouping cache."},` +
			`{"type":"tool","id":"c_r1","name":"read","state":{"status":"completed","input":{"filePath":"src/conversation.odin"},"content":[{"type":"text","text":"1: package tower"}]},"time":{"created":1700000110100,"completed":1700000110220}},` +
			`{"type":"tool","id":"c_r2","name":"read","state":{"status":"completed","input":{"filePath":"src/message_parts.odin"},"content":[{"type":"text","text":"1: package tower"}]},"time":{"created":1700000110220,"completed":1700000110340}},` +
			`{"type":"tool","id":"c_r3","name":"read","state":{"status":"completed","input":{"filePath":"src/settings.odin"},"content":[{"type":"text","text":"1: package tower"}]},"time":{"created":1700000110340,"completed":1700000110480}},` +
			`{"type":"tool","id":"c_g1","name":"grep","state":{"status":"completed","input":{"pattern":"tool_part"},"content":[{"type":"text","text":"src/conversation.odin:654: tool_part"}]},"time":{"created":1700000110480,"completed":1700000110620}},` +
			`{"type":"tool","id":"c_g2","name":"glob","state":{"status":"completed","input":{"pattern":"src/*.odin"},"content":[{"type":"text","text":"src/conversation.odin"}]},"time":{"created":1700000110620,"completed":1700000110750}},` +
			`{"type":"tool","id":"c_ed","name":"edit","state":{"status":"completed","input":{"filePath":"src/settings.odin","oldString":"\tcolumn_w:     f32,\n\treasoning:    string,","newString":"\tcolumn_w:     f32,\n\tdetail:       Detail_Level,\n\treasoning:    string,"},"content":[{"type":"text","text":"Edited src/settings.odin"}]},"time":{"created":1700000111000,"completed":1700000111200}},` +
			`{"type":"tool","id":"c_s1","name":"shell","state":{"status":"completed","input":{"command":"odin check src -vet"},"content":[{"type":"text","text":"OK"}]},"time":{"created":1700000112000,"completed":1700000113400}},` +
			`{"type":"tool","id":"c_s2","name":"shell","state":{"status":"completed","input":{"command":"odin test src -define:ODIN_TEST_NAMES=tower.detail_levels"},"content":[{"type":"text","text":"Finished 5 tests. All passed."}]},"time":{"created":1700000113400,"completed":1700000115100}},` +
			`{"type":"text","text":"Added **conversation.detail** (Compact, Standard, Full) and collapsible tool call groups. Consecutive routine calls collapse on the timeline while edit diffs and answer text stay visible."}` +
			`]},` +
			`{"id":"m2_u","type":"user","text":"Add conversation detail levels and collapsible tool call groups.","time":{"created":1700000109000}}` +
			`],"cursor":{"next":""}}`
		detail_load_page(t, app, s, page)
		session.resize(s, {1280, 820})
		session.frames(s, 6)

		// Initially both groups are collapsed.
		testing.expect(t, session.find(s, "tgh_m2_a_0") != nil, "group 0 header built")
		testing.expect(t, session.find(s, "tgh_m2_a_1") != nil, "group 1 header built")
		testing.expect(t, session.find(s, "tp_m2_a_1") == nil, "group 0 children collapsed")
		testing.expect(t, session.find(s, "tp_m2_a_7") == nil, "group 1 children collapsed")

		// Click group 1 header to expand the 2 shell calls while leaving group 0 collapsed.
		session.click(s, "tgh_m2_a_1")
		session.frames(s, 4)
		testing.expect(t, part_open(app, tool_group_key("m2_a", 1)), "group 1 remembered open")
		testing.expect(t, !part_open(app, tool_group_key("m2_a", 0)), "group 0 still collapsed")
		testing.expect(t, session.find(s, "tp_m2_a_7") != nil && session.find(s, "tp_m2_a_8") != nil, "group 1 children visible")
		testing.expect(t, session.find(s, "tp_m2_a_1") == nil, "group 0 children still hidden")

		// Capture screenshot showing collapsed group 0 ("3 reads · 2 searches"), visible edit diff, and expanded group 1 ("2 shells").
		session.move(s, {8, 8})
		session.frames(s, 3)
		session.save_png(s, "detail-groups.png")

		// Click group 1 header again to collapse it.
		session.click(s, "tgh_m2_a_1")
		session.frames(s, 4)
		testing.expect(t, !part_open(app, tool_group_key("m2_a", 1)), "group 1 collapsed again")
		testing.expect(t, session.find(s, "tp_m2_a_7") == nil && session.find(s, "tp_m2_a_8") == nil, "group 1 children hidden again")

		// Click group 0 header to expand all 5 exploration tools, then collapse again.
		session.click(s, "tgh_m2_a_0")
		session.frames(s, 4)
		for k in 1 ..= 5 {
			testing.expectf(t, session.find(s, fmt.tprintf("tp_m2_a_%d", k)) != nil, "group 0 child %d visible", k)
		}
		session.click(s, "tgh_m2_a_0")
		session.frames(s, 4)
		testing.expect(t, session.find(s, "tp_m2_a_1") == nil, "group 0 collapsed again")
	})
}

// A running or errored tool inside a group shows its state on the group header; an errored group auto-expands so the
// error stays visible, and clicking its header collapses it on the first click.
@(test)
running_and_errored_tools_show_state_on_group_header :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		pane := main_pane(app)

		page := `{"data":[` +
			`{"id":"m3_a","type":"assistant","agent":"build","model":{"id":"claude-model","providerID":"anthropic"},"time":{"created":1700000200000},"content":[` +
			`{"type":"tool","id":"run_1","name":"read","state":{"status":"completed","input":{"filePath":"src/a.odin"},"content":[{"type":"text","text":"ok"}]},"time":{"created":1700000200100,"completed":1700000200200}},` +
			`{"type":"tool","id":"run_2","name":"grep","state":{"status":"running","input":{"pattern":"needle"}},"time":{"created":1700000200200}},` +
			`{"type":"text","text":"Checking build..."},` +
			`{"type":"tool","id":"err_1","name":"shell","state":{"status":"completed","input":{"command":"odin check src"},"content":[{"type":"text","text":"ok"}]},"time":{"created":1700000201000,"completed":1700000201300}},` +
			`{"type":"tool","id":"err_2","name":"shell","state":{"status":"error","input":{"command":"odin test src"},"error":"FAIL: assertion failed in test"},"time":{"created":1700000201300,"completed":1700000201900}}` +
			`]},` +
			`{"id":"m3_u","type":"user","text":"Run checks.","time":{"created":1700000199000}}` +
			`],"cursor":{"next":""}}`
		detail_load_page(t, app, s, page)
		m := find_message(&pane.chat, "m3_a")
		if !testing.expect(t, m != nil, "message loaded") { return }

		gs := message_tool_groups(pane, m, .Standard)
		if !testing.expect(t, gs != nil && len(gs.items) == 2, "2 groups: running + errored") { return }

		// Group 0: contains a Running tool -> status .Running, active hint shown, collapsed by default.
		testing.expect_value(t, gs.items[0].status, Tool_Status.Running)
		testing.expect(t, gs.items[0].running, "group 0 marked running")
		testing.expect(t, session.find(s, "tgh_m3_a_0") != nil, "running group header built")
		testing.expect(t, session.find_text(s, "grep  needle") != nil, "running tool shown on group header")
		testing.expect(t, session.find(s, "tp_m3_a_0") == nil, "running group stays collapsed by default")

		// Group 1: contains an Error tool -> status .Error, red "1 error" badge on header, auto-expanded so error is visible.
		testing.expect_value(t, gs.items[1].status, Tool_Status.Error)
		testing.expect(t, gs.items[1].has_error && gs.items[1].errors == 1, "group 1 counts 1 error")
		testing.expect(t, session.find_text(s, "1 error") != nil, "error count shown on group header")
		testing.expect(t, session.find(s, "tp_m3_a_4") != nil, "errored tool auto-expanded in group")
		testing.expect(t, session.find_text(s, "FAIL: assertion failed") != nil, "error output visible")

		// Clicking the auto-expanded errored group header once collapses it immediately.
		session.click(s, "tgh_m3_a_1")
		session.frames(s, 4)
		testing.expect(t, session.find(s, "tp_m3_a_4") == nil, "clicking errored group header collapses it on first click")
		testing.expect(t, session.find_text(s, "1 error") != nil, "error indicator remains on collapsed header")
	})
}

// Switching detail levels persists in preferences (via command, header menu and pref_set) and updates the conversation
// without per-frame recomputation or scanning off-screen messages.
@(test)
switching_detail_levels_persists_and_caches :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		pane := main_pane(app)
		cache := &pane.conversation.tool_groups

		// Steady frames: zero group recomputation.
		session.frames(s, 3)
		before := cache.computed
		session.frames(s, 10)
		testing.expect_value(t, cache.computed, before)

		// Clicking a group header to expand/collapse: zero group recomputation.
		last_id := fmt.tprintf("msg_%d_a", BENCH_TURNS - 1)
		hdr_name := fmt.tprintf("tgh_%s_0", last_id)
		testing.expect(t, session.find(s, hdr_name) != nil, "last turn has collapsed 4-read group")
		session.click(s, hdr_name)
		session.frames(s, 4)
		testing.expect_value(t, cache.computed, before)
		session.click(s, hdr_name)
		session.frames(s, 4)
		testing.expect_value(t, cache.computed, before)

		// Streaming a text delta into the last message: zero group recomputation (tools signature unchanged).
		bench_event(app, fmt.tprintf(`{{"type":"session.text.delta","data":{{"sessionID":"%s","assistantMessageID":"%s","ordinal":0,"delta":" more text"}}}}`, pane.chat.id, last_id))
		session.frames(s, 4)
		testing.expect_value(t, cache.computed, before)

		// Command conversation.detail cycles Standard -> Full -> Compact -> Standard and persists to cfg_prefs.
		cmd := command_find("conversation.detail")
		if !testing.expect(t, cmd != nil, "conversation.detail command registered") { return }
		command_run(app, cmd)
		commands_apply(app)
		session.frames(s, 4)
		testing.expect_value(t, app.prefs.detail, Detail_Level.Full)
		testing.expect_value(t, config.string_of(&app.cfg_prefs, "conversation.detail"), "full")
		testing.expect(t, session.find(s, hdr_name) == nil, "Full: group header gone")

		command_run(app, cmd)
		commands_apply(app)
		session.frames(s, 4)
		testing.expect_value(t, app.prefs.detail, Detail_Level.Compact)
		testing.expect_value(t, config.string_of(&app.cfg_prefs, "conversation.detail"), "compact")
		testing.expect(t, session.find(s, hdr_name) != nil, "Compact: group header back")

		// Switching to Compact recomputed only visible messages (far fewer than BENCH_TURNS), then 0 on steady frames.
		after_switch := cache.computed
		testing.expectf(t, after_switch > before && after_switch - before < 20, "recomputed only visible messages: +%d (of %d turns)", after_switch - before, BENCH_TURNS)
		session.frames(s, 10)
		testing.expect_value(t, cache.computed, after_switch)

		// Palette command take sets an explicit level and header toolbar selector opens its menu to switch back.
		cmd.take(app, {"standard"})
		session.frames(s, 4)
		testing.expect_value(t, app.prefs.detail, Detail_Level.Standard)
		testing.expect_value(t, config.string_of(&app.cfg_prefs, "conversation.detail"), "standard")

		// Header detail toolbar button opens DETAIL_MENU and picking "Compact" updates the preference.
		session.click(s, "detail")
		session.frames(s, 3)
		testing.expect(t, session.find_text(s, "Conversation detail") != nil, "detail menu open")
		session.click_text(s, "Compact")
		session.frames(s, 3)
		testing.expect_value(t, app.prefs.detail, Detail_Level.Compact)
		testing.expect_value(t, config.string_of(&app.cfg_prefs, "conversation.detail"), "compact")
		testing.expect(t, session.find_text(s, "compact") != nil, "header shows non-default detail word")
	})
}

// Find searches inside collapsed tool groups (in both Standard and Compact) and opens both the group and the matching
// tool call to reveal and highlight the match.
@(test)
find_reveals_text_inside_collapsed_tool_group :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		pane := main_pane(app)
		c := &pane.chat

		for level in ([]string{"standard", "compact"}) {
			pref_set(app, "conversation.detail", level)
			clear(&app.expanded)
			session.frames(s, 3)

			// Turn 5 is far above the view and its 4 reads (parts 1..4) form group 0.
			m := find_message(c, "msg_5_a")
			if !testing.expect(t, m != nil && len(m.parts) > 3, "turn 5 loaded") { return }
			p := &m.parts[3]
			needle := fmt.tprintf("narwhal_%s_token", level)
			p.output = strings.clone(fmt.tprintf("src/far.odin: %s\n", needle), c.alloc)
			chat_changed(c)
			session.frames(s, 2)

			gkey := tool_group_key(m.id, 0)
			testing.expect(t, !part_open(app, gkey), "group 0 starts collapsed")
			testing.expect(t, !part_open(app, p.tool_id), "tool starts collapsed")

			session.key(s, .F, {.Ctrl})
			session.wait_until(s, proc(s: ^session.Session) -> bool { return ui.find_is_open(s.state, session.get(s, "chat").key) }, "find open")
			session.type_text(s, needle)
			session.wait_until(s, proc(s: ^session.Session) -> bool { return !ui.find_pending() && ui.find_index() >= 0 }, "find counted")
			testing.expect_value(t, ui.find_count(), 1)
			session.wait_until(s, find_current_in_view, "match revealed and lit in view")
			testing.expectf(t, part_open(app, gkey), "%s: collapsed group opened by find", level)
			testing.expectf(t, part_open(app, p.tool_id), "%s: matching tool opened by find", level)
			testing.expectf(t, session.find(s, "tp_msg_5_a_3") != nil, "%s: tool row built", level)

			// Close find and snap back to bottom for next level.
			session.key(s, .Escape)
			session.frames(s, 2)
			chat_scroll_event(pane, Scroll_Signal.Snap)
			session.frames(s, 3)
		}
	})
}
