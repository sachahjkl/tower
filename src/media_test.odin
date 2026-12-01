package tower

// The session's media (src/md/features/session-media.md): the list from a session's messages, kept and made again by
// message; the panel; the viewer's walk through the images and videos.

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

// A PNG of `w` by `h` in one colour, as base64.
@(private = "file")
media_png :: proc(w, h: int, c: [3]u8) -> string {
	rgba := make([]u8, w * h * 4, context.temp_allocator)
	for i in 0 ..< w * h { rgba[i * 4], rgba[i * 4 + 1], rgba[i * 4 + 2], rgba[i * 4 + 3] = c[0], c[1], c[2], 255 }
	data := png.encode(rgba, w, h, .Fast)
	defer delete(data)
	return base64.encode(data, allocator = context.temp_allocator)
}

// A session with every kind: a prompt with an image, a PDF and a video; an answer with a reasoning (its link is not
// read), a webfetch, a screenshot and a text; a prompt with an audio note and a file it mentions. Newest first, as the
// server answers.
@(private = "file")
media_page :: proc() -> string {
	shot := media_png(320, 200, {0xd0, 0x60, 0x30})
	screen := media_png(400, 300, {0x30, 0x70, 0xd0})
	u1 := fmt.tprintf(`{{"id":"u1","type":"user","text":"Read https://example.com/spec and look at these.","time":{{"created":1700000000000}},"files":[{{"mime":"image/png","name":"shot.png","data":"%s"}},{{"mime":"application/pdf","name":"paper.pdf","data":"JVBERi0xLjcK"}},{{"mime":"video/mp4","name":"clip.mp4","source":{{"uri":"data:video/mp4;base64,AAAAIGZ0eXBpc29t"}}}}]}}`, shot)
	a1 := fmt.tprintf(`{{"id":"a1","type":"assistant","agent":"build","model":{{"id":"m","providerID":"p"}},"time":{{"created":1700000060000,"completed":1700000090000}},"content":[{{"type":"reasoning","text":"Maybe https://draft.example/ helps."}},{{"type":"tool","id":"c1","name":"webfetch","state":{{"status":"completed","input":{{"url":"https://docs.example.org/page"}},"content":[{{"type":"text","text":"Fetched https://docs.example.org/page: 200"}}]}}}},{{"type":"tool","id":"c2","name":"screenshot","state":{{"status":"completed","input":{{}},"content":[{{"type":"file","mime":"image/png","name":"screen.png","uri":"data:image/png;base64,%s"}}]}}}},{{"type":"text","text":"Done: see https://docs.example.org/page and https://other.example/x."}}]}}`, screen)
	u2 := `{"id":"u2","type":"user","text":"And this note.","time":{"created":1700000120000},"files":[{"mime":"audio/ogg","name":"note.ogg","data":"T2dnUwAC"},{"mime":"text/plain","name":"report.md","source":{"uri":"file:///home/me/my%20report.md"}}]}`
	return fmt.tprintf(`{{"data":[%s,%s,%s],"cursor":{{"next":""}}}}`, u2, a1, u1)
}

@(private = "file")
media_load :: proc(t: ^testing.T, app: ^App, pane: ^Chat_Pane) {
	v, err := json.parse_string(media_page(), allocator = context.temp_allocator)
	testing.expect(t, err == nil)
	chat_load(app, pane, v, false)
}

