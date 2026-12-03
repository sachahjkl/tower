package tower

// What opencode 2.4.3 and 2.4.4 changed and Tower follows: "Always" only when the server can keep it (permission-always.md).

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
