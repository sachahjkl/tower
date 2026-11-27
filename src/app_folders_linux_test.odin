#+build linux
package tower

import "core:fmt"
import "core:os"
import "core:testing"
import setup "gt:setup"

// The person's files of the earlier identity (~/.config/FromentSoftware/OpencodeNative, the logs in ~/.local/state/
// FromentSoftware/OpencodeNative) move once into Tower's folder by the toolkit's adoption, and the program reads them
// there; a folder of Tower's that is already there is never overwritten, and the result says so once; an install goes to ~/.local/opt/FromentSoftware/Tower. Every folder is the
// test's own: none of the machine's is read or written.
@(test)
the_folders_are_the_vendors :: proc(t: ^testing.T) {
	tmp, _ := os.temp_dir(context.temp_allocator)
	root := pjoin({tmp, fmt.tprintf("tower-folders-%d", os.get_pid())})
	defer os.remove_all(root)
	NAMES :: [?]string{"HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME", "XDG_CACHE_HOME"}
	saved: [len(NAMES)]struct { value: string, had: bool }
	for name, i in NAMES {
		saved[i].value, saved[i].had = os.lookup_env(name, context.temp_allocator)
		dir := pjoin({root, name})
		testing.expect(t, os.make_directory_all(dir) == nil, dir)
		_ = os.set_env(name, dir)
	}
	defer for name, i in NAMES {
		if saved[i].had { _ = os.set_env(name, saved[i].value) } else { _ = os.unset_env(name) }
	}

	old_config := pjoin({root, "XDG_CONFIG_HOME", "FromentSoftware", "OpencodeNative"})
	old_logs := pjoin({root, "XDG_STATE_HOME", "FromentSoftware", "OpencodeNative", "logs"})
	testing.expect(t, os.make_directory_all(old_config) == nil && os.make_directory_all(old_logs) == nil)
	testing.expect(t, os.write_entire_file(pjoin({old_config, "servers.txt"}), "s = 1\n") == nil)
	testing.expect(t, os.write_entire_file(pjoin({old_config, "pins.txt"}), "p\n") == nil)
	// (a cache folder of Tower's already there: it stays, and the earlier one is left beside it)
	old_cache := pjoin({root, "XDG_CACHE_HOME", "FromentSoftware", "OpencodeNative"})
	new_cache := pjoin({root, "XDG_CACHE_HOME", "FromentSoftware", "Tower"})
	testing.expect(t, os.make_directory_all(old_cache) == nil && os.make_directory_all(new_cache) == nil)

	// (the toolkit's adoption itself: no earlier install here, so nothing installs and nothing starts)
	launch :: proc(exe: string, args: []string) -> bool { panic("nothing to start: this copy is no earlier install's") }
	a, next := tower_adopt_earlier(launch = launch)
	testing.expect_value(t, next, Adopt_Next.Go)
	testing.expect_value(t, a.folders, setup.Adopt_Outcome.Kept_Both)
	testing.expect(t, a.news, "said once")
	setup.adoption_destroy(&a)
	testing.expect_value(t, config_dir(), pjoin({root, "XDG_CONFIG_HOME", "FromentSoftware", "Tower"}))
	data, err := os.read_entire_file(servers_path(), context.temp_allocator)
	testing.expect(t, err == nil && string(data) == "s = 1\n", "the servers came along")
	testing.expect(t, os.exists(pjoin({config_dir(), "pins.txt"})), "the pins came along")
	testing.expect(t, os.is_dir(pjoin({root, "XDG_STATE_HOME", "FromentSoftware", "Tower", "logs"})), "the logs came along")
	testing.expect(t, !os.exists(old_config), "the old folder is gone")
	testing.expect(t, os.is_dir(old_cache), "a folder of Tower's already there is not overwritten")

	b, again := tower_adopt_earlier(launch = launch)   // (the second start: nothing left to move, nothing said)
	testing.expect_value(t, again, Adopt_Next.Go)
	testing.expect(t, !b.news, "said once only")
	setup.adoption_destroy(&b)
	testing.expect(t, os.exists(servers_path()), "the moved settings stay")

	f := setup.facts(setup_options())
	testing.expect_value(t, f.dir, pjoin({root, "HOME", ".local", "opt", "FromentSoftware", "Tower"}))
	testing.expect_value(t, f.state, setup.State.Not_Installed)
}
