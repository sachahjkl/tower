package towertool

// The program of live, shots, film and measure on Linux: on a desktop nobody sees (toolbox.Program_Session, its own
// sway), so no window opens on the user's, its DevTools server on a port the system has free.

import "core:fmt"
import toolbox "gt:toolbox"

app_start :: proc(app: ^App, command: []string) -> bool {
	s := &app.session
	// (HOME stays the user's: the program finds the local server by what it wrote there, service.json; a picture's program
	// has no server to find, and keeps its state and cache in its folder too)
	env := make([dynamic]string, context.temp_allocator)
	append(&env, fmt.tprintf("XDG_CONFIG_HOME=%s/config", app.settings), "TOWER_NO_SETUP=1")
	if app.own_state {
		append(&env, fmt.tprintf("XDG_STATE_HOME=%s/state", app.settings), fmt.tprintf("XDG_CACHE_HOME=%s/cache", app.settings), fmt.tprintf("XDG_DATA_HOME=%s/data", app.settings))
	}
	o := toolbox.Program_Options{
		command = command,
		env     = env[:],
		log     = app.log,
	}
	if why := toolbox.program_session_start(s, app.settings, o); why != "" {
		fmt.eprintfln("live: %s", why)
		toolbox.program_session_stop(s)
		return false
	}
	app.started, app.process = s.started, s.program
	dt, why := toolbox.program_session_connect(s)
	if why == "" { app.dt = dt; return true }
	if !s.running && s.ended >= 0 {
		fmt.eprintfln("live: the program ended at the start, code %d: see %s", s.ended, app.log)
	} else {
		fmt.eprintfln("live: %s", why)
	}
	toolbox.program_session_stop(s)
	return false
}

// Where the pictures' programs keep their settings: a fixed place, since the settings page shows it (nix develop sets
// TMPDIR to a folder of its own, a new name at each shell).
shots_temp_root :: proc() -> string { return "/tmp" }

app_stop :: proc(app: ^App) {
	toolbox.program_session_stop(&app.session)
}
