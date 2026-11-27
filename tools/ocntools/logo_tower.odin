// Proposals for the logo of "tower", the name to come: a control tower from which a person follows and directs a swarm of
// coding agents. Each is drawn as the bolt is (logo.odin): the same machined tile, brushed silver lit from above, the peach
// accent, shadows that drop below 24 px.
//   A: an air-traffic control tower, its cab of slanted windows on a shaft, one window lit in peach.
//   B: a mast whose top sends signal arcs, the arcs in peach.
//   C: a slim shaft under a round cab that holds a small graph of peach nodes: the swarm.
package ocntools

import "core:fmt"
import cli "gt:cli"
import paint "gt:paint"
import toolbox "gt:toolbox"

Tower_Design :: enum u8 { A, B, C }

TOWER_OUT :: "build/logo"
@(rodata) TOWER_SIZES := [?]int{512, 256, 64, 32, 16}
TOWER_GLASS_TOP :: 0x262626
TOWER_GLASS_BOTTOM :: 0x0A0A0A

tower_design_parse :: proc(s: string) -> (Tower_Design, bool) {
	switch s {
	case "A", "a": return .A, true
	case "B", "b": return .B, true
	case "C", "c": return .C, true
	}
	return {}, false
}

// Writes <out>/<design>-<size>.png for each of TOWER_SIZES (out: "assets" is the bolt's; a proposal goes to TOWER_OUT).
run_tower_logo :: proc(design: Tower_Design, out: string) -> cli.Exit {
	dir := out == LOGO_DEFAULT_OUT ? TOWER_OUT : out
	files: [len(TOWER_SIZES)]toolbox.Logo_File
	for size, i in TOWER_SIZES { files[i] = {path = fmt.aprintf("%s/%v-%d.png", dir, design, size), size = size} }
	d := design
	why := toolbox.write_logo({
		draw = proc(pixels, size: int, user: rawptr) -> paint.Canvas { return draw_tower(pixels, size, (^Tower_Design)(user)^) },
		user = &d, draw_size = LOGO_MASTER * LOGO_SUPERSAMPLE, dir = dir, files = files[:],
	})
	if why != "" { fmt.eprintfln("logo: %s", why); return .Failed }
	return .Done
}

// The grid of a drawing: LOGO_GRID units of u pixels; k scales the mark about the tile's centre.
Tower_Grid :: struct {
	u, k: f32,
}

at :: proc(g: Tower_Grid, x, y: f32) -> [2]f32 {
	c :: LOGO_GRID / 2
	return {((x - c) * g.k + c) * g.u, ((y - c) * g.k + c) * g.u}
}

// A length in grid units, as pixels.
span :: proc(g: Tower_Grid, v: f32) -> f32 { return v * g.k * g.u }

tower_polygon :: proc(p: ^paint.Path, g: Tower_Grid, points: [][2]f32) {
	q := make([][2]f32, len(points), context.temp_allocator)
	for v, i in points { q[i] = at(g, v.x, v.y) }
	paint.polygon(p, q)
}

// A disc (sweep 1) or a hole (sweep -1) in a path filled .Non_Zero.
tower_circle :: proc(p: ^paint.Path, g: Tower_Grid, x, y, r: f32, sweep: f32 = 1) {
	c := at(g, x, y)
	R := span(g, r)
	paint.start_figure(p)
	paint.arc(p, c.x - R, c.y - R, 2 * R, 2 * R, 0, sweep)
	paint.close(p)
}

// The shadow a shape drops on the tile below it: three copies, each lower and fainter (detail 1 and up).
tower_shadow :: proc(c: ^paint.Canvas, shape: paint.Path, g: Tower_Grid, pen: Maybe(paint.Pen) = nil) {
	for k in ([?]int{3, 2, 1}) {
		p := paint.path_clone(shape, context.temp_allocator)
		paint.path_transform(&p, paint.translate(paint.IDENTITY, 0, f32(k) * 0.8 * g.u))
		dark := paint.solid(paint.hex(0x000000, 40 + 25 * (3 - k)))
		if pen, ok := pen.?; ok { paint.stroke(c, p, pen, dark) } else { paint.fill(c, p, dark) }
	}
}