// The session's media: each kind, its count, the conversation's order; a link once; the reasoning not read.
@(test)
the_media_of_a_session_are_its_files_and_links_in_order :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := bench_new()
	pane := main_pane(app)
	open_chat(app, "s")
	bench_clear(app)
	media_load(t, app, pane)
	testing.expect(t, media_sync(pane))
	l := &pane.chat.media
	testing.expect_value(t, l.counts[.Image], 2)
	testing.expect_value(t, l.counts[.Video], 1)
	testing.expect_value(t, l.counts[.Audio], 1)
	testing.expect_value(t, l.counts[.File], 2)
	testing.expect_value(t, l.counts[.Link], 3)
	want := [?]string{"shot.png", "paper.pdf", "clip.mp4", "https://example.com/spec", "https://docs.example.org/page", "screen.png", "https://other.example/x", "note.ogg", "report.md"}
	testing.expect_value(t, len(l.items), len(want))
	for w, i in want {
		if i < len(l.items) { testing.expectf(t, media_name(&l.items[i]) == w, "item %d: %q, not %q", i, media_name(&l.items[i]), w) }
	}
	// (the webfetch's link is its input's, at its first place; a file it mentions is a path of the server's computer)
	testing.expect_value(t, l.items[4].tool, "webfetch")
	testing.expect_value(t, l.items[8].file.path, "/home/me/my report.md")
	testing.expect_value(t, l.items[2].kind, Media_Kind.Video)
	// the walk: the images and the video, in the conversation's order
	walked := make([dynamic]string, context.temp_allocator)
	for w in l.walk { append(&walked, media_name(&l.items[w])) }
	testing.expectf(t, slice_equal(walked[:], {"shot.png", "clip.mp4", "screen.png"}), "the walk: %v", walked)
}

@(private = "file")
slice_equal :: proc(a, b: []string) -> bool {
	if len(a) != len(b) { return false }
	for s, i in a { if s != b[i] { return false } }
	return true
}

// Nothing is made again while the messages do not change; a new part reads only its message again.
@(test)
the_media_list_is_made_again_only_for_what_changed :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := bench_new()
	pane := main_pane(app)
	open_chat(app, "s")
	bench_clear(app)
	media_load(t, app, pane)
	media_sync(pane)
	l := &pane.chat.media
	builds, scans := l.builds, l.scans
	testing.expect_value(t, scans, 3)
	for _ in 0 ..< 5 { testing.expect(t, !media_sync(pane), "no change, nothing made") }
	testing.expect_value(t, l.builds, builds)
	// a new answer streams a link: its message alone is read
	bench_event(app, `{"type":"session.step.started","created":1700000200000,"data":{"sessionID":"s","assistantMessageID":"a2","agent":"build","model":{"id":"m","providerID":"p"},"started":1700000200000}}`)
	bench_event(app, `{"type":"session.text.delta","data":{"sessionID":"s","assistantMessageID":"a2","ordinal":0,"delta":"Also https://new.example/a "}}`)
	testing.expect(t, media_sync(pane))
	testing.expect_value(t, l.counts[.Link], 4)
	testing.expect_value(t, l.scans, scans + 1)
	// a tool hands back a picture in it: one more image, at the end of the walk, the other messages not read
	bench_event(app, `{"type":"session.tool.input.started","data":{"sessionID":"s","assistantMessageID":"a2","id":"c9","name":"read"}}`)
	bench_event(app, `{"type":"session.tool.success","data":{"sessionID":"s","assistantMessageID":"a2","id":"c9","content":[{"type":"file","mime":"image/png","name":"late.png","uri":"data:image/png;base64,iVBORw0KGgo="}]}}`)
	testing.expect(t, media_sync(pane))
	testing.expect_value(t, l.counts[.Image], 3)
	testing.expect_value(t, media_name(&l.items[l.walk[len(l.walk) - 1]]), "late.png")
	testing.expect_value(t, l.scans, scans + 2)
	// another conversation: its own list
	chat_reset(&pane.chat)
	testing.expect(t, media_sync(pane))
	testing.expect_value(t, len(pane.chat.media.items), 0)
}

// What the hooks saw: what would have been opened, and the threads that wrote.
@(private = "file") Media_Seen :: struct { lock: sync.Mutex, opened: [dynamic]string, kinds: [dynamic]System_Open_Kind, writers: [dynamic]int }
@(private = "file") media_seen: Media_Seen

@(private = "file")
media_hooks :: proc() {
	media_seen = {}
	system_open_hook = proc(target: string, kind: System_Open_Kind) {
		sync.lock(&media_seen.lock)
		defer sync.unlock(&media_seen.lock)
		append(&media_seen.opened, strings.clone(target, runtime.heap_allocator()))
		append(&media_seen.kinds, kind)
	}
	media_io_hook = proc(path: string) {
		sync.lock(&media_seen.lock)
		defer sync.unlock(&media_seen.lock)
		append(&media_seen.writers, sync.current_thread_id())
	}
}

