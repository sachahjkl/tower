// The session's media: every image, video, audio file, file and web link its messages hold, in the conversation's order,
// kept with the conversation and made again by message when the messages change (src/md/features/session-media.md). The
// panel (media_view.odin) and the image viewer's steps (images.odin) read it.
package ocn

import "base:runtime"
import "core:fmt"
import "core:net"
import "core:os"
import "core:path/filepath"
import "core:strings"
import fsx "gt:fsx"
import "gt:ui"
import i18n "gt:i18n"
import "core:mem"

// A file a message holds that is no image (those are Image_Ref): its bytes as text, or its place on the server's computer.
// (its strings are the conversation's arena's: they never move while it lives)
File_Ref :: struct {
	name, mime: string,
	data:       string,           // its bytes as base64, or a data URL (encoding); "" with `path`
	encoding:   Image_Encoding,
	path:       string,           // a file of the server's computer (a file:// address), absolute
}

// A prompt's or a tool's file as the server says it: its bytes (`data`, base64), a data URL, or a file:// address. Not
// ok: none of these (an address of the web is a link, not a file).
file_ref :: proc(mime, name, data, uri: string, a: mem.Allocator) -> (ref: File_Ref, ok: bool) {
	mime, name := mime, name
	switch {
	case data != "":
		ref = {data = strings.clone(data, a), encoding = .Base64}
	case strings.has_prefix(uri, "data:"):
		ref = {data = strings.clone(uri, a), encoding = .Data_Url}
		if mime == "" { mime, _, _ = strings.partition(uri[len("data:"):], ";") }
	case strings.has_prefix(uri, "file://"):
		p, decoded := net.percent_decode(uri[len("file://"):], context.temp_allocator)
		if !decoded { p = uri[len("file://"):] }
		// ("file:///C:/x": a drive's path has no slash before it)
		if len(p) >= 3 && p[0] == '/' && p[2] == ':' { p = p[1:] }
		ref = {path = strings.clone(p, a)}
	case:
		return
	}
	if name == "" && ref.path != "" { name = download_name(ref.path) }
	ref.name, ref.mime = strings.clone(name, a), strings.clone(mime, a)
	return ref, true
}

Media_Kind :: enum u8 { Image, Video, Audio, File, Link }

// What said it: the person's prompt, the model's answer, a tool's call (Media_Item.tool names it).
Media_From :: enum u8 { Prompt, Answer, Tool }

Media_Item :: struct {
	kind:  Media_Kind,
	from:  Media_From,
	msg:   string,      // the message's id (the conversation's arena)
	part:  int,         // its part (-1: the prompt's own files)
	at:    f64,         // the message's time (ms)
	tool:  string,      // the tool's name (the arena's)
	image: Image_Ref,   // an image (the arena's)
	file:  File_Ref,    // a video, an audio file, a file (the arena's)
	url:   string,      // a link (its record's copy: a part's text is a buffer that grows, and moves)
}

// What a message gave the list, and the fingerprint of what the scan read: the same fingerprint, the same items.
Media_Record :: struct {
	print: u64,
	items: [dynamic]Media_Item,
	links: [dynamic]string,   // the copies its links point to (owned)
	seen:  bool,              // a message of the last sync has it (else it is dropped)
}

// The list of a conversation (Chat.media), on the heap: its records go and come by message.
Media_List :: struct {
	made:    bool,
	changes: u64,                        // Chat.changes when it was made: until it moves, nothing is done
	gen:     u64,                        // ... and Chat.gen (another conversation)
	records: map[string]^Media_Record,   // by message id (the arena's)
	items:   [dynamic]Media_Item,        // in the conversation's order, a link once
	walk:    [dynamic]int,               // the items the viewer steps through: images and videos
	counts:  [Media_Kind]int,
	version: u64,                        // moves when `items` is made again (the viewer finds its item again)
	// (tests) how many times it was made, and how many messages were scanned
	builds:  int,
	scans:   int,
}

media_free :: proc(l: ^Media_List) {
	for _, r in l.records { media_record_free(r) }
	delete(l.records)
	delete(l.items)
	delete(l.walk)
	l^ = {}
}

