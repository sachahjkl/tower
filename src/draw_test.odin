package tower

// Draw on images (src/md/features/draw-on-images.md): the toolkit's mark editor on a composer's attachment and on the
// viewer's picture; where the result goes; the decode and the encode off the interface's thread.

import "base:runtime"
import "core:encoding/base64"
import "core:encoding/json"
import "core:fmt"
import "core:strings"
import "core:sync"
import "core:testing"
import "gt:png"
import "gt:ui"
import session "gt:testkit/session"
import "gt:testkit/unwatched"

// A PNG of `w` by `h`, a colour across, as a data URL.
@(private = "file")
draw_png_url :: proc(w, h: int) -> string {
	rgba := make([]u8, w * h * 4, context.temp_allocator)
	for y in 0 ..< h {
		for x in 0 ..< w {
			i := (y * w + x) * 4
			rgba[i], rgba[i + 1], rgba[i + 2], rgba[i + 3] = u8(x * 255 / w), 0x70, u8(y * 255 / h), 255
		}
	}
	data := png.encode(rgba, w, h, .Fast)
	defer delete(data)
	return fmt.tprintf("data:image/png;base64,%s", base64.encode(data, allocator = context.temp_allocator))
}

// The size a PNG data URL says (its IHDR); {} when it is no PNG.
@(private = "file")
png_url_size :: proc(uri: string) -> [2]int {
	_, _, b64 := strings.partition(uri, ",")
	file, err := base64.decode(b64, allocator = context.temp_allocator)
	if err != nil || len(file) < 24 || string(file[1:4]) != "PNG" { return {} }
	be :: proc(b: []u8) -> int { return int(b[0]) << 24 | int(b[1]) << 16 | int(b[2]) << 8 | int(b[3]) }
	return {be(file[16:20]), be(file[20:24])}
}

@(private = "file") Draw_Seen :: struct { lock: sync.Mutex, what: [dynamic]string, threads: [dynamic]int }
@(private = "file") draw_seen: Draw_Seen

@(private = "file")
draw_hooks :: proc() {
	draw_seen = {}
	draw_io_hook = proc(what: string) {
		sync.lock(&draw_seen.lock)
		defer sync.unlock(&draw_seen.lock)
		append(&draw_seen.what, what)
		append(&draw_seen.threads, sync.current_thread_id())
	}
}

@(private = "file")
draw_hooks_end :: proc(_: rawptr) { draw_io_hook = nil }

@(private = "file")
draw_editor_size :: proc(app: ^App) -> [2]int {
	dh := app.state.mark_dialog
	return dh != nil && dh.open ? dh.editor.size : {}
}

@(private = "file")
draw_shown :: proc(s: ^session.Session) -> bool { return ui.mark_editor_dialog_shown(&(^App)(s.user).state) }

@(private = "file")
draw_gone :: proc(s: ^session.Session) -> bool { return !ui.mark_editor_dialog_shown(&(^App)(s.user).state) }

