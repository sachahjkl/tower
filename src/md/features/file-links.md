# File links in Markdown replies

A file link names a file on the conversation's server. Resolve it from the pane's folder and capture its connection
when the person clicks. Never substitute the active server after the click, or read a remote path from the local disk.
The menu copies the original target, including escapes. The read uses the decoded path.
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
shows the original text. The side panel and modal share one document and one mode. Moving between
them must not fetch the file again. Resolve relative links from the document's folder on its original
connection. Reuse the conversation renderer so headings, lists, links and code behave consistently.

A linked image belongs to the pane that opened it. If that pane now shows another session or server,
discard the late image instead of offering to attach it to the wrong draft.

The preview stays visible and can close while the worker reads. The title occupies one line so a long file name
cannot move the header controls. Copy link and Download stay in the header across preview states.
If the preview is truncated, show one secondary line directly below the title bar. The line follows the
interface font scale and takes only its line height. Give the scroll area the remaining space.
The text scrolls inside page margins. Ctrl+A selects the preview text. Ctrl+C and the text context menu copy
the selection as it was read, including line breaks.