@(private = "file")
media_hooks_end :: proc(_: rawptr) {
	system_open_hook, media_io_hook = bench_system_open, nil   // (the harness's door again)
}

@(private = "file")
media_opened :: proc(s: ^session.Session) -> bool {
	sync.lock(&media_seen.lock)
	defer sync.unlock(&media_seen.lock)
	return len(media_seen.opened) > 0
}

// The panel: the images' grid, the links' rows; under another tab, its command brings it up; a link opens in the Preview
// (with a middle click or Ctrl, the system's browser); Go to message takes the conversation there; seen, the command
// closes it.
@(test)
the_media_panel_shows_each_kind_and_opens_its_items :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		pane := main_pane(app)
		media_hooks()
		testing.cleanup(t, media_hooks_end, nil)
		// (a Preview exists, as on Windows, its pages in made-up views: the same path on every system, no WebView2)
		app.previews.host = bench_web_host(present = true)
		media_load(t, app, pane)
		session.frames(s, 3)
		testing.expect(t, session.find(s, "media") != nil, "the header's button")
		session.click(s, "media")
		session.wait_box(s, "mt0")
		testing.expect(t, app.media.open)
		testing.expect(t, session.find_text(s, "Images 2") != nil && session.find_text(s, "Links 3") != nil, "each kind with its count")
		session.wait_until(s, proc(s: ^session.Session) -> bool {
			app := (^App)(s.user)
			for &it in main_pane(app).chat.media.items {
				if it.kind != .Image { continue }
				if p := picture(app, it.image, 1); p == nil || p.state != .Ready { return false }
			}
			return true
		}, "the tiles' pictures")
		session.wait_idle(s)
		session.save_png(s, "media-images.png")
		// no frame without a change makes the list again
		builds := pane.chat.media.builds
		session.frames(s, 5)
		testing.expect_value(t, pane.chat.media.builds, builds)
		session.click_text(s, "Links 3")
		session.frames(s, 2)
		testing.expect(t, session.find(s, "mr3") != nil, "the first link's row")
		session.wait_idle(s)
		session.save_png(s, "media-links.png")
		// under another tab of its stack (the Statistics'): the command brings it up, open
		stats_open(app)
		session.frames(s, 3)
		testing.expect(t, session.find(s, "mr3") == nil, "the Statistics in front")
		media_toggle(app)
		session.wait_box(s, "mr3")
		testing.expect(t, app.media.open)
		// the Statistics' command does the same for them
		stats_toggle(app)
		session.wait_box(s, "stats_scroll")
		testing.expect(t, app.stats.open && session.find(s, "mr3") == nil, "the Statistics up, open")
		media_toggle(app)
		session.wait_box(s, "mr3")
		session.click(s, "mr3")
		session.frames(s, 3)
		if preview_available(app) {
			// (the Preview comes in front of the panel, in their stack; the command brings the panel back, its tab out of
			// sight in a strip of three)
			testing.expect(t, app.preview.open, "the link in the Preview")
			testing.expect(t, len(media_seen.opened) == 0, "not the system's browser")
			testing.expect(t, session.find(s, "mr4") == nil, "the Preview in front of the panel")
			media_toggle(app)
			session.wait_box(s, "mr4")
			testing.expect(t, app.media.open)
		} else {
			testing.expectf(t, len(media_seen.opened) == 1 && media_seen.opened[0] == "https://example.com/spec" && media_seen.kinds[0] == .Url, "no Preview here: the system's browser: %v", media_seen.opened)
			testing.expect(t, session.find(s, "mr4") != nil, "the panel stays in front")
		}
		clear(&media_seen.opened); clear(&media_seen.kinds)
		// a middle click: the system's browser, and no autoscroll of the list
		session.click(s, "mr4", .Middle)
		testing.expectf(t, len(media_seen.opened) == 1 && media_seen.opened[0] == "https://docs.example.org/page" && media_seen.kinds[0] == .Url, "a middle click: the system's browser: %v", media_seen.opened)
		clear(&media_seen.opened); clear(&media_seen.kinds)
		// Ctrl+click: the same
		at := session.center(session.get(s, "mr6"))
		session.move(s, at)
		session.event(s, {kind = .Mouse_Press, button = .Left, pos = at, mods = {.Ctrl}})
		session.frames(s, 1)
		session.event(s, {kind = .Mouse_Release, button = .Left, pos = at, mods = {.Ctrl}})
		session.frames(s, 2)
		testing.expectf(t, len(media_seen.opened) == 1 && media_seen.opened[0] == "https://other.example/x" && media_seen.kinds[0] == .Url, "Ctrl+click: the system's browser: %v", media_seen.opened)
		// Go to message
		session.click(s, "mr4", .Right)
		session.frames(s, 2)
		session.click_text(s, "Go to message")
		session.frames(s, 1)
		r, going := pane.view.chat_scroll.(Scroll_Restoring)
		testing.expectf(t, going && r.msg == "a1", "the conversation goes to the webfetch's message: %v", pane.view.chat_scroll)
		// seen, the command closes it
		media_toggle(app)
		session.frames(s, 2)
		testing.expect(t, !app.media.open && !ui.view_is_open(&app.program_views, MEDIA_VIEW), "seen, the command closes it")
	})
}

