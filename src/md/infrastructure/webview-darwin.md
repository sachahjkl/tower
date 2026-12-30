# Preview on Darwin

Keep one nonpersistent WKWebView per live Preview tab. Trame owns its AppKit view, WebKit delegates and asynchronous results.
Tower owns tab identity, remote loopback translation, history, file link origin and the browser tool reply.
Do not start a system browser when WebKit rejects an address, cancels navigation or loses its content process.

Start the web view in the main window. Queue Ready even when it arrives inside open.
Move the same web view before the old window closes. Keep the requested viewport in client pixels when hidden.
Trame finds the owning window from the native view, so a late callback does not need the old Tower window.
Close the web view before dropping the callback state. Trame stops delivery on close; WebView2 has a different callback lifetime.

Metal has no above-child composition surface. Hide the web view while Tower draws over it or needs its pointer input.
Keep the document and its viewport. Do not steal focus from Tower when the overlay goes away.

Treat the last started navigation as the one that changes history and restores scroll.
Track unfinished navigation IDs to recognize redirects. The shared code cannot assume WebView2 orders IDs.
Settle replies for older navigation IDs without applying their completion to the current tab.
Carry WebKit's failure reason with the navigation ID. A failure of the current load hides the native page
and offers retry. A replacement load clears that failure, including when it starts before the next frame.
Never turn a failed navigation into a view-wide initialization error.
Trame rejects results from an earlier document generation. Tower also checks the generation when it takes a queued result.

Use Trame's URL rules: HTTP and HTTPS, `about:blank`, and local file URLs with access to the named file alone.
Do not expand file access to load adjacent assets. The adapter rejects direct `data:` loads.
A user can still explicitly open a page in the system browser.

A native new-window request does not prove that the user opened a link.
Offer one pending destination in the visible source Preview. Require confirmation before opening a tab.
Show the reached HTTP or HTTPS address, including any loopback translation. Refuse credentials and other schemes.
Drop the request when its source leaves the Preview or changes documents. Keep the system browser out of this path.

Let the AppKit menu handle key equivalents first. Queue Tower's Command+K/T/W actions only when the menu does not handle them.
Consume repeats without applying the action again. Leave WebKit's editing keys alone.

Use WebKit's viewport capture and JavaScript result, not a capture of the desktop. Trame formats the PNG and JSON on its worker.
Bound the number of callbacks and the bytes Tower copies between drains. Fail the view if the callback queue fills.