// Silver lit from above between y0 and y1 (grid), its shadow below it and its dark edge from detail 1.
tower_metal :: proc(c: ^paint.Canvas, shape: paint.Path, g: Tower_Grid, y0, y1, px: f32, detail: int) {
	if detail >= 1 {
		tower_shadow(c, shape, g)
		// (stroked before the face, which covers its inner half: where two parts of the shape overlap, no seam)
		paint.stroke(c, shape, {width = 2 * max(0.7 * g.u, px), join = .Round}, paint.solid(paint.hex(0x000000, 170)))
	}
	face := paint.linear({0, at(g, 0, y0).y}, {0, at(g, 0, y1).y}, {}, {})
	paint.set_stops(&face, {{0, paint.hex(0xFFFFFF)}, {0.45, paint.hex(0xDCDCDC)}, {0.75, paint.hex(0xB4B4B4)}, {1, paint.hex(LOGO_COOL_TIP)}})
	paint.fill(c, shape, face)
}

// Peach, lighter at the top, between y0 and y1 (grid).
tower_peach :: proc(g: Tower_Grid, y0, y1: f32) -> paint.Paint {
	return paint.linear({0, at(g, 0, y0).y}, {0, at(g, 0, y1).y}, paint.hex(LOGO_WARM_TIP), paint.hex(LOGO_PEACH))
}

tower_glass :: proc(g: Tower_Grid, y0, y1: f32) -> paint.Paint {
	return paint.linear({0, at(g, 0, y0).y}, {0, at(g, 0, y1).y}, paint.hex(TOWER_GLASS_TOP), paint.hex(TOWER_GLASS_BOTTOM))
}

draw_tower :: proc(pixels, size: int, design: Tower_Design) -> paint.Canvas {
	S := f32(pixels)
	big := paint.canvas_make(pixels, pixels)
	px := S / f32(max(size, 1))
	detail := size >= 48 ? 2 : size >= 24 ? 1 : 0
	u := S / LOGO_GRID
	logo_tile(&big, S, u, px, detail)
	switch design {
	case .A: tower_a(&big, {u = u, k = 1}, px, detail)
	case .B: tower_b(&big, {u = u, k = 1}, px, detail)
	case .C: tower_c(&big, {u = u, k = 1}, px, detail)
	}
	return big
}

// A: the roof, the cab that widens upward, its deck, the shaft and its foot; three windows, the middle one lit.
tower_a :: proc(c: ^paint.Canvas, g: Tower_Grid, px: f32, detail: int) {
	body: paint.Path
	defer paint.path_destroy(&body)
	if detail >= 1 { tower_polygon(&body, g, {{31, 7}, {33, 7}, {33, 12.5}, {31, 12.5}}) }   // the antenna
	tower_polygon(&body, g, {{23, 12}, {41, 12}, {44.5, 15.5}, {19.5, 15.5}})   // the roof
	tower_polygon(&body, g, {{16, 16.5}, {48, 16.5}, {43, 30}, {21, 30}})       // the cab
	tower_polygon(&body, g, {{22.5, 31}, {41.5, 31}, {39.5, 34}, {24.5, 34}})   // its deck
	tower_polygon(&body, g, {{27.5, 34}, {36.5, 34}, {38, 53.5}, {26, 53.5}})   // the shaft
	tower_polygon(&body, g, {{22, 53.5}, {42, 53.5}, {44.5, 57.5}, {19.5, 57.5}})   // its foot
	tower_metal(c, body, g, 7, 57.5, px, detail)

	// the windows: a band inset in the cab, cut by mullions that follow its slant
	y0, y1: f32 = 19, 27.5
	edge :: proc(y: f32) -> f32 { return 16 + (y - 16.5) * 5 / 13.5 + 2.6 }   // the band's left side at y
	l0, l1 := edge(y0), edge(y1)
	r0, r1 := 64 - l0, 64 - l1
	gap: f32 = detail == 0 ? 0 : 0.9
	for i in 0 ..< 3 {
		a0 := l0 + (r0 - l0) * f32(i) / 3 + (i > 0 ? gap : 0)
		b0 := l0 + (r0 - l0) * f32(i + 1) / 3 - (i < 2 ? gap : 0)
		a1 := l1 + (r1 - l1) * f32(i) / 3 + (i > 0 ? gap : 0)
		b1 := l1 + (r1 - l1) * f32(i + 1) / 3 - (i < 2 ? gap : 0)
		pane: paint.Path
		defer paint.path_destroy(&pane)
		tower_polygon(&pane, g, {{a0, y0}, {b0, y0}, {b1, y1}, {a1, y1}})
		paint.fill(c, pane, i == 1 ? tower_peach(g, y0, y1) : tower_glass(g, y0, y1))
	}
}

