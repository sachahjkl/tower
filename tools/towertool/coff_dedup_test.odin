package towertool

import "core:encoding/endian"
import "core:fmt"
import "core:testing"

@(private = "file")
Test_Ar_Member :: struct {
	name: string,
	syms: []string,
}

// Build a valid COFF-style ar archive (`!<arch>\n`, First Linker Member `/`, Longnames `//`, and
// dummy member bodies with odd/even lengths) for testing coff_archive_symbols and coff_overlapping_builtins.
@(private = "file")
make_test_coff_archive :: proc(members: []Test_Ar_Member, gnu_longnames := false, allocator := context.temp_allocator) -> []byte {
	longnames := make([dynamic]byte, allocator)
	name_fields := make([]string, len(members), allocator)
	for m, i in members {
		if len(m.name) <= 15 {
			name_fields[i] = fmt.tprintf("%s/", m.name)
		} else {
			off := len(longnames)
			append(&longnames, ..transmute([]byte)m.name)
			if gnu_longnames {
				append(&longnames, '/', '\n')
			} else {
				append(&longnames, 0)
			}
			name_fields[i] = fmt.tprintf("/%d", off)
		}
	}

	// Count total symbols and build symbol-name string table.
	sym_count := 0
	sym_str_len := 0
	for m in members {
		sym_count += len(m.syms)
		for s in m.syms { sym_str_len += len(s) + 1 }
	}
	lm_size := 4 + sym_count * 4 + sym_str_len

	// Compute byte offsets of each regular member.
	pos := 8
	pos += 60 + lm_size
	if (pos & 1) != 0 { pos += 1 }
	if len(longnames) > 0 {
		pos += 60 + len(longnames)
		if (pos & 1) != 0 { pos += 1 }
	}
	member_offsets := make([]u32, len(members), allocator)
	for i in 0 ..< len(members) {
		member_offsets[i] = u32(pos)
		body_len := 3 + (i % 2) // alternate odd/even sizes to exercise 2-byte alignment
		pos += 60 + body_len
		if (pos & 1) != 0 { pos += 1 }
	}

	out := make([dynamic]byte, 0, pos, allocator)
	append_hdr :: proc(out: ^[dynamic]byte, name: string, size: int) {
		hdr: [60]byte
		for &b in hdr { b = ' ' }
		copy(hdr[0:16], transmute([]byte)name)
		size_s := fmt.tprintf("%d", size)
		copy(hdr[48:58], transmute([]byte)size_s)
		hdr[58] = '`'
		hdr[59] = '\n'
		append(out, ..hdr[:])
	}

	append(&out, ..transmute([]byte)string("!<arch>\n"))

	// First Linker Member
	append_hdr(&out, "/", lm_size)
	cnt_buf: [4]byte
	endian.put_u32(cnt_buf[:], .Big, u32(sym_count))
	append(&out, ..cnt_buf[:])
	for m, i in members {
		for _ in m.syms {
			off_buf: [4]byte
			endian.put_u32(off_buf[:], .Big, member_offsets[i])
			append(&out, ..off_buf[:])
		}
	}
	for m in members {
		for s in m.syms {
			append(&out, ..transmute([]byte)s)
			append(&out, 0)
		}
	}
	if (len(out) & 1) != 0 { append(&out, '\n') }

	// Longnames Member
	if len(longnames) > 0 {
		append_hdr(&out, "//", len(longnames))
		append(&out, ..longnames[:])
		if (len(out) & 1) != 0 { append(&out, '\n') }
	}

	// Regular Members
	for i in 0 ..< len(members) {
		body_len := 3 + (i % 2)
		append_hdr(&out, name_fields[i], body_len)
		for _ in 0 ..< body_len { append(&out, 0xCC) }
		if (len(out) & 1) != 0 { append(&out, '\n') }
	}
	return out[:]
}

@(test)
coff_dedup_finds_only_overlapping_compiler_builtins_members :: proc(t: ^testing.T) {
	vt_ar := make_test_coff_archive({
		{name = "C:\\zig\\cache\\ghostty-vt-static_zcu.obj", syms = {"ghostty_terminal_new"}},
		{name = "C:\\zig\\cache\\compiler_rt.obj", syms = {"__floatuntidf", "__udivti3", "__xmm@80000000000000000000000000000000", ".weak.__floatuntidf.default"}},
	})
	nat_ar := make_test_coff_archive({
		// Regular crate member: never stripped even if it somehow shared a name.
		{name = "tower_native-abc.cgu.0.rcgu.o", syms = {"tower_mermaid_render", "__xmm@80000000000000000000000000000000"}},
		// Colliding compiler_builtins members: stripped.
		{name = "compiler_builtins-aaa.cgu.165.rcgu.o", syms = {"__floatuntidf", ".weak.__floatuntidf.default"}},
		{name = "compiler_builtins-aaa.cgu.007.rcgu.o", syms = {"__udivti3"}},
		// Non-colliding compiler_builtins member (shares only an __xmm@ COMDAT pool entry): kept!
		{name = "compiler_builtins-aaa.cgu.042.rcgu.o", syms = {"__rust_i128_addo", "__xmm@80000000000000000000000000000000"}},
	})

	members, ok := coff_overlapping_builtins(nat_ar, vt_ar, context.temp_allocator)
	testing.expect(t, ok, "coff_overlapping_builtins should parse both archives")
	testing.expect_value(t, len(members), 2)
	if len(members) == 2 {
		testing.expect_value(t, members[0], "compiler_builtins-aaa.cgu.007.rcgu.o")
		testing.expect_value(t, members[1], "compiler_builtins-aaa.cgu.165.rcgu.o")
	}
}

@(test)
coff_dedup_handles_gnu_longnames_and_empty_overlap :: proc(t: ^testing.T) {
	vt_ar := make_test_coff_archive({
		{name = "compiler_rt.obj", syms = {"__floatuntidf"}},
	}, gnu_longnames = true)
	nat_ar := make_test_coff_archive({
		{name = "compiler_builtins-long-name-gnu-style.rcgu.o", syms = {"__rust_probestack"}},
	}, gnu_longnames = true)

	members, ok := coff_overlapping_builtins(nat_ar, vt_ar, context.temp_allocator)
	testing.expect(t, ok, "should parse GNU-style longnames too")
	testing.expect_value(t, len(members), 0)
}
