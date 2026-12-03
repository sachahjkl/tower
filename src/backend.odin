// What a connection can feed (src/md/infrastructure/agents.md, "Capabilities, read by the views"). opencode's server
// feeds everything; an ACP agent a part. A view, a button or a command that its connection cannot feed is absent; a
// request outside the caps is refused before it leaves (request): the views gate first, this is the net under them.
package tower

import "core:log"

Backend_Cap :: enum u8 {
	Sessions,        // the list, a session, its messages, a new one, Stop
	Prompt,
	Permissions,
	Questions,       // forms (opencode), elicitation (ACP, later)
	Agents,          // the agents (ACP: the modes, later)
	Models,
	Commands,        // the server's slash commands
	Children,        // sub-agents as sessions
	Info,            // the server's version and addresses
	Server_Config,   // the settings' pages of the server (its configuration, MCP servers, providers, skills, usage)
	Projects,        // projects and their logos
	Statistics,
	Jobs,            // shells and jobs in the background, their output
	Goal,
	Pairing,
	Fork,            // fork and /btw
	Move,
	Export,
	Shells,          // the terminals (PTYs)
	Automations,
	Artifacts,
	Plugins,
	Integrations,
	Files,           // the server's files (/api/fs): browse, download
	Mentions,        // @ files in the composer (an agent's: this computer's disk)
	Revert,          // what a session changed, going back, take back
	Queue,           // the inbox: what waits during a run
	Viewed,          // the end of a run seen, said to the server
	Rename,
	Archive,
	Delete,
	Compact,
	Attachments,     // files sent with a prompt
	Browser,         // the Preview's tools for the agents (the server's client MCP)
	Approval,        // a session's own permission rules (approval.odin)
}

Backend_Caps :: bit_set[Backend_Cap; u64]

BACKEND_ALL :: Backend_Caps{.Sessions, .Prompt, .Permissions, .Questions, .Agents, .Models, .Commands, .Children, .Info,
	.Server_Config, .Projects, .Statistics, .Jobs, .Goal, .Pairing, .Fork, .Move, .Export, .Shells, .Automations,
	.Artifacts, .Plugins, .Integrations, .Files, .Mentions, .Revert, .Queue, .Viewed, .Rename, .Archive, .Delete, .Compact,
	.Attachments, .Browser, .Approval}

// An ACP v1 agent before it announces more (agents.md, "As built"): what it announces adds to these.
AGENT_CAPS :: Backend_Caps{.Sessions, .Prompt, .Permissions, .Mentions}

// Whether the connection in use feeds the cap. No connection: nothing is asked of anyone, and nothing is hidden.
caps_has :: proc(app: ^App, cap: Backend_Cap) -> bool { return app.conn == nil || cap in app.conn.caps }

// Whether it feeds all of them.
caps_have :: proc(app: ^App, caps: Backend_Caps) -> bool { return app.conn == nil || caps <= app.conn.caps }

// The cap each request needs. (Every kind is here: a new one does not compile until it says.)
@(rodata) REQ_CAP := [Req_Kind]Backend_Cap{
	.Sessions = .Sessions, .Messages = .Sessions, .Older = .Sessions, .Todo_Scan = .Sessions, .Active = .Sessions,
	.Self = .Sessions, .Created = .Sessions, .Missed_Report = .Sessions, .Session_Find = .Sessions,
	// (one kind, many paths: the agent's transport answers the paths it knows, agents.md "As built")
	.Action = .Sessions,
	.Prompt = .Prompt,
	.Permissions = .Permissions, .Permission_Reply = .Permissions,
	.Forms = .Questions, .Form_Reply = .Questions, .Form_Dismiss = .Questions,
	.Agents = .Agents, .Session_Agent = .Agents,
	.Models = .Models, .Session_Model = .Models, .Session_Choice = .Models,
	.Slash = .Commands,
	.Parent = .Children, .Children = .Children, .Peek = .Children,
	.Info = .Info,
	.Cfg = .Server_Config, .Shells = .Server_Config, .Mcp = .Server_Config, .Saved = .Server_Config, .Usage = .Server_Config,
	.Providers = .Server_Config, .Skills = .Server_Config, .Commands = .Server_Config, .Shell_Set = .Server_Config,
	.Mcp_Done = .Server_Config, .Saved_Done = .Server_Config,
	.Projects = .Projects, .Project_Icon = .Projects,
	.Stats = .Statistics, .Context = .Statistics,
	.Shell_List = .Jobs, .Shell_One = .Jobs, .Job_List = .Jobs, .Background = .Jobs, .Shell_Output = .Jobs,
	.Output_Read = .Jobs, .Output_State = .Jobs,
	.Goal = .Goal,
	.Pair = .Pairing,
	.Forked = .Fork, .Btw_Fork = .Fork, .Btw_Aside = .Fork,
	.Session_Moved = .Move,
	.Session_Export = .Export, .Session_Import = .Export,
	.Pty_List = .Shells, .Pty_Made = .Shells, .Pty_Size = .Shells,
	.Automations = .Automations, .Automation_Made = .Automations, .Automation_Done = .Automations,
	.Artifacts = .Artifacts, .Artifact_Read = .Artifacts, .Chat_Artifacts = .Artifacts, .Artifact_Done = .Artifacts,
	.Plugins = .Plugins, .Plugins_Check = .Plugins, .Plugin_Update = .Plugins,
	.Integrations = .Integrations, .Credentials = .Integrations, .Credential_Done = .Integrations, .Connected = .Integrations,
	.Connect_Begin = .Integrations, .Connect_Status = .Integrations,
	.Mention_Files = .Mentions, .Server_Files_List = .Files, .Server_File_Read = .Files, .Server_Files_Find = .Files,
	.Changes_Range = .Revert, .Changes = .Revert, .Revert_Staged = .Revert, .Revert_Done = .Revert, .Revert_Cancelled = .Revert,
	.Take_Back_Stop = .Revert, .Take_Back_Wait = .Revert, .Take_Back_Stage = .Revert, .Take_Back_Commit = .Revert,
	.Inbox = .Queue, .Inbox_Take = .Queue, .Queue_List = .Queue, .Queue_Steer = .Queue, .Queue_Cancel = .Queue,
	.Queue_Replace = .Queue, .Queue_Check = .Queue, .Queue_First_Copy = .Queue, .Queue_First_Cancel = .Queue,
	.Queue_First_Withdraw = .Queue,
	.Session_Viewed = .Viewed,
	.Mcp_Request = .Sessions,
}

// A request that its connection cannot answer: not sent, counted (the test that every view is absent where it cannot
// be fed reads the count), said in the debug log.
req_refused :: proc(app: ^App, to: ^Conn, kind: Req_Kind) -> bool {
	if REQ_CAP[kind] in to.caps { return false }
	app.cx.refused += 1
	app.cx.refused_last = kind
	log.debugf("request %v refused: the connection does not feed %v", kind, REQ_CAP[kind])
	return true
}
