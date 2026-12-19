# Session files

Files is one session panel. Its toolbar action, menu and palette use one command. The detached conversation uses the
same panel beside its transcript. Browse the files (Ctrl+P) still opens the project folder.

## What goes in Files

- The transcript supplies prompt attachments, tool results, generated files and web URLs. Read URLs from prompt
  text, reply text and tool input and output. Include file results that supply only a web URL. Skip reasoning.
  Keep each web URL once, at its first source.
- OpenCode's experimental asset index finds files named or written by the agent, even when Tower has not loaded the
  source message. It also indexes some transcript files. Match its stable message and slot ID
  (`file:<index>`, `attachment:<index>`, `tool:<callID>:<index>` or `generated:<index>`) to the original transcript slot.
  Keep separate occurrences even if they have the same path or bytes. The index's `key` identifies a file, not its occurrence.
- Keep transcript files that the index does not cover. If the route is disabled, missing or unsupported (including ACP),
  the same panel shows the transcript results. Keep those results visible while a request runs or after a request fails.
  Links never needs the asset route.
- Pass the server's opaque cursor only with the filter that produced it. A filter change or index event starts over.
  A pending reply must still match its connection, pane, session and request ticket.
- Prefer the bytes shown in the transcript or stored in a blob. Use a server disk path only for the server's own
  environment. A paired environment's path can identify the file without making it downloadable.

## In the panel

- All, Images, Video, Audio, Documents and Links fit in one filter control at narrow widths. Images is a thumbnail
  gallery. With one or two entries, give the image and its name the available column width. Fit the full image so
  charts keep their labels. The other filters show rows with the name and source. In All, put a bounded image
  thumbnail in the same leading column as the file type icons. The thumbnail opens the shared viewer and
  leaves Go to message and Download available. Build only visible rows or gallery lines.
  Request thumbnails only for visible images through the bounded image cache.
- Send transcript edits and accepted asset pages to a worker in order. A transcript edit replaces only the affected
  message records. Reasoning deltas never enter the index. A change that adds no files or URLs does not rebuild the list.
- The worker merges the records and prepares filter and viewer indices. A frame reads the published snapshot and builds
  only visible rows. The viewer finds its current item by occurrence when the snapshot changes.
- Keep immutable transcript bytes alive until the worker and snapshot release them. The worker copies mutable state and
  asset metadata into owned storage. A cleared page or closed conversation cannot publish an earlier result.
- Go to message scrolls to the top of the source. It can fetch earlier transcript pages. A dialog closes first
  so it does not hide the conversation. The docked panel stays open.
- Images and videos open the viewer. It walks the current files in conversation order and stops at both ends.
  Use arrows at fit, Home or End, the side buttons, a horizontal swipe or Shift+wheel. The viewer preloads the
  two neighboring images. Video uses a Play card until the toolkit can play it inline.
- Open web URLs in Preview. Middle click, Ctrl+click and the context menu can use the system browser.
  A link opened in Preview brings its tab to the front. The Files command can bring Files back.
- Keep copy and file actions in the context menu. Download through the existing Save dialog for bytes available
  from the server. For an inline attachment, opening uses a worker to prepare the temporary file.