// Draw over a composer's image: the editor on its picture; Cancel leaves the attachment, Done puts the drawing in its place.
@(test)
a_drawing_on_an_attachment_takes_its_place :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		pane := main_pane(app)
		draw_hooks()
		testing.cleanup(t, draw_hooks_end, nil)
		ui_thread := sync.current_thread_id()
		uri := strings.clone(draw_png_url(300, 200))
		a := Attachment{name = strings.clone("shot.jpg"), uri = uri, size = len(uri)}
		a.ref = image_ref(a.uri, .Data_Url, "image/png", a.name)
		append(&pane.composer.attachments, a)
		session.wait_box(s, "img0")
		session.hover(s, "img0")
		session.frames(s, 2)
		session.click(s, "att_draw0")
		session.wait_until(s, draw_shown, "the editor")
		session.wait_idle(s)
		testing.expect_value(t, draw_editor_size(app), [2]int{300, 200})
		// Cancel: the attachment as it was
		session.click_text(s, "Cancel")
		session.wait_until(s, draw_gone, "the editor closed")
		session.frames(s, 3)
		testing.expect_value(t, len(pane.composer.attachments), 1)
		testing.expect(t, pane.composer.attachments[0].uri == uri && pane.composer.attachments[0].name == "shot.jpg", "Cancel leaves it")
		// Done: the drawing in its place, a PNG of the result's size
		session.hover(s, "img0")
		session.frames(s, 2)
		session.click(s, "att_draw0")
		session.wait_until(s, draw_shown, "the editor again")
		session.wait_idle(s)
		// a rectangle across the picture's middle (the tool chosen first)
		canvas := session.get(s, "mark_canvas")
		c := session.center(canvas)
		session.drag(s, c - {60, 40}, c + {60, 40})
		session.frames(s, 2)
		session.click_text(s, "Done")
		session.wait_until(s, proc(s: ^session.Session) -> bool {
			c := &main_pane((^App)(s.user)).composer
			return len(c.attachments) == 1 && strings.has_prefix(c.attachments[0].uri, "data:image/png;base64,") && c.attachments[0].name == "shot.png"
		}, "the drawing in the attachment's place")
		got := pane.composer.attachments[0]
		testing.expect_value(t, png_url_size(got.uri), [2]int{300, 200})
		testing.expect(t, got.ref.key != a.ref.key, "another picture: the rectangle drawn on it")
		testing.expect(t, draw_gone(s))
		sync.lock(&draw_seen.lock)
		defer sync.unlock(&draw_seen.lock)
		testing.expectf(t, len(draw_seen.what) == 3, "two decodes and an encode: %v", draw_seen.what)
		for th in draw_seen.threads { testing.expect(t, th != ui_thread, "never on the interface's thread") }
	})
}

// Draw in the viewer: the drawing goes to the composer of the viewer's pane as a new attachment, the viewer closes and the
// prompt takes the keyboard.
@(test)
a_drawing_in_the_viewer_goes_to_its_panes_composer :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		pane := main_pane(app)
		draw_hooks()
		testing.cleanup(t, draw_hooks_end, nil)
		ui_thread := sync.current_thread_id()
		_, _, b64 := strings.partition(draw_png_url(480, 270), ",")
		page := fmt.tprintf(`{{"data":[{{"id":"u1","type":"user","text":"What is wrong here?","time":{{"created":1700000000000}},"files":[{{"mime":"image/png","name":"seen.png","data":"%s"}}]}}],"cursor":{{"next":""}}}}`, b64)
		v, err := json.parse_string(page, allocator = context.temp_allocator)
		testing.expect(t, err == nil)
		chat_load(app, pane, v, false)
		session.frames(s, 3)
		image_view_open(app, pane.chat.messages[0].images[0])
		testing.expect_value(t, app.viewer.walk_pane, MAIN_PANE)
		session.wait_box(s, "view_draw")
		session.wait_idle(s)   // (the viewer is unseen while its size settles: a click before lands on the scrim, which closes it)
		session.click(s, "view_draw")
		session.wait_until(s, draw_shown, "the editor")
		testing.expect_value(t, draw_editor_size(app), [2]int{480, 270})
		session.wait_idle(s)
		session.save_png(s, "draw.png")
		session.click_text(s, "Done")
		session.wait_until(s, proc(s: ^session.Session) -> bool { return len(main_pane((^App)(s.user)).composer.attachments) == 1 }, "the drawing attached")
		got := pane.composer.attachments[0]
		testing.expect_value(t, got.name, "seen-marked.png")
		testing.expect_value(t, png_url_size(got.uri), [2]int{480, 270})
		testing.expect(t, !image_view_shown(app), "the viewer closed")
		session.frames(s, 3)
		testing.expect(t, pane.composer.focused || pane.composer.focus_next, "the prompt has the keyboard")
		sync.lock(&draw_seen.lock)
		defer sync.unlock(&draw_seen.lock)
		testing.expectf(t, len(draw_seen.what) == 2, "a decode and an encode: %v", draw_seen.what)
		for th in draw_seen.threads { testing.expect(t, th != ui_thread, "never on the interface's thread") }
	})
}
