# Views in Tower

The dialogs and the panels are trame's views (its `docs/views.md`, its intent `src/md/features/views.md`). This
file records what Tower decided on top of them.

## Settings lifetime

A Settings visit owns its file choices and the remaining rows of an import. When the view closes
or its dock hides it, cancel those requests and commit any pending field edit.
Do this after all windows have read their input, before the next delivery of worker replies.
Changing the presentation keeps pending field edits. If the view moves to another window, its file
choices from the previous window expire. Shutdown leaves the page before retiring its state.

## Named layouts

The palette saves the frame and the session space together. Apply the layout to live views before the
dock builds. A saved layout never opens a terminal, changes session or discards a composer draft.
Keep the name as user data. Read the choices again when the form opens. A removed name cannot apply.

Reset both spaces. Recovery returns detached panels to their homes without resetting other splits.
The movement lock belongs to the running window. Keep explicit recovery available while dragging is locked.

## What is a view, what is content

- The conversation is the window's content: `views_frame` goes around it, under the title bar and above the status bar.
  The views dock at its edges, not at the window's: the bars stay whole.
- Views: the sessions' sidebar (home Panel left, open at the first start), the Preview, the Statistics and the session's media
  (home Panel right of the session's space: one stack, a tab each; session-files.md), the shells (home Panel bottom, an instance per shell, named by the server's id; the
  instance `""` stands there while there is no shell), each command's output (home Dialog, an instance per command),
  every dialog (`window_views.fm` declares them all).

## A conversation beside a session panel

Trame reserves three em for generic dock content. A conversation needs room for words, the message margins and
the composer. Reserve 22 em before giving a side panel more than its minimum. If the two minima do not fit,
stack the open panel and the conversation in the same space. Measure the session space after the sidebar.

Tower gives Trame the two minimum widths. The dock chooses the layout for this frame. Moving a tab with
`view_present` saves a new layout and can change the active tab. Keeping the same views preserves the chart
selection, keyboard focus, composer and saved split when the window grows again.

## Two dock spaces: the window's and the session's

The window's frame (`views_frame`) holds what belongs to the window: the sessions' sidebar and the shells, which are the
server's, not a session's. Inside it the conversation builds the session's header across its whole width, then a dock
space of its own, `"session"` (`SESSION_SPACE`, `views_dock` with `content`): the messages and the composer are its
content. The session's views have their home there: the Preview, the Statistics, the media, the Swarm (its panel and
the main zone) and the Aside (`session_view`).

- **Why.** A panel of the session at the frame's right cut the session's header in two: the title, the folder and the
  actions stopped where the panel began, and the panel stood beside the header as if it were the window's. The header
  names what these panels show; it goes over them.
- **Toggle the active tab.** The header handles clicks before the session dock builds its panels.
  Trame's view_toggle decides whether to open, raise or close the tab. Only opening requests statistics.
  Buttons and command checkmarks follow the active tab, even when another tab stays open behind it.
- **The main zone is the session space's.** A view "in place of the conversation" (the Swarm, a view the MCP tools put
  in `main`) takes the messages and the composer, not the header: the header's buttons toggle it, and it names the
  session whose tree it shows. `show_main` puts it there; `views_main` reads that space.
- **A session's view is never docked in the frame.** A session's view whose place is the frame (a layout remembered
  before this space, a drop on one of the frame's edges) goes to the same edge of the session space at the next build
  (`session_views_home`: five views, read each build). Refused: a migration of the memory's lines (a rule for every
  start, kept forever); keeping the frame's place (the header is cut again). The extent of the old right zone is not
  carried over: the zone opens at the views' own width once, then keeps the person's.
- **The home page.** With no session shown there is no header: the space starts at the top of the content. Its views
  are the session's (the Statistics and the media are off without one), so the space stays built, its content the home
  page.
- **The shells stay under it all.** The frame's bottom zone goes across the frame's content: under the session's space,
  its side panels included. A shell is the server's, not the session's.
- **The conversation's width is the space's content's.** `conversation_body` reads the width of the space's content box
  in the last layout, as `main_area` reads the frame's: a window being resized lags no frame.
- The ready-made views of the toolkit: the question before a session is deleted (`confirm_open`), its new title
  (`prompt_open`), the install's dialog.

