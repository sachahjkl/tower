package tower

// An ACP agent's connection against a fake agent: this test program started again with FAKE_AGENT_ENV set, its
// @(init) serving ACP v1 on its standard streams (agents.md, "Tests"). Through the real process, pipes and threads:
// gt:rpc's, the agent's worker, the connection's workers, the posts. Each case is a defect that the design must not
// have: what it checks fails without the change.

import "base:runtime"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:sync"
import "core:testing"
import "core:time"
import tk_json "gt:json"
import process "gt:process"
import "gt:ui"
import session "gt:testkit/session"
import "gt:testkit/unwatched"

FAKE_AGENT_ENV :: "TOWER_FAKE_ACP"

// The fake agent: one script per name.
//   chat    a turn: thinking, text, a shell call and its output, a plan, then a permission; after its answer the text
//           says the option chosen and the turn ends (cancelled if the permission was)
//   auth    session/new asks for a sign-in (ACP's auth_required)
//   crash   a prompt makes it say why on its standard error and exit
//   pro     what Antigravity announces: images and embedded files, its modes and models (the objects) and a level of
//           thought (a config option), its commands after session/new; a prompt is answered with what it got:
//           "got: <each block> mode=<mode> model=<model> effort=<level>"
//   claude  what claude-agent-acp 0.113.0 sends (its initialize answer as it came, the shapes of its source): a Bash call
//           with a display terminal, a Write call, a sub-agent (subagent_update, session_message, the Agent call's
//           session reference, the child's own text), then a question (elicitation/create); each only to a client that
//           advertises it, as the adapter does. The answer ends the turn: "answer: <action> <content>"
@(init, private = "file")
fake_agent_init :: proc "contextless" () {
	context = runtime.default_context()
	script, is_agent := os.lookup_env(FAKE_AGENT_ENV, context.temp_allocator)
	if !is_agent { return }
	context.allocator = runtime.heap_allocator()
	os.exit(fake_agent_serve(strings.clone(script)))
}

@(private = "file")
fake_send :: proc(text: string) { _, _ = os.write_string(os.stdout, strings.concatenate({text, "\n"}, context.temp_allocator)) }

@(private = "file")
fake_update :: proc(sid, update: string) {
	fake_send(fmt.tprintf(`{{"jsonrpc":"2.0","method":"session/update","params":{{"sessionId":%s,"update":%s}}}}`, tk_json.quote(sid), update))
}

@(private = "file")
fake_reply :: proc(id, result: string) { fake_send(fmt.tprintf(`{{"jsonrpc":"2.0","id":%s,"result":%s}}`, id, result)) }

