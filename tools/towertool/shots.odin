package towertool

// docs/screenshots/*.webp, which the README shows and the site publishes (site build): the frames the program rendered, in WebP
// (toolbox.webp_encode: a twentieth of their PNG, the text as sharp), so the mouse, the keyboard and the
// windows in front are left alone. The program is the pictures' build (-define:TOWER_DEMO=true, src/md/infrastructure/demo-data.md):
// its server is fixtures in memory, its clock fixed, so a picture is the same from run to run and shows nobody's sessions. Each
// picture starts the program with an empty settings folder, deleted after it (app_end).
//   towertool shots [--only name,name] [--exe file] [--toolkit folder] [--out folder] [--font-dir folder]
//     --only         these pictures alone
//     --exe          this program, not built (it must be a pictures' build)
//     --toolkit      the build against this toolkit
//     --out          writes there instead, the site untouched
//     --font-dir     tries these faces (src/main.odin: fonts_from_dir)

import "base:runtime"
import "core:encoding/json"
import "core:fmt"
import "core:math"
import "core:os"
import "core:strings"
import "core:time"
import cdp "gt:cdp"
import cli "gt:cli"
import toolbox "gt:toolbox"

SHOTS_EXE   :: "build/screenshots" + EXE
SHOTS_DOCS  :: "docs/screenshots"
SHOTS_DEFINE :: "-define:TOWER_DEMO=true"
SHOTS_SETTINGS :: "tower-demo"   // (in the system's temporary folder, a folder per picture that app_end deletes)
SHOT_LIMIT  :: 15 * time.Second
SCROLL_TRIES :: 40
SCROLL_NEAR :: 0.06   // near enough, as a part of the window's height
SCROLL_STEP :: 120.0  // pixels a notch moves, about
SCROLL_MOST :: 10     // notches at a time
// The demo's sessions (src/demo/sessions.json) and their titles, which say that a session is shown.
TOUR_SESSION_ID    :: "ses_demo_tour"
TOUR_TITLE         :: "Add a tide forecast command"
WORK_SESSION_ID    :: "ses_demo_work"
WORK_TITLE         :: "Fix the time zone of the clock"
MEDIA_SESSION_ID   :: "ses_demo_media"
MEDIA_TITLE        :: "Redesign the tide chart"
RELEASE_SESSION_ID :: "ses_demo_release"
RELEASE_TITLE      :: "Plan the 1.4 release"
PARSE_SESSION_ID   :: "ses_demo_sub_parse"
PARSE_TITLE        :: "Write the parser tests"
DEMO_IMAGE         :: "src/demo/tide-chart.png"
// (grey text: the colours of the stripes belong to a screen, and a picture is seen on others, scaled)
SHOT_ARGS   :: [?]string{"--pref", "appearance.theme=OpenCode", "--pref", "appearance.mode=dark", "--pref", "appearance.finish=machined", "--pref", "appearance.text.subpixel=off", "--pref", "appearance.zoom=1", "--pref", "appearance.animations=off", "--scale=1.25"}

Shots :: struct {
	live:              Live,
	docs:              string,
	only:              []string,
	font_dir:          string,
	encoder:           string,   // cwebp (toolbox.webp_encoder)
}

// A picture in the making: the first step that fails is what is said, the steps after it do nothing.
Snap :: struct {
	dt:   ^cdp.Client,
	ok:   bool,
}

@(private = "file")
step :: proc(s: ^Snap, done: bool) { s.ok = s.ok && done }

@(private = "file")
idle :: proc(s: ^Snap) {
	if !s.ok { return }
	_, done := cdp.wait_idle(s.dt, SHOT_LIMIT)
	step(s, done)
}

@(private = "file")
key :: proc(s: ^Snap, name: string) { if s.ok { step(s, cdp.key(s.dt, name)) } }

@(private = "file")
typed :: proc(s: ^Snap, text: string) { if s.ok { step(s, cdp.type_text(s.dt, text)) } }

@(private = "file")
click :: proc(s: ^Snap, name: string) { if s.ok { step(s, cdp.click_name(s.dt, name)) } }

