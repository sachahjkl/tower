// The panel of the session's media (MEDIA_VIEW): its images in a grid, its videos, audio, files and links in rows, a kind
// at a time; a click opens the item, a right click goes to its message or copies it (src/md/features/session-media.md).
package tower

import "core:fmt"
import "core:math"
import "gt:draw"
import "gt:host"
import "gt:ui"
import lucide "gt:lucide"
import i18n "gt:i18n"

MEDIA_TILE_EM :: 7     // an image's square in the grid
MEDIA_ROW_EM  :: 2.6   // a row: its name over where it appeared

// The panel's state: whether it is open (the program's state is the truth: views.md), the kind shown.
Media_View :: struct {
	open:  bool,
	built: bool,         // its view was built in this frame (build_ui clears it first; a tab under another is not: media_toggle)
	kind:  Media_Kind,   // the kind chosen; one with no item shows the first that has some
}

media_panel_open :: proc(app: ^App) {
	app.media.open = true
	ui.view_open(&app.program_views, MEDIA_VIEW, app, owner = &app.state)   // (one open comes forward: its tab in front)
	host.host_settle(&app.window)
}

media_panel_close :: proc(app: ^App) {
	app.media.open = false
	ui.view_close(&app.program_views, MEDIA_VIEW)
	host.host_settle(&app.window)
}

// Shown, hidden. (Open, but under another tab: it comes up.)
media_toggle :: proc(app: ^App) {
	switch {
	case !app.media.open:                                media_panel_open(app)
	case !view_seen(app, MEDIA_VIEW, app.media.built):
		ui.view_open(&app.program_views, MEDIA_VIEW, app, owner = &app.state)
		host.host_settle(&app.window)
	case:                                                media_panel_close(app)
	}
}

// The words of a kind's segment: its name and its count, once.
@(private = "file")
media_kind_label :: proc(k: Media_Kind, n: int) -> string {
	switch k {
	case .Image: return fmt.tprintf(i18n.tr("Images %d"), n)
	case .Video: return fmt.tprintf(i18n.tr("Videos %d"), n)
	case .Audio: return fmt.tprintf(i18n.tr("Audio %d"), n)
	case .File:  return fmt.tprintf(i18n.tr("Files %d"), n)
	case .Link:  return fmt.tprintf(i18n.tr("Links %d"), n)
	}
	return ""
}

media_kind_icon :: proc(k: Media_Kind) -> string {
	switch k {
	case .Image: return lucide.IMAGE
	case .Video: return lucide.FILM
	case .Audio: return lucide.MUSIC
	case .File:  return lucide.FILE_TEXT
	case .Link:  return lucide.LINK
	}
	return ""
}

// The panel's view: the main view's session.
media_view :: proc(v: ^ui.View, app: ^App) {
	app.media.built = true
	em := ui.font_size()
	pane := main_pane(app)
	media_sync(pane)
	l := &pane.chat.media
	if len(l.items) == 0 {
		ui.empty_state("media_empty", {icon = lucide.IMAGES, title = i18n.tr("No media in this session"), note = i18n.tr("The images, videos, audio, files and links of the conversation come here.")})
		return
	}
	// (the kinds that have items; the one chosen, else the first of them)
	kinds := make([dynamic]Media_Kind, context.temp_allocator)
	labels := make([dynamic]string, context.temp_allocator)
	chosen := 0
	for k in Media_Kind {
		if l.counts[k] == 0 { continue }
		if k == app.media.kind { chosen = len(kinds) }
		append(&kinds, k)
		append(&labels, media_kind_label(k, l.counts[k]))
	}
	app.media.kind = kinds[chosen]
	ui.space(ui.SPACE_2)
	ui.next({width = ui.fill(), height = ui.children_sum(), axis = .X, cross = .Center})
	if ui.row(.Center, id = "###media_kinds") {
		ui.space(ui.PAGE_MARGIN)
		if ui.segmented("media_kind", labels[:], &chosen) { app.media.kind = kinds[chosen] }
		ui.spacer(ui.fill())
		ui.space(ui.PAGE_MARGIN)
	}
	ui.space(ui.SPACE_2)
	ui.next({width = ui.fill(), height = ui.fill()})
	if ui.scroll_y("###media_list") {
		kind := app.media.kind
		if kind == .Image {
			ui.next({width = ui.fill(), height = ui.children_sum(), axis = .X})
			if ui.row(id = "###media_grid_row") {
				ui.space(ui.PAGE_MARGIN)
				ui.next({width = ui.fill(), height = ui.children_sum()})
				if ui.flow({em * ui.SPACE_2, em * ui.SPACE_2}, "###media_grid") {
					side := math.round(em * MEDIA_TILE_EM)
					for &it, i in l.items {
						if it.kind != .Image { continue }
						sig := image_tile(app, fmt.tprintf("###mt%d", i), it.image, side)
						media_item_acts(app, pane, &it, i, sig)
					}
				}
				ui.space(ui.PAGE_MARGIN)
			}
		} else {
			for &it, i in l.items {
				if it.kind != kind { continue }
				media_row(app, pane, &it, i, em)
			}
		}
		ui.space(ui.SPACE_3)
	}
}

