# File actions

The file menu uses the target captured when it opened. Resolve a relative path from that target's session folder.
Resolve path segments lexically with the target's separators.
Copy the resolved path with its POSIX root, drive root, or UNC share.
When the target came from a link, keep the original link available if it differs from the resolved path.

Tower opens a file or its parent in the system only for a local target.
For a remote target, browse its parent with the server file source while its connection is shown.
A stale target can still be copied. Preview and Download keep their existing connection routing.

Media rows with a path use the same menu. Media rows with embedded bytes and web links keep their own actions.
