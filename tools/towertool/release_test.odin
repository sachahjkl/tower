package towertool

import "core:fmt"
import "core:os"
import "core:testing"
import signing "gt:signing"
import toolbox "gt:toolbox"
import update "gt:update"
import tower_update "../../src/update"

// (a seed of the test's own: the toolkit's public development seed, never the release's key)
@(private = "file")
TEST_SEED :: "Z3QtbGljZW5jZS1zYW1wbGUtZGV2LXNlZWQtMDAwMSE"

// A release writes Tower's own manifests and, beside them, the earlier feed: the same program under Opencode Native's
// file name, with that product's manifests, which a copy of Opencode Native verifies with its own context and key. A
// version that is not above Opencode Native's last is refused: no copy of it would take it.
@(test)
the_release_writes_both_feeds :: proc(t: ^testing.T) {
	tmp, _ := os.temp_dir(context.temp_allocator)
	dist := fmt.tprintf("%s/tower-feeds-%d", tmp, os.get_pid())
	defer os.remove_all(dist)
	testing.expect(t, os.make_directory_all(dist) == nil)
	saved, had := os.lookup_env(toolbox.UPDATE_KEY_ENV, context.temp_allocator)
	_ = os.set_env(toolbox.UPDATE_KEY_ENV, TEST_SEED)
	defer if had { _ = os.set_env(toolbox.UPDATE_KEY_ENV, saved) } else { _ = os.unset_env(toolbox.UPDATE_KEY_ENV) }

	VERSION :: "0.89.0"
	program := fmt.tprintf("%s/%s", dist, update.expected_file_name(tower_update.PRODUCT, VERSION, update.PLATFORM, context.temp_allocator))
	// (as long as a program must be for a manifest to name it)
	testing.expect(t, os.write_entire_file(program, make([]byte, update.MIN_BINARY, context.temp_allocator)) == nil)
	testing.expect_value(t, release_feeds(program, VERSION, false, dist), "")

	// (the products as the test's key signs them)
	seed, _ := signing.key_decode(TEST_SEED)
	key, _ := signing.public_key_of(seed[:], context.temp_allocator)
	own, earlier := tower_update.PRODUCT, tower_update.EARLIER_PRODUCT
	own.public_key, earlier.public_key = key, key
	for c in ([]string{"stable", "beta"}) {
		name := update.manifest_name(update.PLATFORM, c, context.temp_allocator)
		m, err := manifest_read(own, fmt.tprintf("%s/%s", dist, name), c)
		testing.expectf(t, err == .None && m.file == update.expected_file_name(own, VERSION, update.PLATFORM, context.temp_allocator), "Tower's %s manifest: %v %s", c, err, m.file)
		e, eerr := manifest_read(earlier, fmt.tprintf("%s/%s/%s", dist, EARLIER_DIST, name), c)
		file := update.expected_file_name(earlier, VERSION, update.PLATFORM, context.temp_allocator)
		testing.expectf(t, eerr == .None && e.file == file && e.version == VERSION, "the earlier %s manifest: %v %s", c, eerr, e.file)
		testing.expect(t, os.exists(fmt.tprintf("%s/%s/%s", dist, EARLIER_DIST, file)), "the program under the earlier name")
		_, cross := manifest_read(earlier, fmt.tprintf("%s/%s", dist, name), c)
		testing.expect(t, cross != .None, "Tower's manifest is not valid as Opencode Native's")
	}

	late := fmt.tprintf("%s/%s", dist, update.expected_file_name(tower_update.PRODUCT, tower_update.EARLIER_LAST_VERSION, update.PLATFORM, context.temp_allocator))
	testing.expect(t, os.write_entire_file(late, "\x7fELF") == nil)
	testing.expect(t, release_feeds(late, tower_update.EARLIER_LAST_VERSION, false, dist) != "", "a version not above Opencode Native's last")
}

@(private = "file")
manifest_read :: proc(p: update.Product, path, channel: string) -> (update.Manifest, update.Error) {
	data, e1 := os.read_entire_file(path, context.temp_allocator)
	sig, e2 := os.read_entire_file(fmt.tprintf("%s.sig", path), context.temp_allocator)
	if e1 != nil || e2 != nil { return {}, .Bad_Encoding }
	return update.verify(p, data, string(sig), {platform = update.PLATFORM, channel = channel}, context.temp_allocator)
}
