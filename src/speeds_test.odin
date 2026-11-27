package tower

import "base:runtime"
import "core:encoding/json"
import "core:strings"
import "core:testing"

// A model's service tiers (experimental.model_speeds): the pickers list the model once, its speeds are its own in their
// order (slower, standard, faster); a speed has its model's variants and name; choosing one switches to its model.
@(test)
a_models_speeds_are_offered_beside_it :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := bench_new()
	defer models_clear(app)
	v, _ := json.parse_string(`{"data":[
		{"id":"gpt-5.5","providerID":"openai","name":"GPT-5.5","variants":[{"id":"high"}]},
		{"id":"gpt-5.5-fast","providerID":"openai","name":"GPT-5.5 Fast","experimental":{"speed":{"base":"gpt-5.5","id":"fast","faster":true}}},
		{"id":"gpt-5.5-flex","providerID":"openai","name":"GPT-5.5 Flex","experimental":{"speed":{"base":"gpt-5.5","id":"flex","faster":false}}},
		{"id":"other","providerID":"openai","name":"Other"}]}`, allocator = context.temp_allocator)
	models_load(app, v)
	testing.expect_value(t, len(app.models), 2)   // (the speeds are not models of the pickers)
	base, speed := model_speed_of(app, "gpt-5.5-fast", "openai")
	testing.expect_value(t, base, "gpt-5.5")
	testing.expect_value(t, speed, "fast")
	list := model_speeds(app, "gpt-5.5", "openai")
	testing.expect_value(t, len(list), 3)
	if len(list) == 3 {
		testing.expect_value(t, list[0].name, "flex")
		testing.expect(t, list[1] == nil, "the standard speed between them")
		testing.expect_value(t, list[2].name, "fast")
	}
	testing.expect_value(t, len(model_speeds(app, "other", "openai")), 0)
	testing.expect_value(t, strings.join(model_variants(app, "gpt-5.5-fast", "openai"), ",", context.temp_allocator), "high")
	// the fast speed chosen for the session shown: its model goes, the variant with it
	pane := main_pane(app)
	open_chat(app, "s")
	bench_clear(app)
	pane.chat.model, pane.chat.provider, pane.chat.variant = "gpt-5.5", "openai", "high"
	choose_model(app, pane, Model_Info{id = list[2].id, provider = "openai"})
	r := bench_take(t, .Session_Choice)
	testing.expect(t, strings.contains(r.body, `"id":"gpt-5.5-fast"`), r.body)
	testing.expect(t, strings.contains(r.body, `"variant":"high"`), r.body)
	label, name := composer_model_label(app, pane)
	testing.expect_value(t, label, model_label(app.models[0]))
	testing.expect_value(t, name, "GPT-5.5")
}