@(private = "file")
fake_agent_serve :: proc(script: string) -> int {
	buf: [dynamic]u8
	chunk: [4096]u8
	prompt_id := ""   // the turn waiting for its permission's answer (the JSON text of its id)
	mode, model, effort := "default", "gemini-pro", "medium"   // (pro: what its session is set to)
	speed, model_cfg := "normal", "standard"
	web_search := false
	subagents, questions, terminals := false, false, false     // (claude: what the client advertised)
	for {
		nl := strings.index_byte(string(buf[:]), '\n')
		if nl < 0 {
			n, err := os.read(os.stdin, chunk[:])
			if err != nil || n <= 0 { return 0 }
			append(&buf, ..chunk[:n])
			continue
		}
		line := strings.clone(string(buf[:nl]), context.temp_allocator)
		remove_range(&buf, 0, nl + 1)
		v, _ := json.parse_string(line, allocator = context.temp_allocator)
		id := tk_json.to_text(tk_json.get(v, "id"))
		switch tk_json.text(v, "method") {
		case "initialize":
			caps := tk_json.get(v, "params", "clientCapabilities")
			subagents = tk_json.has(caps, "subagents")
			questions = tk_json.has(caps, "elicitation", "form")
			terminals = tk_json.boolean(caps, "_meta", "terminal_output")
			if script == "claude" {
				fake_reply(id, CLAUDE_INITIALIZE)
			} else if script == "pro" {
				fake_reply(id, `{"protocolVersion":1,"agentCapabilities":{"loadSession":false,"promptCapabilities":{"image":true,"audio":false,"embeddedContext":true}},"agentInfo":{"name":"fake","version":"1.0"}}`)
			} else if script == "rest" {
				fake_reply(id, `{"protocolVersion":1,"agentCapabilities":{"loadSession":false},"agentInfo":{"name":"fake","version":"1.0"}}`)
			} else if script == "v2" {
				asked := int(tk_json.number(v, "params", "protocolVersion"))
				fake_reply(id, fmt.tprintf(`{{"protocolVersion":%d,"agentCapabilities":{{"loadSession":false}},"agentInfo":{{"name":"fake-v2","version":"2.0"}}}}`, asked >= 2 ? 2 : 1))
			} else if script == "crash" {
				fake_reply(id, `{"protocolVersion":1,"agentCapabilities":{"loadSession":true},"agentInfo":{"name":"fake","version":"1.0"}}`)
			} else {
				fake_reply(id, `{"protocolVersion":1,"agentCapabilities":{"loadSession":false},"agentInfo":{"name":"fake","version":"1.0"},"authMethods":[{"id":"login","name":"Log in"}]}`)
			}
		case "session/new":
			if script == "claude" {
				fake_reply(id, fmt.tprintf(`{{"sessionId":"ses_fake","modes":{{"currentModeId":"auto","availableModes":[{{"id":"default","name":"Manual"}},{{"id":"auto","name":"Auto"}}]}},"configOptions":[{{"id":"model","name":"Model","category":"model","type":"select","currentValue":"default","options":[{{"value":"default","name":"Default (recommended)"}},{{"value":"opus","name":"Opus 5.5"}}]}},%s]}}`, fake_claude_effort(effort)))
			} else if script == "pro" {
				fake_reply(id, fmt.tprintf(`{{"sessionId":"ses_fake","modes":{{"currentModeId":"default","availableModes":[{{"id":"default","name":"Default"}},{{"id":"plan","name":"Plan","description":"Plans first"}}]}},"models":{{"currentModelId":"gemini-pro","availableModels":[{{"modelId":"gemini-pro","name":"Gemini Pro"}},{{"modelId":"gemini-flash","name":"Gemini Flash"}}]}},"configOptions":%s}}`, fake_effort(effort)))
				fake_update("ses_fake", `{"sessionUpdate":"available_commands_update","availableCommands":[{"name":"review","description":"Review the changes","input":{"hint":"what to review"}}]}`)
			} else if script == "rest" {
				fake_reply(id, fmt.tprintf(`{{"sessionId":"ses_fake","configOptions":%s}}`, fake_rest_options(model, speed, model_cfg, web_search)))
			} else if script == "auth" {
				fake_send(fmt.tprintf(`{{"jsonrpc":"2.0","id":%s,"error":{{"code":-32000,"message":"Authentication required"}}}}`, id))
			} else {
				fake_reply(id, `{"sessionId":"ses_fake"}`)
			}
		case "session/load":
			sid := tk_json.text(v, "params", "sessionId")
			fake_update(sid, `{"sessionUpdate":"user_message_chunk","content":{"type":"text","text":"replayed prompt"}}`)
			fake_update(sid, `{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"replayed answer"}}`)
			fake_reply(id, "{}")
		case "session/set_mode":
			mode = strings.clone(tk_json.text(v, "params", "modeId"))
			fake_reply(id, "{}")
		case "session/set_model":
			model = strings.clone(tk_json.text(v, "params", "modelId"))
			fake_reply(id, "{}")
		case "session/set_config_option":
			cid := tk_json.text(v, "params", "configId")
			if script == "rest" {
				switch cid {
				case "model":        model = strings.clone(tk_json.text(v, "params", "value"))
				case "speed":        speed = strings.clone(tk_json.text(v, "params", "value"))
				case "model_config": model_cfg = strings.clone(tk_json.text(v, "params", "value"))
				case "web_search":   web_search = tk_json.boolean(v, "params", "value")
				}
				fake_reply(id, fmt.tprintf(`{{"configOptions":%s}}`, fake_rest_options(model, speed, model_cfg, web_search)))
			} else {
				effort = strings.clone(tk_json.text(v, "params", "value"))
				if script == "claude" {
					fake_reply(id, fmt.tprintf(`{{"configOptions":[%s]}}`, fake_claude_effort(effort)))
				} else {
					fake_reply(id, fmt.tprintf(`{{"configOptions":%s}}`, fake_effort(effort)))
				}
			}
		case "session/prompt":
			if script == "claude" {
				sid := tk_json.text(v, "params", "sessionId")
				if terminals {
					// (as 0.113.0 sent them: name capitalised, rawInput in pieces, the output as a delta, then the exit)
					fake_update(sid, `{"_meta":{"claudeCode":{"toolName":"Bash"},"terminal_info":{"terminal_id":"toolu_1"}},"toolCallId":"toolu_1","sessionUpdate":"tool_call","name":"Bash","rawInput":{},"status":"pending","title":"Terminal","kind":"execute","content":[{"type":"terminal","terminalId":"toolu_1"}]}`)
					fake_update(sid, `{"_meta":{"claudeCode":{"toolName":"Bash"}},"toolCallId":"toolu_1","sessionUpdate":"tool_call_update","rawInput":{"command":"ls"},"title":"ls"}`)
					fake_update(sid, `{"_meta":{"claudeCode":{"toolName":"Bash"}},"toolCallId":"toolu_1","sessionUpdate":"tool_call_update","rawInput":{"command":"ls","description":"List files"}}`)
					fake_update(sid, `{"_meta":{"claudeCode":{"toolResponse":{"stdout":"a.txt\nb.txt","stderr":"","interrupted":false},"toolName":"Bash"}},"toolCallId":"toolu_1","sessionUpdate":"tool_call_update"}`)
					fake_update(sid, `{"_meta":{"terminal_output_delta":{"terminal_id":"toolu_1","data":"a.txt\nb.txt\n"}},"toolCallId":"toolu_1","sessionUpdate":"tool_call_update"}`)
					fake_update(sid, `{"_meta":{"claudeCode":{"toolName":"Bash"},"terminal_exit":{"terminal_id":"toolu_1","exit_code":0,"signal":null}},"toolCallId":"toolu_1","sessionUpdate":"tool_call_update","status":"completed"}`)
				} else {
					fake_update(sid, `{"sessionUpdate":"tool_call","toolCallId":"toolu_1","title":"ls","kind":"execute","status":"pending","rawInput":{"command":"ls","description":"List files"},"_meta":{"claudeCode":{"toolName":"Bash"}}}`)
					fake_update(sid, `{"sessionUpdate":"tool_call_update","toolCallId":"toolu_1","status":"completed","content":[{"type":"content","content":{"type":"text","text":"(console) a.txt b.txt"}}],"_meta":{"claudeCode":{"toolName":"Bash"}}}`)
				}
				fake_update(sid, `{"sessionUpdate":"tool_call","toolCallId":"toolu_2","title":"Write /tmp/c.txt","kind":"edit","status":"pending","rawInput":{"file_path":"/tmp/c.txt","content":"hi"},"locations":[{"path":"/tmp/c.txt"}],"_meta":{"claudeCode":{"toolName":"Write"}}}`)
				fake_update(sid, `{"sessionUpdate":"tool_call_update","toolCallId":"toolu_2","status":"completed","_meta":{"claudeCode":{"toolName":"Write"}}}`)
				if subagents {
					// (as 0.113.0 sent them to a client that advertises subagents: no Agent call; the task as a message on both
					// sessions, the child's report as a message back)
					fake_update(sid, `{"sessionUpdate":"subagent_update","sessionId":"ses_child","title":"Find the tests","description":"Explore","capabilities":{"cancel":{}},"state":{"state":"running"}}`)
					fake_update(sid, `{"sessionUpdate":"session_message","messageId":"toolu_3","senderSessionId":"ses_fake","recipientSessionId":"ses_child","content":[{"type":"text","text":"Find the tests in src"}],"recipientMessageId":"toolu_3"}`)
					fake_update("ses_child", `{"sessionUpdate":"session_message","messageId":"toolu_3","senderSessionId":"ses_fake","recipientSessionId":"ses_child","content":[{"type":"text","text":"Find the tests in src"}],"senderMessageId":"toolu_3"}`)
					fake_update("ses_child", `{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"Found 3 tests"}}`)
					fake_update(sid, `{"sessionUpdate":"subagent_update","sessionId":"ses_child","state":{"state":"idle","stopReason":"end_turn"}}`)
					fake_update(sid, `{"sessionUpdate":"session_message","messageId":"toolu_3:reply","senderSessionId":"ses_child","recipientSessionId":"ses_fake","content":[{"type":"text","text":"<tools-used-before-summary>Bash</tools-used-before-summary>\n"},{"type":"text","text":"Found 3 tests"}]}`)
				}
				if questions {
					fake_send(fmt.tprintf(`{{"jsonrpc":"2.0","id":901,"method":"elicitation/create","params":{{"mode":"form","sessionId":%s,"toolCallId":"toolu_4","message":"Which framework?","requestedSchema":{{"type":"object","properties":{{"question_0_custom":{{"type":"string","title":"Other","description":"Type your own answer"}},"question_0":{{"type":"string","title":"Framework","oneOf":[{{"const":"odin","title":"odin"}},{{"const":"rust","title":"rust","description":"The other one"}}]}}}}}}}}}}`, tk_json.quote(sid)))
					prompt_id = strings.clone(id)
				} else {
					fake_update(sid, `{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"answer: none"}}`)
					fake_reply(id, `{"stopReason":"end_turn"}`)
				}
				continue
			}
			if script == "pro" {
				b := strings.builder_make(context.temp_allocator)
				strings.write_string(&b, "got:")
				for block in tk_json.array(v, "params", "prompt") {
					kind := tk_json.text(block, "type")
					what := ""
					switch kind {
					case "text":          what = tk_json.text(block, "text")
					case "image":         what = fmt.tprintf("%s %s", tk_json.text(block, "mimeType"), tk_json.text(block, "data"))
					case "resource_link": what = tk_json.text(block, "uri")
					case "resource":      what = fmt.tprintf("%s %s", tk_json.text(block, "resource", "mimeType"), tk_json.text(block, "resource", "blob"))
					}
					fmt.sbprintf(&b, " [%s %s]", kind, what)
				}
				fmt.sbprintf(&b, " mode=%s model=%s effort=%s", mode, model, effort)
				fake_update(tk_json.text(v, "params", "sessionId"), fmt.tprintf(`{{"sessionUpdate":"agent_message_chunk","content":{{"type":"text","text":%s}}}}`, tk_json.quote(strings.to_string(b))))
				fake_reply(id, `{"stopReason":"end_turn"}`)
				continue
			}
			if script == "rest" {
				sid := tk_json.text(v, "params", "sessionId")
				fake_update(sid, `{"sessionUpdate":"notice","level":"warning","title":"Rate limit","message":"Slowing down"}`)
				fake_update(sid, `{"sessionUpdate":"notice","level":"error","message":"Tool quota hit"}`)
				fake_update(sid, `{"sessionUpdate":"plan_update","entries":[{"content":"Step 1","status":"in_progress","priority":"high"}]}`)
				fake_update(sid, `{"sessionUpdate":"plan_removed"}`)
				fake_update(sid, `{"sessionUpdate":"background_task_update","taskId":"bg_1","command":"cargo test","status":"running","output":"running 4 tests\n"}`)
				fake_update(sid, `{"sessionUpdate":"background_task_update","taskId":"bg_1","status":"completed","exitCode":0,"output":"ok\n"}`)
				fake_update(sid, `{"sessionUpdate":"compaction_update","status":"completed"}`)
				fake_update(sid, fmt.tprintf(`{{"sessionUpdate":"agent_message_chunk","content":{{"type":"text","text":"speed=%s cfg=%s web=%v"}}}}`, speed, model_cfg, web_search))
				fake_reply(id, `{"stopReason":"max_tokens"}`)
				continue
			}
			if script == "v2" {
				sid := tk_json.text(v, "params", "sessionId")
				fake_reply(id, `{"messageId":"m_v2"}`)
				fake_update(sid, `{"sessionUpdate":"state_update","state":"running","background":[{"id":"bg_v2","title":"watch build","status":"running"}]}`)
				fake_update(sid, `{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"from v2"}}`)
				fake_update(sid, `{"sessionUpdate":"state_update","state":"idle","stopReason":"end_turn","background":[]}`)
				continue
			}
			if script == "bg_turn" {
				sid := tk_json.text(v, "params", "sessionId")
				text := ""
				for block in tk_json.array(v, "params", "prompt") {
					if tk_json.text(block, "type") == "text" { text = tk_json.text(block, "text"); break }
				}
				if prompt_id == "" {
					// Prompt 1: stream a response and hold session/prompt open (as agy acp does while timers/subagents run).
					fake_update(sid, `{"sessionUpdate":"tool_call","toolCallId":"bg_sched","name":"schedule","status":"running","rawInput":{"DurationSeconds":30}}`)
					fake_update(sid, `{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"waiting on background"}}`)
					prompt_id = strings.clone(id)
				} else {
					// Prompt 2 arrives while Prompt 1 is still pending: agy acp resolves Prompt 1 immediately, then runs Prompt 2.
					fake_reply(prompt_id, `{"stopReason":"end_turn"}`)
					prompt_id = ""
					fake_update(sid, fmt.tprintf(`{{"sessionUpdate":"agent_message_chunk","content":{{"type":"text","text":"follow-up got: %s"}}}}`, text))
					fake_update(sid, `{"sessionUpdate":"tool_call_update","toolCallId":"bg_sched","status":"completed","rawOutput":"timer_done"}`)
					fake_reply(id, `{"stopReason":"end_turn"}`)
				}
				continue
			}
			if script == "crash" {
				_, _ = os.write_string(os.stderr, "panic: the model went away\n")
				return 3
			}
			sid := tk_json.text(v, "params", "sessionId")
			fake_update(sid, `{"sessionUpdate":"agent_thought_chunk","content":{"type":"text","text":"Looking at the folder."}}`)
			fake_update(sid, `{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"Hello "}}`)
			fake_update(sid, `{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"world"}}`)
			fake_update(sid, `{"sessionUpdate":"tool_call","toolCallId":"t1","title":"List the files","kind":"execute","status":"pending","rawInput":{"command":"ls"}}`)
			fake_update(sid, `{"sessionUpdate":"tool_call_update","toolCallId":"t1","status":"completed","content":[{"type":"content","content":{"type":"text","text":"a.txt"}}]}`)
			fake_update(sid, `{"sessionUpdate":"plan","entries":[{"content":"Read a.txt","priority":"high","status":"completed"},{"content":"Write b.txt","priority":"medium","status":"pending"}]}`)
			fake_send(fmt.tprintf(`{{"jsonrpc":"2.0","id":900,"method":"session/request_permission","params":{{"sessionId":%s,"toolCall":{{"toolCallId":"t2","title":"Write b.txt","kind":"edit","locations":[{{"path":"/tmp/b.txt"}}]}},"options":[{{"optionId":"yes","name":"Allow","kind":"allow_once"}},{{"optionId":"no","name":"Reject","kind":"reject_once"}}]}}}}`, tk_json.quote(sid)))
			prompt_id = strings.clone(id)
		case "":
			// an answer: the question's (claude), the permission's (chat)
			if tk_json.integer(v, "id") == 901 && prompt_id != "" {
				text := fmt.tprintf("answer: %s %s", tk_json.text(v, "result", "action"), tk_json.to_text(tk_json.get(v, "result", "content")))
				fake_update("ses_fake", fmt.tprintf(`{{"sessionUpdate":"agent_message_chunk","content":{{"type":"text","text":%s}}}}`, tk_json.quote(text)))
				fake_reply(prompt_id, `{"stopReason":"end_turn"}`)
				prompt_id = ""
				continue
			}
			if tk_json.integer(v, "id") != 900 || prompt_id == "" { continue }
			if tk_json.text(v, "result", "outcome", "outcome") == "cancelled" {
				fake_reply(prompt_id, `{"stopReason":"cancelled"}`)
			} else {
				fake_update("ses_fake", fmt.tprintf(`{{"sessionUpdate":"agent_message_chunk","content":{{"type":"text","text":"done: %s"}}}}`, tk_json.text(v, "result", "outcome", "optionId")))
				fake_reply(prompt_id, `{"stopReason":"end_turn"}`)
			}
			prompt_id = ""
		case "session/cancel":
			// (the client answers the permission with cancelled: the turn ends there)
		case:
			if id != "null" && id != "" { fake_send(fmt.tprintf(`{{"jsonrpc":"2.0","id":%s,"error":{{"code":-32601,"message":"no"}}}}`, id)) }
		}
		free_all(context.temp_allocator)
	}
}

