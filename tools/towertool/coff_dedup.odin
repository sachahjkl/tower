package towertool

// Windows static-library deduplication: both native/tower_native (Rust's compiler_builtins) and the
// toolkit's build/native/ghostty-vt-static.lib (Zig's bundled compiler_rt.obj) export weak LLVM compiler runtime
// builtins such as __floatuntidf. COFF has no ELF-style weak symbol merging (LLVM emulates weak
// linkage with .weak.<sym>.default.<alias> records), so radlink rejects the duplicate (Error 024)
// and MSVC link.exe aborts with fatal LNK1227 even under /FORCE:MULTIPLE.
//
// Zig bundles all of compiler_rt into one monolithic compiler_rt.obj that libghostty-vt requires
// (for __extendxftf2), while Rust splits compiler_builtins into per-builtin .rcgu.o members.
// Removing the compiler_builtins-* members from tower_native.lib whose exported builtin symbols
// already exist in ghostty-vt-static.lib leaves one clean compiler runtime for both radlink and
// MSVC link.exe. (Feature.Vt passes /FORCE:MULTIPLE too: it covers the strong duplicates, not these weak ones.)

import "core:encoding/endian"
import "core:fmt"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import toolbox "gt:toolbox"

Coff_Symbol :: struct {
	name:   string,
	member: string,
}

@(private = "file")
AR_MAGIC :: "!<arch>\n"
@(private = "file")
AR_HDR_SIZE :: 60

// Parse the First Linker Member and member names of a COFF/GNU ar archive.
// Strings in the returned slice alias `data`.
coff_archive_symbols :: proc(data: []byte, allocator := context.allocator) -> (syms: []Coff_Symbol, ok: bool) {
	if len(data) < len(AR_MAGIC) || string(data[:len(AR_MAGIC)]) != AR_MAGIC { return }

	first_lm: []byte
	has_first_lm := false
	longnames: []byte
	member_at := make(map[u32]string, 64, context.temp_allocator)

	pos := len(AR_MAGIC)
	for pos + AR_HDR_SIZE <= len(data) {
		if (pos & 1) != 0 {
			pos += 1
			if pos + AR_HDR_SIZE > len(data) { break }
		}
		hdr := data[pos : pos + AR_HDR_SIZE]
		if hdr[58] != '`' || hdr[59] != '\n' { return }

		size_str := strings.trim_space(string(hdr[48:58]))
		size, size_ok := strconv.parse_int(size_str)
		if !size_ok || size < 0 || pos + AR_HDR_SIZE + size > len(data) { return }
		body := data[pos + AR_HDR_SIZE : pos + AR_HDR_SIZE + size]
		raw_name := strings.trim_right(string(hdr[0:16]), " ")

		if raw_name == "/" {
			if !has_first_lm {
				first_lm = body
				has_first_lm = true
			}
		} else if raw_name == "//" {
			longnames = body
		} else {
			mname := decode_ar_member_name(raw_name, longnames)
			member_at[u32(pos)] = mname
		}

		pos += AR_HDR_SIZE + size
	}

	if !has_first_lm { return nil, true }
	if len(first_lm) < 4 { return }
	count, _ := endian.get_u32(first_lm[0:4], .Big)
	offsets_end := 4 + int(count) * 4
	if offsets_end > len(first_lm) { return }

	out := make([dynamic]Coff_Symbol, 0, int(count), allocator)
	str_pos := offsets_end
	for i in 0 ..< int(count) {
		off, _ := endian.get_u32(first_lm[4 + i * 4 : 8 + i * 4], .Big)
		if str_pos >= len(first_lm) { return }
		end := str_pos
		for end < len(first_lm) && first_lm[end] != 0 { end += 1 }
		sym_name := string(first_lm[str_pos:end])
		str_pos = end + 1
		if mname, found := member_at[off]; found {
			append(&out, Coff_Symbol{name = sym_name, member = mname})
		}
	}
	return out[:], true
}

@(private = "file")
decode_ar_member_name :: proc(raw_name: string, longnames: []byte) -> string {
	if len(raw_name) >= 2 && raw_name[0] == '/' && raw_name[1] >= '0' && raw_name[1] <= '9' {
		off, ok := strconv.parse_int(raw_name[1:])
		if ok && off >= 0 && off < len(longnames) {
			end := off
			for end < len(longnames) && longnames[end] != 0 && longnames[end] != '\n' { end += 1 }
			return strings.trim_right(string(longnames[off:end]), "/")
		}
	}
	return strings.trim_right(raw_name, "/")
}

