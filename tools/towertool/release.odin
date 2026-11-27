package towertool

// What the release workflow does, as commands of this tool (.github/workflows/release.yml):
//   release dist <tag>             (after build release, on each system) the tag must be APP_VERSION's (vX.Y.Z, or vX.Y.Z-beta.N for
//                                  a beta); the release files of this system in build/dist (package), and the signed update
//                                  manifests of its channels: a beta goes to the beta channel, a release to both ($UPDATE_SIGNING_KEY);
//                                  in build/dist/earlier the earlier feed: the same program and manifests as Opencode Native's
//   release publish <tag> <folder> (with gh, GH_TOKEN and GH_REPO) the files of every system in <folder>: their SHA256SUMS.txt, the
//                                  GitHub release (made from the CHANGELOG's section, NOTES.md, when it does not exist yet; its
//                                  files replaced when it does), and the beta channel's fixed address (the release channel-beta);
//                                  then <folder>/earlier the same way in sachahjkl/opencode_native ($EARLIER_GH_TOKEN)

import "core:crypto/sha2"
import "core:encoding/hex"
import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"
import cli "gt:cli"
import update "gt:update"
import tower_update "../../src/update"
import toolbox "gt:toolbox"

run_release :: proc(args: []string) -> cli.Exit {
	switch {
	case len(args) == 2 && args[0] == "dist":    return release_dist(args[1])
	case len(args) == 3 && args[0] == "publish": return release_publish(args[1], args[2])
	}
	fmt.eprintln("release dist <tag> | publish <tag> <folder>")
	return .Usage
}

// The version of a tag (v0.20.0, v0.20.0-beta.1: 0.20.0), and whether it is a beta.
tag_version :: proc(tag: string) -> (version: string, beta: bool) {
	v := strings.trim_prefix(tag, "v")
	if i := strings.index(v, "-beta"); i >= 0 { return v[:i], true }
	return v, false
}

@(private = "file")
release_dist :: proc(tag: string) -> cli.Exit {
	version, beta := tag_version(tag)
	source := toolbox.project_version(TOWER_PROJECT)
	found := source != ""
	if !found || source != version { fmt.eprintfln("release: tag %s does not match APP_VERSION %s (%s)", tag, source, SETUP_FILE); return .Failed }
	if run_package({version}) != .Done { return .Failed }
	file := fmt.tprintf("%s/%s", DIST_DIR, update.expected_file_name(tower_update.PRODUCT, version, update.PLATFORM, context.temp_allocator))
	if why := release_feeds(file, version, beta, DIST_DIR); why != "" { fmt.eprintfln("release: %s", why); return .Failed }
	return .Done
}

// The folder of the earlier feed in a release's files: published to tower_update.EARLIER_REPOSITORY, apart from Tower's
// own, whose manifests have the same names.
EARLIER_DIST :: "earlier"

// The signed manifests of the program (Tower's file of this release, in dist) on its channels: Tower's own in dist, and
// the earlier feed in dist/EARLIER_DIST, the program under Opencode Native's file name with that product's manifests, so
// every copy of Opencode Native updates to Tower (toolbox.update_earlier). A beta goes to the beta channel, a release to
// both. why: "" when all is written.
release_feeds :: proc(program, version: string, beta: bool, dist: string) -> (why: string) {
	channels := beta ? []string{"beta"} : []string{"stable", "beta"}
	for c in channels {
		out := fmt.tprintf("%s/%s", dist, update.manifest_name(update.PLATFORM, c, context.temp_allocator))
		if w := toolbox.update_manifest(tower_update.PRODUCT, program, version, c, out); w != "" { return fmt.tprintf("the %s manifest could not be signed: %s", c, w) }
		earlier := fmt.tprintf("%s/%s", dist, EARLIER_DIST)
		if w := toolbox.update_earlier(tower_update.PRODUCT, tower_update.EARLIER_PRODUCT, program, version, tower_update.EARLIER_LAST_VERSION, c, earlier); w != "" {
			return fmt.tprintf("the earlier feed's %s manifest could not be written: %s", c, w)
		}
	}
	return ""
}