// claude-agent-acp 0.113.0's answer to initialize, as it came on this computer.
@(private = "file")
CLAUDE_INITIALIZE :: `{"protocolVersion":1,"agentCapabilities":{"_meta":{"claudeCode":{"promptQueueing":true},"authStatus":{}},"promptCapabilities":{"image":true,"embeddedContext":true},"mcpCapabilities":{"http":true,"sse":true,"acp":true},"auth":{"logout":{},"status":{}},"providers":{},"loadSession":true,"sessionCapabilities":{"additionalDirectories":{},"close":{},"delete":{},"fork":{},"list":{},"options":{},"resume":{},"status":{},"systemPrompt":{"mode":{"override":{}}},"title":{}}},"agentInfo":{"name":"@agentclientprotocol/claude-agent-acp","title":"Claude Agent","version":"0.113.0"},"authMethods":[],"_meta":{"steering":{"supported":true}}}`

// Claude's level of thought: its first value is "default".
@(private = "file")
fake_claude_effort :: proc(current: string) -> string {
	return fmt.tprintf(`{{"id":"effort","name":"Effort","category":"thought_level","type":"select","currentValue":%s,"options":[{{"value":"default","name":"Default"}},{{"value":"low","name":"Low"}},{{"value":"high","name":"High"}}]}}`, tk_json.quote(current))
}

// The level of thought as a config option of category thought_level, set to `current`.
@(private = "file")
fake_effort :: proc(current: string) -> string {
	return fmt.tprintf(`[{{"id":"effort","name":"Effort","category":"thought_level","type":"select","currentValue":%s,"options":[{{"value":"low","name":"Low"}},{{"value":"medium","name":"Medium"}},{{"value":"high","name":"High"}}]}}]`, tk_json.quote(current))
}