@(private = "file")
media_record_free :: proc(r: ^Media_Record) {
	h := runtime.heap_allocator()
	for s in r.links { delete(s, h) }
	delete(r.links)
	delete(r.items)
	free(r, h)
}

// The list of `pane`'s conversation as its messages are now: made again only when they changed since, and then only the
// messages whose fingerprint moved are read. True: it was made again.
media_sync :: proc(pane: ^Chat_Pane) -> bool {
	c := &pane.chat
	l := &c.media
	if l.made && l.changes == c.changes && l.gen == c.gen { return false }
	h := runtime.heap_allocator()
	if l.records == nil { l.records = make(map[string]^Media_Record, allocator = h) }
	if l.items.allocator.procedure == nil { l.items.allocator, l.walk.allocator = h, h }
	l.made, l.changes, l.gen = true, c.changes, c.gen
	l.builds += 1
	for _, r in l.records { r.seen = false }
	clear(&l.items)
	clear(&l.walk)
	l.counts = {}
	links := make(map[string]bool, allocator = context.temp_allocator)
	for &m in c.messages {
		// (a synthetic message gives what a job saved: generate_video's videos)
		if m.kind != .User && m.kind != .Assistant && !(m.kind == .Synthetic && len(m.files) > 0) { continue }
		print := media_print(&m)
		r := l.records[m.id] or_else nil
		if r == nil {
			r = new(Media_Record, h)
			r.items.allocator, r.links.allocator = h, h
			l.records[m.id] = r
			r.print = print ~ 1   // (never the same: scanned below)
		}
		if r.print != print {
			media_scan(&m, r)
			r.print = print
			l.scans += 1
		}
		r.seen = true
		for it in r.items {
			if it.kind == .Link {
				if it.url in links { continue }
				links[it.url] = true
			}
			if it.kind == .Image || it.kind == .Video { append(&l.walk, len(l.items)) }
			l.counts[it.kind] += 1
			append(&l.items, it)
		}
	}
	// (a message gone: its record goes. Two messages of one id would share one: the ids are the server's, unique)
	gone := make([dynamic]string, context.temp_allocator)
	for id, r in l.records { if !r.seen { append(&gone, id) } }
	for id in gone {
		media_record_free(l.records[id])
		delete_key(&l.records, id)
	}
	l.version += 1
	return true
}

// What the scan of `m` reads, folded: a text is known by its place and its length (a part's text only grows in its buffer,
// and one that changed otherwise is another buffer), the files by their count.
@(private = "file")
media_print :: proc(m: ^Message) -> u64 {
	h := u64(HASH_MIX_A)
	mix :: proc(h: ^u64, v: u64) {
		h^ = (h^ ~ v) * HASH_MIX_B
		h^ ~= h^ >> 31
	}
	text :: proc(h: ^u64, s: string) {
		mix(h, u64(uintptr(raw_data(s))))
		mix(h, u64(len(s)))
	}
	mix(&h, u64(m.kind))
	mix(&h, transmute(u64)m.created)
	text(&h, m.text)
	mix(&h, u64(len(m.images)))
	mix(&h, u64(len(m.files)))
	mix(&h, u64(len(m.parts)))
	for &p in m.parts {
		mix(&h, u64(p.kind))
		text(&h, string(p.text[:]))
		text(&h, p.input)
		text(&h, p.output)
		text(&h, p.tool_name)
		mix(&h, u64(len(p.images)))
		mix(&h, u64(len(p.files)))
	}
	return h
}

