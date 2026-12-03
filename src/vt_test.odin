package tower

// The emulation as Tower uses it (gt:vt through terminal.odin): the theme's colours, the title a shell sets, what the grid
// is given and what it asks. (The binding's layouts and the emulation alone are tested in gui_toolkit's tests/vt; the
// widget on a screen of its own in its tests/term.)

import "base:runtime"
import "core:testing"
import "gt:platform"
import "gt:term"
import vt "gt:vt"

@(test)
the_colours_and_the_options_reach_the_terminal :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()   // (the title is set from a callback, on the default allocator)
	sh := term_new("x", "t", "")
	defer term_free(sh)
	if !testing.expect(t, term.refresh(&sh.view), "a picture") { return }
	// (set by term_new: a colour of alpha 0, or one not given, would leave Ghostty's defaults)
	c := theme_colors()
	testing.expect_value(t, sh.view.picture.background, vt.color_of(vt.rgb_of(c.steps[1])))
	testing.expect_value(t, sh.view.picture.foreground, vt.color_of(vt.rgb_of(c.texts[2])))
}

@(test)
what_a_program_sets_is_read_back :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()   // (the title is set from a callback, on the default allocator)
	sh := term_new("x", "t", "")
	defer term_free(sh)
	term_feed(sh, "\x1b]0;a title\x07")
	testing.expect_value(t, sh.title, "a title")
	term_feed(sh, "\x1b]0;\x07")
	testing.expect_value(t, sh.title, "a title")   // (an empty title keeps the last one)

	for _ in 0 ..< 40 { term_feed(sh, "line\r\n") }
	bar, ok := term.scrollbar(&sh.view)
	testing.expect(t, ok && bar.total > bar.len, "history above the screen")
	at_end := bar.offset
	term.scroll(&sh.view, -3)
	bar, _ = term.scrollbar(&sh.view)
	testing.expect_value(t, bar.offset, at_end - 3)
	testing.expect(t, !term.at_bottom(&sh.view), "scrolled up")
	term.scroll_bottom(&sh.view)
	testing.expect(t, term.at_bottom(&sh.view), "and back")
}

@(test)
the_cursor_is_where_the_text_stopped :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	sh := term_new("x", "t", "")
	defer term_free(sh)
	term_feed(sh, "\x1b[3;5H")
	testing.expect(t, term.refresh(&sh.view), "a picture")
	c := sh.view.picture.cursor
	testing.expect(t, c.shown, "shown")
	testing.expect_value(t, c.x, 4)
	testing.expect_value(t, c.y, 2)
	term_feed(sh, "\x1b[6 q")   // (a bar)
	term.refresh(&sh.view)
	testing.expect_value(t, sh.view.picture.cursor.shape, term.Cursor_Shape.Bar)
	term_feed(sh, "\x1b[4 q")   // (an underline)
	term.refresh(&sh.view)
	testing.expect_value(t, sh.view.picture.cursor.shape, term.Cursor_Shape.Underline)
}

// A frame builds again only the rows libghostty-vt says changed: none when the shell wrote nothing (the draw then reads no cell).
@(test)
a_row_is_built_again_only_when_it_changed :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	sh := term_new("x", "t", "")
	defer term_free(sh)
	// (what the draw does before it draws, out of a frame: the rows built by this refresh)
	build :: proc(sh: ^Term) -> int {
		before := sh.view.rows_built
		if !term.refresh(&sh.view) { return -1 }
		return sh.view.rows_built - before
	}
	rows := sh.view.rows
	term_feed(sh, "hello\r\nworld")
	testing.expect_value(t, build(sh), rows)
	if !testing.expect_value(t, len(sh.view.lines), rows) { return }
	testing.expect_value(t, term.row_text(&sh.view, 0), "hello")
	testing.expect_value(t, term.row_text(&sh.view, 1), "world")
	testing.expect_value(t, build(sh), 0)   // (nothing written: nothing read)
	term_feed(sh, "!")
	n := build(sh)
	testing.expect(t, n >= 1 && n < rows, "only the rows written are built again")
	testing.expect_value(t, term.row_text(&sh.view, 1), "world!")
	testing.expect_value(t, term.row_text(&sh.view, 0), "hello")
	term_recolour(sh)
	testing.expect_value(t, build(sh), rows)   // (the colours moved: every row)
}

