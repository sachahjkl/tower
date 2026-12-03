# Jump to a session by its id, on any server

A person pastes a session's id (`ses_…`) in the palette, or follows a link to it in a message, and that session opens,
whichever server Tower knows has it. opencode 2.4.4's desktop and TUI do the same ("Jump to sessions by ID and deep
links"). A link `opencode://session/<id>` is the same jump.

## The search, in order

1. **The shown server's list** (`find_session`): the session opens at once.
2. **The rosters** (`app.rosters`, all-servers.md): a row with that id names its server; `session_ref_open` shows that
   server (it connects one that is not live) and opens the session.
3. **A direct read on each live connection**: `GET /api/session/<id>` (`Req_Kind.Session_Find`). The rosters hold only
   root sessions that are not archived, and a list holds only the most recent ones: a sub-agent, an archived or an old
   session is found here. The first good answer wins; its server is shown and the session opens. When every answer is
   a failure, a toast says that no server has the session.

## Decisions

- **One state for the jump in progress, in the App** (`Session_Jump`), not in a world: the answers come from several
  worlds. A new jump replaces it; an answer for another id is ignored.
- **The answer only notes the server; the open waits for the end of the frame** (`session_jump_follow`, beside
  `rosters_follow`). An answer of a background connection runs with its world swapped in (connections.md): an open
  or a toast made there would act on that world and be dropped at `world_leave`.
- **A link keeps Back; the palette does not.** A link in a message opens the session as a sub-agent's card does
  (`drill_down`) when the session is on the shown server: the reader expects Back. The palette opens it as a root
  (`open_root`), as its `@` source does. A session on another server opens as a root: Back does not cross servers.
- **The palette's source answers only an id** (`session_jump` source, in the plain search): a query that is one word
  of `ses_` and letters, digits and `_`, or an `opencode://session/<id>` link. Its one item says the id. Any other
  query gets no item, so the source costs nothing in a normal search. It has no prefix: a second source under `@`
  would rename that prefix's hint from "Sessions" to "Go to".
- **`opencode://session/<id>` is a link word** (`ui.link_words_set`), beside `ses_`: the whole link is one target.

## Refused

- **Registering the `opencode://` scheme with the system.** The opencode desktop owns it; two programs for one scheme
  make the system ask, or pick one at random.
- **Reading every server's whole list to find one id.** The direct read is one small request per live connection.
- **Searching servers that are not live.** It would connect each one; a person opens a server's tab for that.

## Subtle points

- An ACP agent has no session read by id; its connection answers a failure, which counts as "not here".
- A server left before its answer (`on_left`) counts as "not here" too, so the jump always ends.
