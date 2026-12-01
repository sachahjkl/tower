package tower

// The Markdown of the answers, what Tower adds to the toolkit's markdown package: its diagrams. (The blocks, their cache,
// the tables and the lists are tested in the toolkit: tests/markdown.)

import "base:runtime"
import "core:testing"
import "gt:ui"

// A gantt chart in seconds since 1970 (dateFormat X), as a model writes the timing of its calls, is a diagram.
@(test)
a_gantt_in_seconds_is_a_diagram :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := bench_new()
	defer diagrams_free(app)
	GANTT :: "gantt\n    title Déroulé des trois appels\n    dateFormat X\n    axisFormat %S s\n    section Parallèle\n    Lecture du dossier      :a1, 0, 1\n    Code Mode               :a2, 0, 2\n    Sous-agent explore      :a3, 0, 3\n    section Séquentiel\n    Rédaction de la réponse :after a3, 1\n"
	d := diagram_of(app, GANTT, .Dark)
	if !testing.expect(t, d != nil) { return }
	testing.expectf(t, d.why == "", "a diagram: %s", d.why)
	testing.expect(t, len(d.doc.items) > 0, "its shapes and words")
}

// A diagram follows the program's lightness with no background; a theme chosen (Appearance › Diagrams, or the viewer's
// bar) is laid out in that theme and drawn on its own background, kept apart from the program's.
@(test)
a_chosen_diagram_theme_has_its_background :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := bench_new()
	defer diagrams_free(app)
	CODE :: "flowchart LR\n  a --> b\n"
	app.cx.theme.light = false
	own := diagram_of(app, CODE, .Program)
	if !testing.expect(t, own != nil && own.why == "") { return }
	testing.expect_value(t, own.theme, ui.Diagram_Theme.Dark)
	testing.expect(t, !own.backed, "the program's: no background")
	light := diagram_of(app, CODE, .Light)
	if !testing.expect(t, light != nil && light.why == "") { return }
	testing.expect_value(t, light.theme, ui.Diagram_Theme.Light)
	testing.expect(t, light.backed, "chosen: on its background")
	testing.expect(t, diagram_key(app, CODE, .Program, .Text) != diagram_key(app, CODE, .Dark, .Text), "the program's dark and a chosen dark are two layouts")
	ui.set_diagram_theme(&app.state, .Forest)
	testing.expect_value(t, diagram_theme_now(app), ui.Diagram_Theme.Forest)
}
