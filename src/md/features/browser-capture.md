# Browser capture

WebView2 and WebKit lend the PNG to the native callback. Stage one bounded heap copy and queue its capture ID.
The event drain hands the staged bytes to the application chores without another copy.
The chores encode directly into the complete JSON-RPC image reply and free the PNG.

Keep the call visible to navigation, close, timeout, link retirement and live update while the chores run.
The interface checks the call and socket again after it applies browser events.
A cancelled call cannot publish an image. The socket outbox owns the accepted reply and checks its serial again before sending.
Return rejected image replies to the chores for disposal.

Limit the application to one active capture or encoding job. Limit each link to one image reply in its outbox or sender.
A parked tab cannot request a capture. A PNG larger than the preview reply limit follows the capture failure path.