// The items of one message, in its order: a prompt's images, its other files, the links of its text; an answer's parts in
// their order, each with its images, its files, then the links of its text (a tool's: of its input, then of its output).
@(private = "file")
media_scan :: proc(m: ^Message, r: ^Media_Record) {
	h := runtime.heap_allocator()
	for s in r.links { delete(s, h) }
	clear(&r.links)
	clear(&r.items)
	base := Media_Item{msg = m.id, part = -1, at = m.created}
	if m.kind == .User {
		base.from = .Prompt
		media_add_files(r, base, m.images[:], m.files[:])
		media_add_links(r, base, m.text)
		return
	}
	if m.kind == .Synthetic && len(m.files) > 0 {   // (a report of a job that saved files: generate_video's)
		it := base
		it.from, it.tool = .Tool, "generate_video"
		media_add_files(r, it, nil, m.files[:])
	}
	for &p, i in m.parts {
		it := base
		it.part = i
		switch p.kind {
		case .Reasoning:
		case .Text:
			it.from = .Answer
			media_add_links(r, it, string(p.text[:]))
		case .Tool:
			it.from, it.tool = .Tool, p.tool_name
			media_add_files(r, it, p.images[:], p.files[:])
			media_add_links(r, it, p.input)
			media_add_links(r, it, p.output)
		}
	}
}

@(private = "file")
media_add_files :: proc(r: ^Media_Record, base: Media_Item, images: []Image_Ref, files: []File_Ref) {
	for img in images {
		it := base
		it.kind, it.image = .Image, img
		append(&r.items, it)
	}
	for f in files {
		it := base
		it.kind, it.file = media_kind_of(f.mime, f.name), f
		append(&r.items, it)
	}
}

// The web addresses of `s`, as the conversation makes them links (ui.web_address_len), each copied.
@(private = "file")
media_add_links :: proc(r: ^Media_Record, base: Media_Item, s: string) {
	h := runtime.heap_allocator()
	i := 0
	for i < len(s) {
		j := strings.index(s[i:], "http")
		if j < 0 { break }
		at := i + j
		n := ui.web_address_len(s, at)
		if n == 0 { i = at + 4; continue }
		url := strings.clone(s[at:at + n], h)
		append(&r.links, url)
		it := base
		it.kind, it.url = .Link, url
		append(&r.items, it)
		i = at + n
	}
}

// A file's kind: by its mime, else by its name's extension.
media_kind_of :: proc(mime, name: string) -> Media_Kind {
	switch {
	case strings.has_prefix(mime, "image/"): return .Image
	case strings.has_prefix(mime, "video/"): return .Video
	case strings.has_prefix(mime, "audio/"): return .Audio
	case mime != "" && mime != "application/octet-stream": return .File
	}
	switch strings.to_lower(filepath.ext(name), context.temp_allocator) {
	case ".png", ".jpg", ".jpeg", ".gif", ".webp", ".bmp": return .Image
	case ".mp4", ".webm", ".mov", ".mkv", ".avi", ".m4v": return .Video
	case ".mp3", ".wav", ".ogg", ".oga", ".flac", ".m4a", ".aac", ".opus": return .Audio
	}
	return .File
}

// What an item is called: its file's name, a link's address.
media_name :: proc(it: ^Media_Item) -> string {
	switch it.kind {
	case .Image: if it.image.name != "" { return it.image.name }
	case .Video, .Audio, .File: if it.file.name != "" { return it.file.name }
	case .Link: return it.url
	}
	return media_kind_word(it.kind)
}

// A kind as a word of the interface (singular: an item without a name).
media_kind_word :: proc(k: Media_Kind) -> string {
	switch k {
	case .Image: return i18n.tr("Image")
	case .Video: return i18n.tr("Video")
	case .Audio: return i18n.tr("Audio")
	case .File:  return i18n.tr("File")
	case .Link:  return i18n.tr("Link")
	}
	return ""
}

// Where an item appeared: what said it, and when.
media_where :: proc(app: ^App, it: ^Media_Item) -> string {
	who: string
	switch it.from {
	case .Prompt: who = i18n.tr("Prompt")
	case .Answer: who = i18n.tr("Reply")   // ("Answer" is the verb of a question's button)
	case .Tool:   who = it.tool
	}
	if it.at <= 0 { return who }
	return fmt.tprintf("%s · %s", who, clock_text(it.at, app.prefs.clock24))
}

////////////////////////////////
// Opening an item with the system's program

// A test sees here what would be opened, instead of the system: a target and its kind. nil: the system opens it.
media_open_hook: proc(target: string, kind: ui.Open_Kind)
// A test sees here each file a media item is written to, on the thread that writes it: never the interface's. nil: none.
media_io_hook: proc(path: string)