@(private = "file")
fake_rest_options :: proc(model, speed, model_cfg: string, web_search: bool) -> string {
	return fmt.tprintf(
		`[{{"id":"model","name":"Model","category":"model","type":"select","currentValue":%s,"options":[{{"value":"gemini-pro","name":"Gemini Pro"}}]}},` +
		`{{"id":"speed","name":"Speed","category":"speed","type":"select","currentValue":%s,"options":[{{"value":"flex","name":"Flex"}},{{"value":"normal","name":"Normal"}},{{"value":"fast","name":"Fast"}}]}},` +
		`{{"id":"model_config","name":"Context window","category":"model_config","type":"select","currentValue":%s,"options":[{{"value":"standard","name":"200K"}},{{"value":"1m","name":"1M"}}]}},` +
		`{{"id":"web_search","name":"Web search","category":"tools","type":"boolean","currentValue":%v}}]`,
		tk_json.quote(model), tk_json.quote(speed), tk_json.quote(model_cfg), web_search,
	)
}

// An App of the bench (no window) connected to the fake agent running a script.
@(private = "file")
fake_agent_app :: proc(script: string) -> ^App {
	app := bench_new()
	the_app = app   // (the posts of the stream and of the agent read it, as they do on the interface's thread)
	fake_agent_connect(app, script)
	return app
}

@(private = "file")
fake_agent_connect :: proc(app: ^App, script: string, name := "Fake") {
	env := make([dynamic]string, context.temp_allocator)
	here, _ := os.environ(context.temp_allocator)
	for e in here { if !strings.has_prefix(e, FAKE_AGENT_ENV + "=") { append(&env, e) } }
	append(&env, fmt.tprintf("%s=%s", FAKE_AGENT_ENV, script))
	dir, _ := os.get_working_directory(context.temp_allocator)
	s := Server{name = name, command = process.executable_path(), folder = dir}
	c := acp_conn_make(app, s, env[:])
	app.conn = c
	app.link = .Connecting
	acp_start(c.acp)
}

// The posts run until the condition holds, within a bound (a test never waits for a fixed time).
@(private = "file")
settle :: proc(t: ^testing.T, app: ^App, done: proc(app: ^App) -> bool, what: string, loc := #caller_location) -> bool {
	start := time.tick_now()
	for time.tick_since(start) < 15 * time.Second {
		ui.drain_posts(&app.state, max(int))
		if done(app) { return true }
		time.sleep(2 * time.Millisecond)
	}
	testing.expectf(t, false, "%s: not within the bound", what, loc = loc)
	return false
}

// The agent's connection stopped and freed, as the program does when it leaves a server.
@(private = "file")
fake_agent_end :: proc(t: ^testing.T, app: ^App) {
	c := app.conn
	conn_stop(c)
	settle(t, app, proc(app: ^App) -> bool { return app.conn.holders == 1 }, "the agent ended")
	app.conn = nil
	conn_release(app, c)
}

@(private = "file")
shown_text :: proc(app: ^App) -> string {
	b := strings.builder_make(context.temp_allocator)
	for &m in main_pane(app).chat.messages {
		if m.kind == .User { fmt.sbprintf(&b, "[user %s]", m.text) }
		for &p in m.parts {
			switch p.kind {
			case .Text:      fmt.sbprintf(&b, "[text %s]", string(p.text[:]))
			case .Reasoning: fmt.sbprintf(&b, "[thinking %s]", string(p.text[:]))
			case .Tool:      fmt.sbprintf(&b, "[%s %v %s]", p.tool_name, p.status, p.output)
			}
		}
	}
	return strings.to_string(b)
}

// A prompt from the home page: a session made by session/new, the prompt sent, the turn streamed as Tower's events
// (thinking, text, a call and its output, the plan as a todo list), the permission's card and its answer, the end; then
// the page read again at the end of the run (from what the connection kept) says the same.
@(test)
an_agent_answers_a_prompt_with_its_calls_and_a_permission :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := fake_agent_app("chat")
	settle(t, app, proc(app: ^App) -> bool { return online(app) }, "initialize")
	pane := main_pane(app)
	outgoing_composer(app, pane, "hi", "")
	settle(t, app, proc(app: ^App) -> bool { return len(app.permissions) == 1 }, "the permission")
	text := shown_text(app)
	testing.expectf(t, strings.contains(text, "[user hi]"), "the prompt shows: %s", text)
	testing.expectf(t, strings.contains(text, "[thinking Looking at the folder.]"), "the thinking: %s", text)
	testing.expectf(t, strings.contains(text, "[text Hello world]"), "the text, its pieces joined: %s", text)
	testing.expectf(t, strings.contains(text, "[bash Done a.txt]"), "the call, its output: %s", text)
	testing.expectf(t, strings.contains(text, "[todowrite Done"), "the plan as a todo list: %s", text)
	testing.expect(t, pane.chat.busy, "it runs")
	p := app.permissions[0]
	testing.expect_value(t, p.session, pane.chat.id)
	testing.expect_value(t, p.message, "Write b.txt")
	testing.expect(t, !p.savable, "it offers no allow_always: no Always")
	reply_permission(app, &app.permissions[0], "once")
	settle(t, app, proc(app: ^App) -> bool { return !main_pane(app).chat.busy && strings.contains(shown_text(app), "done: yes") }, "the turn's end")
	testing.expect_value(t, len(app.permissions), 0)
	// (the page read again at the run's end: Messages, answered from what was kept)
	settle(t, app, proc(app: ^App) -> bool { return main_pane(app).chat.loaded && !main_pane(app).chat.loading && app.pending == 0 }, "the page")
	text = shown_text(app)
	testing.expectf(t, strings.contains(text, "[user hi]") && strings.contains(text, "[text Hello world]") && strings.contains(text, "done: yes"), "the page says it all: %s", text)
	testing.expect_value(t, len(app.sessions), 1)
	testing.expect_value(t, app.conn.acp.unsupported, 0)
	testing.expect_value(t, app.cx.refused, 0)
	// (it announced no modes, models, commands or files: their controls are absent)
	testing.expect(t, app.conn.caps & {.Agents, .Models, .Commands, .Attachments} == {}, "nothing it did not announce")
	fake_agent_end(t, app)
}

// The text of the last answer shown (temp).
@(private = "file")
last_answer :: proc(app: ^App) -> string {
	msgs := main_pane(app).chat.messages
	#reverse for &m in msgs {
		if m.kind != .Assistant { continue }
		for &p in m.parts { if p.kind == .Text { return string(p.text[:]) } }
	}
	return ""
}

// A prompt to the pro agent, sent and answered: what the agent says it got. (Temp.)
@(private = "file")
pro_prompt :: proc(t: ^testing.T, app: ^App, text: string) -> string {
	n := len(main_pane(app).chat.messages)
	outgoing_composer(app, main_pane(app), text, "")
	@(static) before: int
	before = n
	settle(t, app, proc(app: ^App) -> bool {
		c := &main_pane(app).chat
		return len(c.messages) > before && !c.busy && strings.has_prefix(last_answer(app), "got:") && app.pending == 0
	}, "the answer")
	return strings.clone(last_answer(app), context.temp_allocator)
}

