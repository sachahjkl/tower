# Conversation loading

The first read waits briefly before showing a centred indicator. A fast reply can open the conversation without a flash.
The indicator stays still when animations are off. A pending aside prompt takes its place.

The loading card and both bottom statuses share the horizontal centre of the laid-out conversation viewport.
The reading column can be narrower than this viewport. Its width and margin do not place the indicators.

When a conversation already has a transcript, the pane's latest-page read still uses `pane.read`. A slow read displays
a small status above the bottom edge of the viewport. The status sits outside the scroll content and above the composer.
It does not add a transcript row, change the scroll anchor or take wheel input. If the latest-message shortcut is present,
it stays above the status.

If the read fails, keep the transcript and its pending scroll restore. Show that the messages are out of date.
The status replaces the generic request notice. Authentication failures still show their notice. Retry only the latest-page read.
An earlier-page read or a live run has its own progress indicator. Do not add a second progress indicator while either runs.