media_open_target :: proc(target: string, kind: ui.Open_Kind) {
	if media_open_hook != nil { media_open_hook(target, kind); return }
	ui.open(target, kind)
}

// A link of the media: in the Preview, or (`system`: a middle click, Ctrl, the menu's line; no Preview on this system) in
// the system's browser.
media_link_open :: proc(app: ^App, url: string, system: bool) {
	if !link_allowed(url) { ui.announce(&app.announcer, .Warn, fmt.tprintf(i18n.tr("Link not opened: %s"), ellipsize(url, TOAST_TITLE_CHARS))); return }
	if system || !preview_available(app) { media_open_target(url, .Url); return }
	preview_open(app, url)
}

// A video, an audio file or a file with the system's program. Its bytes in the message: written to a temp file on a
// worker first. A file of the server's computer: where it is when that computer is this one, else downloaded.
media_open :: proc(app: ^App, pane: ^Chat_Pane, it: ^Media_Item) {
	f := it.file
	if it.kind == .Image { f = {name = it.image.name, mime = it.image.mime, data = it.image.data, encoding = it.image.encoding} }
	switch {
	case f.path != "":
		if folders_are_here(app) { media_open_target(f.path, .Path) } else { download_ask(app, f.path, pane_dir(app, pane)) }
	case f.data != "":
		media_write_open(app, f)
	}
}

@(private = "file")
Media_Write :: struct { app: ^App, file: File_Ref, path: string, ok: bool }

// The bytes of `f` in a file of the temp folder, then opened. (The name keeps the file's own, behind its bytes' key: two
// files of one name do not overwrite each other, and one opened again is written again, the same.)
@(private = "file")
media_write_open :: proc(app: ^App, f: File_Ref) {
	h := runtime.heap_allocator()
	job := new(Media_Write, h)
	job.app = app
	job.file = {name = strings.clone(f.name, h), mime = strings.clone(f.mime, h), data = strings.clone(f.data, h), encoding = f.encoding}
	ui.task(&app.state, proc(data: rawptr) {
		j := (^Media_Write)(data)
		h := runtime.heap_allocator()
		bytes, owned := image_bytes({data = j.file.data, encoding = j.file.encoding}, h)
		defer if owned { delete(bytes, h) }
		if !owned && j.file.encoding == .Data_Url {
			// (a data URL that is no base64: its text after the comma)
			_, _, rest := strings.partition(j.file.data, ",")
			bytes = transmute([]u8)rest
		}
		name := media_safe_name(j.file.name != "" ? j.file.name : "file")
		dir := fmt.tprintf("%s/opencode-native-media", fsx.temp_dir(context.temp_allocator))
		_ = os.make_directory_all(dir)
		key := image_ref(j.file.data, .Bytes, "", "").key
		j.path = fmt.aprintf("%s/%x-%s", dir, key, name, allocator = h)
		if media_io_hook != nil { media_io_hook(j.path) }
		j.ok = os.write_entire_file(j.path, bytes) == nil
	}, proc(data: rawptr, _: u64) {
		j := (^Media_Write)(data)
		defer media_write_free(j)
		if j.ok { media_open_target(j.path, .Path) } else { ui.announce(&j.app.announcer, .Bad, fmt.tprintf(i18n.tr("%s could not be opened"), j.file.name)) }
	}, job, media_write_free)
}

@(private = "file")
media_write_free :: proc(data: rawptr) {
	j := (^Media_Write)(data)
	h := runtime.heap_allocator()
	delete(j.file.name, h); delete(j.file.mime, h); delete(j.file.data, h); delete(j.path, h)
	free(j, h)
}

// A file's name that every system takes: what a path or a shell reads otherwise is "_".
@(private = "file")
media_safe_name :: proc(name: string) -> string {
	b := strings.builder_make(context.temp_allocator)
	for c in transmute([]u8)name {
		strings.write_byte(&b, strings.index_byte("/\\:*?\"<>|", c) >= 0 || c < ' ' ? '_' : c)
	}
	return strings.to_string(b)
}
