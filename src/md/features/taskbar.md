# The taskbar button

The window's button in the task bar (Windows) or the dock (Linux) says what runs and what waits for the person, as
opencode 2.4's desktop does. The toolkit draws and sends it (`platform.taskbar_progress`, `ui.taskbar_badge`,
`platform.taskbar_attention`; ext/gui_toolkit/src/md/features/taskbar.md). This file says what Tower shows on it and why.

## What it says

- **A progress while sessions run**: indeterminate. A run has no fraction Tower can know (a turn ends when the model
  says so); a bar that moved by a guess would lie. No session runs: no progress.
- **A count of the sessions that wait for the person**: a permission, a question or a form waiting (`waits_sessions`).
  It counts sessions, not requests: a session with three questions is one place to go. Its words to a screen reader
  say "sessions are waiting for you".
- **A request for attention when a wait begins and the window is not focused**: a new permission, question or form.
  Once per new wait: a wait seen already does not ask again, and the toolkit ends the flash when the window is focused.
  When no wait is left, the attention is taken back.

## Decisions

- **Computed when the marks change, not at each build** (`marks_changed`: a run started or ended, a wait came or
  went). The counts and the waits seen are kept in `Taskbar`. Each build passes the kept values to the toolkit, whose
  calls do nothing when nothing changed; the badge takes a new theme's accent at the next build.
- **The main window's button only**: a panel in a window of its own is the same program; one button says it.
- **The app id** is set before the first window (`set_app_id`, `APP_SLUG`): Linux's launcher entry names it.
- **Refused: a count of requests.** Three questions of one session counted three; the person has one session to open.
- **Refused: attention at each wait while one is already shown.** A burst of questions flashed again and again.
