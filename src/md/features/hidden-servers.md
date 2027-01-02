# Hide a server

Hide removes a server from the selector, All servers and notifications. It keeps the saved connection.

## Decisions

- **A mark on the server's line in `servers.txt`** (`Server.hidden`): its value starts with the word `hidden` and a tab,
  then the line as before. No address, agent or `local` line starts so. The order and the password stay.
- **Hide disconnects.** The server stops sending notifications. Removing its roster also removes its sessions from All servers.
- **Keep hidden entries in place.** The selector maps each visible server to its saved entry.
- **The shown server hidden: the first one not hidden is shown.** The last server not hidden cannot be hidden: its item is
  disabled. The server of `--url` is not saved, so it cannot be hidden either.
- **The server menu shows a hidden server again**: a submenu "Hidden servers" lists them; a choice shows the server
  again and connects it. A start whose last server is hidden shows the first one not hidden.

## Refused

- **A hidden server that stays connected.** The desktop keeps it out of the notifications; a stream that nobody reads
  costs a thread and a connection for nothing.
- **A setting that lists the hidden servers.** The servers live in `servers.txt` and the server menu; a second place
  to edit them is a second list to keep right.
