// A stop before the model answered takes the prompt back into the composer (src/md/features/take-back.md): interrupt, wait
// for the run to settle, revert the prompt without its files, commit, and the composer has it again.
package tower

import "core:encoding/base64"
import "core:encoding/json"
import "core:fmt"
import "core:strings"
import "gt:ui"
import tk_json "gt:json"

// The take-back on its way (App.take_back): its session, the prompt it takes (once the wait is over) and what it was.
Take_Back :: struct {
	session: string,                 // ("": none on its way; owned)
	text:    string,                 // the prompt's text, once found (owned)
	files:   [dynamic]Attachment,    // its files, as the composer attaches them (owned)
}

// The composer's stop of the run of the session the pane shows: it takes the prompt back when it can.
stop_run :: proc(app: ^App, pane: ^Chat_Pane) {
	id := pane.chat.id
	if id == "" { return }
	if app.take_back.session != "" || !take_back_wanted(app, pane) { interrupt_session(app, id); return }
	app.take_back.session = strings.clone(id)
	request(app, .Take_Back_Stop, "POST", fmt.tprintf("/api/session/%s/interrupt", id), "", id)
}

// The composer empty and nothing waiting: the person has not moved on. The prompt not answered yet.
take_back_wanted :: proc(app: ^App, pane: ^Chat_Pane) -> bool {
	if strings.trim_space(ui.text_edit_string(&pane.composer.area)) != "" || len(pane.composer.attachments) > 0 || attaching(app, pane) { return false }
	if pane.queue.session == pane.chat.id && len(pane.queue.items) > 0 { return false }
	return unanswered_prompt(pane.chat.messages[:]) >= 0
}

// The last prompt, unless the model answered it with text or a tool call, or another run began after it (a shell, a
// compaction, a synthetic message). Reasoning alone is no answer. -1: none.
unanswered_prompt :: proc(messages: []Message) -> int {
	#reverse for &m, i in messages {
		switch m.kind {
		case .User: return i
		case .Shell, .Compaction, .Synthetic: return -1
		case .Assistant:
			for &p in m.parts {
				if p.kind == .Tool || (p.kind == .Text && strings.trim_space(string(p.text[:])) != "") { return -1 }
			}
		case .Idle, .Switch, .Other:
		}
	}
	return -1
}

take_back_end :: proc(app: ^App) {
	t := &app.take_back
	delete(t.session); delete(t.text)
	for a in t.files { delete(a.name); delete(a.uri) }
	delete(t.files)
	t^ = {}
}

// The pane that shows the session of the take-back (nil: none).
@(private = "file")
take_back_pane :: proc(app: ^App) -> ^Chat_Pane {
	for &pane, i in app.panes { if pane_is_shown(app, i) && pane.chat.id == app.take_back.session { return &pane } }
	return nil
}

take_back_stop_on_ok :: proc(app: ^App, r: ^Request, v: json.Value) {
	if r.tag != app.take_back.session { return }
	// (false: nothing ran, or a stop was already on its way: that one decides)
	if !tk_json.boolean(v, "interrupted") { take_back_end(app); return }
	request(app, .Take_Back_Wait, "POST", fmt.tprintf("/api/experimental/session/%s/wait", r.tag), "", r.tag)
}

// The run settled: the prompt is read again, the start of an answer may have come meanwhile. Its text and files are kept
// before the commit drops it.
take_back_wait_on_ok :: proc(app: ^App, r: ^Request, v: json.Value) {
	t := &app.take_back
	if r.tag != t.session { return }
	pane := take_back_pane(app)
	at := pane != nil ? unanswered_prompt(pane.chat.messages[:]) : -1
	if at < 0 { take_back_end(app); return }
	m := &pane.chat.messages[at]
	t.text = strings.clone(m.text)
	for img in m.images { append(&t.files, attachment_of(data_url_of(img.data, img.encoding, img.mime), img.name)) }
	for f in m.files {
		if f.path != "" || f.data == "" { continue }   // (a file of the server's computer: its name is in the text)
		append(&t.files, attachment_of(data_url_of(f.data, f.encoding, f.mime), f.name))
	}
	request(app, .Take_Back_Stage, "POST", fmt.tprintf("/api/session/%s/revert/stage", r.tag), fmt.tprintf(`{{"messageID":%s,"files":false}}`, tk_json.quote(m.id)), r.tag)
}

take_back_stage_on_ok :: proc(app: ^App, r: ^Request, v: json.Value) {
	if r.tag != app.take_back.session { return }
	request(app, .Take_Back_Commit, "POST", fmt.tprintf("/api/session/%s/revert/commit", r.tag), "", r.tag)
}

// The prompt is out of the session: the composer has it again, now if it is shown, else when it is.
take_back_commit_on_ok :: proc(app: ^App, r: ^Request, v: json.Value) {
	t := &app.take_back
	if r.tag != t.session { return }
	outgoing_give_back(app, t.session, t.text, t.files[:])
	clear(&t.files)   // (the composer's now)
	take_back_end(app)
}

// Failed on the way: the run is stopped all the same, the prompt stays in the session (the toast says why).
take_back_on_fail :: proc(app: ^App, r: ^Request, f: Failure, message: string) -> (told: bool) {
	if r.tag == app.take_back.session { take_back_end(app) }
	return false
}

// A server left: what was on its way is that server's.
take_back_on_left :: proc(app: ^App, r: ^Request) {
	if r.tag == app.take_back.session { take_back_end(app) }
}

// Bytes as the server gave them (base64, or a data URL) as a data URL, as the composer attaches a file (temp memory).
@(private = "file")
data_url_of :: proc(data: string, encoding: Image_Encoding, mime: string) -> string {
	b64 := data
	switch encoding {
	case .Data_Url: return data
	case .Base64:
	case .Bytes:    b64 = base64.encode(transmute([]u8)data, allocator = context.temp_allocator)
	}
	return fmt.tprintf("data:%s;base64,%s", mime != "" ? mime : "application/octet-stream", b64)
}
