// Draw on images: a picture of the composer, the viewer or the conversation in the toolkit's mark editor; the result to
// the composer (src/md/features/draw-on-images.md). The pixels are decoded and the result encoded on the chores.
package tower

import "base:runtime"
import "core:encoding/base64"
import "core:fmt"
import "core:path/filepath"
import "core:strings"
import "gt:image"
import "gt:png"
import "gt:ui"
import marks "gt:marks"
import i18n "gt:i18n"

// What the program holds of the drawings: a picture is being decoded for the editor (its button shows busy, and another
// ask waits for nothing).
Draw :: struct {
	asking: bool,
	key:    u64,   // ... the picture's
}

// A drawing on its way, from the decode of its picture to the attachment of its result (heap).
@(private = "file")
Draw_Job :: struct {
	app:    ^App,
	pane:   int,         // the slot of the pane whose composer takes the result (the panes never move)
	chat:   string,      // that pane's session when it was asked (owned)
	key:    u64,         // the picture's key: an attachment of that composer with it is replaced
	name:   string,      // the picture's name (owned)
	ref:    Image_Ref,   // the picture, until decoded (owned)
	viewer: bool,        // asked from the viewer: Done closes it, and the prompt takes the keyboard
	img:    image.Image, // the decode's
	ok:     bool,
	rgba:   []u8,        // the result (the editor's, then the encode's)
	size:   [2]int,
	uri:    string,      // ... as a data URL of a PNG (owned)
	bytes:  int,         // ... its PNG's size
}

// A test sees here each decode and encode, on the thread that makes it: never the interface's. nil: none.
draw_io_hook: proc(what: string)

// The editor on `ref`, once its pixels are decoded; its result to `pane`'s composer (`from_viewer`: asked from the viewer).
draw_start :: proc(app: ^App, pane: ^Chat_Pane, ref: Image_Ref, from_viewer: bool) {
	if app.draw.asking || ref.key == 0 || ref.data == "" { return }
	h := runtime.heap_allocator()
	j := new(Draw_Job, h)
	j^ = {app = app, pane = pane_index(app, pane), chat = strings.clone(pane.chat.id, h), key = ref.key, name = strings.clone(ref.name != "" ? ref.name : "image", h), ref = image_ref_clone(ref, h), viewer = from_viewer}
	app.draw = {asking = true, key = ref.key}
	ui.task(&app.state, draw_decode, draw_decoded, j, draw_job_free)
}

// Whether the picture `key` is being decoded for the editor (its button shows busy).
draw_asking :: proc(app: ^App, key: u64) -> bool { return app.draw.asking && app.draw.key == key }

@(private = "file")
draw_decode :: proc(data: rawptr) {
	j := (^Draw_Job)(data)
	h := runtime.heap_allocator()
	if draw_io_hook != nil { draw_io_hook("decode") }
	bytes, owned := image_bytes(j.ref, h)
	defer if owned { delete(bytes, h) }
	j.img, _, j.ok = image.decode(bytes, h)
}

@(private = "file")
draw_decoded :: proc(data: rawptr, _: u64) {
	j := (^Draw_Job)(data)
	app := j.app
	app.draw = {}
	h := runtime.heap_allocator()
	if !j.ok || j.img.width == 0 || j.img.height == 0 {
		ui.announce(&app.announcer, .Bad, fmt.tprintf(i18n.tr("%s cannot be drawn on: the image is unreadable"), j.name))
		draw_job_free(j)
		return
	}
	// (the editor copies the pixels: the decode's go now)
	opened := ui.mark_editor_dialog(&app.state, j.img.pixels, j.img.width, j.img.height, draw_options(), draw_done, j, fmt.tprintf(i18n.tr("Draw on %s"), j.name))
	image.destroy(&j.img, h)
	image_ref_delete(&j.ref, h)
	if !opened {
		ui.announce(&app.announcer, .Bad, fmt.tprintf(i18n.tr("%s cannot be drawn on: the image is unreadable"), j.name))
		draw_job_free(j)
	}
}

// The editor's first choices: every tool, the rectangle first (to show a detail is to frame it), the theme's accent first
// among the colours.
@(private = "file")
draw_options :: proc() -> ui.Mark_Editor_Options {
	accent := theme_colors().hues[ui.Hue.Accent] >> 8
	colors := make([dynamic]u32, 0, len(marks.COLORS) + 1, context.temp_allocator)
	append(&colors, accent)
	for c in marks.COLORS { if c != accent { append(&colors, c) } }
	return {tool = marks.Tool.Rectangle, colors = colors[:]}
}