NOT_THEIRS_NOTE :: "\n---\n\nAn independent project: not built by the OpenCode team, and not affiliated with them.\n"
BETA_RELEASE    :: "channel-beta"

@(private = "file")
release_publish :: proc(tag, folder: string) -> cli.Exit {
	version, beta := tag_version(tag)
	entries, err := os.read_all_directory_by_path(folder, context.temp_allocator)
	if err != nil { fmt.eprintfln("release: cannot read %s", folder); return .Failed }
	programs := make([dynamic]string, context.temp_allocator)   // <update name>-*: the files of the release
	manifests := make([dynamic]string, context.temp_allocator)  // update-*: their signed manifests
	for e in entries {
		if strings.has_prefix(e.name, tower_update.UPDATE_NAME + "-") { append(&programs, e.name) }
		if strings.has_prefix(e.name, "update-") { append(&manifests, e.name) }
	}
	slice.sort(programs[:])
	slice.sort(manifests[:])

	sums := strings.builder_make(context.temp_allocator)
	for name in programs {
		data, rerr := os.read_entire_file(fmt.tprintf("%s/%s", folder, name), context.temp_allocator)
		if rerr != nil { fmt.eprintfln("release: cannot read %s", name); return .Failed }
		ctx: sha2.Context_256
		sha2.init_256(&ctx)
		sha2.update(&ctx, data)
		digest: [sha2.DIGEST_SIZE_256]byte
		sha2.final(&ctx, digest[:])
		fmt.sbprintf(&sums, "%s  %s\n", string(hex.encode(digest[:], context.temp_allocator)), name)
	}
	if os.write_entire_file(fmt.tprintf("%s/SHA256SUMS.txt", folder), strings.to_string(sums)) != nil { return .Failed }
	fmt.print(strings.to_string(sums))

	// (the licences of what the programs hold, beside them: the Windows program is one file, with no archive to carry them)
	if os.copy_file(fmt.tprintf("%s/%s", folder, toolbox.NOTICES_FILE), toolbox.NOTICES_FILE) != nil { fmt.eprintfln("release: no %s", toolbox.NOTICES_FILE); return .Failed }
	files := make([dynamic]string, context.temp_allocator)
	append(&files, ..programs[:])
	append(&files, "SHA256SUMS.txt", toolbox.NOTICES_FILE)
	append(&files, ..manifests[:])
	in_folder := toolbox.Run_Options{dir = folder, echo = true}
	if _, code := toolbox.capture({"gh", "release", "view", tag}); code == 0 {
		cmd := make([dynamic]string, context.temp_allocator)
		append(&cmd, "gh", "release", "upload", tag)
		append(&cmd, ..files[:])
		append(&cmd, "--clobber")
		if !toolbox.run(cmd[:], in_folder) { return .Failed }
	} else {
		notes := fmt.tprintf("%s/NOTES.md", folder)
		text := read_text(notes)
		if os.write_entire_file(notes, strings.concatenate({text, NOT_THEIRS_NOTE}, context.temp_allocator)) != nil { return .Failed }
		cmd := make([dynamic]string, context.temp_allocator)
		append(&cmd, "gh", "release", "create", tag)
		append(&cmd, ..files[:])
		if beta { append(&cmd, "--prerelease") }
		append(&cmd, "--title", fmt.tprintf("Tower %s", version), "--notes-file", "NOTES.md")
		if !toolbox.run(cmd[:], in_folder) { return .Failed }
	}

	// the beta channel's fixed address: the programs and their beta manifests
	beta_files := make([dynamic]string, context.temp_allocator)
	for name in programs { if !strings.has_suffix(name, ".tar.gz") { append(&beta_files, name) } }
	for name in manifests { if strings.contains(name, "-beta.json") { append(&beta_files, name) } }
	if _, code := toolbox.capture({"gh", "release", "view", BETA_RELEASE}); code != 0 {
		if !run("gh", "release", "create", BETA_RELEASE, "--prerelease", "--title", "Beta channel", "--notes", "What the beta channel of the updater reads.") { return .Failed }
	}
	cmd := make([dynamic]string, context.temp_allocator)
	append(&cmd, "gh", "release", "upload", BETA_RELEASE)
	append(&cmd, ..beta_files[:])
	append(&cmd, "--clobber")
	if !toolbox.run(cmd[:], in_folder) { return .Failed }
	return toolbox.ended(release_publish_earlier(tag, fmt.tprintf("%s/%s", folder, EARLIER_DIST), beta))
}

