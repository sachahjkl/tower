# Roadmap

## Now

- **Tab numbers while the modifier is held** (opencode 2.3.0). Holding Ctrl shows the number of each tab that Ctrl+1 to Ctrl+9 opens, as
  the desktop does after 400 ms. Tower has no such shortcuts yet: decide first which list gets them (the
  sidebar's sessions, the server tabs).

## Next

- **Notifications from every server.** A run that ends or a question on a server in the background notifies you and
  goes to What you missed, and a click opens that server's session. The identity (server, session) exists already
  ([all-servers.md](src/md/features/all-servers.md), "Next").

- **Automations of every server in one view** (opencode 2.4.3's desktop). One list of the scheduled and event
  automations of every live server, with the session each wakes, paused, resumed or deleted from there. Today each
  session's dialog lists its own ([automations.md](src/md/features/automations.md)).
- **/fork with a choice of where** (opencode 2.4.4's desktop). `/fork` lists "Full session" first, then the prompts to fork
  before. Today the session menu forks the whole session and a message's menu forks from it; the fork route has no new
  option in 2.4.4 (no `before`: the whole history).

## Later

- **The swarm across agents.** One task sent to several agents and opencode at once, watched in the swarm, their reports
  side by side. This waits for several connections live at once ([agents.md](src/md/infrastructure/agents.md)).

- **Old pinned sessions.** A pinned session older than the 200 sessions the list reads is read by its id, so it still
  leads the sidebar ([pinned-sessions.md](src/md/features/pinned-sessions.md)).
- **Play videos and audio inline.** The viewer plays a video or an audio file in place of its Play card. This waits for
  a player in gui_toolkit ([session-media.md](src/md/features/session-media.md)).
- **Preview a remote file outside the session's folder.** Today the Files dialog previews and searches a remote server
  only inside the session's folder, because /api/fs/read reads only inside a location; reopen this if the server reads an
  absolute path or offers a read without a location.
- **Usage in the composer** (opencode 2.4.4's desktop). A usage badge on the model button, the Go plan's meter, and a
  Free section in the model picker. This waits for a read of the account's usage that Tower can show without the
  desktop's account flow.
- **The model that writes titles** (opencode 2.4.4, `agents.title.model` in the configuration). A setting on the server's
  page picks the model that Regenerate the title and new sessions use.
- **The full output of a long shell call** (opencode 2.4.4, `fullOutputPath`). A shell call whose output was cut keeps
  its start and end; its card opens the whole file, downloaded first from a remote server.
- **Sizes and dates of a remote server's files.** /api/fs/list gives only a path and a type, so the file browser hides
  these columns for a server; show them when the server gives them.

## Maybe

- **Download a folder of the server.** A folder comes as one archive, the way a file comes
  ([remote-download.md](src/md/features/remote-download.md)). This waits for the server to offer an archive of a folder;
  one request per file over /api/fs/list is the other way open, slower and with no archive.