// The editor's answer (once, at a later build of the main window): Done's pixels to PNG on the chores; Cancel leaves all.
@(private = "file")
draw_done :: proc(rgba: []u8, size: [2]int, ok: bool, user: rawptr) {
	j := (^Draw_Job)(user)
	app := j.app
	if !ok {
		delete(rgba, runtime.heap_allocator())
		draw_job_free(j)
		return
	}
	if j.viewer {
		// (the person asks their question now: the prompt, where the picture goes)
		if image_view_shown(app) { ui.view_close(&app.program_views, IMAGE_VIEW) }
		app.panes[j.pane].composer.focus_next = true
	}
	j.rgba, j.size = rgba, size
	ui.task(&app.state, draw_encode, draw_encoded, j, draw_job_free)
}

@(private = "file")
draw_encode :: proc(data: rawptr) {
	j := (^Draw_Job)(data)
	h := runtime.heap_allocator()
	if draw_io_hook != nil { draw_io_hook("encode") }
	file := png.encode(j.rgba, j.size.x, j.size.y, .Fast, h)
	defer delete(file, h)
	delete(j.rgba, h)
	j.rgba = nil
	if len(file) == 0 { return }
	b64, err := base64.encode(file, allocator = h)
	if err != nil { return }
	defer delete(b64, h)
	j.uri = strings.concatenate({"data:image/png;base64,", b64}, h)
	j.bytes = len(file)
}

// The result in the composer: in the place of the attachment it was drawn on, else a new one.
@(private = "file")
draw_encoded :: proc(data: rawptr, _: u64) {
	j := (^Draw_Job)(data)
	defer draw_job_free(j)
	app := j.app
	if j.uri == "" { ui.announce(&app.announcer, .Bad, i18n.tr("The drawing could not be saved")); return }
	pane := &app.panes[j.pane]
	stem := strings.trim_suffix(j.name, filepath.ext(j.name))
	if pane.chat.id == j.chat {
		for &a in pane.composer.attachments {
			if a.ref.key != j.key { continue }
			name := fmt.aprintf("%s.png", stem)
			delete(a.name)
			delete(a.uri)
			a = {name = name, uri = strings.clone(j.uri), size = j.bytes}
			a.ref = image_ref(a.uri, .Data_Url, "image/png", a.name)
			return
		}
	}
	a := Attachment{name = fmt.aprintf("%s-marked.png", stem), uri = strings.clone(j.uri), size = j.bytes}
	a.ref = image_ref(a.uri, .Data_Url, "image/png", a.name)
	composer_take(app, pane, j.chat, a, "")
}

@(private = "file")
draw_job_free :: proc(data: rawptr) {
	j := (^Draw_Job)(data)
	h := runtime.heap_allocator()
	image.destroy(&j.img, h)
	image_ref_delete(&j.ref, h)
	delete(j.rgba, h)
	delete(j.chat, h)
	delete(j.name, h)
	delete(j.uri, h)
	free(j, h)
}

// The pane whose composer takes what the viewer's picture becomes: the viewer's (its walk's), else the main view's.
draw_viewer_pane :: proc(app: ^App) -> ^Chat_Pane {
	if p := app.viewer.walk_pane; p >= 0 && pane_open(app, p) { return &app.panes[p] }
	return main_pane(app)
}

// The palette's "Draw on the image": the viewer's picture, else the last image attached in the main view's composer.
draw_command :: proc(app: ^App) {
	if image_view_shown(app) && app.viewer.ref.key != 0 { draw_start(app, draw_viewer_pane(app), app.viewer.ref, true); return }
	if ref, ok := draw_last_attached(app); ok { draw_start(app, main_pane(app), ref, false) }
}

draw_command_can :: proc(app: ^App) -> bool {
	_, ok := draw_last_attached(app)
	return (image_view_shown(app) && app.viewer.ref.key != 0) || ok
}

@(private = "file")
draw_last_attached :: proc(app: ^App) -> (Image_Ref, bool) {
	#reverse for a in main_pane(app).composer.attachments { if a.ref.key != 0 { return a.ref, true } }
	return {}, false
}
