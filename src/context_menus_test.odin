package tower

// Context menus and their submenus (src/md/features/context-menus.md): session right-click Copy and Export submenus,
// and tool call Copy submenu grouping when three or more variants exist.

import "base:runtime"
import "core:fmt"
import "core:strings"
import "core:testing"
import session "gt:testkit/session"
import "gt:testkit/unwatched"
import "gt:ui"

@(private = "file")
open_session_copy_submenu :: proc(t: ^testing.T, s: ^session.Session, row_id: string, loc := #caller_location) -> bool {
	row := session.find(s, row_id)
	if !testing.expect(t, row != nil, "session row built", loc = loc) { return false }
	session.click_at(s, session.center(row), .Right)
	session.frames(s, 3)
	if !testing.expect(t, ui.menu_is_open("session_menu"), "session menu open", loc = loc) { return false }
	copy_row := session.find_text(s, "Copy")
	if !testing.expect(t, copy_row != nil, "Copy submenu item present", loc = loc) { return false }
	session.click_at(s, session.center(copy_row))
	session.frames(s, 3)
	return testing.expect_value(t, ui.menu_depth(), 2, loc = loc)
}

// Right-clicking a session opens a Copy submenu with Title, Session ID, Project name, and Folder path; clicking each
// copies the exact expected string to the clipboard.
@(test)
session_context_menu_copy_submenu :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		session.frames(s, 3)
		if !testing.expect(t, len(app.sessions) > 0, "bench sessions loaded") { return }
		target := app.sessions[0]
		row_id := fmt.tprintf("r_%s", target.id)
		testing.expect(t, target.title != "" && target.id != "" && target.directory != "", "target session has title, id, and folder")

		if !open_session_copy_submenu(t, s, row_id) { return }
		testing.expect(t, session.find_text(s, "Title") != nil, "Title item in Copy submenu")
		testing.expect(t, session.find_text(s, "Session ID") != nil, "Session ID item in Copy submenu")
		testing.expect(t, session.find_text(s, "Project name") != nil, "Project name item in Copy submenu")
		testing.expect(t, session.find_text(s, "Folder path") != nil, "Folder path item in Copy submenu")
		session.save_png(s, "session-submenu.png")

		// (the second box that says "title": the first is the menu's "Regenerate the title")
		title := session.find_text(s, "Title", 1)
		if !testing.expect(t, title != nil, "Title in the Copy submenu") { return }
		session.click_at(s, session.center(session.acts_on(title)))
		session.frames(s, 2)
		testing.expect_value(t, session.clipboard(s), target.title)

		if !open_session_copy_submenu(t, s, row_id) { return }
		session.click_text(s, "Session ID")
		session.frames(s, 2)
		testing.expect_value(t, session.clipboard(s), target.id)

		if !open_session_copy_submenu(t, s, row_id) { return }
		session.click_text(s, "Project name")
		session.frames(s, 2)
		testing.expect_value(t, session.clipboard(s), base_name(target.directory))

		if !open_session_copy_submenu(t, s, row_id) { return }
		session.click_text(s, "Folder path")
		session.frames(s, 2)
		testing.expect_value(t, session.clipboard(s), target.directory)
	})
}

// Primary session acts stay one click away at the top level while Export variants group in an Export submenu.
@(test)
session_context_menu_export_submenu :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		session.frames(s, 3)
		row_id := fmt.tprintf("r_%s", app.sessions[0].id)
		row := session.find(s, row_id)
		if !testing.expect(t, row != nil, "session row built") { return }

		session.click_at(s, session.center(row), .Right)
		session.frames(s, 3)
		testing.expect(t, session.find_text(s, "Rename…") != nil, "primary act stays flat")
		testing.expect(t, session.find_text(s, "Fork") != nil, "Fork stays flat")
		testing.expect(t, session.find_text(s, "Delete…") != nil, "Delete stays flat")
		testing.expect(t, session.find_text(s, "Export without the text…") == nil, "export variant nested in submenu")

		exp := session.find_text(s, "Export")
		if !testing.expect(t, exp != nil, "Export submenu present") { return }
		session.click_at(s, session.center(exp))
		session.frames(s, 3)
		testing.expect_value(t, ui.menu_depth(), 2)
		testing.expect(t, session.find_text(s, "Export…") != nil, "Export… in submenu")
		testing.expect(t, session.find_text(s, "Export without the text…") != nil, "Export without the text… in submenu")
	})
}

// A tool call with 3+ Copy variants groups them into a Copy submenu; one with only Output and Input keeps them flat.
@(test)
tool_context_menu_copy_submenu_threshold :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		pane := main_pane(app)
		a := pane.chat.alloc

		// Add one assistant message with two tool parts: one with 4 copy variants, one with 2.
		parts := make([dynamic]Part, 0, 2, a)
		append(&parts, Part{
			kind      = .Tool,
			tool_name = strings.clone("edit", a),
			output    = strings.clone("ok", a),
			input     = strings.clone("{\"file\":\"a.odin\"}", a),
			file_path = strings.clone("/work/src/a.odin", a),
			patch     = strings.clone("--- a\n+++ b\n", a),
		})
		append(&parts, Part{
			kind      = .Tool,
			tool_name = strings.clone("fetch", a),
			output    = strings.clone("200 OK", a),
			input     = strings.clone("{\"url\":\"https://example.com\"}", a),
		})
		append(&pane.chat.messages, Message{id = strings.clone("m_tool_ctx", a), kind = .Assistant, parts = parts})

		// 4 Copy variants -> grouped in Copy submenu.
		ctx_open(app, .Tool, "m_tool_ctx", 0, {}, pane)
		session.frames(s, 3)
		copy_sub := session.find_text(s, "Copy")
		if !testing.expect(t, copy_sub != nil, "Copy submenu for 4 copy variants") { return }
		testing.expect(t, session.find_text(s, "Copy the output") == nil, "flat copy items replaced by submenu")
		session.click_at(s, session.center(copy_sub))
		session.frames(s, 3)
		testing.expect_value(t, ui.menu_depth(), 2)
		testing.expect(t, session.find_text(s, "Output") != nil, "Output in Copy submenu")
		testing.expect(t, session.find_text(s, "Diff") != nil, "Diff in Copy submenu")
		testing.expect(t, session.find_text(s, "Path") != nil, "Path in Copy submenu")
		testing.expect(t, session.find_text(s, "Input") != nil, "Input in Copy submenu")
		session.click_text(s, "Path")
		session.frames(s, 2)
		testing.expect_value(t, session.clipboard(s), "/work/src/a.odin")

		// 2 Copy variants -> kept flat.
		ctx_open(app, .Tool, "m_tool_ctx", 1, {}, pane)
		session.frames(s, 3)
		testing.expect(t, session.find_text(s, "Copy the output") != nil, "2 variants stay flat")
		testing.expect(t, session.find_text(s, "Copy the input") != nil, "2 variants stay flat")
		session.click_text(s, "Copy the output")
		session.frames(s, 2)
		testing.expect_value(t, session.clipboard(s), "200 OK")
	})
}
