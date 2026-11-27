package tower

import "base:runtime"
import "core:fmt"
import "core:strings"
import "core:testing"
import "gt:ui"
import lucide "gt:lucide"
import session "gt:testkit/session"
import "gt:testkit/unwatched"

// The composer's bar and the header's actions (src/md/features/bars.md) at a narrow and a wide width. Narrow: nothing
// of a bar leaves it or covers another, the model's name is one line, what folded is in the "…" menu and acts from it.
// Wide: everything is in the bar and no "…" shows. The pictures: build/session/<this test>/bars-narrow.png, bars-wide.png.
@(test)
the_bars_fold_what_does_not_fit_into_more :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		pane := main_pane(app)
		c := &pane.chat
		app.conn = bench_conn(app)
		defer { bench_clear(app); app.conn = nil; c.busy = false }
		// a session as one is used: another agent, a variant, nothing asked, a run going with a prompt to steer it, figures,
		// a past sub-agent
		append(&app.models, Model_Info{id = strings.clone("opus"), provider = strings.clone("claude-agent"), name = strings.clone("Opus 5.5"), efforts = strings.clone("low, medium, high")})
		app.cx.catalog_version += 1
		c.chose_model, c.chose_provider, c.chose_variant = strings.clone("opus", c.alloc), strings.clone("claude-agent", c.alloc), strings.clone("high", c.alloc)
		c.chose_agent = strings.clone("plan", c.alloc)
		approval_seen(app, c.id, .Allow_All)
		c.busy, c.tokens_in, c.tokens_out, c.cost = true, 120_000, 8_000, 1.25
		append(&c.children, Session_Info{id = strings.clone("ses_kid"), title = strings.clone("Find the loaders"), agent = strings.clone("explore"), created = 1, updated = 2})
		steer := app.prefs.steer_first
		app.prefs.steer_first = true
		defer app.prefs.steer_first = steer
		session.click(s, "composer")
		session.type_text(s, "go on")

		composer_items := []string{"attach", "agent", "model", "variant", "approval", "terminal_btn", "stop2", "send", "toolbar_more"}
		// (the variant's menu row says what it is; the bar says its state)
		header_items := []string{"subs", "figures", "stop", "toolbar_more"}
		tools := fmt.tprintf("tools_%d", pane_index(app, pane))

		// narrow: the screenshot's pane, a composer about 500 px wide
		session.resize(s, {820, BENCH_SIZE.y})
		session.frames(s, 8)
		bar, header := session.get(s, tools), session.get(s, "hdr_tools")
		testing.expectf(t, bar.rect.max.x - bar.rect.min.x < 560, "a narrow composer: %v", bar.rect.max.x - bar.rect.min.x)
		in_composer := bar_shown(t, s, bar, composer_items)
		in_header := bar_shown(t, s, header, header_items)
		for name in ([]string{"send", "stop2", "model", "toolbar_more"}) { testing.expectf(t, slice_has(in_composer[:], name), "narrow: %q in the composer's bar", name) }
		testing.expect(t, !slice_has(in_composer[:], "attach"), "narrow: Attach folded first")
		model := session.get(s, "model", within = bar)
		// (two lines are a line taller than a control)
		testing.expectf(t, model.rect.max.y - model.rect.min.y < model.font_size * (ui.CONTROL_HEIGHT_EM + 1), "the model's name on one line: %v tall", model.rect.max.y - model.rect.min.y)
		testing.expect(t, session.find_text(s, "Opus 5.5") != nil, "the model says its name")
		testing.expect(t, session.find(s, "title_b") != nil && slice_has(in_header[:], "stop") && slice_has(in_header[:], "toolbar_more"), "narrow header: the title, Stop and \"…\"")
		testing.expect(t, !slice_has(in_header[:], "figures"), "narrow header: the figures folded")
		title := session.get(s, "title_b")
		testing.expectf(t, title.rect.max.x <= header.rect.min.x + 0.5, "the title before the actions: %v, %v", title.rect.max.x, header.rect.min.x)
		session.save_png(s, "bars-narrow.png")

		// the composer's "…": its folded items, and one acts from it (the variant's menu, as a submenu)
		session.click_at(s, session.center(session.get(s, "toolbar_more", within = bar)))
		session.frames(s, 3)
		testing.expect(t, session.find_text(s, "Attach files") != nil, "Attach in the menu")
		if !slice_has(in_composer[:], "variant") { testing.expect(t, session.find_text(s, "Thinking: high") != nil, "the variant's row: its kind and its state") }
		if !slice_has(in_composer[:], "variant") {
			session.click_text(s, "high")
			session.frames(s, 3)
			// ("low": the row of the variant's menu, not a word of the conversation that has it)
			for i in 0 ..< 64 {
				b := session.find_text(s, "low", i)
				if b == nil { testing.fail_now(t, "the variant menu's row \"low\"") }
				if b.rect.min.y > 0 && b.text == "low" { session.click_at(s, session.center(session.acts_on(b))); break }
			}
			session.frames(s, 3)
			testing.expect_value(t, shown_variant(app, pane), "low")
		}
		session.key(s, .Escape)
		session.frames(s, 3)
		// the header's "…": the figures, and they open the Statistics
		session.click_at(s, session.center(session.get(s, "toolbar_more", within = session.get(s, "hdr_tools"))))
		session.frames(s, 3)
		stats := app.stats.open
		session.click_text(s, "120.0k in · 8.0k out · $1.25")
		session.frames(s, 3)
		testing.expect(t, app.stats.open != stats, "the figures' row opens the Statistics")
		if app.stats.open { stats_toggle(app) }
		session.frames(s, 3)

		// wide: everything in the bars, no "…"
		session.resize(s, BENCH_SIZE)
		session.frames(s, 8)
		bar, header = session.get(s, tools), session.get(s, "hdr_tools")
		in_composer = bar_shown(t, s, bar, composer_items)
		in_header = bar_shown(t, s, header, header_items)
		for name in composer_items[:len(composer_items) - 1] { testing.expectf(t, slice_has(in_composer[:], name), "wide: %q in the composer's bar", name) }
		for name in header_items[:len(header_items) - 1] { testing.expectf(t, slice_has(in_header[:], name), "wide: %q in the header's bar", name) }
		// the bar's words: the state alone (the variant chosen from "…" above, "plan", "all", the model's name), the full
		// words in the menu and the tip
		for words in ([]string{shown_variant(app, pane), "plan", "all", "Opus 5.5"}) {
			b := word_in(s, bar, words)
			testing.expectf(t, b != nil, "wide: the bar says %q", words)
		}
		testing.expect(t, word_in(s, bar, "Agent: plan") == nil && word_in(s, bar, "claude-agent/Opus 5.5") == nil, "wide: not the menu's words")
		// the shield in the mode's hue: "all" asks nothing, yellow, its glyph not the colour of its words
		if shield, words := word_in(s, session.get(s, "approval", within = bar), lucide.SHIELD), word_in(s, bar, "all"); shield != nil && words != nil {
			testing.expectf(t, shield.text_color != words.text_color && shield.text_color.r > shield.text_color.b * 1.5, "the shield yellow: %v (its words %v)", shield.text_color, words.text_color)
		} else {
			testing.fail_now(t, "the shield's glyph and its words")
		}
		testing.expect(t, !slice_has(in_composer[:], "toolbar_more") && !slice_has(in_header[:], "toolbar_more"), "wide: no \"…\"")
		session.save_png(s, "bars-wide.png")
	})
}