// The modes, the models and the level of thought that a session announces are the composer's agents, models and
// variants; the session's own values show; a choice in the composer is the agent's method for it (set_mode, set_model,
// set_config_option), answered before the next prompt goes.
@(test)
an_agent_s_modes_models_and_levels_are_the_composer_s :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := fake_agent_app("pro")
	settle(t, app, proc(app: ^App) -> bool { return online(app) }, "initialize")
	testing.expect(t, !caps_has(app, .Agents) && !caps_has(app, .Models), "nothing before a session announces it")
	got := pro_prompt(t, app, "hi")
	testing.expectf(t, strings.contains(got, "mode=default model=gemini-pro effort=medium"), "its defaults: %s", got)
	settle(t, app, proc(app: ^App) -> bool { return len(app.agents) == 2 && len(app.models) == 2 }, "the lists")
	testing.expect(t, caps_has(app, .Agents) && caps_has(app, .Models), "the pickers are offered")
	testing.expect_value(t, app.agents[1].id, "plan")
	testing.expect_value(t, app.agents[1].mode, "primary")
	testing.expect_value(t, app.models[0].provider, "Fake")
	testing.expect_value(t, app.models[0].efforts, "low, medium, high")
	pane := main_pane(app)
	model, provider := shown_model(app, pane)
	testing.expect_value(t, model, "gemini-pro")
	testing.expect_value(t, provider, "Fake")
	testing.expect_value(t, shown_agent(app, pane), "default")
	testing.expect_value(t, shown_variant(app, pane), "medium")
	choose_agent(app, pane, "plan")
	model_choose(app, pane, model_key("Fake", "gemini-flash"))
	choose_variant(app, pane, "high")
	settle(t, app, proc(app: ^App) -> bool {
		c := &main_pane(app).chat
		return c.agent == "plan" && c.model == "gemini-flash" && c.variant == "high" && app.pending == 0
	}, "the session's own values")
	got = pro_prompt(t, app, "again")
	testing.expectf(t, strings.contains(got, "mode=plan model=gemini-flash effort=high"), "set on the agent: %s", got)
	testing.expect_value(t, app.conn.acp.unsupported, 0)
	testing.expect_value(t, app.cx.refused, 0)
	fake_agent_end(t, app)
}

// The commands an agent announces are the composer's slash commands; one sent is the prompt's text.
@(test)
an_agent_s_commands_are_slash_commands :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := fake_agent_app("pro")
	settle(t, app, proc(app: ^App) -> bool { return online(app) }, "initialize")
	testing.expect(t, !caps_has(app, .Commands), "none before it announces them")
	pro_prompt(t, app, "hi")
	settle(t, app, proc(app: ^App) -> bool { return slash_known(app, "review") }, "the commands")
	testing.expect(t, caps_has(app, .Commands), "the commands are offered")
	testing.expect_value(t, app.cx.slash[0].description, "Review the changes")
	pane := main_pane(app)
	testing.expect(t, slash_send(app, pane, "/review the diff"), "a command")
	@(static) n: int
	n = len(pane.chat.messages)
	settle(t, app, proc(app: ^App) -> bool {
		return len(main_pane(app).chat.messages) > n && !main_pane(app).chat.busy && strings.contains(last_answer(app), "[text /review the diff]") && app.pending == 0
	}, "the command's answer")
	testing.expect_value(t, app.cx.refused, 0)
	fake_agent_end(t, app)
}

// Files with a prompt, when the agent announces them: an image is an image block, another file an embedded resource, a
// file named with @ a link; the @ list is read from this computer's disk.
@(test)
an_agent_takes_images_files_and_mentions :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := fake_agent_app("pro")
	settle(t, app, proc(app: ^App) -> bool { return online(app) && caps_has(app, .Attachments) }, "initialize")
	pane := main_pane(app)
	append(&pane.composer.attachments, attachment_of("data:image/png;base64,iVBORw0KGgo=", "a.png"))
	append(&pane.composer.attachments, attachment_of("data:application/pdf;base64,JVBERi0=", "b.pdf"))
	append(&pane.composer.mentions.chosen, Mention{.File, strings.clone("@c.txt"), strings.clone("file:///tmp/c.txt"), strings.clone("c.txt")})
	got := pro_prompt(t, app, "look at @c.txt")
	testing.expectf(t, strings.contains(got, "[text look at @c.txt]"), "the text: %s", got)
	testing.expectf(t, strings.contains(got, "[image image/png iVBORw0KGgo=]"), "the image: %s", got)
	testing.expectf(t, strings.contains(got, "[resource application/pdf JVBERi0=]"), "the file: %s", got)
	testing.expectf(t, strings.contains(got, "[resource_link file:///tmp/c.txt]"), "the mention: %s", got)
	// (the @ list: the folder this test runs in, from the disk)
	m := &pane.composer.mentions
	m.open = true
	delete(m.query)
	m.query = strings.clone("acp_test")
	dir, _ := os.get_working_directory(context.temp_allocator)
	request(app, .Mention_Files, "GET", fmt.tprintf("/api/fs/find?%s&query=acp_test&type=file&limit=10", location_query(dir)), reading = &m.read, pane = pane)
	settle(t, app, proc(app: ^App) -> bool { return len(main_pane(app).composer.mentions.hits) > 0 }, "the @ list")
	testing.expect_value(t, m.hits[0].label, "src/acp_test.odin")
	testing.expect_value(t, app.cx.refused, 0)
	testing.expect_value(t, app.conn.acp.unsupported, 0)
	fake_agent_end(t, app)
}

// The parts of a conversation's tool calls, by name (temp).
@(private = "file")
tool_parts :: proc(app: ^App, name: string) -> []^Part {
	out := make([dynamic]^Part, context.temp_allocator)
	for &m in main_pane(app).chat.messages { for &p in m.parts { if p.kind == .Tool && p.tool_name == name { append(&out, &p) } } }
	return out[:]
}

// A turn of Claude Code (claude-agent-acp): its Bash call shows its terminal's raw output, its Write call is Tower's
// write, its sub-agent is a child session of the connection with its card in the parent (agent, prompt, session), and the
// child's own text is in the child's page.
@(test)
claude_code_s_tools_terminal_and_sub_agents :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := fake_agent_app("claude")
	settle(t, app, proc(app: ^App) -> bool { return online(app) }, "initialize")
	pane := main_pane(app)
	outgoing_composer(app, pane, "look around", "")
	settle(t, app, proc(app: ^App) -> bool { return len(app.cx.forms) == 1 }, "the question")
	// (dismissed: the turn ends; the question has its own test)
	form_dismiss(app, app.cx.forms[0])
	settle(t, app, proc(app: ^App) -> bool { return !main_pane(app).chat.busy && strings.has_prefix(last_answer(app), "answer:") && app.pending == 0 }, "the turn's end")
	testing.expectf(t, strings.contains(last_answer(app), "answer: decline"), "a dismissal declines: %s", last_answer(app))
	bash := tool_parts(app, "bash")
	testing.expect_value(t, len(bash), 1)
	if len(bash) == 1 { testing.expect_value(t, bash[0].output, "a.txt\nb.txt\n") }
	testing.expect_value(t, len(tool_parts(app, "write")), 1)
	card: ^Part
	for &m in pane.chat.messages { for &p in m.parts { if p.kind == .Tool && p.sub_session != "" { card = &p } } }
	testing.expect(t, card != nil, "the sub-agent's card")
	if card != nil {
		testing.expect_value(t, card.sub_session, "ses_child")
		testing.expect_value(t, card.sub_agent, "Explore")
		testing.expect_value(t, card.sub_prompt, "Find the tests in src")
		testing.expect_value(t, card.sub_desc, "Find the tests")
		testing.expect(t, card.done, "the reply ends the card")
		testing.expect_value(t, card.output, "Found 3 tests")
	}
	// (the report is the card's: never a user message of the parent)
	for m in pane.chat.messages { testing.expect(t, !(m.kind == .User && strings.contains(m.text, "Found 3 tests")), "the report is not a user message") }
	testing.expect(t, caps_has(app, .Children), "sub-agents are offered")
	// (the frame's deferred_tick reads the children after its debounce: asked here, then run as it would)
	testing.expect(t, ui.deferred_in_ms(&app.cx.due[.Children]) > 0, "the children are read again")
	load_children(app, pane)
	settle(t, app, proc(app: ^App) -> bool { return find_child(&main_pane(app).chat, "ses_child") != nil }, "the child in the parent's list")
	child := find_child(&pane.chat, "ses_child")
	testing.expect_value(t, child.parent, "ses_fake")
	testing.expect_value(t, child.title, "Find the tests")
	testing.expect(t, !(app.busy["ses_child"] or_else false), "the child's run ended")
	// (its own page: the task it got, then its text)
	sync_lock_and_page :: proc(app: ^App) -> string {
		a := app.conn.acp
		sync.lock(&a.lock)
		defer sync.unlock(&a.lock)
		for s in a.sessions { if s.id == "ses_child" { return acp_page(a, s) } }
		return ""
	}
	page := sync_lock_and_page(app)
	testing.expectf(t, strings.contains(page, "Find the tests") && strings.contains(page, "Found 3 tests"), "the child's page: %s", page)
	testing.expect_value(t, app.conn.acp.unsupported, 0)
	testing.expect_value(t, app.cx.refused, 0)
	fake_agent_end(t, app)
}