@(private = "file")
mouse :: proc(s: ^Snap, kind: string, x, y: f64, press := false, button := "left") {
	if !s.ok { return }
	extra := press ? fmt.tprintf(`,"button":"%s","buttons":%d,"clickCount":1`, button, kind == "mousePressed" ? (button == "left" ? 1 : 2) : 0) : ""
	_, done := cdp.call(s.dt, "Input.dispatchMouseEvent", fmt.tprintf(`{{"type":"%s","x":%f,"y":%f%s}}`, kind, x, y, extra))
	step(s, done)
}

@(private = "file")
window_height :: proc(dt: ^cdp.Client) -> f64 {
	r, _ := cdp.call(dt, "Toolkit.state")
	o, _ := r.(json.Object)
	return cdp.number(o["height"])
}

// A place in the window as parts of it, rounded: a wheel zooms around it, so a pixel off moves the whole of a picture.
@(private = "file")
shot_at :: proc(dt: ^cdp.Client, x, y: f64) -> (px, py: int) {
	r, _ := cdp.call(dt, "Toolkit.state")
	o, _ := r.(json.Object)
	return int(math.round(cdp.number(o["width"]) * x)), int(math.round(cdp.number(o["height"]) * y))
}

// How many notches bring something `distance` pixels away nearer: at least one, at most SCROLL_MOST.
scroll_notches :: proc(distance: f64) -> int {
	n := clamp(int(math.round(abs(distance) / SCROLL_STEP)), 1, SCROLL_MOST)
	return distance < 0 ? -n : n
}

// The conversation scrolled until `text` is near `at` (as a part of the window's height).
@(private = "file")
scroll_to :: proc(s: ^Snap, text: string, at: f64) {
	if !s.ok { return }
	height := window_height(s.dt)
	x, y := shot_at(s.dt, 0.65, 0.4)
	for _ in 0 ..< SCROLL_TRIES {
		boxes := cdp.find(s.dt, text)
		if len(boxes) == 0 {   // (a lazy column: it is further up, what a conversation opened at its end has above)
			film_wheel(s.dt, x, y, -5)
			idle(s)
			continue
		}
		d := boxes[0].y - at * height
		if abs(d) < height * SCROLL_NEAR { return }
		film_wheel(s.dt, x, y, scroll_notches(d))
		idle(s)
	}
	fmt.eprintfln("shots: could not bring into view: %s", text)
	s.ok = false
}

// A press and a release on the n-th box whose text is exactly `text` (Toolkit.click takes any text holding it, in any case).
@(private = "file")
click_exact :: proc(s: ^Snap, text: string, n: int, button := "left") {
	if !s.ok { return }
	seen := 0
	for b in cdp.find(s.dt, text) {
		if b.text != text { continue }
		if seen == n {
			x, y := b.x + b.w / 2, b.y + b.h / 2
			mouse(s, "mouseMoved", x, y)
			mouse(s, "mousePressed", x, y, press = true, button = button)
			mouse(s, "mouseReleased", x, y, press = true, button = button)
			return
		}
		seen += 1
	}
	fmt.eprintfln("shots: no box %d reading %s", n, text)
	s.ok = false
}

// The composer on a model anybody has, whatever this server's default is (chosen here, nothing is sent: it goes with a prompt).
@(private = "file")
any_model :: proc(s: ^Snap) {
	click(s, "model")
	idle(s)
	typed(s, "deepseek")
	idle(s)
	key(s, "Enter")
	idle(s)
}

@(private = "file") ready_subagents :: proc(s: ^Snap) { scroll_to(s, "Yes, but first launch", 0.2) }

// (the last match, in view: the picture shows the current one)
@(private = "file") ready_find :: proc(s: ^Snap) { key(s, "shift+Enter"); idle(s) }

@(private = "file")
ready_picker :: proc(s: ^Snap) {
	click(s, "model")
	idle(s)
	typed(s, "claude")
	idle(s)
}

// (the panel, by its key: the session is loaded by then)
@(private = "file")
ready_statistics :: proc(s: ^Snap) {
	key(s, "ctrl+i")
	idle(s)
}

