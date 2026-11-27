// A model's speeds (opencode 2.4.1, experimental.model_speeds): a service tier of a model ("gpt-5.5-fast") is a model of its
// own on the server, linked to its base model by experimental.speed. The pickers list the base model once; the composer
// offers its speeds beside the variant (src/md/features/model-speeds.md).
package tower

import "core:encoding/json"
import "core:fmt"
import "core:strings"
import "gt:ui"
import tk_json "gt:json"
import lucide "gt:lucide"
import i18n "gt:i18n"

// A speed of a model: the model that serves it, its base model's id, its name ("fast", "flex"), and whether it is faster than
// the standard speed. (Strings owned.)
Model_Speed :: struct {
	id, provider, base, name: string,
	faster: bool,
}

// A model of the catalogue that is a speed of another: kept in app.speeds, not in the list a picker shows. False: a model.
speed_load :: proc(app: ^App, it: json.Value) -> bool {
	base := tk_json.text(it, "experimental", "speed", "base")
	if base == "" { return false }
	append(&app.speeds, Model_Speed{
		id = strings.clone(tk_json.text(it, "id")), provider = strings.clone(tk_json.text(it, "providerID")),
		base = strings.clone(base), name = strings.clone(tk_json.text(it, "experimental", "speed", "id")),
		faster = tk_json.boolean(it, "experimental", "speed", "faster"),
	})
	return true
}

speeds_clear :: proc(app: ^App) {
	for s in app.speeds { delete(s.id); delete(s.provider); delete(s.base); delete(s.name) }
	clear(&app.speeds)
}

// The model a session's model is a speed of, and that speed ("": the standard speed, or a model with no speeds).
model_speed_of :: proc(app: ^App, model, provider: string) -> (base, speed: string) {
	for s in app.speeds { if s.id == model && s.provider == provider { return s.base, s.name } }
	return model, ""
}

// The speeds of a base model, in the order the desktop gives them: the slower ones, the standard one (nil), the faster ones
// (temp memory).
model_speeds :: proc(app: ^App, base, provider: string) -> []^Model_Speed {
	out := make([dynamic]^Model_Speed, context.temp_allocator)
	for pass in 0 ..< 2 {
		if pass == 1 { append(&out, nil) }
		for &s in app.speeds {
			if s.base == base && s.provider == provider && s.faster == (pass == 1) { append(&out, &s) }
		}
	}
	if len(out) == 1 { return nil }   // (the standard one alone: no speed to choose)
	return out[:]
}

// The id of the menu of the model's speeds.
SPEED_MENU :: "speed_menu"

// How fast the model shown answers: a tool of the composer's bar beside the variant, that opens the menu of its speeds
// (features/bars.md: at the standard speed a glyph that folds first; another speed says its word and stays). None when it
// has none. `speeds`: model_speeds of the model shown.
speed_tool :: proc(app: ^App, pane: ^Chat_Pane, speeds: []^Model_Speed) {
	if len(speeds) == 0 { return }
	model, provider := shown_model(app, pane)
	_, current := model_speed_of(app, model, provider)
	set := current != ""
	word := set ? current : i18n.tr("standard")
	ui.toolbar_tool("speed", {label = fmt.tprintf(i18n.tr("Speed: %s"), word), bar_label = word, icon = lucide.ZAP, words = set, priority = set ? 2 : 0, menu = SPEED_MENU, tip = fmt.tprintf(i18n.tr("How fast the model answers: %s"), word)})
}

// The speeds' menu, built after the bar.
speed_menu :: proc(app: ^App, pane: ^Chat_Pane, em: f32, speeds: []^Model_Speed) {
	if len(speeds) == 0 { return }
	model, provider := shown_model(app, pane)
	base, current := model_speed_of(app, model, provider)
	if ui.menu(SPEED_MENU, em * 12) {
		for s, i in speeds {
			label := s != nil ? s.name : i18n.tr("standard")
			if ui.menu_item(fmt.tprintf("%s###sp%d", label_safe(label), i), "", (s != nil ? s.name : "") == current).clicked {
				choose_model(app, pane, Model_Info{id = s != nil ? s.id : base, provider = provider})
			}
		}
	}
}
