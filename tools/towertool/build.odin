package towertool

// The program's build, test and check are the toolkit's (toolbox.build_commands, src/md/infrastructure/build-commands.md
// of the toolkit); this file gives what is Tower's own: the Rust library, built before any odin command of the program
// (prepare), and the check of that Rust. The crates are pinned by native/Cargo.lock (--locked). The terminal's emulation,
// libghostty-vt, is the toolkit's (Feature.Vt): its build_native fetches it prebuilt into the toolkit's build/native.

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import cli "gt:cli"
import tk_changelog "gt:changelog"
import toolbox "gt:toolbox"

EXE         :: toolbox.EXE_SUFFIX
GT_DEFAULT  :: toolbox.TOOLKIT_DEFAULT
OUT_DEFAULT :: "build/tower" + EXE

NATIVE_DIR :: "native"
GT_NATIVE_DIR :: GT_DEFAULT + "/native"   // the toolkit's crates tower_native takes by path (gt_mermaid)
NATIVE_OUT :: "build/native"
SETUP_FILE :: "src/setup.odin"
// (not native/target: that one is cargo's own default, and a stale copy of the library has no place beside the crates)
RUST_TEST_DIR :: "../../build/native/test"

when ODIN_OS == .Windows {
	NATIVE_LIB           :: NATIVE_OUT + "/tower_native.lib"
	NATIVE_TARGET        :: "x86_64-pc-windows-msvc"
	NATIVE_BUILT_RELEASE :: NATIVE_OUT + "/target/" + NATIVE_TARGET + "/release/tower_native.lib"
	NATIVE_BUILT_DIST    :: NATIVE_OUT + "/target/" + NATIVE_TARGET + "/dist/tower_native.lib"
	// (the toolkit's build_native puts it there, Feature.Vt)
	VT_LIB               :: "build/native/ghostty-vt-static.lib"
} else {
	NATIVE_LIB           :: NATIVE_OUT + "/libtower_native.a"
	NATIVE_TARGET        :: ""
	NATIVE_BUILT_RELEASE :: NATIVE_OUT + "/target/release/libtower_native.a"
	NATIVE_BUILT_DIST    :: NATIVE_OUT + "/target/dist/libtower_native.a"
}

// The tests: the program's take the toolkit's one test session (one at a time, sharded across processes by test_src_sharded);
// the tool's link nothing of the program.
@(rodata) TOWER_TESTS := [?]toolbox.Test_Package{{path = "src", one_thread = true}, {path = "src/update"}, {path = TOWER_TOOL}}
@(rodata) TOWER_FAST_TESTS := [?]toolbox.Test_Package{{path = "src/update"}, {path = TOWER_TOOL}}
@(rodata) TOWER_CHECKS := [?]toolbox.Build_Check{check_rust}
TOWER_TOOL :: "tools/towertool"
// (a variable, as TOWER_PROJECT is: a constant's slice would live on the stack of build_options)
TOWER_I18N := toolbox.I18n_Catalogues{dirs = {"src"}, folder = "i18n"}

// What the toolkit's build, test and check get: GT=<folder> another toolkit (the toolkit reads it), OUT=<file> the
// program elsewhere. Dev is the build with no word: every check, every try and every picture runs one, in a second.
// Fresh: a build never writes the program that runs (Windows refuses it); the check's release build takes its place.
build_options :: proc() -> toolbox.Build_Options {
	p := TOWER_PROJECT
	if out := os.get_env("OUT", context.temp_allocator); out != "" { p.program = out }
	return {
		project = p, changelog_command = tk_changelog.command(p), tests = TOWER_TESTS[:], tool = TOWER_TOOL,
		catalogues = TOWER_I18N, notices = true, prepare = prepare_native, checks = TOWER_CHECKS[:],
		iterate = .Dev, fresh = true, pinned_odin = true,
	}
}

fast_test_options :: proc() -> toolbox.Build_Options {
	o := build_options()
	o.tests = TOWER_FAST_TESTS[:]
	return o
}