## The bottom zone's span

The frame's bottom zone goes across the content alone (`View_Span.Content`, trame 0.365's default for a window's
frame): the shells docked at the bottom stay under the session's column, the sidebar and the right panel go the
window's full height. Tower keeps the toolkit's default; the person chooses otherwise on the settings' Window page
(`Page_Options.views`), and the layout keeps it.

## The shells' strip

When a window receives live terminals, restore their positions without saving a partial layout. Suspend persistence
on the receiving views for that operation. Restore the previous policy even if persistence was already off. Trame
continues to own the shared cache and any writes in progress.

The shells' stack always has its `.Underline` tab strip (`tabs_always`, the frame's default tab style), one shell or
several, as a terminal has: its tab says which shell it is, its "+" (`new_tab`, `i18n.later("New terminal")`) makes
another, and each tab closes through its menu, Ctrl+W, or the stack's close button. Floating or in a window of its own,
a shell has no strip: its header has the "+". The grid's own menu does not repeat it. A new shell is made by the server
(`term_create`, an answer later): its view opens when the answer comes, not during the "+"'s call, so it opens where the
shells' memory says (the last place a shell was docked), not by the toolkit's rule that puts what the call opens in its
stack.

The Preview and the Statistics have no `tabs_always`. The old dock drew a strip over every stack, the Preview's alone
too, as a dock's leaf must; the user's rule for the views is that a panel alone adds no chrome. The Preview has its own
`.Underline` strip of browser tabs: a second strip over it would say "Preview" twice. Both open, they share a stack and
its `.Underline` strip.

The Aside (`/btw`, `BTW_VIEW`) keeps `tabs_always` so its `.Underline` tab shows the fork's title and its strip carries
"Open in the main view" (`chat-panes.md`). It stays a single-instance pane with no "+" button because an aside begins
from `/btw <question>`, not from a blank tab.

## The program's state says what is open

`Preview.open`, `Stats_View.open`, `Terminals.open`, an output's being alive and the state machine of Changes
(`Changes_State`) stay the truth: what opens or closes them opens or closes the view at once. The user's close of a view
comes back as its answer, read at the start of each build of the main window (`views_answers`), and closes it in the
program's state. Refused: the view's being open as the only truth. The Preview's `open` is per session (a parked
browser stays open, out of sight), and a test without a build must see a panel open the moment it is asked.

## The palette

The command palette stays the program's own view (`COMMANDS_VIEW`): it lists sessions, agents, models, the server's
commands and settings, narrowed by a first character, which the toolkit's palette does not. It lists the moves of the
views (`ui.View_Commands` of the window it is opened over) beside the commands. A move chosen is made in the next build
of the main window (`palette_answer`): not while views are built. The help (F1) stays the program's own view too: it
lists the composer's keys, which are no commands.

## The window's commands over a dialog

The palette, the keys, the settings and quit are the window's (`scope = .Window` in `COMMANDS`). Their keys work over
every view shown as a dialog: the settings are one, and the palette lists the settings. `command_keyed` lets them through
`overlay_open`; a menu and the file dialog still keep the keys while they are open (the composer's chooser is a
palette: a view, as the palette). A window command needs
no `over`: it works over a dialog already. The toolkit's `ui.chord_pressed` takes their keys from wherever the focus is.

## A shell's input

The grid of a shell (and of a command's output) must read its input before the interface does: Ctrl+K, Escape,
Ctrl+= are the shell's when it has the keyboard. This is the one exception to the window's commands: a shell gets
Ctrl+K, Ctrl+Shift+P, F1 and Ctrl+, too, and Ctrl+Shift+T alone comes through, to hide the shells from inside them. Every window's `input` hook takes them out (`term_events`): the main
window's, and a view's window's, which is the main window's hook (host.view_windows gives it). `term.Group` routes each
window's input to the grids built in it (`term.View.group_built_in`) and routes the pointer to the grid in front at the
event's own position (`ui.pointer_on_at`). In a view's window the hook does nothing else: the main window's own work (the conversation's
zoom, the drops, the side buttons of the mouse) stays the main window's.

## The Preview's page