@(private = "file")
palette_run :: proc(s: ^Snap, command: string) {
	key(s, "ctrl+k")
	idle(s)
	typed(s, command)
	idle(s)
	key(s, "Enter")
	idle(s)
	// (a command that opens a view beside the conversation leaves the palette open: it goes)
	if s.ok && len(cdp.find(s.dt, "Enter Run")) > 0 { key(s, "Escape"); idle(s) }
}

// (commands only: `>`)
@(private = "file")
ready_palette :: proc(s: ^Snap) {
	key(s, "ctrl+k")
	idle(s)
	typed(s, ">")
	idle(s)
}

@(private = "file") ready_diff :: proc(s: ^Snap) { scroll_to(s, "ZoneInfo(zones", 0.3) }

@(private = "file")
ready_activity :: proc(s: ^Snap) {
	key(s, "ctrl+j")
	idle(s)
}

// A shell's output in its view: the grid of the terminal panel, fed from what the call handed back.
@(private = "file")
ready_terminal :: proc(s: ^Snap) {
	scroll_to(s, "pytest -q", 0.55)
	click_exact(s, "pytest -q", 0, button = "right")   // (its menu: Inspect the output)
	idle(s)
	click_exact(s, "Inspect the output", 0)
	idle(s)
}

@(private = "file")
ready_mention :: proc(s: ^Snap) {
	click(s, "composer")
	typed(s, "What does @cl")
	idle(s)
}

// (the first row of the file list: there once the folder is read)
@(private = "file")
ready_files :: proc(s: ^Snap) {
	key(s, "ctrl+p")
	if s.ok { step(s, cdp.wait_for(s.dt, "README.md", SHOT_LIMIT)) }
	click_exact(s, "README.md", 0)
	idle(s)
}

@(private = "file") ready_schedules :: proc(s: ^Snap) { palette_run(s, "Automations of this session") }

// (searched: what shows is what the server can connect)
@(private = "file")
ready_connections :: proc(s: ^Snap) {
	click(s, "int_find")
	typed(s, "open")
	idle(s)
}

// (it looks at start; the settings open on their Updates page: --settings=update)
// (the demo's build looks for nothing on its own: the page as it opens)
@(private = "file") ready_updates :: proc(s: ^Snap) {
	if s.ok { step(s, cdp.wait_for(s.dt, "Check now", SHOT_LIMIT)) }
}

@(private = "file")
ready_subagent_session :: proc(s: ^Snap) {
	scroll_to(s, "Survey the NOAA client", 0.4)
	click_exact(s, "Open", 0)
	if s.ok { step(s, cdp.wait_for(s.dt, "sub-agent", SHOT_LIMIT)) }
	idle(s)
}

// (about one pixel of the picture per pixel of the window: sharp)
@(private = "file")
ready_viewer :: proc(s: ^Snap) {
	if s.ok { step(s, cdp.wait_for(s.dt, "conversation.webp", SHOT_LIMIT)) }
	if !s.ok { return }
	x, y := shot_at(s.dt, 0.45, 0.45)
	film_wheel(s.dt, x, y, -1)
	idle(s)
}

// The swarm in the main view, a sub-agent's node chosen: its pane beside the graph.
@(private = "file")
ready_swarm :: proc(s: ^Snap) {
	key(s, "ctrl+shift+w")
	idle(s)
	click_exact(s, "Write the parser tests", 0)
	idle(s)
}

@(private = "file") ready_media :: proc(s: ^Snap) { palette_run(s, "Session media") }

// The mark editor on the image the viewer shows (--image), an arrow and a box drawn on it by the pointer.
@(private = "file")
ready_draw :: proc(s: ^Snap) {
	if s.ok { step(s, cdp.wait_for(s.dt, "tide-chart.png", SHOT_LIMIT)) }
	palette_run(s, "Draw on the image")
}

// The sidebar's Pinned section, the release's question in the composer's place.
@(private = "file") ready_pinned :: proc(s: ^Snap) { idle(s) }

