# Sidebar, composer and header actions

## Workspace

Use the caption for the project and command palette. The conversation owns its title and path.
Keep the middle of the caption draggable. On narrow windows the palette shortcut and menu remain available.
Keep the terminal and settings outside the scrolling session list so they do not move as work arrives.
The selection follows the row radius, but the row still takes a click across the full width.

Show the requested operation and its resource above the permission choices. A narrow
agent pane needs the full line for the operation. Let translated choices wrap together.

## Sidebar

The sidebar uses the palette's commands. Keep New session first and fold Refresh list first.
Both raised buttons share the width of the search field. The accent marks New session as the primary action.
Keep one row and one position for New session throughout a resize. Refresh list loses its label
before it moves into More tools. Use the row's assigned width for both changes so earlier frames
cannot change what fits at the same width.
If a translated New session label needs more room at minimum width, reduce the gap and end inset.
The window owns shortcuts even when the sidebar is hidden. A second key reader can bypass a dialog.
Each command has one target, whether it came from the bar, More tools, the palette or a shortcut.
`session.refresh_list` needs an online connection with Sessions. It leaves the visible conversations alone.
`app.refresh` (F5) reloads them too. Queue both by identity and check availability again after the frame.

At 14 em, the full French search label exceeds the field width. The visible hint can omit the target
because the session list is beside it. Keep the target in the accessible name, even after typing.

## Hex dictation

Use Hex's local /dictations API, never its simulated paste. A dictation belongs to the connection,
session and composer that started it. It outlives focus. Keep partial text outside the editor until
Finish. Append the final transcript once, preserving edits, and never submit it.
Only a running local instance with serviceCapture gets a microphone. The control worker renews the
ten-second lease independently of frames. Levels and partial text use separate event streams so
silence cannot block Finish. Cancel on shutdown and when the preference is turned off.

Keep the origin on the draft. Only a final Hex result marks the draft. Send the origin as message metadata.
The model cannot read metadata, so prefix the sent text with a short transcription hint. Keep this hint
out of the editor and strip it from the displayed message only when its origin matches.
Android voice delegations already include a structured instruction and conversation context.
Read those fields once when the message arrives. Show the instruction first and keep the context folded.
A malformed envelope or a quotation inside an ordinary message stays literal.

## Conversation tables

A thin square outline separates the table from the prose. The header rule and subtle stripes meet the outline without a gutter.
A recessed frame belongs to code, not to rows. The table keeps its copy button and horizontal scroll.

## Composer and header

Both bars are the toolkit's tool bar (`ui.toolbar`, `.Fold`; its intent is
`ext/trame/src/md/features/toolbar.md`). This file says what Tower puts in them, in which order they
fold, and why.

The split-flap run indicator centers each letter in a fixed cell. A temporary letter can change the ink,
but its width cannot move the next letter or the controls beside the indicator.

## Purpose

- A narrow pane (a `/btw` panel, a window cut in two) made the composer's row wider than the pane: the model's label
  wrapped onto two lines, the buttons crowded, and the terminal and send buttons were cut at the right edge. The
  header had the same fault. A bar must keep one line, cut nothing, and keep every act reachable.
- Tower had its own fold (`composer_fit`: three levels of "leave the words out"). It shrank the words but never moved an
  act out of the way, so a narrow enough pane still cut the end. The toolkit's bar folds whole items into a "…" menu,
  where each act keeps its icon, its label and the menu's filter. Tower's fold is gone.

## What stays, what folds: by use, not by place

The toolkit folds the lowest priority first, and a group's last item first among equals. Tower sets each item's priority
from how a person uses it. The rule: **what a person acts on or must see stays; what is at its default folds**.

- **An item at its default says nothing a person needs to read.** It shows as a glyph and folds first. An item whose
  state differs from its default shows that state in one or two words (`plan`, `high`, `all`) and stays longer: a
  setting that is not the usual one is what a person must notice before sending.
- **The composer**, from the most kept to the first folded:
  - **Send (or Save, Queue, Steer) and Stop**: the pinned group; they never fold. They are why the composer exists,
    and Stop is urgent.
  - **The model menu** groups effort, speed and session approvals. A second set of buttons for the same choices
    makes the composer wider and splits the current state across two places. Keep a single control per choice.
    Preview and Terminal are workspace actions. Keep them on the left of the composer toolbar after the agent
    and model pickers. Keep their shortcuts (Ctrl+Shift+B and Ctrl+Shift+T) and open states.
    Use common insets and heights. Hide unavailable actions and their spacing. If the picker is unavailable,
    keep the corresponding tools on the bar so the palette and connections without models still have access.
  - **The model** (priority 4): the choice changed most and glanced at before each prompt. It says the model's name
    ("Opus 5.5"), not "provider/name": the name is what a person reads; the provider is in the tooltip and in the
    menu row's right column. A very long name is cut in its middle past `COMPOSER_MODEL_MAX_EM` (`ui.elide`).
  - **Add** starts the left group. Show the agent name next, including the default role.
  - **Dictation** belongs immediately before Stop and Send. It controls input for the current prompt.
    Files can also come from paste or drop.
  - **Context hints** (priority −1) explain active operations such as editing a queued message.
    Keep the idle bar clear. The Send tooltip shows the configured shortcut.
    An action target identifies a control for navigation. Its tooltip must also use the active key binding.
    Do not put key names in labels. A remapped command keeps its name and changes its shortcut.
