# Hide a server

A person keeps a server in the list but does not want to see it: a test server, a machine that is off for weeks. "Hide"
in the server tab's menu takes it out of the tabs, the All servers inbox and the notifications. opencode 2.4.4's
desktop has the same ("hide any server across tabs, inbox, and notifications").

## Decisions

- **A mark on the server's line in `servers.txt`** (`Server.hidden`): its value starts with the word `hidden` and a tab,
  then the line as before. No address, agent or `local` line starts so. The order and the password stay.
- **Hide disconnects.** A hidden server has no tab to show its waits and no inbox rows, so its stream has nobody to
  serve; its notifications stop with it. Its roster goes (`roster_forget`): the All servers inbox has no row of it.
- **The tabs list the servers that are not hidden** (`servers_visible`). A tab's index is a position in that list; the
  tab strip's choice, move and menu are mapped to the index in `app.servers`. A move keeps the hidden servers where they
  are between the others.
- **The shown server hidden: the first one not hidden is shown.** The last server not hidden cannot be hidden: its item is
  disabled. The server of `--url` is not saved, so it cannot be hidden either.
- **The chevron menu shows a hidden server again**: a submenu "Hidden servers" lists them; a choice shows the server
  again and connects it. A start whose last server is hidden shows the first one not hidden.

## Refused

- **A hidden server that stays connected.** The desktop keeps it out of the notifications; a stream that nobody reads
  costs a thread and a connection for nothing.
- **A setting that lists the hidden servers.** The servers live in `servers.txt` and the server menu; a second place
  to edit them is a second list to keep right.
