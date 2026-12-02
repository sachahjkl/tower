#+build windows
package tower

import "core:fmt"
import "core:log"
import win "core:sys/windows"

// Report a fatal startup error (before the window is usable) to the log, stderr, and — when built with
// -subsystem:windows and no console stderr is attached — a native error message box so Tower never exits silently.
startup_fail :: proc(title, why: string) {
	log.error(why)
	fmt.eprintfln("tower: %s", why)
	err := win.GetStdHandle(win.STD_ERROR_HANDLE)
	if err != nil && err != win.INVALID_HANDLE_VALUE { return }
	win.MessageBoxW(
		nil,
		win.utf8_to_wstring(why, context.temp_allocator),
		win.utf8_to_wstring(title, context.temp_allocator),
		win.MB_OK | win.MB_ICONERROR,
	)
}
