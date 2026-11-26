# Work that holds the turn, pushed to the background

A tool call that holds its session's turn can go on in the background while the session goes on. ocn offers it in four
places: a "push to background" hint under the call in the conversation, the same hint on the line over the composer, the
activity tray's row with its Background button, and the palette command `session.background`. All four send
`POST /api/session/:id/background`. Once moved, the call says "in background" with the orange lamp while its work runs,
and "finished in background" after.

Two kinds of call hold a turn this way.

## A shell call

The `shell` (or `bash`) tool. Its result, once moved, names the server's command: "... (shell ID: sh_...)". The command
is in `GET /api/shell` and, when it is a background job, in `GET /api/experimental/job` with `kind: "shell"` and its
`shellID`. ocn offers the hint for every running shell call.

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

So ocn treats a running `execute` call whose metadata says `background: true` as it treats a running shell call: the same
four places offer the move. A moved script is read from its result's "Script cm_..." and from the session's job list,
asked without a kind (`status=running`): a `codemode` item with that id means it still runs. An id the list does not have
is over: the server drops a background job from the list once its report is delivered.

## Refused

- **Offering the move for every `execute` call.** Without `full_codemode` the request moves nothing. The flag in the
  progress metadata is what the server gives clients for this.
- **"Inspect" for a script.** A script has no output stream of its own (no `/api/shell/:id`); its shells are their own
  rows. Inspect stays a shell's.
