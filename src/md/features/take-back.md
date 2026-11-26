# A stop before the answer takes the prompt back

opencode 2.4.2's desktop: a stop pressed before the model wrote text or called a tool takes the prompt out of the session
and puts it back in the composer, images included. The likeliest reason to stop that early is to reword what was just sent.

## What the server gives

Nothing of its own: the client does it with requests it already has (`packages/app/src/session/revert.ts`, `takeBack`).

1. `POST /api/session/:id/interrupt`. Its answer `interrupted` says whether a run was stopped. A second stop finds the
   run already stopping and answers `false`: only one take-back starts.
2. `POST /api/experimental/session/:id/wait`: the interrupt answers before the run settles, and the start of an answer may
   still be on its way.
3. The prompt is read again from the conversation: the last user message, unless an assistant message after it has text
   or a tool call, or a shell, a compaction or a synthetic message came after it (each starts a run of its own). Reasoning
   alone does not count: the take-back works well into a long thinking phase.
4. `POST /api/session/:id/revert/stage` with `files: false` (the model called no tool: a file changed meanwhile is the
   person's), then `POST .../revert/commit` at once. Nothing of an answer is lost: no Undo, no notice.
5. Its text and its files go back to the composer of the session.

## The decision

- Every stop of the composer's session takes back: Escape's second press, its banner's "Stop now", the composer's Stop
  button, the conversation's stop hint and `session.stop` (Ctrl+Esc). One proc, `stop_run`, decides; the activity
  tray's Stop of a call stops only.
- Only when the composer is empty (no text, no file, none being read), and no prompt waits in the session's queue: a draft
  or a waiting prompt means the person moved on. This is read when the stop is pressed.
- The text and the files are copied before the commit: the commit drops the message, and the page read again with it.
- What comes back goes through the composer's way back for a prompt that failed (`Outgoing` in stage `Returned`): in
  the composer if the session is shown, else when it is shown again; ahead of what was typed since.
- One take-back at a time (`App.take_back`): a server switch or the session's deletion ends it.

## Refused

- **A setting.** The desktop has none; a person who wants the turn kept types before stopping.
- **Restoring the files of the server's computer (`file://` mentions).** Their names stay in the text.