// A row of a video, an audio file, a file or a link: its icon, its name, where it appeared.
@(private = "file")
media_row :: proc(app: ^App, pane: ^Chat_Pane, it: ^Media_Item, i: int, em: f32) {
	ui.next({width = ui.fill(), height = ui.px(math.round(em * MEDIA_ROW_EM)), axis = .X, cross = .Center, cursor = .Hand})
	name := media_name(it)
	ui.a11y({role = .Button, name = name})
	// (a link's row keeps the middle button: it opens the link, and starts no autoscroll in the list)
	b := ui.build_box(it.kind == .Link ? {.Clickable, .Focusable, .Middle_Click} : {.Clickable, .Focusable}, fmt.tprintf("###mr%d", i))
	sig := ui.signal(b)
	b.custom = row_hover_draw
	if ui.parent(b) {
		ui.space(ui.PAGE_MARGIN)
		glyph(media_kind_icon(it.kind), ui.theme_color("weak text"), math.round(em * ICON_REGULAR))
		ui.space(ui.SPACE_2)
		ui.next({width = ui.fill(), height = ui.children_sum(), axis = .Y})
		if ui.column() {
			// (each line its own height: text() takes its parent's, and this column's is theirs)
			text("n", name, it.kind == .Link ? ui.theme_color("link") : ui.theme_color("text"), ui.Style_Mod{font_size = math.round(em * FS_NOTE), height = ui.px(math.round(em * 1.3))}, ui.fill())
			text("w", media_where(app, it), ui.theme_color("faint text"), ui.Style_Mod{font_size = math.round(em * FS_CAPTION), height = ui.px(math.round(em * 1.1))}, ui.fill())
		}
		ui.space(ui.PAGE_MARGIN)
	}
	media_item_acts(app, pane, it, i, sig)
}

// A row's ground while the pointer is on it (the swarm's rows too).
row_hover_draw :: proc(b: ^ui.Box, _: rawptr, dc: ^draw.Context) {
	if b.hot_t <= 0 { return }
	c := ui.theme_color("well")
	c.a *= b.hot_t
	draw.rect(dc, b.rect, c)
}

// What a click and a right click on an item do.
@(private = "file")
media_item_acts :: proc(app: ^App, pane: ^Chat_Pane, it: ^Media_Item, i: int, sig: ui.Signal) {
	switch {
	case it.kind == .Link && (sig.clicked || sig.middle_clicked):
		// (a middle click or Ctrl+click: the system's browser, as a browser opens a link elsewhere)
		media_link_open(app, it.url, sig.middle_clicked || .Ctrl in sig.mods)
	case !sig.clicked:
	case it.kind == .Image || it.kind == .Video: image_view_walk(app, pane, i)
	case: media_open(app, pane, it)
	}
	if ui.context_take(sig.box) { ctx_open_media(app, pane, it) }
}

// Go to message: the conversation goes to the message's top, as a mark of the prompts' rail does. A dialog's scrim
// would hide it: the panel put in a dialog closes first.
media_go_to :: proc(app: ^App, pane: ^Chat_Pane, msg: string) {
	if ui.view_presentation(&app.program_views, MEDIA_VIEW) == .Dialog { media_panel_close(app) }
	if image_view_shown(app) { ui.view_close(&app.program_views, IMAGE_VIEW) }
	chat_scroll_event(pane, Scroll_Restore{msg, -math.round(ui.font_size() * PROMPT_RAIL_MARGIN_EM)})
}

// The header's tool: the panel, while the session has media; held down while it shows (features/bars.md).
media_tool :: proc(app: ^App, pane: ^Chat_Pane) {
	media_sync(pane)
	if len(pane.chat.media.items) == 0 { return }
	if ui.toolbar_tool("media", {label = i18n.tr("Media"), icon = lucide.IMAGES, priority = 1, on = app.media.open, command = {id = "session.media"}}) { media_toggle(app) }
}
