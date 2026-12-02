package towertool

// Sharded headless test runner for `src/` (package `tower`): compiles `build/test_src[.exe]` once
// with `-build-mode:test -define:ODIN_TEST_THREADS=1` and runs its `@(test)` procedures in parallel
// across isolated child processes (each with its own config/cache/temp directory so tests never
// race on `ui` globals, `servers.txt`, or temp folders).

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
@(require) import base "gt:base"
import tk_process "gt:process"
import toolbox "gt:toolbox"

Shard_Options :: struct {
	shard_index: int,    // 1-based shard index (0: run all tests)
	shard_total: int,    // total shards (0 or 1: run all tests)
	jobs:        int,    // parallel local worker processes (0: auto)
	exe:         string, // prebuilt test_src executable ("": compile it first)
}

// Parse `K/N` (1-based) into (shard_index, shard_total).
parse_shard_spec :: proc(spec: string) -> (idx, total: int, ok: bool) {
	slash := strings.index_byte(spec, '/')
	if slash <= 0 || slash + 1 >= len(spec) { return }
	i, iok := strconv.parse_int(spec[:slash])
	n, nok := strconv.parse_int(spec[slash + 1:])
	if !iok || !nok || n < 1 || i < 1 || i > n { return }
	return i, n, true
}

// Scan `dir` for every `@(test)` procedure that compiles on this OS (matching `_<os>.odin`
// suffixes and `#+build` tags) and return their sorted `tower.<name>` selectors for `-tests:`.
discover_src_tests :: proc(dir: string, allocator := context.temp_allocator) -> []string {
	entries, err := os.read_all_directory_by_path(dir, context.temp_allocator)
	if err != nil { return nil }
	names := make([dynamic]string, allocator)
	for e in entries {
		if e.type == .Directory || !strings.has_suffix(e.name, ".odin") { continue }
		if !filename_matches_os(e.name) { continue }
		data, rerr := os.read_entire_file(e.fullpath, context.temp_allocator)
		if rerr != nil { continue }
		text := string(data)
		if !file_matches_os(text) { continue }
		saw_test := false
		for raw in strings.split_lines_iterator(&text) {
			line := strings.trim_space(raw)
			if line == "" || strings.has_prefix(line, "//") { continue }
			if strings.has_prefix(line, "@(test)") {
				saw_test = true
				rest := strings.trim_space(line[len("@(test)"):])
				if rest == "" { continue }
				line = rest
			}
			if saw_test {
				if idx := strings.index(line, "::"); idx > 0 && strings.contains(line[idx:], "proc") {
					ident := strings.trim_space(line[:idx])
					if ident != "" { append(&names, fmt.tprintf("tower.%s", ident)) }
					saw_test = false
				} else if !strings.has_prefix(line, "@") {
					saw_test = false
				}
			}
		}
	}
	slice.sort(names[:])
	return names[:]
}

@(private = "file")
filename_matches_os :: proc(name: string) -> bool {
	if strings.has_suffix(name, "_linux.odin") || strings.has_suffix(name, "_linux_test.odin") { return ODIN_OS == .Linux }
	if strings.has_suffix(name, "_windows.odin") || strings.has_suffix(name, "_windows_test.odin") { return ODIN_OS == .Windows }
	if strings.has_suffix(name, "_darwin.odin") || strings.has_suffix(name, "_darwin_test.odin") { return ODIN_OS == .Darwin }
	if strings.has_suffix(name, "_other.odin") || strings.has_suffix(name, "_other_test.odin") { return ODIN_OS != .Windows }
	return true
}

@(private = "file")
file_matches_os :: proc(text: string) -> bool {
	rest := text
	for raw in strings.split_lines_iterator(&rest) {
		line := strings.trim_space(raw)
		if line == "" || strings.has_prefix(line, "//") { continue }
		if !strings.has_prefix(line, "#+build ") { return true }
		tag := strings.trim_space(line[len("#+build "):])
		switch tag {
		case "linux":    return ODIN_OS == .Linux
		case "!linux":   return ODIN_OS != .Linux
		case "windows":  return ODIN_OS == .Windows
		case "!windows": return ODIN_OS != .Windows
		case "darwin":   return ODIN_OS == .Darwin
		case "!darwin":  return ODIN_OS != .Darwin
		}
		return true
	}
	return true
}