// A question of Claude Code (elicitation/create, as its AskUserQuestion tool makes it) is a form: a field per property,
// in the order of their keys, a choice with its options; the answer goes back as accept with the content.
@(test)
claude_code_s_questions_are_forms :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := fake_agent_app("claude")
	settle(t, app, proc(app: ^App) -> bool { return online(app) }, "initialize")
	testing.expect(t, !caps_has(app, .Questions), "no forms before one comes")
	outgoing_composer(app, main_pane(app), "ask me", "")
	settle(t, app, proc(app: ^App) -> bool { return len(app.cx.forms) == 1 }, "the question")
	testing.expect(t, caps_has(app, .Questions), "forms are offered")
	f := app.cx.forms[0]
	testing.expect_value(t, f.title, "Which framework?")
	testing.expect_value(t, f.session, "ses_fake")
	testing.expect_value(t, len(f.fields), 2)
	if len(f.fields) == 2 {
		testing.expect_value(t, f.fields[0].key, "question_0")
		testing.expect_value(t, f.fields[0].title, "Framework")
		testing.expect_value(t, len(f.fields[0].options), 2)
		testing.expect_value(t, f.fields[0].options[1].description, "The other one")
		testing.expect_value(t, f.fields[1].key, "question_0_custom")
		f.fields[0].choice = 1
	}
	body, problem, _ := form_answer(f)
	testing.expect_value(t, problem, "")
	request(app, .Form_Reply, "POST", fmt.tprintf("/api/session/%s/form/%s/reply", f.session, f.id), body, f.id)
	settle(t, app, proc(app: ^App) -> bool { return len(app.cx.forms) == 0 && !main_pane(app).chat.busy && strings.has_prefix(last_answer(app), "answer:") && app.pending == 0 }, "the answer")
	testing.expectf(t, strings.contains(last_answer(app), `answer: accept {"question_0":"rust"}`), "the answer: %s", last_answer(app))
	testing.expect_value(t, app.cx.refused, 0)
	fake_agent_end(t, app)
}

// Claude's level named "default" is the composer's own default: not among the variants, and set again by it.
@(test)
claude_code_s_default_level_is_the_composer_s :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := fake_agent_app("claude")
	settle(t, app, proc(app: ^App) -> bool { return online(app) }, "initialize")
	outgoing_composer(app, main_pane(app), "ask me", "")
	settle(t, app, proc(app: ^App) -> bool { return len(app.cx.forms) == 1 && len(app.models) == 2 }, "the session")
	testing.expect_value(t, app.models[0].efforts, "low, high")
	pane := main_pane(app)
	choose_variant(app, pane, "high")
	settle(t, app, proc(app: ^App) -> bool { return main_pane(app).chat.variant == "high" && app.pending == 0 }, "high")
	choose_variant(app, pane, "")
	settle(t, app, proc(app: ^App) -> bool { return main_pane(app).chat.variant == "" && app.pending == 0 }, "the default again")
	form_dismiss(app, app.cx.forms[0])
	settle(t, app, proc(app: ^App) -> bool { return !main_pane(app).chat.busy && app.pending == 0 }, "the turn's end")
	fake_agent_end(t, app)
}

// The Claude Code preset runs its adapter through npx when the PATH has npx and not the adapter; the sign-in is claude's
// either way.
@(test)
the_claude_code_preset_goes_through_npx :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	claude: Agent_Preset
	for p in AGENT_PRESETS { if p.label == "Claude Code" { claude = p } }
	testing.expect_value(t, preset_command(claude, .Found), "claude-agent-acp")
	testing.expect_value(t, preset_command(claude, .Through_Npx), "npx -y @agentclientprotocol/claude-agent-acp")
	login := acp_login_command(claude.npx)
	defer delete(login)
	testing.expect_value(t, login, "claude")
}

// Stop while the agent waits for a permission: session/cancel, the permission answered cancelled (ACP v1), its card
// gone, the turn ended by the agent with the stop reason cancelled.
@(test)
stop_cancels_the_turn_and_its_permission :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := fake_agent_app("chat")
	settle(t, app, proc(app: ^App) -> bool { return online(app) }, "initialize")
	pane := main_pane(app)
	outgoing_composer(app, pane, "hi", "")
	settle(t, app, proc(app: ^App) -> bool { return len(app.permissions) == 1 }, "the permission")
	stop_run(app, pane)
	settle(t, app, proc(app: ^App) -> bool { return !main_pane(app).chat.busy && len(app.permissions) == 0 }, "the stop")
	text := shown_text(app)
	testing.expectf(t, !strings.contains(text, "done:"), "no option was chosen: %s", text)
	settle(t, app, proc(app: ^App) -> bool { return app.pending == 0 }, "the page")
	msgs := main_pane(app).chat.messages
	testing.expect_value(t, msgs[len(msgs) - 1].finish, "cancelled")
	fake_agent_end(t, app)
}

// An agent that asks for a sign-in: the link says so, the home page has the command to run; the prompt comes back to
// the composer.
@(test)
a_sign_in_shows_its_command :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := fake_agent_app("auth")
	settle(t, app, proc(app: ^App) -> bool { return online(app) }, "initialize")
	outgoing_composer(app, main_pane(app), "hi", "")
	settle(t, app, proc(app: ^App) -> bool { return app.link == .Agent_Sign_In && app.pending == 0 }, "the sign-in")
	testing.expectf(t, strings.has_suffix(app.conn.acp.login, " --login"), "the command: %q", app.conn.acp.login)
	testing.expect_value(t, link_word(app), "sign-in needed")
	testing.expect_value(t, ui.text_edit_string(&main_pane(app).composer.area), "hi")
	fake_agent_end(t, app)
}