@(private = "file")
is_compiler_builtins_member :: proc(member: string) -> bool {
	base := member
	if i := strings.last_index_any(base, "/\\"); i >= 0 { base = base[i + 1:] }
	return strings.has_prefix(base, "compiler_builtins-")
}

// Constant-pool COMDAT entries and COFF weak-default helper aliases are not colliding builtin functions.
@(private = "file")
is_ignorable_coff_symbol :: proc(sym: string) -> bool {
	return strings.has_prefix(sym, "__xmm@") ||
		strings.has_prefix(sym, "__ymm@") ||
		strings.has_prefix(sym, "__zmm@") ||
		strings.has_prefix(sym, "__real@") ||
		strings.has_prefix(sym, ".weak.") ||
		strings.has_prefix(sym, "__imp_")
}

// Sorted list of compiler_builtins-* members in `native_data` that export at least one non-COMDAT
// symbol also exported by `vt_data`.
coff_overlapping_builtins :: proc(native_data, vt_data: []byte, allocator := context.allocator) -> (members: []string, ok: bool) {
	vt_syms, vt_ok := coff_archive_symbols(vt_data, context.temp_allocator)
	if !vt_ok { return }
	nat_syms, nat_ok := coff_archive_symbols(native_data, context.temp_allocator)
	if !nat_ok { return }

	vt_set := make(map[string]struct{}, len(vt_syms), context.temp_allocator)
	for s in vt_syms {
		if is_ignorable_coff_symbol(s.name) { continue }
		vt_set[s.name] = {}
	}

	seen := make(map[string]struct{}, 64, context.temp_allocator)
	out := make([dynamic]string, 0, 64, allocator)
	for s in nat_syms {
		if !is_compiler_builtins_member(s.member) { continue }
		if is_ignorable_coff_symbol(s.name) { continue }
		if s.name not_in vt_set { continue }
		if s.member in seen { continue }
		seen[s.member] = {}
		append(&out, s.member)
	}
	slice.sort(out[:])
	return out[:], true
}

// On Windows, strip colliding compiler_builtins-* members from `native_lib` in place via MSVC lib.exe.
// Idempotent: a fast no-op when no overlap remains.
dedup_compiler_builtins :: proc(native_lib, vt_lib: string) -> bool {
	nat_bytes, nat_err := os.read_entire_file(native_lib, context.temp_allocator)
	if nat_err != nil { fmt.eprintfln("build: cannot read %s: %v", native_lib, nat_err); return false }
	vt_bytes, vt_err := os.read_entire_file(vt_lib, context.temp_allocator)
	if vt_err != nil { fmt.eprintfln("build: cannot read %s: %v", vt_lib, vt_err); return false }

	remove, ok := coff_overlapping_builtins(nat_bytes, vt_bytes, context.temp_allocator)
	if !ok { fmt.eprintfln("build: cannot parse COFF archives %s and %s", native_lib, vt_lib); return false }
	if len(remove) == 0 { return true }

	rsp := NATIVE_OUT + "/dedup.rsp"
	b := strings.builder_make(context.temp_allocator)
	strings.write_string(&b, "/NOLOGO\n")
	fmt.sbprintfln(&b, "%s", native_lib)
	fmt.sbprintfln(&b, "/OUT:%s", native_lib)
	for m in remove {
		if strings.contains_any(m, " \t") {
			fmt.sbprintfln(&b, "/REMOVE:\"%s\"", m)
		} else {
			fmt.sbprintfln(&b, "/REMOVE:%s", m)
		}
	}
	if os.write_entire_file(rsp, transmute([]byte)strings.to_string(b)) != nil {
		fmt.eprintfln("build: cannot write %s", rsp)
		return false
	}
	defer _ = os.remove(rsp)

	if !toolbox.run({"lib", fmt.tprintf("@%s", rsp)}, {echo = true}) { return false }

	// Verify every overlapping compiler_builtins member was actually removed by lib.exe.
	after_bytes, after_err := os.read_entire_file(native_lib, context.temp_allocator)
	if after_err != nil { fmt.eprintfln("build: cannot re-read %s: %v", native_lib, after_err); return false }
	remaining, rem_ok := coff_overlapping_builtins(after_bytes, vt_bytes, context.temp_allocator)
	if !rem_ok { fmt.eprintfln("build: cannot re-parse %s after dedup", native_lib); return false }
	if len(remaining) > 0 {
		fmt.eprintfln("build: %d overlapping compiler_builtins members remained in %s (first: %s)", len(remaining), native_lib, remaining[0])
		return false
	}
	fmt.printfln("stripped %d overlapping compiler_builtins members from %s", len(remove), native_lib)
	return true
}