Picture :: struct {
	name:    string,
	session: string,   // the session shown ("": the tour)
	extra:   string,   // one more argument
	theme, mode, style: string,   // the look it shows, other than SHOT_ARGS' (appearance.theme, .mode, .style)
	ready:   proc(s: ^Snap),
	image:   string,   // an image opened in the viewer (--image): "docs" the conversation's picture, taken first, else a path
	system:  Maybe(runtime.Odin_OS_Type),   // taken on this system alone
}

PICTURES :: [?]Picture{
	{name = "conversation"},
	{name = "subagents", ready = ready_subagents},
	{name = "find", extra = "--find=http", ready = ready_find},
	{name = "picker", ready = ready_picker},
	{name = "statistics", ready = ready_statistics},
	{name = "palette", ready = ready_palette},
	{name = "diff", session = WORK_SESSION_ID, ready = ready_diff},
	{name = "activity", session = WORK_SESSION_ID, ready = ready_activity},
	{name = "terminal", session = WORK_SESSION_ID, ready = ready_terminal},
	{name = "mention", session = WORK_SESSION_ID, ready = ready_mention},
	{name = "files", session = WORK_SESSION_ID, ready = ready_files},
	{name = "schedules", session = WORK_SESSION_ID, ready = ready_schedules},
	{name = "connections", extra = "--settings=connections", ready = ready_connections},
	{name = "updates", extra = "--settings=update", ready = ready_updates},
	{name = "settings", extra = "--settings=general"},
	{name = "subagent-session", ready = ready_subagent_session},
	{name = "viewer", image = "docs", ready = ready_viewer},
	{name = "swarm", ready = ready_swarm},
	{name = "media", session = MEDIA_SESSION_ID, ready = ready_media},
	{name = "draw", session = MEDIA_SESSION_ID, image = DEMO_IMAGE, ready = ready_draw},
	{name = "pinned", session = RELEASE_SESSION_ID, ready = ready_pinned},
	// the themes: a light one, a flat one, a black one with its own colours
	{name = "theme-gruvbox-light", theme = "Gruvbox", mode = "light"},
	{name = "theme-nord-flat", theme = "Nord", style = "flat"},
	{name = "theme-retro", theme = "Retro"},
	// the Linux build: a sub-agent at work, taken where the tool runs on Linux
	{name = "linux", session = PARSE_SESSION_ID, system = .Linux},
}

// Is this picture among those of this run?
wanted :: proc(p: Picture, only: []string) -> bool {
	if system, has := p.system.?; has && system != ODIN_OS { return false }
	if len(only) == 0 { return true }
	for name in only { if name == p.name { return true } }
	return false
}

// The title the session shows once it is loaded.
@(private = "file")
session_title :: proc(id: string) -> string {
	switch id {
	case WORK_SESSION_ID:    return WORK_TITLE
	case MEDIA_SESSION_ID:   return MEDIA_TITLE
	case RELEASE_SESSION_ID: return RELEASE_TITLE
	case PARSE_SESSION_ID:   return PARSE_TITLE
	}
	return TOUR_TITLE
}