run_test :: proc(args: []string) -> cli.Exit {
	opts: Shard_Options
	build_only := false
	names := ""
	for a in args {
		if strings.has_prefix(a, "--shard=") {
			idx, total, ok := parse_shard_spec(a[len("--shard="):])
			if !ok { fmt.eprintfln("test: invalid shard %q (expected K/N)", a); return .Usage }
			opts.shard_index, opts.shard_total = idx, total
		} else if strings.has_prefix(a, "--exe=") {
			opts.exe = a[len("--exe="):]
		} else if strings.has_prefix(a, "--jobs=") {
			j, ok := strconv.parse_int(a[len("--jobs="):])
			if !ok || j < 1 { fmt.eprintfln("test: invalid jobs %q", a); return .Usage }
			opts.jobs = j
		} else if a == "--build-only" {
			build_only = true
		} else if !strings.has_prefix(a, "-") && names == "" {
			names = a
		} else {
			fmt.eprintfln("test: what is %s?", a)
			return .Usage
		}
	}
	if build_only {
		if _, ok := build_src_test_exe(build_options()); !ok { return .Failed }
		return toolbox.ended(toolbox.program_test(fast_test_options()))
	}
	if names != "" { return toolbox.ended(toolbox.program_test(build_options(), names)) }
	if opts.shard_total > 1 { return toolbox.ended(test_src_sharded(build_options(), opts)) }
	if !test_src_sharded(build_options(), opts) { return .Failed }
	return toolbox.ended(toolbox.program_test(fast_test_options()))
}

run_check :: proc(args: []string) -> cli.Exit {
	if len(args) > 0 { fmt.eprintln("check"); return .Usage }
	if !toolbox.program_check(fast_test_options()) { return .Failed }
	return toolbox.ended(test_src_sharded(build_options()))
}

// build --force: the Rust library built again, whatever its stamp says.
// build release: uses Cargo's [profile.dist] (fat LTO, codegen-units=1); dev/debug/tests use fast [profile.release].
@(private = "file")
force_native: bool
@(private = "file")
dist_native: bool

// The toolkit's build with --force, which is this program's alone.
run_build :: proc(args: []string) -> cli.Exit {
	release, debug := false, false
	for a in args {
		switch a {
		case "dev":     // (the build with no word, Build_Options.iterate)
		case "release": release = true
		case "debug":   debug = true
		case "--force": force_native = true
		case:
			fmt.eprintfln("build: what is %s?", a)
			return .Usage
		}
	}
	if release && debug { fmt.eprintln("build: release or debug, not both"); return .Usage }
	dist_native = release
	return toolbox.ended(toolbox.program_build(build_options(), release, debug))
}

// Every file under `dir`.
files_under :: proc(dir: string, out: ^[dynamic]string) {
	entries, err := os.read_all_directory_by_path(dir, context.temp_allocator)
	if err != nil { return }
	for e in entries {
		if e.type == .Directory { files_under(e.fullpath, out); continue }
		append(out, e.fullpath)
	}
}

// What every odin command of the program links of its own: the Rust library. The toolkit's build_native ran before it and
// put libghostty-vt in the toolkit's build/native. On Windows, strips the compiler_builtins members of tower_native.lib that
// libghostty-vt's compiler_rt also defines (coff_dedup.odin: /FORCE:MULTIPLE, which Feature.Vt adds, does not cover them)
// and places WARP 1.0.22 beside the build/test executables in build/ so software offscreen tests run Shader Model 6.9.
@(private = "file")
prepare_native :: proc(p: toolbox.Project) -> bool {
	if !build_native(force_native, dist_native) { return false }
	when ODIN_OS == .Windows {
		if !dedup_compiler_builtins(NATIVE_LIB, fmt.tprintf("%s/%s", toolbox.toolkit_dir(p), VT_LIB)) { return false }
		warp_src := fmt.tprintf("%s/build/d3d10warp.dll", toolbox.toolkit_dir(p))
		warp_dst := toolbox.BUILD_DIR + "/d3d10warp.dll"
		if os.exists(warp_src) && !os.exists(warp_dst) {
			_ = make_folder(toolbox.BUILD_DIR)
			_ = os.copy_file(warp_dst, warp_src)
		}
	}
	return true
}

// Fast debug cargo test (no fat LTO): keeps `towertool check` fast.
@(private = "file")
check_rust :: proc(p: toolbox.Project) -> bool {
	return toolbox.run({"cargo", "test", "--locked", "--target-dir", RUST_TEST_DIR}, {dir = "native/tower_native", echo = true})
}

