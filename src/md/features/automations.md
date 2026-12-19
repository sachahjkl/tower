# Automations

opencode 2.4.0 replaced the schedules (`/api/experimental/schedule`, a prompt that wakes a session) with automations
(`/api/experimental/automation`): a prompt, a Code Mode script or a shell command, run at a time, every interval, on a cron
or on an MCP event. 2.4.2 has no schedule routes left, so the session's dialog moved to automations; it keeps its place
(the palette's `session.automations`, the sidebar's menu of a session).

## What the server gives

- `GET ?sessionID=` lists those the session created; `POST` creates; `POST /:id/pause`, `/resume`; `DELETE /:id`. No
  event says that one changed: the dialog reads the list when it opens and after each of its own requests.
- In opencode 2.6.4, `PATCH /:id` edits an automation in place. Paused automations stay paused. A new trigger
  reactivates a done automation. Runs already in progress finish with the old settings.
- An automation's `lastOutcome` (fired, late, skipped, disabled, failed, expired) and `lastOutput`: for a command,
  "Exit code: N" and its output; for a script, its logs; for a prompt, where it went. No list of the runs: the last one is
  all the server keeps.
- They are on unless the configuration says `"automations": false`; then the routes answer 403, which the dialog says as
  any refusal. They are no experimental option: Tower's `experimental_check` no longer reads a key for them.

## The decision

- The form makes a prompt to the session or a shell command in its folder (`Action_Mode`). A shell action asks its
  permission once, at the creation, in the session: the question shows as any permission does.
- A script, or a watch of an MCP event, is not made here: the server authorises a script's tools, and a watch, from the
  agent's tool call in the session (`automation_create`). The list shows them all the same.
- Edit opens a separate draft inside the dialog. Read the selected automation again before filling the draft.
  Keep the action type fixed and send only changed fields. A changed action carries its original prompt target or script
  arguments. A changed schedule keeps its time zone. Leave the ID, state, expiry and run data to the server.
- Keep a rejected draft so the user can correct it. An empty timeout removes the limit for code or shell actions.
  Let the server validate dates, cron expressions, durations and script authorization.
- The edit draft and its pending requests belong to one session on one server. Discard them when that session is replaced.
  A reply from a parked server acts only on its own draft. MCP event watches require the local `automation_update` tool.
- "In 2 hours" is a trigger `at` whose time is "in 2 hours": the server has no `in` of its own.
- A name is needed: without one, it is what the automation does, in a line of `AUTOMATION_NAME_RUNES` at most. The row
  then does not repeat it under the name (each fact once).
- A row's third line is its last run: the first line of the output and its last ("Exit code: 2 · make: *** Error 2"), in
  red when the run failed. It is made when the list is read, not at each frame.
- What you missed: an automation's prompt has the id `msg_aut_<id>_<run>` and `metadata.automation.name`; the run it
  starts is an entry "Automation run" (missed.fm), as a schedule's run was.

## Refused

- **Keeping the schedule routes for an older server.** The server the program targets has none.
- **A history of runs.** The server keeps the last one only.
