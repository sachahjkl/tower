// logo: the program's logo, design A of logo_tower.odin (a control tower of brushed silver on a machined dark tile, one
// window lit in peach). Small sizes drop the shadows (detail picked from the size). Drawn by the toolkit's paint package.
//   towertool logo [--out folder]                      the shipped logo (default assets)
//   towertool logo --design A|B|C [--out folder]       one of the three designs: <out>/<design>-<size>.png (default build/logo)
// Writes logo.png (512), logo_256/64/32/16.png, tower.ico (the toolbox's sizes, PNG entries) and the project's picture
// (.project/image.png) with toolbox.write_logo. site/img/logo.png is a copy of assets/logo.png.
package towertool

import "core:fmt"
import cli "gt:cli"
import paint "gt:paint"
import toolbox "gt:toolbox"

LOGO_DEFAULT_OUT :: "assets"
LOGO_ICO :: "tower.ico"
// The design that ships (src/md/features/logo.md).
LOGO_DESIGN :: Tower_Design.A
// Supersampling of the largest file: it is drawn at 512 * LOGO_SUPERSAMPLE, every other size at least that wide too, then
// shrunk by the toolbox (write_logo).
LOGO_SUPERSAMPLE :: 4
LOGO_MASTER :: 512
// The drawing's grid: LOGO_GRID x LOGO_GRID units.
LOGO_GRID :: 64
@(rodata) LOGO_FILE_SIZES := [?]int{256, 64, 32, 16}   // logo_<size>.png, besides logo.png (512)
LOGO_TILE_TOP :: 0x303030
LOGO_TILE_BOTTOM :: 0x0E0E0E
LOGO_PEACH :: 0xE8935A
LOGO_WARM_TIP :: 0xFAB283
LOGO_COOL_TIP :: 0x9C9C9C

run_logo :: proc(args: []string) -> cli.Exit {
	out := ""
	design: Maybe(Tower_Design)
	for i := 0; i < len(args); i += 1 {
		switch {
		case args[i] == "--design" && i + 1 < len(args):
			i += 1
			d, ok := tower_design_parse(args[i])
			if !ok { fmt.eprintfln("logo: --design A, B or C, not %s", args[i]); return .Usage }
			design = d
		case args[i] == "--out" && i + 1 < len(args):
			i += 1
			out = args[i]
		case:
			fmt.eprintfln("logo: what is %s?", args[i])
			return .Usage
		}
	}
	if d, ok := design.?; ok { return run_tower_logo(d, out != "" ? out : TOWER_OUT) }
	if out == "" { out = LOGO_DEFAULT_OUT }
	// (the drawing is this program's; the files every program makes of its logo are the toolbox's)
	d := LOGO_DESIGN
	why := toolbox.write_logo({
		draw = proc(pixels, size: int, user: rawptr) -> paint.Canvas { return draw_tower(pixels, size, (^Tower_Design)(user)^) },
		user = &d, draw_size = LOGO_MASTER * LOGO_SUPERSAMPLE, dir = out, master = LOGO_MASTER, sizes = LOGO_FILE_SIZES[:], ico = fmt.tprintf("%s/%s", out, LOGO_ICO), project_image = true,
	})
	if why != "" { fmt.eprintfln("logo: %s", why); return .Failed }
	return .Done
}

// The machined dark tile every design sits on, with its lit rim from detail 1.
logo_tile :: proc(big: ^paint.Canvas, S, u, px: f32, detail: int) {
	m := detail == 0 ? 1 * u : 3 * u
	r := 13 * u
	tile: paint.Path
	defer paint.path_destroy(&tile)
	paint.round_rect(&tile, m, m, S - 2 * m, S - 2 * m, r)
	paint.fill(big, tile, paint.linear({0, m}, {0, S - m}, paint.hex(LOGO_TILE_TOP), paint.hex(LOGO_TILE_BOTTOM), .Repeat), .Even_Odd)
	if detail >= 1 {
		// lit rim (top) fading to nothing (bottom), and again from the top colour past 70 % (GDI+'s gradients repeat)
		rim: paint.Path
		defer paint.path_destroy(&rim)
		paint.round_rect(&rim, m + 1.2 * u, m + 1.2 * u, S - 2 * m - 2.4 * u, S - 2 * m - 2.4 * u, r - 1.2 * u)
		paint.stroke(big, rim, {width = 1.4 * u}, paint.linear({0, m}, {0, S * 0.7}, paint.hex(0xFFFFFF, 70), paint.hex(0xFFFFFF, 0), .Repeat))
	}
	paint.stroke(big, tile, {width = max(1.6 * u, px)}, paint.solid(paint.hex(0x000000, 230)))
}