@(private = "file")
take :: proc(s: ^Shots, p: Picture) -> bool {
	args := make([dynamic]string, context.temp_allocator)
	common := SHOT_ARGS
	append(&args, ..common[:])
	if s.font_dir != "" { append(&args, fmt.tprintf("--font-dir=%s", s.font_dir)) }
	session := p.session != "" ? p.session : TOUR_SESSION_ID
	append(&args, fmt.tprintf("--session=%s", session))
	if p.extra != "" { append(&args, p.extra) }
	if p.theme != "" { append(&args, "--pref", fmt.tprintf("appearance.theme=%s", p.theme)) }
	if p.mode != "" { append(&args, "--pref", fmt.tprintf("appearance.mode=%s", p.mode)) }
	if p.style != "" { append(&args, "--pref", fmt.tprintf("appearance.finish=%s", p.style)) }
	switch p.image {
	case "":
	case "docs": append(&args, fmt.tprintf("--image=%s/conversation.webp", s.docs))
	case:
		image, err := os.get_absolute_path(p.image, context.temp_allocator)
		if err != nil { return false }
		append(&args, fmt.tprintf("--image=%s", image))
	}

	app, started := launch(&s.live, p.name, ..args[:])
	if !started { return false }
	defer app_end(&app)
	dt := &app.dt
	if !cdp.wait_for(dt, session_title(session), SHOT_LIMIT) { fmt.eprintfln("shots: %s: the session does not show", p.name); return false }
	if _, quiet := cdp.call(dt, "Toolkit.waitIdle", fmt.tprintf(`{{"timeout":%d}}`, int(time.duration_milliseconds(SHOT_LIMIT)))); !quiet { return false }

	snap := Snap{dt = dt, ok = true}
	if p.ready != nil { p.ready(&snap) }
	if snap.ok {   // the pointer over the title bar: nothing hovered, no scroll bar called up
		x, y := shot_at(dt, 0.5, 0.02)
		mouse(&snap, "mouseMoved", f64(x), f64(y))
	}
	idle(&snap)   // (what hover lit goes out)
	if !snap.ok {   // (what the window showed then, for whoever reads why)
		frame := fmt.tprintf("%s/%s-failed.png", LIVE_DIR, p.name)
		cdp.shot(dt, frame)
		fmt.eprintfln("shots: %s failed: %s", p.name, frame)
		return false
	}

	// (the frame as the program gives it, then in WebP where it is kept)
	frame := fmt.tprintf("%s/%s.png", LIVE_DIR, p.name)
	if !cdp.shot(dt, frame) { return false }
	if !toolbox.webp_encode(s.encoder, frame, fmt.tprintf("%s/%s.webp", s.docs, p.name)) { return false }
	fmt.printfln("saved %s", p.name)
	return true
}

run_shots :: proc(args: []string) -> cli.Exit {
	// (the settings page shows its folder: a picture names one of nobody's tree, the same at each run)
	s := Shots{live = {exe = SHOTS_EXE, settings = fmt.tprintf("%s/%s", shots_temp_root(), SHOTS_SETTINGS)}, docs = SHOTS_DOCS}
	gt, built := "", false
	for i := 0; i < len(args); i += 1 {
		a := args[i]
		if i + 1 >= len(args) { fmt.eprintfln("shots: what is %s?", a); return .Usage }
		i += 1
		value := args[i]
		switch a {
		case "--only":     s.only = strings.split(value, ",", context.temp_allocator)
		case "--exe":      s.live.exe, built = value, true
		case "--toolkit":  gt = value
		case "--out":      s.docs = value
		case "--font-dir": s.font_dir = value
		case:
			fmt.eprintfln("shots: what is %s?", a)
			return .Usage
		}
	}
	if !make_folder(s.docs) || !make_folder(LIVE_DIR) { return .Failed }
	absolute, err := os.get_absolute_path(s.docs, context.temp_allocator)   // (the viewer opens one of them, from a folder of its own)
	if err != nil { fmt.eprintfln("shots: %s: %v", s.docs, err); return .Failed }
	s.docs = absolute
	encoder, why := toolbox.webp_encoder("build")
	if why != "" { fmt.eprintfln("shots: no WebP encoder: %s", why); return .Failed }
	s.encoder = encoder
	if !built {   // (the pictures' build: the demo's server in place of a real one)
		o := build_options()
		o.program = s.live.exe
		if gt != "" { o.toolkit = gt }
		defines := make([dynamic]string, context.temp_allocator)
		append(&defines, ..o.defines)
		append(&defines, SHOTS_DEFINE)
		o.defines = defines[:]
		if !toolbox.program_build(o) { return .Failed }
	}
	// (one that fails is taken once more, said, and does not stop the others: a run says every picture that failed twice)
	pictures := PICTURES
	failed := make([dynamic]string, context.temp_allocator)
	for p in pictures {
		if !wanted(p, s.only) || take(&s, p) { continue }
		fmt.eprintfln("shots: %s again (its log: %s/%s.log)", p.name, LIVE_DIR, p.name)
		if !take(&s, p) { append(&failed, p.name) }
	}
	if len(failed) > 0 { fmt.eprintfln("shots: failed: %s", strings.join(failed[:], ", ", context.temp_allocator)); return .Failed }
	return .Done
}
