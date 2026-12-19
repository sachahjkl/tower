# Scratch sessions

Offer a scratch session on Home, in the app menu and in the command palette. OpenCode owns the persistent directory.
Tower needs no project, local folder or first prompt. OpenCode agents connected through ACP do not offer this action.

`POST /api/experimental/location/scratch` takes no body and returns `{directory}`. Pass that location to
`POST /api/session` with the usual new-session approval preset. Run at most one pair of requests per connection.
If either request fails, report the failure on its server. Do not retry automatically or fall back to another directory.

Both requests belong to the OpenCode connection that started the action. If the person navigates away or changes
connections, finish on the original connection if it still lives. Refresh its session list without changing the selection.
Otherwise, open the new session as a root conversation. Normal navigation keeps the previous composer draft with its conversation.