// A session's panel opens under the session's header (views.md, Two dock spaces): the header goes on across the
// window, over the panel, its actions where they were; a panel put in the window's frame goes to the session's space.
@(test)
a_session_panel_opens_under_the_header :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		pane := main_pane(app)
		media_load(t, app, pane)
		session.frames(s, 3)
		before := session.get(s, "media").rect
		session.click(s, "media")
		session.wait_box(s, "mt0")
		session.frames(s, 2)
		hdr := session.get(s, "hdr").rect
		zone := session.get(s, "view_zone_Right").rect
		testing.expectf(t, hdr.max.x >= zone.max.x - 0.5, "the header goes on over the panel: %v, the panel %v", hdr, zone)
		testing.expectf(t, zone.min.y >= hdr.max.y - 0.5, "the panel starts under the header: %v, the header %v", zone, hdr)
		testing.expectf(t, session.get(s, "media").rect == before, "the header's actions keep their place: %v, before %v", session.get(s, "media").rect, before)
		info, _ := ui.view_info(&app.program_views, MEDIA_VIEW)
		testing.expect_value(t, info.space, SESSION_SPACE)
		session.wait_idle(s)
		session.save_png(s, "session-panel-under-header.png")
		// put in the window's frame (a layout remembered before the session's space): it goes back under the header
		ui.view_present(&app.program_views, MEDIA_VIEW, .Panel, ui.View_Place{edge = .Right})
		session.frames(s, 3)
		info, _ = ui.view_info(&app.program_views, MEDIA_VIEW)
		testing.expect_value(t, info.space, SESSION_SPACE)
		testing.expect(t, session.get(s, "view_zone_Right").rect.min.y >= session.get(s, "hdr").rect.max.y - 0.5, "under the header again")
	})
}

