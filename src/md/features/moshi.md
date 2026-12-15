# Moshi visuals

[Moshi's visual marker](https://getmoshi.app/docs/inline-visuals) names an HTML document on the machine that produced the reply.
A path on a remote server must never open a file of the same name on this computer.

Keep the syntax in the Moshi module. Only a complete standalone `::moshi-visual` line in prose represents a visual.
The title, or the file name without a title, is the selectable text for display, search and copy.
Code examples, incomplete markers and unknown directives stay literal. The stored reply retains the original source.
An ordinary Markdown link does not become a visual just because it points at an HTML file.

Open the visual only on request. An active page must not start scripts as the conversation scrolls past.
Read at most 512 KiB on a worker from the connection that supplied the message.
Use a private local copy so the browser needs neither a server credential nor a proxy.
Keep the page in a sandboxed frame with its own origin. Allow inline interactions and the library and font hosts
from Moshi's visual contract. Use the same isolated document in Tower's browser and the system browser.
Keep the original file available for download separately from that copy.