// What the Rust library is made of. (Not native/target, which cargo test may leave there: only the crates' own folders.)
@(private = "file")
native_stamp :: proc() -> string {
	files := make([dynamic]string, context.temp_allocator)
	append(&files, NATIVE_DIR + "/Cargo.toml", NATIVE_DIR + "/Cargo.lock")
	// (its crates, and the toolkit's it takes by path: a new toolkit's gt_mermaid is a new library)
	for dir in ([]string{NATIVE_DIR, GT_NATIVE_DIR}) {
		entries, _ := os.read_all_directory_by_path(dir, context.temp_allocator)
		for e in entries {
			manifest := fmt.tprintf("%s/Cargo.toml", e.fullpath)
			if e.type != .Directory || !os.exists(manifest) { continue }
			append(&files, manifest)
			files_under(fmt.tprintf("%s/src", e.fullpath), &files)
		}
	}
	slice.sort(files[:])
	all := strings.builder_make(context.temp_allocator)
	for f in files { strings.write_string(&all, read_text(f)) }
	return toolbox.sha256_hex(transmute([]byte)strings.to_string(all), context.temp_allocator)
}

@(private = "file")
write_text :: proc(path, text: string) -> bool {
	if os.write_entire_file(path, transmute([]byte)text) == nil { return true }
	fmt.eprintfln("build: cannot write %s", path)
	return false
}

// Whether `got` (from build/native/STAMP) satisfies `hash` for the requested profile: a `dist` library
// already satisfies `release` (dev/tests), so switching from release to dev does not rebuild Cargo.
native_stamp_ok :: proc(got, hash: string, dist: bool) -> bool {
	trimmed := strings.trim_space(got)
	if dist { return trimmed == fmt.tprintf("%s dist", hash) }
	return trimmed == fmt.tprintf("%s release", hash) || trimmed == fmt.tprintf("%s dist", hash) || trimmed == hash
}

@(private = "file")
build_native :: proc(force, dist: bool) -> bool {
	// Nix builds towerNative in its own cached derivation and copies libtower_native.a into build/native/.
	if !force && os.get_env("TOWER_PREBUILT_NATIVE", context.temp_allocator) != "" && os.exists(NATIVE_LIB) {
		fmt.printfln("tower_native prebuilt in %s", NATIVE_OUT)
		return true
	}
	stamp_file := NATIVE_OUT + "/STAMP"
	hash := native_stamp()
	if !force && os.exists(NATIVE_LIB) && native_stamp_ok(read_text(stamp_file), hash, dist) {
		fmt.printfln("tower_native up to date in %s", NATIVE_OUT)
		return true
	}
	if !make_folder(NATIVE_OUT) { return false }
	target_dir := "../" + NATIVE_OUT + "/target"
	profile := dist ? "dist" : "release"
	built_path := dist ? NATIVE_BUILT_DIST : NATIVE_BUILT_RELEASE
	built := false
	when ODIN_OS == .Windows {
		// (the static C runtime, as Odin's programs link it: libwebp's C, compiled by the cc crate, otherwise asks for the
		// DLL's __imp_malloc and the like, which no Odin program links; the toolkit's tk build_native does the same)
		crt := "target." + NATIVE_TARGET + ".rustflags=['-C','target-feature=+crt-static']"
		built = toolbox.run({"cargo", "build", "--profile", profile, "--locked", "--target", NATIVE_TARGET, "--target-dir", target_dir, "--config", crt}, {dir = NATIVE_DIR, echo = true})
	} else {
		built = toolbox.run({"cargo", "build", "--profile", profile, "--locked", "--target-dir", target_dir}, {dir = NATIVE_DIR, echo = true})
	}
	if !built { return false }
	if os.copy_file(NATIVE_LIB, built_path) != nil { fmt.eprintfln("build: no %s", built_path); return false }
	if !write_text(stamp_file, fmt.tprintf("%s %s", hash, profile)) { return false }
	fmt.printfln("built %s (%s)", NATIVE_LIB, profile)
	return true
}

// The collection of the toolkit at `gt` (its packages are in its src folder).
gt_collection :: proc(gt: string) -> string { return fmt.tprintf("-collection:gt=%s/src", gt) }
