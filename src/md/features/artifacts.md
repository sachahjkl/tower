# Published pages

The card belongs to the pane that requested the session. Its folder can differ from the main conversation.
Resolve server-relative Markdown links to artifact views before interpreting file paths.
Use the originating connection and directory, as for a card. A browser does not inherit Tower's
server authentication. Keep the bundle reader available when direct navigation cannot work.
The view root opens the default entry. An explicit path opens that exact file in the bundle.
Keep the link's query and fragment on the local copy. Only the pane's directory goes to the server.
Click the card or list row to view the page. A separate button opens its details and files.
The context menu offers the same view action, a bundle download and a link to the published page.
Use Preview when available, otherwise the system browser.
Keep the originating pane and folder for requests. Open the page in its own Preview tab.
For local pages, read the bundle through the existing connection. Keep relative assets beside the entry.
OpenCode lists large or binary files under omitted. Fetch those paths from the local provider's view route.
Write each bundle to a new directory. Never overwrite another download or a previously viewed bundle.
For downloads, let the user choose the parent directory and state that the download includes the bundle files.
If the server cannot supply every file, fail the download instead of silently publishing an incomplete bundle.
Use the request worker for downloads and disk writes. Only an answer for the originating conversation can navigate.
Copy a direct published URL without credentials or URL parameters. For a local provider, use the anonymous server's view route.
If the server requires credentials or supplies no stable address, do not copy a temporary file URL or a secret.
A missing entry cannot select an arbitrary file instead.
