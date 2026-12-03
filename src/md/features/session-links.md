# A session's id is a link

An agent writes the id of a session it made or read ("the child was ses_01HZ…"), and opencode 2.3.0 opens that
session from it. Tower makes `ses_…` a link wherever a text has links: plain text (`ui.rich_links`) and
Markdown, inline code alone too.

## The decision

- The toolkit's link words (`ui.link_words_set`): the prefix `ses_` is set once for the process, in an `@(init)`
  (the toolkit refuses a second call: its prefixes are read without a lock by the threads that make runs).
- The link's target is the id. `link_open` opens it as a sub-agent's card does (`drill_down`): Back returns to the
  session it was read in.

## A middle click on a link

- A web address opens in the system's browser, as a browser opens a link elsewhere: a localhost address too, whose
  left click goes to the Preview. A session's id opens as a left click does: no browser can open it.
- The toolkit's rich text reports it (`Rich_Result.link_middle_clicked`) and keeps the middle press from the
  conversation's autoscroll; a middle press on plain text still starts it.

## Refused

- Finding ids by a pattern in each text at each frame: the runs are made when a text changes, by the same pass that
  finds web addresses.
- Opening it as a new root (`open_root`): the reader followed a link and expects Back.

## Subtle points

- An id that the shown server does not list is searched on every server Tower knows (session-jump.md): the session
  opens on its server. An id that no server has opens nothing; a toast says so.
- `opencode://session/<id>` is a link too, the same jump.