// Compile `build/test_src[.exe]` once (used by both local sharded runs and CI `--build-only`).
build_src_test_exe :: proc(o: toolbox.Build_Options) -> (exe: string, ok: bool) {
	if !toolbox.build_native(o.project) { return "", false }
	if o.prepare != nil && !o.prepare(o.project) { return "", false }
	_ = os.make_directory_all("build")
	exe = fmt.tprintf("build/test_src%s", toolbox.EXE_SUFFIX)
	extra := []string{
		"-build-mode:test",
		"-define:TOOLKIT_BLOCKING_CHECK=true",
		"-define:ODIN_TEST_THREADS=1",
		"-define:ODIN_TEST_LOG_STATE_CHANGES=true",
		fmt.tprintf("-out:%s", exe),
	}
	if !toolbox.run(toolbox.odin_command(o.project, "build", "src", extra), {echo = true}) { return "", false }
	return exe, true
}

// Compile (unless `opts.exe` is provided) and run all discovered `src/` tests (or shard K/N) across
// parallel isolated child processes.
test_src_sharded :: proc(o: toolbox.Build_Options, opts: Shard_Options = {}) -> bool {
	prebuilt := opts.exe != ""
	exe := opts.exe
	if !prebuilt {
		built, ok := build_src_test_exe(o)
		if !ok { return false }
		exe = built
	} else if !os.exists(exe) {
		fmt.eprintfln("test_src_sharded: %s does not exist", exe)
		return false
	}

	all_tests := discover_src_tests("src")
	if len(all_tests) == 0 {
		fmt.eprintln("test_src_sharded: no @(test) procedures found in src/")
		return false
	}

	// Filter to the requested shard K/N when sharding across CI runners.
	tests := all_tests
	if opts.shard_total > 1 {
		picked := make([dynamic]string, 0, len(all_tests) / opts.shard_total + 1, context.temp_allocator)
		for name, k in all_tests {
			if k % opts.shard_total == opts.shard_index - 1 { append(&picked, name) }
		}
		tests = picked[:]
	}
	if len(tests) == 0 { return true }

	jobs := opts.jobs
	if jobs <= 0 {
		jobs = clamp(os.get_processor_core_count(), 1, 4)
		if env_s := strings.trim_space(os.get_env("TOWER_TEST_SHARDS", context.temp_allocator)); env_s != "" {
			if parsed, ok := strconv.parse_int(env_s); ok && parsed >= 1 { jobs = parsed }
		}
	}
	if len(tests) < 8 { jobs = 1 }
	if jobs > len(tests) { jobs = len(tests) }

	Worker :: struct {
		proc_handle: os.Process,
		log_file:    ^os.File,
		log_path:    string,
		sandbox_dir: string,
		count:       int,
		started:     bool,
	}
	runs := make([]Worker, jobs, context.temp_allocator)
	began := time.tick_now()
	if opts.shard_total > 1 {
		fmt.printfln("> running shard %d/%d (%d of %d src tests) across %d workers (%s)", opts.shard_index, opts.shard_total, len(tests), len(all_tests), jobs, exe)
	} else {
		fmt.printfln("> running %d src tests across %d workers (%s)", len(tests), jobs, exe)
	}

	_ = os.make_directory_all("build")
	abs_build, _ := os.get_absolute_path("build", context.temp_allocator)
	when ODIN_OS == .Linux {
		lvp := ""
		given, _ := os.lookup_env("VK_DRIVER_FILES", context.temp_allocator)
		if !strings.contains(given, "lvp_icd") {
			if found_lvp, ok := base.software_vulkan_driver(); ok { lvp = found_lvp }
		}
	}

	for i in 0 ..< jobs {
		mine := make([dynamic]string, context.temp_allocator)
		for name, k in tests {
			if k % jobs == i { append(&mine, name) }
		}
		log_path := fmt.tprintf("build/test_src_worker_%d.log", i + 1)
		f, ferr := os.open(log_path, {.Write, .Create, .Trunc, .Inheritable})
		if ferr != nil {
			fmt.eprintfln("%s: %v", log_path, ferr)
			return false
		}
		sandbox, _ := filepath.join({abs_build, fmt.tprintf("test_worker_%d", i + 1)}, context.temp_allocator)
		_ = os.remove_all(sandbox)
		env: []string
		when ODIN_OS == .Linux {
			cache_dir, _ := filepath.join({sandbox, "cache"}, context.temp_allocator)
			config_dir, _ := filepath.join({sandbox, "config"}, context.temp_allocator)
			data_dir, _ := filepath.join({sandbox, "data"}, context.temp_allocator)
			state_dir, _ := filepath.join({sandbox, "state"}, context.temp_allocator)
			tmp_dir, _ := filepath.join({sandbox, "tmp"}, context.temp_allocator)
			for d in ([]string{cache_dir, config_dir, data_dir, state_dir, tmp_dir}) { _ = os.make_directory_all(d) }
			if lvp != "" {
				env = toolbox.env_with(
					{"VK_ICD_FILENAMES", "XDG_CACHE_HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME", "TMPDIR"},
					fmt.tprintf("VK_DRIVER_FILES=%s", lvp),
					fmt.tprintf("XDG_CACHE_HOME=%s", cache_dir),
					fmt.tprintf("XDG_CONFIG_HOME=%s", config_dir),
					fmt.tprintf("XDG_DATA_HOME=%s", data_dir),
					fmt.tprintf("XDG_STATE_HOME=%s", state_dir),
					fmt.tprintf("TMPDIR=%s", tmp_dir),
				)
			} else {
				env = toolbox.env_with(
					{"XDG_CACHE_HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME", "TMPDIR"},
					fmt.tprintf("XDG_CACHE_HOME=%s", cache_dir),
					fmt.tprintf("XDG_CONFIG_HOME=%s", config_dir),
					fmt.tprintf("XDG_DATA_HOME=%s", data_dir),
					fmt.tprintf("XDG_STATE_HOME=%s", state_dir),
					fmt.tprintf("TMPDIR=%s", tmp_dir),
				)
			}
		} else when ODIN_OS == .Windows {
			roaming_dir, _ := filepath.join({sandbox, "roaming"}, context.temp_allocator)
			local_dir, _ := filepath.join({sandbox, "local"}, context.temp_allocator)
			tmp_dir, _ := filepath.join({sandbox, "tmp"}, context.temp_allocator)
			for d in ([]string{roaming_dir, local_dir, tmp_dir}) { _ = os.make_directory_all(d) }
			env = toolbox.env_with(
				{"APPDATA", "LOCALAPPDATA", "TEMP", "TMP"},
				fmt.tprintf("APPDATA=%s", roaming_dir),
				fmt.tprintf("LOCALAPPDATA=%s", local_dir),
				fmt.tprintf("TEMP=%s", tmp_dir),
				fmt.tprintf("TMP=%s", tmp_dir),
			)
		}
		cmd := []string{exe, fmt.tprintf("-tests:%s", strings.join(mine[:], ",", context.temp_allocator))}
		desc := os.Process_Desc{command = cmd, env = env, stdout = f, stderr = f}
		ph, perr := tk_process.start(desc)
		if perr != nil {
			os.close(f)
			fmt.eprintfln("worker %d/%d cannot start: %v", i + 1, jobs, perr)
			return false
		}
		runs[i] = {proc_handle = ph, log_file = f, log_path = log_path, sandbox_dir = sandbox, count = len(mine), started = true}
	}

	all_ok := true
	for i in 0 ..< jobs {
		r := &runs[i]
		if !r.started { all_ok = false; continue }
		state, werr := os.process_wait(r.proc_handle, os.TIMEOUT_INFINITE)
		os.close(r.log_file)
		data, _ := os.read_entire_file(r.log_path, context.temp_allocator)
		text := string(data)
		missing := strings.contains(text, "No test found for the name")
		ok := werr == nil && toolbox.succeeded(state) && !missing
		if ok {
			fmt.printfln("  worker %d/%d (%d tests): ok", i + 1, jobs, r.count)
			_ = os.remove(r.log_path)
			_ = os.remove_all(r.sandbox_dir)
		} else {
			all_ok = false
			fmt.eprintfln("  worker %d/%d (%d tests): FAILED (exit %d)\n%s", i + 1, jobs, r.count, toolbox.exit_code(state), text)
		}
	}
	if all_ok {
		if !prebuilt { _ = os.remove(exe) }
		fmt.printfln("all %d src tests passed across %d workers in %.1fs", len(tests), jobs, time.duration_seconds(time.tick_since(began)))
	}
	return all_ok
}