// The agent crashes mid-turn: below 3 crashes it enters Retrying, restarts automatically, comes back Online and reloads
// the open session (session/load); on the 3rd crash it suspends (Agent_Ended, suspended = true) with stderr preserved.
@(test)
an_agent_that_ends_says_why :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := fake_agent_app("crash")
	app.conn.acp.retry_ms = 20
	settle(t, app, proc(app: ^App) -> bool { return online(app) }, "initialize")
	// Crash #1: restarts automatically and replays the open session via session/load.
	outgoing_composer(app, main_pane(app), "hi", "")
	settle(t, app, proc(app: ^App) -> bool { return app.link == .Retrying }, "crash 1 retrying")
	testing.expect(t, !main_pane(app).chat.busy, "no run goes on after crash 1")
	settle(t, app, proc(app: ^App) -> bool { return online(app) && strings.contains(shown_text(app), "replayed answer") }, "restart 1 online and reloaded")
	// session/load replay must replace stale mirror messages instead of duplicating history.
	testing.expect_value(t, len(main_pane(app).chat.messages), 2)
	// Crash #2: restarts automatically again.
	outgoing_composer(app, main_pane(app), "hi 2", "")
	settle(t, app, proc(app: ^App) -> bool { return app.link == .Retrying }, "crash 2 retrying")
	settle(t, app, proc(app: ^App) -> bool { return online(app) && app.pending == 0 }, "restart 2 online")
	testing.expect_value(t, len(main_pane(app).chat.messages), 2)
	// Crash #3: suspended until the user clicks Try again.
	outgoing_composer(app, main_pane(app), "hi 3", "")
	settle(t, app, proc(app: ^App) -> bool { return app.link == .Agent_Ended }, "crash 3 suspended")
	testing.expect(t, app.conn.acp.suspended, "suspended after 3 crashes")
	testing.expectf(t, strings.contains(app.conn.acp.end_text, "the model went away"), "its words: %q", app.conn.acp.end_text)
	testing.expect(t, !main_pane(app).chat.busy, "no run goes on")
	c := app.conn
	settle(t, app, proc(app: ^App) -> bool { return app.conn.holders == 1 }, "its hold let go")
	app.conn = nil
	conn_release(app, c)
}

// Notices, compaction, speed config options, extra select/boolean config options, background tasks, and max_tokens warning.
@(test)
an_agent_s_notices_compaction_speeds_options_and_background_tasks :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := fake_agent_app("rest")
	settle(t, app, proc(app: ^App) -> bool { return online(app) }, "initialize")
	pane := main_pane(app)
	// Create a session so its config options (model, speed, model_config, web_search) load.
	outgoing_composer(app, pane, "first", "")
	settle(t, app, proc(app: ^App) -> bool {
		return main_pane(app).chat.id != "" && !main_pane(app).chat.busy && app.pending == 0 && len(app.speeds) == 2
	}, "first turn and speeds loaded")
	// Verify speed tiers (flex = slower, fast = faster) and extra options loaded on the session.
	speeds := model_speeds(app, "gemini-pro", "Fake")
	if testing.expect_value(t, len(speeds), 3) {
		testing.expect(t, speeds[0] != nil && speeds[0].name == "flex" && !speeds[0].faster, "slower speed before standard")
		testing.expect(t, speeds[1] == nil, "standard speed in the middle")
		testing.expect(t, speeds[2] != nil && speeds[2].name == "fast" && speeds[2].faster, "faster speed after standard")
	}
	if testing.expect_value(t, len(pane.chat.options), 2) {
		testing.expect_value(t, pane.chat.options[0].id, "model_config")
		testing.expect_value(t, pane.chat.options[0].current, "standard")
		testing.expect_value(t, pane.chat.options[1].id, "web_search")
		testing.expect(t, pane.chat.options[1].is_bool && pane.chat.options[1].current == "false", "boolean option starts false")
	}
	// Verify notices (warning, error, and max_tokens), compaction message, and background job.
	has_warn, has_err, has_max := false, false, false
	for e in app.cx.effects {
		if st, is := e.(Effect_Session_Toast); is {
			if st.kind == .Warn && st.what == "Rate limit" && st.detail == "Slowing down" { has_warn = true }
			if st.kind == .Bad && st.what == "Tool quota hit" { has_err = true }
			if st.kind == .Warn && strings.contains(st.what, "maximum tokens") { has_max = true }
		}
	}
	testing.expect(t, has_warn, "warning notice recorded as session toast")
	testing.expect(t, has_err, "error notice recorded as bad session toast")
	testing.expect(t, has_max, "max_tokens stop reason posts a warning notice")
	has_compaction := false
	for &m in pane.chat.messages { if m.kind == .Compaction { has_compaction = true } }
	testing.expect(t, has_compaction, "compaction_update appended a compaction message")
	testing.expect(t, caps_has(app, .Jobs), "background task grew Jobs cap")
	if testing.expect_value(t, len(app.conn.acp.jobs), 1) {
		j := app.conn.acp.jobs[0]
		testing.expect_value(t, j.id, "bg_1")
		testing.expect_value(t, j.status, "exited")
		testing.expect(t, j.has_exit && j.exit_code == 0, "exit code recorded")
		testing.expect_value(t, string(j.output[:]), "running 4 tests\nok\n")
	}
	// Switch speed to fast, context window to 1m, and toggle web_search to true, then send a second prompt.
	choose_model(app, pane, Model_Info{id = speeds[2].id, provider = "Fake"})
	choose_session_option(app, pane, "model_config", "1m", false)
	choose_session_option(app, pane, "web_search", "true", true)
	settle(t, app, proc(app: ^App) -> bool {
		c := &main_pane(app).chat
		_, sp := model_speed_of(app, c.model, c.provider)
		return app.pending == 0 && sp == "fast" && len(c.options) == 2 && c.options[0].current == "1m" && c.options[1].current == "true"
	}, "speed and extra options updated")
	outgoing_composer(app, pane, "second", "")
	settle(t, app, proc(app: ^App) -> bool {
		return !main_pane(app).chat.busy && app.pending == 0 && strings.contains(last_answer(app), "speed=fast cfg=1m web=true")
	}, "second turn confirms speed and extra options")
	testing.expect_value(t, app.conn.acp.unsupported, 0)
	testing.expect_value(t, app.cx.refused, 0)
	fake_agent_end(t, app)
}

// ACP v2 preview option: negotiates protocolVersion 2, keeps turn busy past prompt insertion ack until state_update
// idle, syncs state_update.background into Jobs, and falls back to v1 cleanly when an agent answers 1.
@(test)
acp_v2_negotiates_and_drives_turns_with_state_update :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := bench_new()
	the_app = app
	app.prefs.acp_v2 = true
	fake_agent_connect(app, "v2")
	settle(t, app, proc(app: ^App) -> bool { return online(app) }, "v2 initialize")
	testing.expect_value(t, app.conn.acp.protocol, 2)
	pane := main_pane(app)
	outgoing_composer(app, pane, "hello v2", "")
	settle(t, app, proc(app: ^App) -> bool {
		return !main_pane(app).chat.busy && app.pending == 0 && strings.contains(last_answer(app), "from v2")
	}, "v2 turn ended by state_update idle")
	testing.expect(t, caps_has(app, .Jobs), "state_update.background grew Jobs cap")
	if testing.expect_value(t, len(app.conn.acp.jobs), 1) {
		testing.expect_value(t, app.conn.acp.jobs[0].id, "bg_v2")
		testing.expect_value(t, app.conn.acp.jobs[0].status, "exited")
	}
	fake_agent_end(t, app)
	// Fallback: requesting v2 against a v1 agent negotiates protocolVersion 1.
	app2 := bench_new()
	the_app = app2
	app2.prefs.acp_v2 = true
	fake_agent_connect(app2, "chat")
	settle(t, app2, proc(app: ^App) -> bool { return online(app) }, "v1 fallback initialize")
	testing.expect_value(t, app2.conn.acp.protocol, 1)
	fake_agent_end(t, app2)
}

