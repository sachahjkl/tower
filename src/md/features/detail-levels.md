# Conversation detail levels and collapsible tool groups

How much of an agent's work shows in a conversation, and how consecutive routine tool calls collapse into a single
timeline row. The code is `src/detail_levels.fm`, wired into `conversation.fm`, `message_parts.fm`,
`settings.fm`, `chrome.fm` and `commands.fm`; the tests are `src/detail_levels_test.fm`.

## Events and message times

Synthetic events without a dedicated card use the same anchored fold as tool calls. Session mail
shows a green envelope, sender, destination and preview instead of the transport header.
Keep an explicit sender alias. If the sender name is the source session ID, use the known title.
Resolve the title and project by ID from the session index and the child indexes of open conversations.
Build each child index when its parent receives the list. The header does not request session data.
If no title is available, show the ID. Keep the project icon from the sidebar image cache.
Elide sender titles at the end. Keep the full name on hover and in the accessible name.
Keep a visible gap between the preview and the timestamp.
Keep the sender's name and the disclosure arrow on the header itself.
Round all four corners when folded. When expanded, both upper corners stay round.
Use the same shape for the green fill and keyboard focus.
Choose the text colours against the actual fill, including on hover.
Keep the original payload in the message. Find can reveal the body while folded. Selection copies the visible body only.

Classify other synthetic events when reading history or the live inbox, after dedicated handlers.
Ignore whitespace around an exact automatic UTC clock reminder. Show its date, time, seconds and UTC beside a clock icon.
Wrap the timestamp to keep it readable in narrow windows. Find and selection use the displayed timestamp.
In the clock tooltip, give the local time the most weight. Keep the date and UTC offset next to it.
If the server's creation time differs, show it in UTC. Give it and the exact event type separate labels.
Convert local time with Tower's cached current offset at ingestion. Show the offset because it can differ from the historical offset.
Activate the clock row to read and select the timing details and exact original markup.
Keep the original payload in the message. A timestamp with extra text, attributes or an invalid date stays on the event path.
If an event has one matching tag pair, show its sentence-case name and first body line with a neutral event icon.
In the expanded event, align the attributes and body with the title. Give each attribute a readable label and keep its value and order.
Prepare the attribute text at ingestion. Find and selection use the same text that the event shows.
Prepare the tooltip's fields and bounded excerpts at ingestion. Do not recover fields from the text used for selection.
Use one native tooltip for the whole header. Place it beside the header so the header stays visible.
Give the icon and title the first line. Wrap the body and align the attribute labels separately from their values.
The message's Copy action keeps its original payload.
Plain events use the same icon. Leave ambiguous markup on the existing plain text path.

The local date shares the time line with the clock and elapsed time. Keep the duration when the
line narrows. The timestamp still gives the full date and time on hover.

## Purpose

An agent often makes many read, search or shell calls before it edits a file or answers. Showing every routine call as
its own row fills the screen with noise while the person reads for edits, errors, images and the answer. At other times
the person wants every tool call and reasoning block in full.

The level sets the grouping policy. Explicit block rules take precedence over grouping, so an expanded
execute call never disappears inside a folded group. A manual click still toggles one block.

## Block rules

The settings grid edits the global defaults. The session grid stores only exceptions, keyed by server and
session. Its slider can override the level independently of individual rows. Resetting one row restores
inheritance. A session with no exceptions follows future global changes.
Use the same rules for rendering, selection and find. Hidden blocks contribute no text. Keep failed tools
visible so hiding routine work cannot hide a failure. Never group a tool with an explicit rule.
Cache the effective policy per chat and include it in the grouping and search caches.

A small thought bubble identifies the summary. Keep its tint local to the label. A full-width card
gives a thought the weight of a user message. Align the text under the label without a vertical rule.
Render inline emphasis in the summary instead of showing Markdown delimiters. Keep the text selectable.

A reasoning start signals activity, not the availability of a summary. Show the header only after
the first text arrives. An empty end event must not discard a streamed summary or leave it active.

## The three detail levels

`conversation.detail` takes three values (saved in `prefs.txt`, default `standard`):

- **Compact**: quiet reading. Any consecutive run of 2 or more routine plain tool calls (read, search, shell, todo,
  other — anything that does not edit files and carries no images) collapses into one summary row (for example,
  `4 tool calls · read, grep, shell`). Reasoning starts folded even when `conversation.reasoning` is `expanded` (unless
  `hidden`). Routine tool calls start folded even when `conversation.expand_tools` is on. Edits with diffs, errors,
  images, sub-agent cards and answer text stay visible.
- **Standard** (default): balanced reading. Consecutive runs of 2 or more routine tool calls in the same category group
  into one collapsible row: exploration (`read`, `search`) groups together (`3 reads · 2 searches`), consecutive
  `shell` calls group together (`3 shells`), and consecutive `todo` or `other` calls group with their own category.
  Single standalone tool calls, edit diffs, images and sub-agent cards stay individual rows. Reasoning follows
  `conversation.reasoning`, and `conversation.expand_tools` opens groups and tool bodies by default.
- **Full**: every tool call and reasoning block renders individually with no grouping. Tool bodies follow
  `conversation.expand_tools` and reasoning follows `conversation.reasoning`.

## Where a person changes it

- **Settings > Conversation**: the `conversation.detail` preference sits beside `conversation.reasoning` and
  `conversation.expand_tools`.
- **Session header toolbar**: the menu opens either grid. Quick levels change the session if it has overrides,
  otherwise they change the global default. The menu names the scope. It follows
  `features/bars.md`: at the default (`Standard`) it shows as a glyph with priority 0 and folds early on narrow
  windows; at `Compact` or `Full` it shows its word with priority 2 so the reader sees the non-default mode.
