# Conversation detail levels and collapsible tool groups

How much of an agent's work shows in a conversation, and how consecutive routine tool calls collapse into a single
timeline row. The code is `src/detail_levels.odin`, wired into `conversation.odin`, `message_parts.odin`,
`settings.odin`, `chrome.odin` and `commands.odin`; the tests are `src/detail_levels_test.odin`.

## Purpose

An agent often makes many read, search or shell calls before it edits a file or answers. Showing every routine call as
its own row fills the screen with noise while the person reads for edits, errors, images and the answer. At other times
the person wants every tool call and reasoning block in full.

One setting (`conversation.detail`) controls this density, and consecutive routine tool calls collapse into one
expandable row on the timeline.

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
- **Session header toolbar**: one tool (`detail`) opens a menu of the three levels with short descriptions. It follows
  `features/bars.md`: at the default (`Standard`) it shows as a glyph with priority 0 and folds early on narrow
  windows; at `Compact` or `Full` it shows its word with priority 2 so the reader sees the non-default mode.
- **Command palette**: `conversation.detail` (`Set the detail level…`) picks a level from its choices in the palette
  or cycles `Compact → Standard → Full → Compact` when invoked directly or by key.

## Tool group behaviour

- **Never grouped**: sub-agent cards, file-editing tools (`Tool_Kind.Edit`), and any tool call that returned images.
  A single routine tool call is not wrapped in a group: a one-item group would take the same row height while hiding
  its target.
- **Expanded state**: stored in `App.expanded` under `tg_<message_id>_<group_index>`, the same map used by
  individual tool calls and reasoning. Clicking a group header toggles it in place and anchors the scroll position
  (`part_toggle`) so the header stays under the pointer.
- **Live and error state**: a group's timeline mark reflects its tools in priority order: `Running` / `Pending`
  (pulsing yellow lamp and live elapsed time), `Error` (red pip and red error count on the header), `Done` (green pip),
  then `Unknown`. A group that contains an errored tool opens by default so the error stays visible even in Compact;
  clicking its header still collapses it.
- **Caching**: groups are cached per pane in `Conversation.tool_groups` (allocated in `Chat.alloc`, dropped
  automatically on `chat_reset`), keyed by message id and validated against `Chat.changes`, `Detail_Level` and a
  tool-parts signature. Steady frames do one O(1) lookup with zero allocations; text and reasoning streaming deltas do
  not rebuild groups; switching detail levels recomputes only the messages that the lazy column builds.
- **Find and copy**: `message_write` wraps each group in `copy_fold(t, group_key, group_open)`. A collapsed group
  contributes no selectable text to a copy of visible content (`whole = false`), matching the built boxes. Find
  (`whole = true`) still traverses every tool inside collapsed groups and records both the group key and the tool key
  in `Copy_Text.folds`, so `message_reveal` opens both on a match.

## Refused

- **A separate `conversation.group_tools` boolean beside `conversation.detail`**: two settings would govern the same
  grouping behaviour and produce conflicting combinations (such as `Compact` with grouping off). Folding grouping into
  the three detail levels gives one clear control with zero duplicate settings.
- **Grouping across assistant messages**: combining tool calls from separate `Message` entries would break the lazy
  column's one-message-per-row invariant and `ui.Text_Rows` indexing for selection and find.
- **Grouping single routine calls in Compact**: wrapping one tool in a summary row saves zero vertical space while
  hiding the file path or command that fits on the same single line.

## Subtle points

- When `conversation.expand_tools` is enabled in `Standard`, groups default to open so that tool inputs and outputs
  appear without an extra click per group, and `message_text(..., whole = true)` matches the built boxes when
  `expand_tools` and `reasoning = "expanded"` are set.
- Clicking an auto-expanded group (errored tool or `expand_tools`) passes its default-open value to `part_toggle` so
  the first click collapses it immediately.