// The views a command can open, closed between two commands.
@(private = "file")
DIALOG_VIEWS := [?]string{SETTINGS_VIEW, STATS_VIEW, MEDIA_VIEW, SWARM_VIEW, CHANGES_VIEW, AUTOMATIONS_VIEW, ARTIFACTS_VIEW, SERVER_VIEW, AGENT_VIEW, PAIR_VIEW, MISSED_VIEW, DELETE_VIEW, RENAME_VIEW}

// The design's test (agents.md, "Tests"): with an agent connected, every command the palette offers runs and every
// view it opens is built; no request leaves that the agent cannot answer, and the agent is asked nothing it has no
// answer for. A view or a command that the agent cannot feed and that is not absent fails here. The picture of the
// conversation: build/session/<this test>/acp-agent.png.
@(test)
with_an_agent_nothing_asks_what_it_cannot_answer :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) { nothing_unanswerable(t, "chat") })
}

// The same with an agent that announces modes, models, a level, commands and files: what its caps grew to open does not
// ask more than they feed.
@(test)
with_an_agent_that_announces_more_nothing_asks_what_it_cannot_answer :: proc(t: ^testing.T) {
	unwatched.run(t, proc(t: ^testing.T) { nothing_unanswerable(t, "pro") })
}

@(private = "file")
nothing_unanswerable :: proc(t: ^testing.T, script: string) {
	context.allocator = runtime.heap_allocator()
	app, s := bench_app(t)
	// (the tab of the agent, as "Add an agent" makes it: the picture shows it)
	append(&app.servers, Server{name = "Antigravity", command = "agy acp"})
	app.server = len(app.servers) - 1
	fake_agent_connect(app, script, "Antigravity")
	chat_home(app)
	session.wait_until(s, proc(s: ^session.Session) -> bool { return online((^App)(s.user)) }, "initialize")
	pane := main_pane(app)
	outgoing_composer(app, pane, "List the files and write b.txt", "")
	if script == "chat" {
		session.wait_until(s, proc(s: ^session.Session) -> bool { return len((^App)(s.user).permissions) == 1 }, "the permission")
		session.frames(s, 4)
		session.click_text(s, "Allow once")
	}
	session.wait_until(s, proc(s: ^session.Session) -> bool { app := (^App)(s.user); return main_pane(app).chat.id != "" && !main_pane(app).chat.busy && app.pending == 0 }, "the turn's end")
	session.advance(s, 2000)   // (the list read again once things are quiet: the title the agent's session took)
	session.frames(s, 4)
	if script == "chat" {
		session.save_png(s, "acp-agent.png")
		testing.expect(t, session.find_text(s, "Hello world") != nil, "the answer shows")
	} else {
		session.save_png(s, "acp-agent-pro.png")
		testing.expect(t, caps_have(app, {.Agents, .Models, .Commands, .Attachments}), "what it announced is offered")
	}
	testing.expect_value(t, app.cx.refused, 0)
	// (app.setup: the toolkit's install page starts its folders' watcher on the interface's thread: gui_toolkit
	// setup/dialog.odin:227, a toolkit request; system_open_test.odin says it)
	skip := []string{"app.quit", "app.restart", "app.update_install", "app.update_restart", "session.copy_id", "session.pin", "session.new", "nav.home", "app.setup"}
	commands: for &c in COMMANDS {
		for id in skip { if c.id == id { continue commands } }
		if !command_enabled(app, &c) { continue }
		c.run(app)
		commands_apply(app)
		session.frames(s, 3)
		for name in DIALOG_VIEWS { ui.view_close(&app.program_views, name) }
		ui.palette_close(&app.palette.pal)
		ui.shortcuts_sheet_close(&app.palette.sheet)
		session.frames(s, 2)
		testing.expectf(t, app.cx.refused == 0, "%s: a request outside the agent's caps (%v)", c.id, app.cx.refused_last)
		app.cx.refused = 0
	}
	testing.expect_value(t, app.conn.acp.unsupported, 0)
	c := app.conn
	conn_stop(c)
	session.wait_until(s, proc(s: ^session.Session) -> bool { return (^App)(s.user).conn.holders == 1 }, "the agent ended")
	app.conn = nil
	conn_release(app, c)
}

// A follow-up prompt sent while the agent still holds an earlier session/prompt open (e.g. agy acp waiting on a
// background timer or subagent) must go through immediately without 409, show in the conversation, keep the session
// busy across the first prompt's reply, and finish cleanly when the second prompt resolves.
@(test)
a_follow_up_prompt_works_while_an_earlier_prompt_is_open :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	app := fake_agent_app("bg_turn")
	settle(t, app, proc(app: ^App) -> bool { return online(app) }, "initialize")
	pane := main_pane(app)
	outgoing_composer(app, pane, "start background", "")
	settle(t, app, proc(app: ^App) -> bool {
		return main_pane(app).chat.busy && strings.contains(shown_text(app), "waiting on background") && app.pending == 0
	}, "prompt 1 answered while staying open")
	// ACP has no server-side inbox queue: composer_send_as stays .Idle while busy.
	testing.expect_value(t, composer_send_as(app, pane), Send_As.Idle)
	// Sending a second message while s.busy is true must succeed (no 409 lockout) and resolve both prompts cleanly.
	outgoing_composer(app, pane, "second message", "")
	settle(t, app, proc(app: ^App) -> bool {
		return !main_pane(app).chat.busy && strings.contains(shown_text(app), "follow-up got: second message") && app.pending == 0
	}, "prompt 2 resolved and turn ended")
	text := shown_text(app)
	testing.expectf(t, strings.contains(text, "[user start background]"), "prompt 1 shown: %s", text)
	testing.expectf(t, strings.contains(text, "[user second message]"), "prompt 2 shown: %s", text)
	testing.expectf(t, strings.contains(text, "waiting on background"), "answer 1 shown: %s", text)
	testing.expectf(t, strings.contains(text, "follow-up got: second message"), "answer 2 shown: %s", text)
	testing.expectf(t, strings.contains(text, "[schedule Done timer_done]"), "background tool finished: %s", text)
	testing.expect_value(t, ui.text_edit_string(&pane.composer.area), "")
	testing.expect_value(t, app.conn.acp.unsupported, 0)
	testing.expect_value(t, app.cx.refused, 0)
	fake_agent_end(t, app)
}

// A line of servers.txt says an agent or a server, and reads back as it was written; a command line splits as a
// shell would, quotes kept together; a preset's sign-in command is its own.
@(test)
an_agent_entry_reads_back :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	a := Server{name = "Antigravity", command = "agy acp", folder = "/home/me/code"}
	b := server_entry_read(a.name, server_entry_value(a, context.temp_allocator))
	defer server_free(b)
	testing.expect_value(t, b.command, "agy acp")
	testing.expect_value(t, b.folder, "/home/me/code")
	testing.expect_value(t, b.url, "")
	s := server_entry_read("Work", "http://host:4096	sealed")
	defer server_free(s)
	testing.expect_value(t, s.url, "http://host:4096")
	testing.expect_value(t, s.field, "sealed")
	testing.expect_value(t, s.command, "")
	parts := acp_split_command(`"C:/Program Files/agent.exe" --acp`)
	defer { for p in parts { delete(p) }; delete(parts) }
	testing.expect_value(t, len(parts), 2)
	testing.expect_value(t, parts[0], "C:/Program Files/agent.exe")
	login := acp_login_command("agy acp")
	defer delete(login)
	testing.expect_value(t, login, "agy acp --login")
}
