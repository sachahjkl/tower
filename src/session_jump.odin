// A session opened by its id on whichever server has it (md/features/session-jump.md): the palette's pasted id, a link in a
// message, an opencode://session/<id> link.
package tower

import "core:encoding/json"
import "core:fmt"
import "core:strings"
import i18n "gt:i18n"

// The link of the opencode clients to a session (opencode 2.4.4's desktop and TUI). Tower follows it; the system's scheme
// stays the opencode desktop's.
SESSION_LINK_PREFIX :: "opencode://session/"

// A jump in progress: the answers of several worlds note where the session is, the end of a frame opens it.
Session_Jump :: struct {
	id:    string,        // the session asked for (owned; "": none)
	back:  bool,          // a link in a message: on the shown server, Back comes back
	asked: int,           // reads on their way
	found: string,        // the name of the first server that answered with it (owned; "": none yet)
}

// The id in `text` when it is only a session's id or its opencode:// link ("" when it is not one).
session_id_of :: proc(text: string) -> string {
	t := strings.trim_space(text)
	if strings.has_prefix(t, SESSION_LINK_PREFIX) { t = t[len(SESSION_LINK_PREFIX):] }
	t = strings.trim_right(t, "/")
	if !strings.has_prefix(t, SESSION_ID_PREFIX) || len(t) == len(SESSION_ID_PREFIX) { return "" }
	for c in transmute([]u8)t {
		if !((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_') { return "" }
	}
	return t
}

// Session `id` opened where it is: the shown server's list, then the rosters, then a read on each live connection.
// `back`: a link in a message (Back returns to where it was read, on the shown server).
session_jump :: proc(app: ^App, id: string, back := false) {
	if id == "" { return }
	session_jump_clear(app)
	if find_session(app, id) != nil {
		if back { drill_down(app, id) } else { open_root(app, id) }
		return
	}
	shown := app.server >= 0 && app.server < len(app.servers) ? app.servers[app.server].name : ""
	for &r in app.rosters {
		if r.server == shown { continue }   // (its list said it already)
		for row in r.rows {
			if row.id == id { session_ref_open(app, {r.server, id}); return }
		}
	}
	app.jump.id, app.jump.back = strings.clone(id), back
	path := fmt.tprintf("/api/session/%s", id)
	for c in app.live {
		if REQ_CAP[.Session_Find] not_in c.caps { continue }   // (a connection that feeds no sessions)
		request(app, .Session_Find, "GET", path, tag = id, conn = c)
		app.jump.asked += 1
	}
	if app.jump.asked == 0 { session_jump_end(app) }
}

session_jump_clear :: proc(app: ^App) {
	delete(app.jump.id); delete(app.jump.found)
	app.jump = {}
}

// After each frame, out of any visit: the server found is shown and the session opens; when every read failed, a toast.
session_jump_follow :: proc(app: ^App) {
	j := &app.jump
	if j.id == "" || app.visiting != nil { return }
	if j.found != "" {
		shown := app.server >= 0 && app.server < len(app.servers) && app.servers[app.server].name == j.found && app.conn != nil
		if shown && j.back { drill_down(app, j.id) } else { session_ref_open(app, {j.found, j.id}) }
		session_jump_clear(app)
		return
	}
	if j.asked == 0 { session_jump_end(app) }
}

@(private = "file")
session_jump_end :: proc(app: ^App) {
	effect_toast(app, .Warn, fmt.tprintf(i18n.tr("No server has the session %s"), app.jump.id))
	session_jump_clear(app)
}

////////////////////////////////
// What the answers to its requests do (net.odin REQ_FACTS)

session_find_on_ok :: proc(app: ^App, r: ^Request, v: json.Value) {
	if r.tag != app.jump.id { return }   // (a jump since: this one is over)
	app.jump.asked -= 1
	if app.jump.found != "" || r.conn.server < 0 || r.conn.server >= len(app.servers) { return }
	app.jump.found = strings.clone(app.servers[r.conn.server].name)
}

session_find_on_fail :: proc(app: ^App, r: ^Request, f: Failure, message: string) -> (told: bool) {
	if r.tag == app.jump.id { app.jump.asked -= 1 }
	return true   // (not here: the end of the jump says it once)
}

session_find_on_left :: proc(app: ^App, r: ^Request) {
	if r.tag == app.jump.id { app.jump.asked -= 1 }
}
