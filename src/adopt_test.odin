package tower

import "core:strings"
import "core:testing"
import setup "gt:setup"

// The earlier identity is what Opencode Native's installs carry: its names, its marks, its manifest and cleanup names,
// its install folder and its folder in its vendor's. A wrong fact leaves an install that nothing removes.
@(test)
the_earlier_identity_is_opencode_natives :: proc(t: ^testing.T) {
	e := earlier()
	if !testing.expect_value(t, len(e), 1) { return }
	id := e[0].identity
	testing.expect_value(t, id.name, "Opencode Native")
	testing.expect_value(t, id.slug, "opencode-native")
	testing.expect_value(t, id.key, "OpencodeNative")
	testing.expect_value(t, id.vendor_key, "FromentSoftware")
	testing.expect_value(t, id.entry_marker, "X-OpencodeNative-Integration")
	testing.expect_value(t, id.registry_mark, "OpencodeNativeIntegration")
	testing.expect_value(t, id.manifest_name, "opencode-native-install.txt")
	testing.expect_value(t, id.cleanup_name, "opencode-native-uninstall")
	testing.expect_value(t, id.nix_runtime_name, "opencode-native-runtime")
	testing.expect_value(t, id.uninstall_arguments, "--setup")
	testing.expect_value(t, e[0].install_folder, "OpencodeNative")
	testing.expect(t, strings.has_prefix(e[0].program_folder, "FromentSoftware") && strings.has_suffix(e[0].program_folder, "OpencodeNative"), e[0].program_folder)
	testing.expect_value(t, e[0].kinds, setup.Earlier{}.kinds)   // (every kind moves)
	o := setup_options()
	testing.expect_value(t, o.program_folder, APP_FOLDER)
	testing.expect_value(t, len(o.earlier), 1)
}

// What the start does with the adoption's result (fakes: a test adopts no real install): a copy that was the earlier
// install's file starts the adopted one and ends; folders that did not move end the start with the words; else on.
@(test)
the_start_follows_the_adoption :: proc(t: ^testing.T) {
	@(static) launched: string
	@(static) launch_works: bool
	launch :: proc(exe: string, args: []string) -> bool {
		launched = exe
		return launch_works
	}

	relaunch :: proc(o: setup.Setup_Options) -> setup.Adoption {
		return {earlier = "Opencode Native", name = "Tower", folders = .Done, install = .Done, relaunch = "/x/Tower/tower", news = true}
	}
	launch_works = true
	_, next := tower_adopt_earlier(relaunch, launch)
	testing.expect_value(t, next, Adopt_Next.Relaunched)
	testing.expect_value(t, launched, "/x/Tower/tower")
	launch_works = false
	_, next = tower_adopt_earlier(relaunch, launch)
	testing.expect_value(t, next, Adopt_Next.Go)   // (the adopted copy did not start: this one runs on)

	launched = ""
	stop :: proc(o: setup.Setup_Options) -> setup.Adoption {
		return {earlier = "Opencode Native", name = "Tower", folders = .Running, install = .Running, stop = true, news = true}
	}
	_, next = tower_adopt_earlier(stop, launch)
	testing.expect_value(t, next, Adopt_Next.Stop)
	testing.expect_value(t, launched, "")
	words, bad := setup.adoption_words(stop({}))
	testing.expect(t, bad && strings.contains(words, "Opencode Native"), words)

	@(static) options_named: bool
	nothing :: proc(o: setup.Setup_Options) -> setup.Adoption {
		options_named = len(o.earlier) == 1 && o.program_folder == APP_FOLDER
		return {}
	}
	_, next = tower_adopt_earlier(nothing, launch)
	testing.expect_value(t, next, Adopt_Next.Go)
	testing.expect(t, options_named, "the adoption is given the earlier identity and Tower's folder")
	testing.expect_value(t, launched, "")
}
