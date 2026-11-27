# Work that holds the turn, pushed to the background

A tool call that holds its session's turn can go on in the background while the session goes on. Tower offers it in four
places: a "push to background" hint under the call in the conversation, the same hint on the line over the composer, the
activity tray's row with its Background button, and the palette command `session.background`. All four send
`POST /api/session/:id/background`. Once moved, the call says "in background" with the orange lamp while its work runs,
and "finished in background" after.

Two kinds of call hold a turn this way.

## A shell call

The `shell` (or `bash`) tool. Its result, once moved, names the server's command: "... (shell ID: sh_...)". The command
is in `GET /api/shell` and, when it is a background job, in `GET /api/experimental/job` with `kind: "shell"` and its
`shellID`. Tower offers the hint for every running shell call.

## A Code Mode script

With opencode's `full_codemode` flag (2.4), the model runs its tools inside an `execute` script, and a shell command is a
`tools.shell` call inside that script. The conversation then has a running `execute` part and no running `shell` part.
Offering the hint for shell parts only hid it from every command of such a session.

What the server does (v2.4.1, `packages/core/src/codemode/job.ts`):

- Each `execute` call is a job of kind `codemode`, id `cm_...`. The script blocks its session up to its `timeout` input
  (2 minutes by default); after that, or when `POST /api/session/:id/background` releases it (`Job.backgroundAll` moves
  every job that blocks the session, of any kind), the call ends at once.
- Its result then says "Script cm_... is still running; its result will arrive in this session." and its metadata
  `jobID`. The script's own result comes later as a synthetic message (job-reports.md).
- While it runs, its progress metadata says `background: true`: "this script can move to the background". An `execute`
  call without `full_codemode` runs inline and has no such flag.
- A shell inside the script does not block the session on its own (`Job.BlockingParent`): the script is what moves.

So Tower treats a running `execute` call whose metadata says `background: true` as it treats a running shell call: the same
four places offer the move. A moved script is read from its result's "Script cm_..." and from the session's job list,
asked without a kind (`status=running`): a `codemode` item with that id means it still runs. An id the list does not have
is over: the server drops a background job from the list once its report is delivered.

## A script in the background, and its shells

- A moved script is a row of the activity tray of its own ("execute", in background), from the session's job list. Its title
  is its call's first line of code, read when the list comes: the job's own title is "Code Mode script" for every script. Its
  Stop cancels the job (`POST /api/experimental/job/:id/cancel`), not the session's run: the session went on without it.
- The line over the composer counts it with the commands, and the sidebar's lamp lights for it: the lamp reads every
  running job but a sub-agent's (a sub-agent's child says it works by its own run). A video or an image job lights it too.
- The shells a script runs are not commands of the tray. Each would flash as one for its life, a script running several
  in a row. Since 2.4.2 the server stamps each shell with the call that started it (`metadata.callID`): a script's shell
  names its `execute` call. A shell whose call is a tool call that is not a shell is the script's. One with a job of its
  own (a call of the script that timed out and left its command running) is a command: it outlives its call. A shell that
  names no call (an older server, a person's `!` command) shows.
- `experimental.job.updated` (a job started, moved, ended) reads the tray and the lamps again, as `shell.*` does.

## Refused

- **Offering the move for every `execute` call.** Without `full_codemode` the request moves nothing. The flag in the
  progress metadata is what the server gives clients for this.
- **Matching a script's shells by their command** (the desktop's way before 2.4.2): a shell that starts between two
  progress updates is matched by nothing and flashes. The stamp is exact.
- **"Inspect" for a script.** A script has no output stream of its own (no `/api/shell/:id`); its shells are their own
  rows. Inspect stays a shell's.
