#+build !windows
package tower

import "core:fmt"
import "core:log"

// Report a fatal startup error (before the window is usable) to the log and stderr.
startup_fail :: proc(title, why: string) {
	_ = title
	log.error(why)
	fmt.eprintfln("tower: %s", why)
}