// The look of a cell reaches the row as the widget draws it: its colour, a line under it, the selection.
@(test)
a_cell_is_drawn_with_its_look :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	sh := term_new("x", "t", "")
	defer term_free(sh)
	term_feed(sh, "\x1b[4;38;2;10;20;30mab\x1b[0m cd")
	term.refresh(&sh.view)
	r := sh.view.lines[0]
	if !testing.expect_value(t, len(r.runs), 2) { return }
	testing.expect_value(t, string(r.text[r.runs[0].from:r.runs[0].to]), "ab")
	testing.expect(t, r.runs[0].color != r.runs[1].color, "its own colour")
	testing.expect_value(t, len(r.marks), 1)
	term.select_begin(&sh.view, {3, 0})
	term.select_to(&sh.view, {4, 0})
	term.refresh(&sh.view)
	r = sh.view.lines[0]
	selected := false
	for f in r.fills { if f.selected && f.from == 3 && f.to == 5 { selected = true } }
	testing.expect(t, selected, "the selection's cells")
	testing.expect_value(t, term.selection_text(&sh.view), "cd")
}

// A program's colour by number is the theme's: red (31) is the theme's red, the cube after the 16 made between the
// background and the text (not Ghostty's console colours).
@(test)
a_shells_colours_are_the_themes :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	sh := term_new("x", "t", "")
	defer term_free(sh)
	c := theme_colors()
	red := vt.rgb_of(c.hues[5])
	p := vt.palette_of(term_colours())
	testing.expect_value(t, p[1], red)
	testing.expect_value(t, p[4], vt.rgb_of(c.hues[1]))
	testing.expect(t, p[16] != {} || p[231] != {}, "the cube made")
	term_feed(sh, "\x1b[31mr\x1b[0m")
	term.refresh(&sh.view)
	r := sh.view.lines[0]
	if testing.expect(t, len(r.runs) > 0, "a run") { testing.expect_value(t, r.runs[0].color, vt.color_of(red)) }
}

// What the shell gets, byte for byte, through Ghostty's encoder: a wrong number of a key sends something else without a word.
@(test)
a_key_says_what_a_terminal_says :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	sh := term_new("x", "t", "")
	defer term_free(sh)
	expect :: proc(t: ^testing.T, sh: ^Term, k: platform.Key, mods: platform.Modifiers, want: string) {
		testing.expect_value(t, term.encode_key(&sh.view, {k, mods, false}), want)
	}
	expect(t, sh, .Return, {}, "\r")
	expect(t, sh, .Backspace, {}, "\x7f")
	expect(t, sh, .Tab, {}, "\t")
	expect(t, sh, .Escape, {}, "\x1b")
	expect(t, sh, .Up, {}, "\x1b[A")
	expect(t, sh, .Left, {}, "\x1b[D")
	expect(t, sh, .Home, {}, "\x1b[H")
	expect(t, sh, .End, {}, "\x1b[F")
	expect(t, sh, .Delete, {}, "\x1b[3~")
	expect(t, sh, .Page_Up, {}, "\x1b[5~")
	expect(t, sh, .F1, {}, "\x1bOP")
	expect(t, sh, .F5, {}, "\x1b[15~")
	expect(t, sh, .C, {.Ctrl}, "\x03")
	expect(t, sh, .K, {.Ctrl}, "\x0b")
	expect(t, sh, .Z, {.Ctrl}, "\x1a")
	expect(t, sh, .B, {.Alt}, "\x1bb")
	expect(t, sh, .A, {}, "")                  // (its character comes by the Text event)
	expect(t, sh, .N2, {.Ctrl, .Alt}, "")      // (AltGr: a character too)
	term_feed(sh, "\x1b[?1h")                  // (application cursor keys)
	expect(t, sh, .Up, {}, "\x1bOA")
}

// The modes the widget reads are the shell's: brackets around a paste, the mouse for a program that asks.
@(test)
the_modes_are_the_shells :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	sh := term_new("x", "t", "")
	defer term_free(sh)
	testing.expect_value(t, term.paste_text(&sh.view, "a\nb"), "a\rb")
	testing.expect(t, !term.tracks_mouse(&sh.view), "the pointer selects")
	term_feed(sh, "\x1b[?2004h\x1b[?1000h")
	testing.expect_value(t, term.paste_text(&sh.view, "a\nb"), "\x1b[200~a\nb\x1b[201~")
	testing.expect(t, term.tracks_mouse(&sh.view), "the program has the mouse")
}
