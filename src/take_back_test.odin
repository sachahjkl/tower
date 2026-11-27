package tower

import "base:runtime"
import "core:encoding/json"
import "core:fmt"
import "core:testing"
import "gt:ui"

@(private = "file")
conversation :: proc(app: ^App, answer: string) {
	pane := main_pane(app)
	open_chat(app, "s")
	bench_clear(app)
	page := fmt.tprintf(`{{"data":[
		{{"id":"a1","type":"assistant","content":[%s],"time":{{"created":4}}}},
		{{"id":"u1","type":"user","text":"reword me","time":{{"created":3}},"files":[{{"mime":"image/png","name":"shot.png","data":"iVBORw0KGgo="}}]}},
		{{"id":"a0","type":"assistant","content":[{{"type":"text","text":"ok"}}],"time":{{"created":2}}}},
		{{"id":"u0","type":"user","text":"before","time":{{"created":1}}}}],"cursor":{{"next":""}}}}`, answer)
	v, _ := json.parse_string(page, parse_integers = true, allocator = context.temp_allocator)
	chat_load(app, pane, v, false)
	bench_event(app, `{"type":"session.execution.started","data":{"sessionID":"s"}}`)
}

// A stop while the model only thought takes the prompt out of the session and puts it back in the empty composer, its
// image with it; the files of the folder are left alone.
@(test)
a_stop_before_the_answer_takes_the_prompt_back :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := bench_new()
	pane := main_pane(app)
	defer drafts_destroy(app)
	conversation(app, `{"type":"reasoning","text":"thinking"}`)
	escape_stop(app, pane)
	escape_stop(app, pane)   // (the second press stops)
	bench_answer(app, bench_take(t, .Take_Back_Stop), 200, `{"interrupted":true}`)
	bench_answer(app, bench_take(t, .Take_Back_Wait), 204, "")
	stage := bench_take(t, .Take_Back_Stage)
	testing.expect_value(t, stage.path, "/api/session/s/revert/stage")
	testing.expect_value(t, stage.body, `{"messageID":"u1","files":false}`)
	bench_answer(app, stage, 200, `{}`)
	bench_answer(app, bench_take(t, .Take_Back_Commit), 204, "")
	testing.expect_value(t, ui.text_edit_string(&pane.composer.area), "reword me")
	testing.expect_value(t, len(pane.composer.attachments), 1)
	if len(pane.composer.attachments) == 1 {
		testing.expect_value(t, pane.composer.attachments[0].uri, "data:image/png;base64,iVBORw0KGgo=")
		testing.expect_value(t, pane.composer.attachments[0].name, "shot.png")
	}
	testing.expect_value(t, app.take_back.session, "")
}

// Text or a tool call is an answer; a draft in the composer means the person moved on: the stop only stops.
@(test)
a_stop_after_the_answer_or_with_a_draft_only_stops :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := bench_new()
	pane := main_pane(app)
	defer drafts_destroy(app)
	conversation(app, `{"type":"reasoning","text":"thinking"},{"type":"text","text":"Sure"}`)
	stop_run(app, pane)
	testing.expect_value(t, bench_take(t, .Action).path, "/api/session/s/interrupt")
	conversation(app, `{"type":"tool","id":"c1","name":"read","state":{"status":"running","input":{}}}`)
	stop_run(app, pane)
	testing.expect_value(t, bench_take(t, .Action).path, "/api/session/s/interrupt")
	conversation(app, `{"type":"reasoning","text":"thinking"}`)
	ui.text_edit_set(&pane.composer.area, "a new thought")
	stop_run(app, pane)
	testing.expect_value(t, bench_take(t, .Action).path, "/api/session/s/interrupt")
	// a stop that found the run already stopping takes nothing back
	ui.text_edit_set(&pane.composer.area, "")
	stop_run(app, pane)
	bench_answer(app, bench_take(t, .Take_Back_Stop), 200, `{"interrupted":false}`)
	testing.expect_value(t, app.take_back.session, "")
	testing.expect_value(t, ui.text_edit_string(&pane.composer.area), "")
}
