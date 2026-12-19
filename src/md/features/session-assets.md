# Session assets

Assets is a separate session tab. OpenCode owns its index: it includes files named by replies and
files written by tools, even before Tower has loaded the source message. Media still lists links
and attachments from the transcript Tower has loaded.

Use the experimental asset list on the pane's OpenCode connection. The first page and each type
filter start at the newest asset. Pass an opaque cursor back only with the filter that produced it.
Show a recoverable error if the server refuses the request, including if its session_asset flag is off.
Asset changes and staged revert changes invalidate the list rather than editing opaque pages in place.
Ignore replies for an earlier session, connection, or selection.
The request worker prepares one page. The tab builds visible rows and requests thumbnails through
the bounded image cache.

Prefer stored bytes when a blob is present: these are the bytes the conversation showed. For a path
without a blob, use the existing server file route only if the path is on the server's own disk.
Use the image cache for thumbnails and the existing viewer and download flow for those bytes.
Go to message can load earlier conversation pages before it scrolls to the source.
