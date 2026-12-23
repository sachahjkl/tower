# File links in Markdown replies

A file link names a file on the conversation's server. Resolve it from the pane's folder and capture its connection
when the person clicks. Never substitute the active server after the click, or read a remote path from the local disk.
The menu copies the original target, including escapes. The read uses the decoded path.
In a task list, only the link label opens the target. Trame owns the read-only checkbox and the inline formatting.
Keep the task text selectable so a click beside the link cannot open a file or a web page.
Trame parses Markdown images. Show the picture in the reply and its selectable caption below it.
Resolve image paths on the same connection as file links. Load visible images on a worker with bounded reads.
For automatic local reads, require the resolved file to stay inside the session folder.
For automatic server reads, refuse redirects. An external image stays a link.
A click opens the viewer for the source pane. The context menu keeps the original target.
If the picture is unavailable, keep the caption and a usable link.

A click opens a preview. Fetch bounded bytes on a worker and treat them as data. Use the image viewer for pictures
and show text as selectable text, with no navigation or execution. If the file cannot be previewed, show why.
Only the separate Download action asks where to save a copy.

Use Trame's file language and syntax colors for recognized text files. Capture the palette and monospace font before
sending the read job. The worker finds spans and makes the styled runs after truncation.
A restyle job shares the immutable file bytes and spans. Keep the previous runs visible until the worker returns.
Only the current file and requested style can accept the replacement. Do not fetch the file again or clear selection.
Plain text and highlighted code share the same wrapping and scrolling. Copy always returns the original text.

Open Markdown beside the conversation so the reader can refer to both. Start in Preview. Source
shows the original text. Open other text files in the modal by default. An explicit side panel action
opens any file in the side panel. The modal and side panel share the loaded document and its mode.
Moving between them must not fetch the file again. Resolve relative links from the document's
folder on its original connection. Reuse the conversation renderer for headings, lists, links and code.

A linked image belongs to the pane that opened it. If that pane now shows another session or server,
discard the late image instead of offering to attach it to the wrong draft.

The preview stays visible and can close while the worker reads. The title occupies one line so a long file name
cannot move the header controls. The status line shows the path and the line from the link.
Hover over the status line to read the full path if the available width cuts it.
Copy link and Download stay in the header across preview states.

Use one opaque reading surface across the full width and height of the body in both presentations.
Keep page margins inside this surface. If the preview is truncated, show one secondary line directly below
the title bar. The line follows the interface font scale and takes only its line height.
Give the scroll area the remaining space. Ctrl+A selects the preview text. Ctrl+C and the text context menu
copy the selection as it was read, including line breaks.

The file name and the whole reading surface share the same file actions. A selection adds Copy before
the file actions. A nested link takes priority over its document. In a session, opening a file beside
the conversation is an explicit choice. Inside the reader, changing presentation moves the current
document instead of reading it again. Find searches the visible document, not the conversation behind it.
