// Pinned sessions (src/md/features/pinned-sessions.md): the client's, per server, in pins.txt (app.stores.pins: read at the
// start, written by its worker). A build reads the set in memory of the server connected (app.pins), made again only when the
// server changes; a pin or an unpin is an input of the sidebar's sections (marks_changed).
package tower

import "core:fmt"
import "core:strings"
import store "gt:store"

PINS_FILE :: "pins.txt"

// This computer's server in a pin's key: its port can change at each start, its sessions do not.
PINS_LOCAL :: "local"

Pins :: struct {
	server: string,            // the server's key the set is of (owned)
	ids:    map[string]bool,   // its pinned sessions (keys owned)
	made:   bool,
	ver:    u64,               // moves at each change (the palette's `@` marks the pinned rows)
}

// The key of the server connected in pins.txt ("": none yet, nothing can be pinned).
pins_server :: proc(app: ^App) -> string {
	if app.server < 0 || app.server >= len(app.servers) { return "" }
	s := app.servers[app.server]
	if s.local { return PINS_LOCAL }
	// (a space parts the server from the session in a key: an address has none, but one typed with a space must not mix them)
	if strings.index_byte(s.url, ' ') >= 0 { return "" }
	return s.url
}

// The pinned sessions of the server connected. Made from the store when the server changed: the store is in memory, no disk.
pins_of :: proc(app: ^App) -> ^map[string]bool {
	p := &app.pins
	server := pins_server(app)
	if p.made && p.server == server { return &p.ids }
	pins_clear(p)
	p.made, p.server = true, strings.clone(server)
	if server == "" { return &p.ids }
	prefix := fmt.tprintf("%s ", server)
	for e in store.list(&app.stores.pins) {
		if id := strings.trim_prefix(e.key, prefix); len(id) < len(e.key) && id != "" { p.ids[strings.clone(id)] = true }
	}
	return &p.ids
}

session_pinned :: proc(app: ^App, id: string) -> bool { return pins_of(app)^[id] or_else false }

// Whether session `id` can be pinned here: a root session of a server with a key. (A sub-agent has no row of its own.)
session_pinnable :: proc(app: ^App, id: string) -> bool {
	if id == "" || pins_server(app) == "" { return false }
	s := find_session(app, id)
	return s == nil || s.parent == ""
}

// The person pins or unpins a session: the sidebar shows it at once (the hold under the pointer ends, as for an archive).
session_pin :: proc(app: ^App, id: string, pin: bool) {
	if !session_pinnable(app, id) || session_pinned(app, id) == pin { return }
	pins_put(app, id, pin)
	sidebar_hold_end(app)
}

session_pin_toggle :: proc(app: ^App, id: string) { session_pin(app, id, !session_pinned(app, id)) }

// The server deleted a session: its pin goes. (No hold ended: the server's change, not the person's.)
pins_session_gone :: proc(app: ^App, id: string) {
	if session_pinned(app, id) { pins_put(app, id, false) }
}

@(private = "file")
pins_put :: proc(app: ^App, id: string, pin: bool) {
	ids := pins_of(app)
	key := fmt.tprintf("%s %s", app.pins.server, id)
	if pin {
		if !store.set(&app.stores.pins, key, "") { return }
		ids^[strings.clone(id)] = true
	} else {
		store.remove(&app.stores.pins, key)
		if k, _ := delete_key(ids, id); k != "" { delete(k) }
	}
	app.pins.ver += 1
	marks_changed(app)
}

@(private = "file")
pins_clear :: proc(p: ^Pins) {
	for k in p.ids { delete(k) }
	clear(&p.ids)
	delete(p.server)
	p.server, p.made = "", false
}