The page is a child window of the system's (WebView2 on Windows). It follows the panel to another window at once
(`View_Options.moved`, at a move and at an opening straight into a window), because the window it leaves can close
before the frame ends; the panel closed, it goes back to the main window first (`preview_home`). It is placed after
the frames of every window (`frame`: `preview_after_frames`), where its panel was laid out.

While the page is shown (`v.shown && p.open && t.view != nil`), `preview_view` registers its page box with
`ui.native_child(b)` (trame `popup-over-native.md`). The toolkit places the main DirectComposition surface below
child windows (`render.set_under_children`), draws overlapping tooltips, menus, toasts, floating views, and dialogs on
an above-children composition surface, and shields interactive intersections so pointer input reaches them. The page
stays visible behind them instead of stepping aside.

The session's browser tabs (`preview_strip`) always show when the session has at least one tab. They use `ui.tabs_ex`
with `.Underline` over the panel's background, each tab's title and close button (`×`) in `Tabs_Options.content`,
middle-click close through `Tabs_Result.closed`, and the "+" button (`pv_new`) right after the last tab in
`Tabs_Options.after`. The address bar does not repeat the "+" button.

### Moving a browser page

The session owns one list. The panel shows its prefix. Each remaining page has its own external view,
keyed by the page ID. This keeps the same WebView, address edit and pending agent calls across a move.
An empty strip still accepts a drop. The native window's return action appends its page to the strip.
Closing a tab still destroys it. Before parking a session or closing Preview, return its pages to the panel.

Use one Tab_Out for the browser. Commit a drop between frames and resolve the page by its serial then:
an agent can close or move a page during the drag. The gap includes the source only for a local reorder.
Each page window reports its own layout and focus. Reparent the child before closing its window.

Keep the source tab faint from lift until release or cancellation, including in a page window.
Build the pointer image at the window root from the lifted page's serial, icon and title. Capturing a
strip also captures its controls and neighbours. Over the panel, show the full landing slot and move the neighbouring tabs and
the new-tab button aside. Measure gaps from layout positions so the moving tabs cannot change the target.
While the system owns the drag loop, repaint the source and panel through their window callbacks.
For a returning page, the slot replaces the floating card. Show its title there until the drop.

### Updating with previews open

Transfer the selected server's current browser and its parked session browsers. Keep the session keys, tab
identities and order, selected tabs, and address edits. Keep the current panel and detached tabs in their
view layouts. Keep tab identities reserved even after all their pages close.

Open the saved address in a new WebView in the same profile. Require open pages that had live content to
finish loading before granting the update. Keep parked and background tabs lazy. Preserve the observed
address trail for Back and Forward. Follow those addresses on demand so the update never replays requests
to earlier pages. Sample the document scroll position after pending work settles. A new request
or a return to waiting for other work invalidates the samples and their script identifiers.
If a live, non-empty page supports scripts, require a valid position within one second.
Empty pages and hosts without script support do not need a sample.

Restore the position after the saved address loads. Use instant scrolling so the page's smooth
scroll setting cannot delay the readback. Require both coordinates within one CSS pixel of the
sample to allow browser rounding. A wrong or missing reply prevents takeover for visible pages.
Parked tabs keep their positions and attempt restoration when they first load.

Do not copy the WebView, script state, page inputs, active requests or POST bodies. An address that cannot
be reopened in a fresh WebView keeps the old process in charge. A failed reload of an open page also keeps
the old process in charge.

## A dialog opens with its answer

The backdrop mixes pixels across background edges before it darkens the scene.
The dialog content stays sharp. An offscreen test draws a black-to-white edge behind the dialog and another inside it.
Sample each side of both edges. A flat translucent veil darkens white but cannot spread light across the background edge.

A dialog whose content comes from the server or a worker calls `ui.view_not_ready` while that answer is on its way. Its
dialog stays unseen for 100 ms at most, then shows what it holds. It opens with what was read and at its size.
Otherwise it shows "Reading…" and grows or swaps a moment later.

- **One signal for every reading.** `read_shown` notes a reading still on its way (`read_pending`). A view that shows
  readings calls `dialog_reads(app, v)` at the top of its build. The settings, the schedules, the artifacts, What this
  session changed, and the Statistics put in a dialog use it. Refused: a check per page of what it reads. The pages are
  the toolkit's callbacks with no view, and a list kept apart from `read_shown` goes stale.