- **Command palette**: `conversation.detail` (`Set the detail level…`) picks a level from its choices in the palette
  or cycles `Compact → Standard → Full → Compact` when invoked directly or by key.

## Tool group behaviour

Recorded reads and edits share a flat header and source preview. A nested file tool indents its header, preview and actions once.
Each read or diff shows number gutters only if its own source contains line numbers.
Keep the recorded numbers. Start the signs of an unnumbered diff at the normal left inset, even beside a numbered preview.
Highlight the recorded result by path. Keep the styled runs with the result, so a frame does not lex the same source again.
Full view and View file share one row. Full view opens the recorded result independently of the current file on disk.

- **Steps**: the server often sends one assistant message per call. Continue a run across steps of the same agent and
  model. Stop at visible text, another speaker, a completed answer, a sub-agent, an edit or an image.
  Reasoning does not break a run. Compact folds it with the following calls. Standard keeps each reasoning control
  in place so expanded reasoning stays visible. Full keeps each part independent.
- **Never grouped**: sub-agent cards, file-editing tools (`Tool_Kind.Edit`), and any tool call that returned images.
  A single routine tool call is not wrapped in a group: a one-item group would take the same row height while hiding
  its target.
- **Expanded state**: stored in `App.expanded` under `tg_<message_id>_<group_index>`, the same map used by
  individual tool calls and reasoning. Clicking a group header toggles it in place and anchors the scroll position
  (`part_toggle`) so the header stays under the pointer.
- **Grouped calls**: a single leading chevron controls the group. Child icons carry status without extra marks.
  Code Mode reports the calls inside `execute` as ordered snapshots in `state.metadata.toolCalls`.
  Show each action, including repeated writes. A later snapshot replaces the earlier one.
  When a call has actions and recorded source, a code button switches between them within the same call.
  Keep this switch independent of the detail fold and the nested action folds. The header still opens inline details.
  Until the reader picks a view, the details can show a source preview alongside the actions.
  Find reads both views. A match selects the view that contains it. Copy reads only the visible view.
  Show the script as plain text until a worker supplies its syntax colors. Use the existing tool text budget
  for the worker's snapshot. Show the rest of the script as plain text so the reader can still copy it all.
  Discard a result after a newer request for that source or a conversation reset.
  While the input is still streaming, show it without syntax colors.
  Keep the script and its output on the parent. Align them with the parent label. Separate cards obscure
  their relationship to the action list. Never infer actions from source text or invent file contents.
  Each nested call uses the same tool view as a direct call. Keep repeated paths separate by ordinal.
  Indent nested file views once to show ownership. Reads and edits share the header and preview edges.
  A read is neutral source code. Only a diff marks additions and removals.
  Use the file language for both. Keep selections independent of the gutter and syntax colors.
  A recorded patch belongs to that call. If only a path is available, distinguish the current file
  from the owning turn's combined diff. Never attribute a turn's changes to one write.
  Show each file of a multi-file patch at the same depth as the other script actions.
  Keep the action's status on its file rows and show its server output once above them.
  Keep each file's own diff and context actions. Keep the six-file preview separate from the six-action preview.
  Find and copy follow the file rows and their fold. The patch envelope supplies the file rows without a separate header.
  Dispatch each call by tool name, regardless of nesting. Mail shows the message and the other
  session. Resolve a reply through the original message ID. Only a known session is a navigation
  target. A mail message ID is not a session ID.
  Grouped shell output belongs to the command line. Align its selectable text with the label above it.
  A second panel interrupts the list, especially for a one-line error. Keep errors red and other output
  secondary on the conversation background. Standalone commands keep their code surface and controls.
  Let wrapped command text determine its own height. Keep the status and controls on the first line.
  A status must have a one-line height of its own. If it fills the row by percentage, it can inherit the
  viewport height through containers that size to their children.
- **Live and error state**: the group reflects its tools in priority order: `Running` / `Pending`
  (amber with live elapsed time), `Error` (red with an error count on the header), `Done` (neutral),
  then `Unknown`. A group that contains an errored tool opens by default so the error stays visible even in Compact;
  clicking its header still collapses it.
- **Caching**: build the adjacent steps together when the lazy column first needs one. Cache the local ranges
  by row in the pane. Invalidate them on structural changes and pagination. Streaming more bytes into an existing
  part does not change the ranges.
- **Find and copy**: `message_write` wraps each group in `copy_fold(t, group_key, group_open)`. A collapsed group
  contributes no selectable text to a copy of visible content (`whole = false`), matching the built boxes. Find
  (`whole = true`) still traverses every tool inside collapsed groups and records both the group key and the tool key
  in `Copy_Text.folds`, so `message_reveal` opens both on a match.

## Refused

- **A separate `conversation.group_tools` boolean beside `conversation.detail`**: two settings would govern the same
  grouping behaviour and produce conflicting combinations (such as `Compact` with grouping off). Folding grouping into
  the three detail levels gives one clear control with zero duplicate settings.
- **Merging messages**: each step keeps its lazy item and text row. Only the first row draws the group header.
  Each row uses that header's expansion key but renders and searches its own parts under their original ids.
  This keeps selection, context actions and find offsets tied to the source message.
- **Grouping single routine calls in Compact**: wrapping one tool in a summary row saves zero vertical space while
  hiding the file path or command that fits on the same single line.

## Subtle points

- When `conversation.expand_tools` is enabled in `Standard`, groups default to open so that tool inputs and outputs
  appear without an extra click per group, and `message_text(..., whole = true)` matches the built boxes when
  `expand_tools` and `reasoning = "expanded"` are set.
- Clicking an auto-expanded group (errored tool or `expand_tools`) passes its default-open value to `part_toggle` so
  the first click collapses it immediately.
