# Files opened from two sources

The paperclip, project icon picker and session import start on this computer. When the connected server runs elsewhere
and supports file reads, these dialogs can also browse its files. The remote folder history belongs to the server and
the action. The local folder history stays independent.
A loopback URL alone does not identify this computer: a tunnel can serve a remote project through localhost.
Only the built-in server and local agents can open their file links directly from disk.
The two-source dialog uses the toolkit because the system dialog only browses this computer.

The dialog reports the source with its paths. A server path goes through the authenticated download transport, including
when a local file has the same path. A worker limits the bytes it keeps and discards an incomplete response. Attachments
use the file's name and MIME type with the data URL. If Tower cannot attach a server file, it reports the failure.
It does not replace the attachment with a path mention.

The file picker and read belong to the connection shown when the action began. A server switch or disconnect invalidates
the result. The composer also checks its pane's session generation so a late attachment cannot reach a different draft.
Session import checks the original view before sending the existing import request. The project icon belongs to the
selected project on the original connection.

The icon picker starts in the clicked session's or group's project worktree when it contains that folder.
OpenCode reports a project's main worktree as `canonical` and its other worktrees as `sandboxes`.
Use the most specific matching worktree. If no worktree matches, use the clicked folder.
The global project's `/` does not replace a session's folder.
Attachments and import use the pane's session location, including the session list's location if the detail has none.

The server file source supplies its own places, in this order: the starting folder, recent session folders from
that server, and the filesystem root. Each path appears once. A Windows server uses the drive or share root of
the starting folder. The source does not use this computer's places.

The source selector belongs above the places because changing the source replaces the entire set of folders.
The icon picker starts with the Images filter. Show other files reveals excluded files without enabling them.
All files lets a person select an image with another extension.
Only content that the image decoder can read becomes an icon.

Folder selection, path mentions, downloads and save dialogs each have a single source. The two-source picker applies
only when the action opens a file and can consume its bytes from either computer.

The composer's local `/cd` completes folders from the active connection's folder listing. Relative paths start in
that pane's session directory or the home composer's selected directory. Without a selected directory, the home
composer uses the server's default location. The client can resolve `~/` only when the server runs on this computer.
If the server supplies its own `cd` command, the server owns that command's arguments. While the first command
list loads, Enter keeps the draft until Tower knows which command is available.

The composer completes only the final path component on the command line. It keeps spaces and the typed parent
path. A worker prepares the folder list once per parent; changing the prefix uses that list again. A reply is valid
only for the pane, connection and parent that requested it. Tab and click add a separator so completion continues
inside the chosen folder. Enter keeps its submit behavior. The remaining draft lines and attachments stay in place.