// B: a ball on an A-frame mast, two arcs each side of it.
tower_b :: proc(c: ^paint.Canvas, g: Tower_Grid, px: f32, detail: int) {
	cx, cy: f32 = 32, 23
	arcs: paint.Path
	defer paint.path_destroy(&arcs)
	for r in ([?]f32{10.5, 18}) {
		for side in ([?]f32{0, 0.5}) {
			o := at(g, cx, cy)
			R := span(g, r)
			paint.start_figure(&arcs)
			paint.arc(&arcs, o.x - R, o.y - R, 2 * R, 2 * R, side - 0.085, 0.17)
		}
	}
	pen := paint.Pen{width = span(g, detail == 0 ? 4.4 : 3.6), cap = .Round}
	if detail >= 1 { tower_shadow(c, arcs, g, pen) }
	paint.stroke(c, arcs, pen, tower_peach(g, cy - 12, cy + 12))

	body: paint.Path
	defer paint.path_destroy(&body)
	tower_polygon(&body, g, {{32, 25}, {44, 57}, {20, 57}})
	if detail >= 2 {
		// the frame's two bays, cut out (wound the other way)
		tower_polygon(&body, g, {{32, 34.5}, {28.6, 43.5}, {35.4, 43.5}})
		tower_polygon(&body, g, {{27.6, 46.5}, {25.9, 52.8}, {38.1, 52.8}, {36.4, 46.5}})
	}
	tower_circle(&body, g, cx, cy, 5)
	tower_metal(c, body, g, cy - 5, 57, px, detail)
}

// C: a round cab ringed in silver on a slim shaft; in its glass, a hub and three agents, linked.
tower_c :: proc(c: ^paint.Canvas, g: Tower_Grid, px: f32, detail: int) {
	// (at 16 px the cab grows, so that its glass holds three dots that do not blur into one)
	cx, cy, R, ring: f32 = 32, 21, 14, 3
	if detail == 0 { cy, R, ring = 22, 16, 3.4 }
	body: paint.Path
	defer paint.path_destroy(&body)
	tower_circle(&body, g, cx, cy, R)
	tower_circle(&body, g, cx, cy, R - ring, -1)
	tower_polygon(&body, g, {{30, cy + R - 1}, {34, cy + R - 1}, {35.5, 54.5}, {28.5, 54.5}})
	tower_polygon(&body, g, {{24, 54.5}, {40, 54.5}, {41.5, 58}, {22.5, 58}})
	tower_metal(c, body, g, cy - R, 58, px, detail)

	glass: paint.Path
	defer paint.path_destroy(&glass)
	tower_circle(&glass, g, cx, cy, R - ring + 0.2)
	paint.fill(c, glass, tower_glass(g, cy - R, cy + R))

	// a hub and three agents; at 16 px, three agents linked in a triangle (a hub among them is a blot)
	hub := [2]f32{31, 22.5}
	leaves := detail == 0 ? [?][2]f32{{25.5, 17.5}, {38.5, 18}, {32, 29}} : [?][2]f32{{25, 16.5}, {38.5, 17}, {35.5, 28.5}}
	lines: paint.Path
	defer paint.path_destroy(&lines)
	for l, i in leaves {
		a := detail == 0 ? leaves[(i + 1) % len(leaves)] : hub
		paint.start_figure(&lines)
		paint.move_to(&lines, at(g, a.x, a.y).x, at(g, a.x, a.y).y)
		paint.line_to(&lines, at(g, l.x, l.y).x, at(g, l.x, l.y).y)
	}
	if detail >= 1 {
		// two agents linked to each other too: a graph, not a molecule
		a, b := at(g, leaves[1].x, leaves[1].y), at(g, leaves[2].x, leaves[2].y)
		paint.start_figure(&lines)
		paint.move_to(&lines, a.x, a.y)
		paint.line_to(&lines, b.x, b.y)
	}
	peach := tower_peach(g, cy - R + ring, cy + R - ring)
	paint.stroke(c, lines, {width = span(g, detail == 0 ? 2.6 : 1.5), cap = .Round}, peach)
	dots: paint.Path
	defer paint.path_destroy(&dots)
	if detail >= 1 { tower_circle(&dots, g, hub.x, hub.y, 3) }
	for l in leaves { tower_circle(&dots, g, l.x, l.y, detail == 0 ? 3.8 : 2.3) }
	paint.fill(c, dots, peach)
}