- **The header**: the session's title keeps the room. The actions take what the title leaves, at the bar's end.
  Keep the exact title width while streamed text resolves other fonts. At 125% scale, a provisional width moved
  the copy button 24 pixels over the title for one frame. Trame invalidates exact widths when the font source changes.
  - **Stop** (priority 5): urgent while a run works. It is the composer's Stop too: both take the prompt back
    (`stop_run`, take-back.md).
  - **The sub-agents while some run** (priority 3): their count in words ("2 active") and a pulsing dot. The past
    ones are a glyph (priority 0): history, read rarely.
  - **The figures** (priority 2): one item shows the token counts and any reported cost. It opens Statistics.
    Keep it ahead of browsing actions. The More tools button takes space when the first item folds.
    In a detached caption, use an icon. Keep the figures in its tooltip and in its More tools row.
  - **Media** (priority 1): a glyph, there only while the session has media, held down while its panel is open.
  - **Assets** (priority −1): fold this browsing action before the figures in both main and detached sessions.
    Keep it available in the header's More tools menu.

## Layout decisions

- **The composer's bar is the pane's width**: its items at its start; the panels' group, the "…" button and the
  pinned group (Stop, Send) at its end.
- **The bar says a state in a word, the menu says what it is** (`bar_label` and `label`): "high" in the bar,
  "Thinking: high" in the "…" menu, the tooltip and to a screen reader; "Opus 5.5" in the bar, "provider/name" in the
  menu. A word alone in a menu row says nothing, and a menu filters on its rows' words.
- **Calm**: a tool in words has no face at rest (the toolkit's default); Send stays raised, the act the bar exists for.
  The shield's glyph is in its mode's hue (`icon_intent`: nothing asked, yellow). A chooser that a tool opened lights
  it (`lit`), a mode that is on holds it down (`on`).
- **The main header**: the title column is as wide as its words (`children_sum`, strictness 0); the bar takes the rest
  (`fill_least`, at least the "…" button's room). The layout takes the room from the bar's share first
  (`share_slack`), so the title shrinks only when the bar has folded everything. The actions are one `end` group:
  they stand at the bar's end and fold.
- **The detached caption**: the title and toolbar share the space left by the window controls. Let the title
  and path truncate so Media and Statistics can stay beside the drag handle. Use the same More tools menu
  when the caption cannot fit all actions.
- **The session's id shows beside the title on hover only when the bar has room for it** (its free width in the last
  layout). Shown anyway, it took the room of an action under the pointer, and that action jumped into the "…" menu.
  - **The decision does not move what it decides on.** The id takes the bar's room, so the free width of the last
    layout depends on whether the id was there. The decision adds the id's width back when it was shown: the room is
    the room without the id. Read raw, the id hid itself, freed its room, and came back the next build: it blinked at
    a width at the limit.
  - **It comes back with 1 em to spare** (hysteresis): a width that only just holds it keeps it, and does not bring it.
  - **Never over the title.** When the title column is narrower than its words (the title is cut), the id is not
    shown: it would be drawn over the end of the title.
- **The words of a tool are the toolkit's button**: one line, never cut. A label too long for the bar folds; it never
  wraps.
- **The menus of the variant, the speed, the approvals and the sub-agents are built after the bar** (`Toolbar_Tool.menu`): a
  tool opens its menu under itself in the bar, or as the submenu of its row in the "…" menu.
- **A tool names its palette command only in the main view** (`ui.Command{id}`): a name stated twice goes to the last
  box built, and the palette's commands act on the main view.

## Model picker height

The grip changes the list viewport in row units. A short query or an empty result keeps the same viewport.
The window caps the viewport without changing the saved preference. Drag continuously and save whole rows on release.
Round the effective viewport height to the nearest pixel and cap it at the last whole pixel that fits.
This keeps the controls below the list steady when the panel's bottom edge stays at the same pixel.
The list clips its rows; the header, settings and footer keep their own heights.
When a local catalogue exists, prepare the first result before showing the panel. Keep the search editor active during preparation.
If the catalogue has yet to arrive, show the loading state immediately. Keep the current settings space during a filter or catalogue refresh.
Use one selection to measure and build the settings. A click in the list updates the settings in the next build.
The toolkit places the popover above its anchor using the current layout.

## Composer Add menu

The plus button opens above the composer. Its rows act on the pane that built it, including in a detached window.
Images and files opens the same picker as Ctrl+U. Commands and Context use the editor's slash and mention completion.
Place the slash before existing draft text and leave the caret after the slash. Add a mention without replacing selected text.
The menu's shell input is separate from the prompt editor. Keep the prompt text and attachments when a shell command runs.

A typed leading exclamation mark addresses the session shell endpoint on its server. The composer never queues this text
as a prompt. The endpoint needs an existing idle session and a backend that supports session shell commands.
Keep the command on request failure. Dictated text does not invoke the endpoint.

`/cd` follows OpenCode 2.5.1: move the current session on its server, or validate the next session's folder from Home.
Text below the command line is the draft. Remove the command line only after success, and keep the attachments.
`/editor` edits the draft locally with `VISUAL` or `EDITOR`. Pass the draft in a private temporary file, outside the process arguments.
Wait on a worker and apply the result only to the same composer. Keep any text typed while the editor was open.

## Refused

- **Tower's own levels of fold** (`composer_fit`): see Purpose.
- **Pinning the model**: a pinned group stands at the bar's end, far from the agent and the variant that go with it.
  Priority 4 keeps it until only Send and the "…" button fit.
- **One fold by position** (the last item first, whatever it is): the approval mode "all" folded before Attach.

## Toolkit requests

None open. trame 0.362.0 answered the six this design asked for: `Toolbar_Group_Options.end`,
`Toolbar_Tool.bar_label`, no face at rest for a tool in words, `icon_intent`, `dot` and `badge`, `lit`.
