# Launch a swarm

`/swarm` in the composer, or "Launch a swarm" in the palette, opens a form that starts a hierarchy of agents on
opencode: a coordinator session whose first prompt names the roles, the limits and how to delegate and report. The
swarm view then opens on that session (`swarm.md`). Code: `src/swarm_launch.odin`.

## What opencode gives (v2.4.2, verified in its source)

- **The `subagent` tool** (`packages/core/src/tool/plugin/subagent.ts`) takes `agent` (an agent of the server's
  config), `description` (a 3 to 5 word label, the child's title), `prompt` (the task), and two optional fields:
  `model` (`providerID/modelID` or `providerID/modelID#variant`) and `sessionID` (a follow-up to a child).
- **A sub-agent always runs in the background**: the call returns at once with the child's id; the parent gets a
  `<background-result kind="subagent">` message each time the child goes idle. No call waits for a child.
- **An agent of mode `primary` (build, plan) cannot be a sub-agent.** The tool refuses it. A role's agent is one of
  mode `subagent` or `all` (general, explore, the person's own).
- **Depth**: `experimental.subagent_depth`, 1 by default (`session/subagent-depth.ts`). A sub-agent cannot start
  its own unless the person's config raises it. The hierarchy is two levels: the coordinator and its workers. The
  instruction says so.
- **A child starts with no context** but its prompt (the server adds "You are a subagent spawned by another
  session."). The instruction tells the coordinator to put the context in each prompt.
- **The model of a child**: the call's `model`, else the agent's configured model, else the parent's.
- **Approvals**: starting a sub-agent is the permission action `subagent` on the agent's id; the session's rules
  decide (`approval.odin`'s presets: "Allow everything" asks nothing).

## The form

A dialog of the toolkit's controls (`dropdown`, `text_edit`, `well`, `card`, `button`), not the palette's run mode: that
one asks one argument at a time on one line, and a swarm has a list of roles.

### One grid

- **One label column, one control column.** The label column is as wide as the longest label; every control starts at
  the control column's left edge and is left-aligned in it. The wide controls fill the column (Start from, Goal, the
  coordinator's model); the short ones have a fixed width (At once, Approvals).
- **A label is on its control's first line**: its box has a control's height and its top is the control's top, for
  the multi-line controls too (the goal, the instruction).
- **The roles are one table in a card**, in the control column: the columns' titles once (Agent, Model, At most), then
  per role its agent, model, count and × on one line, its mission under them (it wraps: a one-line field showed only
  its end), a line between two roles. "Add a role" is under the card, at the column's left edge.
- **One gap between two rows** (`SPACE_4`); the body's left padding is the title's (`DIALOG_MARGIN_EM`); at the right,
  that padding plus the scroll bar's gutter: no control under the bar.
- **The footer is a bar of its own** under a line: the body scrolls above it, nothing passes under it. "Save as
  template" at its left (a secondary act), Cancel and Launch at its right. The buttons are raised, not ghosts: a
  ghost's glyph sits a padding inside its box, off the column's edge.
- The test measures it on the frame shown, wide and narrow: one x for every row's control, each label's top at its
  control's, the controls clear of the bar, the scroll area above the footer.

### Refused: `ui.form_row` (toolkit bug, reported)

`form_row` (`ext/gui_toolkit/src/ui/widgets_ext.odin`, `form_row`, the label's `next` at line 1759) gives the label
`pct(0.34)`, which shrinks (`pct`'s strictness is 0), and its widget `fill()`, 100 % of the row. A widget of a fixed
width leaves the label its 34 %; a `fill` widget overflows the row by the label's width, and the overflow is taken from
both, so the label shrinks and the control moves left. The first form had its controls at three x. The row also
centres its label on the widget (`set_next_axis(.X, .Center)`), so a tall widget had its label in its middle. The fix,
in the toolkit: the label `pct(0.34, 1)` (it keeps its column; the widget gives way), the row's cross `.Start` and the
label `control_height()` tall. Until it is released, Tower lays out its own grid (`grid_row`).

- **Start from**: the presets, then this server's templates. A choice fills the coordinator, the roles and the
  rules; the goal stays.
- **Goal**: several lines, prefilled with what `/swarm` was followed by, or the composer's text from the palette.
- **Coordinator**: an agent (mode `primary` or `all`) and a model. Both default to the composer's.
- **Roles**: each is an agent (default `general`), a model ("The agent's": no `model` in the call), a count (the
  most sub-agents of that role) and a one-sentence mission. "Add a role" adds one; × removes one.
- **At once**: the most sub-agents that run together (1 to 8). One is "one after the other".
- **Approvals**: the approval preset the new session is made with (`new_session_body`); it starts at the shown
  session's mode, or `permission.new_sessions` on the home page. A session's custom rules have no name a new
  session can take: the form starts at "As configured" then.
- **Instruction**, a fold: the generated prompt, editable. It is made again when a field changes, until the person
  edits it; then "Generate again" shows. Each fact once: the fold shows the text that goes, not a second summary.
- **Save as template**: a name, then the coordinator, the roles and the rules (not the goal) are stored.

### Refused: a "background or not" switch

The server always runs a sub-agent in the background. A switch that says otherwise would lie. "At once: 1" gives the
sequential run: the coordinator waits for each report before the next start.

## The instruction

Made from the plan alone (`swarm_instruction`, a pure procedure; the test compares its text): the goal; the
coordinator's job (plan, delegate, check, synthesise; it does not do the workers' work); each role with its agent,
its model when one is named, its count and its mission; the rules: split the goal into tasks, start each with the
`subagent` tool (its fields named), at most N at once, wait for the `<background-result>` messages instead of
polling, put the context in each prompt, no sub-agent of a sub-agent; each worker ends with a short report; the
coordinator ends with a synthesis.

## Launch

- **Always a new session**, in the directory of the session shown (or the home page's). Refused: the current
  session when it is empty. Tower makes a session at its first prompt, so an empty one is rare; and its agent, its
  model and its rules were set for another purpose.
- **The steps are the composer's** (`outgoing.odin`): `POST /api/session` with the chosen approval rules, the
  coordinator's agent, its model, then the prompt. The Outgoing carries the choice (`Outgoing.launch`): the
  preferences of new sessions are not touched.
- **The swarm view opens** in the main view when the session is made and shown (`swarm_main_on`, once).
- The composer's text that the goal came from leaves the composer at the launch, not at the form's opening: a
  cancel loses nothing.

### Decided: a role that is no server agent

A role's agent that the server does not list (a template of another server, a preset's `explore` on a server without
it) becomes `general`, its mission unchanged. v1 writes no config. Later: create the agents in the config; ACP agents
as workers.

## Templates

- In `swarm_templates.txt` beside the other stores (`stores.odin`): one line per template, the key
  `<server> <name>` (the server's key as `pins_server`), the value the plan as JSON. Read once at the start; written
  by `gt:store`'s worker: the interface's thread never waits on the disk.
- Listed in the form's "Start from", and in the palette under `>` as "Swarm: <name>"; choosing one opens the form
  with it.