- **The others say it themselves.** These dialogs call `view_not_ready` directly:
  - Pairing waits for its code.
  - What you missed waits for the report of the card shown.
  - The diagram viewer waits for a layout in the direction chosen before.
  - The image viewer waits for its picture and for the build after it asks for its size. `ui.view_size` takes effect in
    the next build, and a dialog of a known size shows in its first build.
- **What a person starts keeps its own state.** Go back's "Reading…" while the server writes the files back, a
  direction chosen in the open viewer, Try again: the dialog is shown already, and the words say what goes on.
- **Not the shells.** A shell's view is a panel by default, and making a shell is the server starting a process. Its
  "Making a shell…" is what a person waits for.

## A dialog summoned by a key

Every view that a command's own key opens has `View_Options.quick` (70 ms fade): the settings, What you missed, the
Statistics, the shells, the Preview, the sidebar. It acts only when the view is a dialog. The toolkit's palettes (the
commands, the composer's chooser) have it already. The keys sheet (F1), the rename question (F2) and the
file browser (Ctrl+P) are the toolkit's views, which have no `quick` yet.

## The image viewer

As a dialog it opens around its picture: its size is asked at each build (`ui.view_size`), from the share of the window
the person chose (`conversation.image_viewer_size`), its header's height and its border. In every presentation the
picture's area is all the body leaves above the bar, and the picture fits it (`ui.preview`, which clips it to the area).

- **The size the person gives it with its grips is kept.** The toolkit keeps a dialog's resized size until the size
  asked changes. The viewer stops asking once the person resizes it (`Image_Viewer.grown`). The share saved is what
  the picture takes when it fits the area of that size, for the next pictures.
- **Refused: the picture's own box, sized from the share.** Its box kept its height when the person made the dialog
  taller, and ran past the dialog's edge when the share made it wider than the dialog: the two sizes disagreed as soon
  as the share reached its most and the person kept dragging.
- **The header names the picture once.** Keep the title on one line. A wrapped name can take the entire body
  of a short dialog. Trame adds an ellipsis when needed and keeps the full accessible name.
  The bar holds the size ("W × H · zoom") and the actions.
- **The dialog is as wide as its bar needs, measured.** The need is read from the last layout (`viewer_bar_need`):
  every part as wide as it asks, plus the border. A picture narrower than that gets room on its sides. The size asked
  changes while the measure settles, so the dialog stays unseen until it is right. `VIEWER_MIN_W_EM` is only the width
  before a first layout, and the floor of the least.
- **Refused: a constant for the bar's width.** 26 em was a guess. At some sizes of the interface it was too narrow,
  and Close ran past the dialog's edge. Labels in another language need more again.
- **The size text keeps the width of its widest zoom** (`VIEW_NATIVE_MAX`). Otherwise a zoom with one more digit
  changes the need, and the dialog resizes under the person's zoom.
- **The grips stop at the bar's need.** The bar's need is the opening's least width (`ui.view_size`'s `min_width_em`,
  trame 0.324), asked at each build: a grown dialog asks its last size again (`Image_Viewer.asked`), so a new
  least alone keeps the person's size. Before, the least was the kind's, fixed at registration, and the grips went
  under the need.
- **Keep room for the picture.** The height minimum leaves space for the picture between the header and the bar.
  The window bounds still take precedence over both minimums. When the body is short, the padding gives way
  and the bar stays inside the body. If even the controls cannot fit, the header remains the way to close.
- **A window narrower than the bar.** Use labelled icons for the actions so they take less space, with the same
  keyboard and pointer actions. The compact bar keeps the zoom percentage and omits the image dimensions.
  The counter and zoom give way before the buttons. Keep the full bar's measured width as the dialog minimum
  so a grip cannot switch to the compact bar while the window has room for the full bar.
- **Attach to message returns to the source draft.** The paperclip keeps the original file and leaves the text
  and other attachments intact. The viewer remembers the source pane and session when it opens, even for an
  image outside the media list. Prepare the attachment on a worker and use the normal draft routing when it
  finishes. Attach one copy per draft. The action requires attachment support and does not apply to videos.
- **A new picture is a new opening.** The record of a viewer still open keeps the person's size; the first build after
  `image_view_open` asks for the kind's size once, so the asked size changes and the person's size goes.
