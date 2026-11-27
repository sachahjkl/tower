# Roadmap

## Now

- **Tab numbers while the modifier is held** (opencode 2.3.0). Holding Ctrl shows the number of each tab that Ctrl+1 to Ctrl+9 opens, as
  the desktop does after 400 ms. Tower has no such shortcuts yet: decide first which list gets them (the
  sidebar's sessions, the server tabs).

## Next

- **The rest of ACP for agents.** An agent's models, modes and effort in the composer, its slash commands, its
  questions (elicitation), its sub-agents, its notices, files sent with a prompt, and a restart after a crash
  ([agents.md](src/md/infrastructure/agents.md)).
- **The pictures of the documentation, again.** The README's and the site's pictures still show the old model picker and
  the colours before the theme. `towertool shots` needs the demo sessions on the local server; make them reproducible
  so the pictures can be made again on any machine.
- **The sessions of every server in one list.** A setting shows the sessions of all servers in one list sorted by activity,
  each with the mark of its server, beside today's one tab per server. This needs a state per server (sessions, event
  stream, requests, What you missed) and a session identity that carries its server; decide first which servers stay
  connected, the cost of one event stream each, and how to open another server's session without dropping everything.

## Later

- **The swarm across agents.** One task sent to several agents and opencode at once, watched in the swarm, their reports
  side by side. This waits for several connections live at once ([agents.md](src/md/infrastructure/agents.md)).
- **ACP v2, as an option.** A setting asks an agent for ACP v2 while v2 is in Preview
  ([agents.md](src/md/infrastructure/agents.md)).
- **The swarm's Down and Up layouts on top and bottom ports.** A link leaves a parent at its bottom and enters a child at
  its top, with no loop round a child left of its parent: waits for the toolkit's node graph to release them
  ([swarm.md](src/md/features/swarm.md)).

- **Old pinned sessions.** A pinned session older than the 200 sessions the list reads is read by its id, so it still
  leads the sidebar ([pinned-sessions.md](src/md/features/pinned-sessions.md)).
- **Play videos and audio inline.** The viewer plays a video or an audio file in place of its Play card. This waits for
  a player in gui_toolkit ([session-media.md](src/md/features/session-media.md)).
- **Preview a remote file outside the session's folder.** Today the Files dialog previews and searches a remote server
  only inside the session's folder, because /api/fs/read reads only inside a location; reopen this if the server reads an
  absolute path or offers a read without a location.
- **Sizes and dates of a remote server's files.** /api/fs/list gives only a path and a type, so the file browser hides
  these columns for a server; show them when the server gives them.

## Maybe

- **Download a folder of the server.** A folder comes as one archive, the way a file comes
  ([remote-download.md](src/md/features/remote-download.md)). This waits for the server to offer an archive of a folder;
  one request per file over /api/fs/list is the other way open, slower and with no archive.