// The token of the earlier feed's repository (a secret of the release workflow): the workflow's own token reaches only
// this repository.
EARLIER_TOKEN_ENV :: "EARLIER_GH_TOKEN"

// The earlier feed in tower_update.EARLIER_REPOSITORY: the release of the tag (the latest, which the stable channel of
// Opencode Native reads) and its channel-beta, each with the program under the earlier name and its manifests.
// The default branch of the earlier repository, where its release tags are made.
@(private = "file")
EARLIER_BRANCH :: "master"

@(private = "file")
release_publish_earlier :: proc(tag, folder: string, beta: bool) -> bool {
	entries, err := os.read_all_directory_by_path(folder, context.temp_allocator)
	if err != nil { fmt.eprintfln("release: no earlier feed in %s", folder); return false }
	token := os.get_env(EARLIER_TOKEN_ENV, context.temp_allocator)
	if token == "" { fmt.eprintfln("release: no %s: the earlier feed is not published", EARLIER_TOKEN_ENV); return false }
	env := toolbox.env_with({"GH_TOKEN", "GH_REPO"}, fmt.tprintf("GH_TOKEN=%s", token), "GH_REPO=" + tower_update.EARLIER_REPOSITORY)
	o := toolbox.Run_Options{dir = folder, env = env, echo = true}
	files, beta_files := make([dynamic]string, context.temp_allocator), make([dynamic]string, context.temp_allocator)
	for e in entries {
		append(&files, e.name)
		if !strings.has_prefix(e.name, "update-") || strings.contains(e.name, "-beta.json") { append(&beta_files, e.name) }
	}
	slice.sort(files[:])
	version, _ := tag_version(tag)
	notes := fmt.tprintf("Opencode Native is now Tower: this release brings Tower %s to the copies of Opencode Native, which then take their install and settings over. https://github.com/sachahjkl/tower", version)
	if !beta {
		cmd := make([dynamic]string, context.temp_allocator)
		if _, code := toolbox.capture({"gh", "release", "view", tag}, o); code == 0 {
			append(&cmd, "gh", "release", "upload", tag)
			append(&cmd, ..files[:])
			append(&cmd, "--clobber")
		} else {
			append(&cmd, "gh", "release", "create", tag)
			append(&cmd, ..files[:])
			// (--target: run inside Tower's checkout, gh sees Tower's tag of the same name and refuses to make the other repo's)
			append(&cmd, "--target", EARLIER_BRANCH, "--title", fmt.tprintf("Tower %s (for Opencode Native)", version), "--notes", notes)
		}
		if !toolbox.run(cmd[:], o) { return false }
	}
	if _, code := toolbox.capture({"gh", "release", "view", BETA_RELEASE}, o); code != 0 {
		if !toolbox.run({"gh", "release", "create", BETA_RELEASE, "--target", EARLIER_BRANCH, "--prerelease", "--title", "Beta channel", "--notes", "What the beta channel of Opencode Native's updater reads."}, o) { return false }
	}
	cmd := make([dynamic]string, context.temp_allocator)
	append(&cmd, "gh", "release", "upload", BETA_RELEASE)
	append(&cmd, ..beta_files[:])
	append(&cmd, "--clobber")
	return toolbox.run(cmd[:], o)
}