// The items of `names` that `bar` shows: each within the bar, on one line, none over another.
@(private = "file")
bar_shown :: proc(t: ^testing.T, s: ^session.Session, bar: ^ui.Box, names: []string) -> [dynamic]string {
	shown := make([dynamic]string, context.temp_allocator)
	boxes := make([dynamic]^ui.Box, context.temp_allocator)
	for name in names {
		b := session.find(s, name, within = bar)
		if b == nil || b.rect.max.x - b.rect.min.x < 1 { continue }
		// (a rect is rounded to whole pixels on its own: one item's edge can round past its bar's by one)
		testing.expectf(t, b.rect.min.x >= bar.rect.min.x - 1 && b.rect.max.x <= bar.rect.max.x + 1, "%q within its bar: %v in %v", name, b.rect, bar.rect)
		for o, i in boxes {
			apart := b.rect.max.x <= o.rect.min.x + 0.5 || o.rect.max.x <= b.rect.min.x + 0.5
			testing.expectf(t, apart, "%q over %q: %v, %v", name, shown[i], b.rect, o.rect)
		}
		append(&shown, name)
		append(&boxes, b)
	}
	return shown
}

// The box under `within` whose text is `words` exactly.
@(private = "file")
word_in :: proc(s: ^session.Session, within: ^ui.Box, words: string) -> ^ui.Box {
	if within == nil { return nil }
	if within.text == words && within.rect.max.x > within.rect.min.x { return within }
	for c := within.first; c != nil; c = c.next {
		if b := word_in(s, c, words); b != nil { return b }
	}
	return nil
}

@(private = "file")
slice_has :: proc(list: []string, s: string) -> bool {
	for x in list { if x == s { return true } }
	return false
}