// The viewer walks the images and the video in the conversation's order, starts at the one opened, stops at the ends;
// the video's Play writes its bytes on a worker, then opens them.
@(test)
the_viewer_steps_through_the_images_and_videos :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		pane := main_pane(app)
		media_hooks()
		testing.cleanup(t, media_hooks_end, nil)
		media_load(t, app, pane)
		media_sync(pane)
		l := &pane.chat.media
		// opened from the screenshot's thumbnail: its place in the walk
		image_view_open(app, l.items[l.walk[2]].image)
		testing.expect_value(t, app.viewer.walk_at, 2)
		testing.expect_value(t, app.viewer.walk_pane, MAIN_PANE)
		session.wait_text(s, "3 / 3")
		session.key(s, .Right)
		session.frames(s, 2)
		testing.expect_value(t, app.viewer.walk_at, 2)   // (the end stops it)
		session.key(s, .Home)
		session.wait_text(s, "1 / 3")
		testing.expect_value(t, app.viewer.ref.name, "shot.png")
		// the next picture is asked ahead
		testing.expect(t, picture(app, l.items[l.walk[2]].image, 0) != nil)
		session.key(s, .Left)
		session.frames(s, 2)
		testing.expect_value(t, app.viewer.walk_at, 0)
		session.key(s, .Right)
		session.wait_box(s, "view_play")
		testing.expect_value(t, app.viewer.walk_at, 1)
		testing.expect(t, session.find_text(s, "2 / 3") != nil, "the counter")
		session.wait_idle(s)
		session.save_png(s, "viewer-video.png")
		ui_thread := sync.current_thread_id()
		session.click(s, "view_play")
		session.wait_until(s, media_opened, "the video opened")
		testing.expect_value(t, len(media_seen.writers), 1)
		testing.expect(t, len(media_seen.writers) == 1 && media_seen.writers[0] != ui_thread, "written on a worker")
		testing.expectf(t, strings.has_suffix(media_seen.opened[0], "-clip.mp4") && media_seen.kinds[0] == .Path, "the temp file opened: %v", media_seen.opened)
		// the side button steps too; End goes to the last
		session.click(s, "view_next")
		session.frames(s, 2)
		testing.expect_value(t, app.viewer.walk_at, 2)
		session.key(s, .Home)
		session.frames(s, 2)
		session.key(s, .End)
		session.frames(s, 2)
		testing.expect_value(t, app.viewer.walk_at, 2)
		// a swipe of the touchpad: one step per gesture, however far it goes; fingers to the right, the next
		session.key(s, .Home)
		session.wait_text(s, "1 / 3")
		at := session.center(session.get(s, "view_well"))
		for _ in 0 ..< 8 { session.finger_scroll(s, at, {1.5, 0.1}) }
		session.finger_lift(s)
		testing.expect_value(t, app.viewer.walk_at, 1)
		for _ in 0 ..< 3 { session.finger_scroll(s, at, {-1.5, 0}) }
		session.finger_lift(s)
		testing.expect_value(t, app.viewer.walk_at, 0)
		// a wheel's notches across are no swipe
		session.wait_idle(s)
		at = session.center(session.get(s, "view_well"))
		for _ in 0 ..< 6 { session.wheel(s, at, {1, 0}) }
		testing.expect_value(t, app.viewer.walk_at, 0)
		// Shift+wheel: a notch down, the next (the video's card: no preview there); up, back
		session.wheel(s, at, {0, 1}, {.Shift})
		session.wait_box(s, "view_play")
		testing.expect_value(t, app.viewer.walk_at, 1)
		session.wheel(s, session.center(session.get(s, "view_card")), {0, -1}, {.Shift})
		session.frames(s, 2)
		testing.expect_value(t, app.viewer.walk_at, 0)
		// an image in no list is shown alone
		ui.view_close(&app.program_views, IMAGE_VIEW)
		session.frames(s, 2)
		image_view_open(app, image_ref(media_png(10, 10, {1, 2, 3}), .Base64, "image/png", "alone.png"))
		testing.expect_value(t, app.viewer.walk_pane, -1)
	})
}

// A middle click on a link of the conversation's text: the system's browser, a localhost address too, whose left
// click goes to the Preview (session-links.md).
@(test)
a_middle_click_on_a_link_opens_the_systems_browser :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		media_hooks()
		testing.cleanup(t, media_hooks_end, nil)
		app.previews.host = bench_web_host(present = true)
		session.frames(s, 2)
		local :: "http://localhost:3000/"
		link_clicked({link_clicked = -1, link_middle_clicked = 0, link = local})
		testing.expect(t, len(media_seen.opened) == 1 && media_seen.opened[0] == local, "the middle click: the system's browser")
		testing.expect(t, !app.preview.open, "not the Preview")
		link_clicked({link_clicked = 0, link_middle_clicked = -1, link = local})
		testing.expect(t, app.preview.open, "a left click on localhost: the Preview")
		testing.expect_value(t, len(media_seen.opened), 1)
	})
}
