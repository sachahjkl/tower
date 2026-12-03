package tower

// What opencode 2.4.3 and 2.4.4 changed and Tower follows: "Always" only when the server can keep it (permission-always.md);
// an archived session stays archived when a prompt goes to it (pinned-sessions.md).

import "base:runtime"
import "core:testing"
import session "gt:testkit/session"
import "gt:testkit/unwatched"

// A request without a save list (2.4.4: the policy experimental.permission.save denies it) has no "Always": not on its card,
// and an "always" sent anyway goes nowhere. A request with one has it.
@(test)
always_shows_only_when_the_request_can_be_saved :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) {
		context.allocator = runtime.heap_allocator()
		app, s := bench_app(t)
		bench_event(app, `{"type":"permission.asked","data":{"request":{"id":"p1","sessionID":"` + BENCH_CHAT_ID + `","action":"bash","resources":["git push"]}}}`)
		session.frames(s, 3)
		card := session.find(s, "perm_p1")
		if !testing.expect(t, card != nil, "the card") { return }
		testing.expect(t, session.find(s, "once", within = card) != nil, "Allow once")
		testing.expect(t, session.find(s, "always", within = card) == nil, "no Always: the server keeps no rule for it")
		testing.expect(t, !app.permissions[0].savable)
		session.wait_idle(s)
		session.save_png(s, "permission_without_always.png")
		reply_permission(app, &app.permissions[0], "always")
		testing.expect(t, !app.permissions[0].replying, "nothing sent: its buttons stay")

		bench_event(app, `{"type":"permission.replied","data":{"id":"p1"}}`)
		bench_event(app, `{"type":"permission.asked","data":{"request":{"id":"p2","sessionID":"` + BENCH_CHAT_ID + `","action":"bash","resources":["git push"],"save":["git push *"]}}}`)
		session.frames(s, 3)
		card = session.find(s, "perm_p2")
		if !testing.expect(t, card != nil, "the second card") { return }
		testing.expect(t, session.find(s, "always", within = card) != nil, "Always: the server keeps git push *")
		session.save_png(s, "permission_with_always.png")
		session.click(s, "always")
		session.frames(s, 2)
		testing.expect(t, app.permissions[0].replying, "its answer is on its way")
	})
}

// A prompt sent to an archived session: the prompt goes, the session stays in Archived. Nothing brings it back but the
// server's session.unarchived (a person's act).
@(test)
a_prompt_to_an_archived_session_leaves_it_archived :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := bench_new()
	append(&app.sessions, Session_Info{id = "s1", title = "One", archived = 3})
	sessions_changed(app)
	open_chat(app, "s1")
	bench_clear(app)
	outgoing_composer(app, main_pane(app), "go on", "")
	testing.expect_value(t, bench_count(.Prompt), 1)
	testing.expect_value(t, bench_count(.Action), 0)
	testing.expect(t, session_is_archived(app, "s1"), "still archived")
	bench_event(app, `{"type":"session.unarchived","created":9,"data":{"sessionID":"s1"}}`)
	testing.expect(t, !session_is_archived(app, "s1"), "the server's word brings it back")
	clear(&app.sessions)
	sessions_changed(app)
}
