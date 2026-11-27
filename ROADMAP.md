# Roadmap

## Now

- **The update name becomes Tower's.** The first Tower publishes its updates under the name `opencode-native`, so that
  every copy of Opencode Native updates by itself; the next release sets `tower_update.UPDATE_NAME` to `tower`, and its
  files take Tower's name ([rename-to-tower.md](src/md/features/rename-to-tower.md)).
- **Take over an install of Opencode Native.** At its first start Tower replaces the old shortcuts, Settings > Apps entry,
  menu entry and install folder with its own, so nothing of the old name stays. This waits for gt:setup's
  `Setup_Options.earlier` and `setup.adopt_earlier`; `tower_adopt_earlier` is the place to call them
  ([rename-to-tower.md](src/md/features/rename-to-tower.md)).
- **Tab numbers while the modifier is held** (opencode 2.3.0). Holding Ctrl shows the number of each tab that Ctrl+1 to Ctrl+9 opens, as
  the desktop does after 400 ms. Tower has no such shortcuts yet: decide first which list gets them (the
  sidebar's sessions, the server tabs).

## Next

- **The pictures of the documentation, again.** The README's and the site's pictures still show the old model picker and
  the colours before the theme. `towertool shots` needs the demo sessions on the local server; make them reproducible
  so the pictures can be made again on any machine.
- **The sessions of every server in one list.** A setting shows the sessions of all servers in one list sorted by activity,
  each with the mark of its server, beside today's one tab per server. This needs a state per server (sessions, event
  stream, requests, What you missed) and a session identity that carries its server; decide first which servers stay
  connected, the cost of one event stream each, and how to open another server's session without dropping everything.

## Later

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
