# The swarm

A session that launches sub-agents, which launch their own, which run shells and scripts in the background and ask
for permissions, is a tree that the conversation shows one card at a time. The Swarm view shows that tree whole, as a
live graph (`src/swarm.odin`, `src/swarm_view.odin`): what runs, what waits, what ended, and how it hangs together.

## The swarm model: the seam

- **A small model of its own** (`Swarm`), not Tower's opencode state read by the view. Its nodes: a session, a
  sub-agent's session, a background job (a shell, a script, an image, a video), a request that waits for the person.
  Its edges: parent → child, session → job, session → wait. Per node: its kind, its title, its state (Running,
  Waiting, Done, Failed, Cancelled), its agent and its model, when it started and ended, its cost and tokens when
  known, its tool calls, its task (a sub-agent's prompt), its last activity line and its report.
- **Fed from Tower's opencode state** (`swarm_from_tower`): the list of sessions and the shown session's children
  (parents), what runs (`app.busy`), what each child said it does (`Chat.live`), the sub-agent's view
  (`sub_view`: its prompt, its result), the commands and the background jobs (`Activity`), the jobs' reports, the
  permissions and the forms.
- **Why a seam.** Tower will drive other agents than opencode (ACP: Gemini CLI, Antigravity…) through a
  backend-neutral agent model, designed apart. That model will feed `Swarm` in place of `swarm_from_tower`; the view
  reads only `Swarm`. So `Swarm` holds plain values: no `Session_Info`, no `Part`, no request.

## Its root and what it holds

- **The root is the top of the tree of the session shown**: its topmost parent known (`self.parent`, then the list
  of sessions). A drill-down from the graph opens a sub-agent in the main view and the graph stays the same tree, the
  session shown marked; Back returns. Refused: the session shown as the root. The graph would be made again at each
  drill-down, and the overview gone the moment one looks into a branch.
- **Children** come from the list of sessions (their `parentID`) and from the shown session's own list of children
  (read for it, never cut by the sidebar's limit).
- **Jobs**: the folder's shells that name a session of the tree (one that names none is the shown session's), the
  shown session's scripts, images and videos that run in the background, and the ones its reports say ended
  (`Message.jobs`), once by id. A shell that a script runs is the script's: no node of its own (`job_in_script`).
- **Waits**: each permission and each form of a session of the tree, a node under it. The session that waits is
  Waiting.
- **What is known of a deep node is less.** Its prompt, its report and its tool count are those of the shown
  session's children (its conversation names them). A deeper sub-agent has its title, agent, model, cost and state;
  its activity line once the shown session is its ancestor (`child_event` follows the descendants while the view is
  open). The card says what is known; the node opens the rest.

## Made on a change, never per frame

- **The model is made again only when one of its sources moved** (`Swarm_Kept.at`): the root, the list of sessions
  (`sessions_ver`), what runs and waits (`marks_ver`), the children (`children_ver`), the index of calls and reports
  (`subs_seq`), what the children do (`Chat.live_ver`, moved by an activity line or a count that changed, not by a
  delta of text), the jobs (`Activity.jobs_ver`, moved when a job comes, goes, changes state or prints), the
  conversation shown (`Chat.gen`: which node is marked), the em and the theme's colours (`Swarm_Look`). A frame
  compares these and draws.
- **The graph's nodes, ports and links are made with it**, owned, and given to `ui.node_graph` as they are.
- **What changes by the second is drawn, not made**: a node's run time is its body (`Graph_Options.body`), which the
  widget builds only for the nodes in view. The hover's hit test and the card's place are found again only when the
  pointer or the view moved, not at each frame.

## The layout

- **Left to right, by depth**: a column per level, the children of a node stacked down from it. The toolkit's ports
  are on a node's sides (`flowgraph.Side` is In or Out) and its links leave to the right; a tree set top-down would
  draw every link looping back. A top-down tree waits for ports on the top and the bottom (toolkit request).
- **Tidy at first**: a depth-first pass gives each leaf the next row; a node stands at its first child's row.
- **Stable after**: a node keeps its place for the life of the view's root (`Swarm_Kept.pos`). A new node goes in its
  column under the lowest node already there, and never above its parent: nothing moves. A node the person dragged
  stays where they put it.
- **The heights the layout counts are the nodes' own**: a node's body has a fixed height (two lines of title, the
  state line, the activity line), whatever its title's length, so the estimate (`swarm_node_h`) is never short.

## The fit

- **On open, and when the root changes**, not at each new node: a person looking at a branch keeps it.
- **The whole tree when it reads**: across the box's width at zoom 1 at most, `SWARM_ZOOM_LEAST` (0.85) at least,
  centred.
- **Else whole columns, none cut.** The columns that tile the box: `c` columns at the zoom that makes them its width,
  a half gutter at each side, so the next column starts past the box's edge. When `c` columns fit at zoom 1 with room
  over, one more column if it reads at `SWARM_ZOOM_TIGHT` (0.8); else zoom 1, the room over at the left, the last
  column half a gutter from the right edge. From the root's column; from the first column that runs when none of the
  root's columns has a node that runs or waits. Refused: a fit of the whole at any zoom (round 1: 0.5, the words did
  not read), and zoom 1 from the root's corner (a column cut at the panel's edge).
- **The box takes the height the fit shows** (`Swarm_View.graph_h`), between 30 % and 70 % of the panel; it follows
  the tree as it grows, at the zoom the person has. The detail takes the rest. Refused: the graph filling the panel
  (round 1: a strip of nodes in a tall empty canvas).
- **The minimap only while some of the tree is out of the box** (two corners compared, by the last layout). For six
  nodes that fit, it was a third of the canvas. "Back to content" is the toolkit's.
- The width is read when the box's width is the same two builds in a row: the panel glides open.

## A node

- **A card at the panel's size at zoom 1** (17 em). The widget's header: the kind's icon, "agent · model" (a job's or
  a wait's kind and folder). The body: the title, bold, two lines at most then "…" (`rich_paragraph`'s
  `max_lines`); the lamp and the state with its run time on one line; the last activity. The widget's header holds
  one line, so the title is the body's (toolkit request: a two-line title).
- **One lamp**: the body's (`swarm_lamp`: running breathes yellow, waiting breathes in the accent, an end its sign).
  The widget draws no state of its own but a failure's red and a stop's fade (`swarm_graph_state`).
- **The session shown has the accent** on its header: it says where the main view is. The others' headers are quiet
  (the faint text's colour): the toolkit tints every header with the accent by default, which would mark none. A
  waiting one's header is yellow.
- **Links by kind**: the colour of the parent's out port of that kind (a child, a job, a wait). A dashed line for a
  job waits for links styled by the toolkit (request).

## Interactions

- **Hover**: the card at once (the rail's style): the task, what it does now, the counts (tools, tokens, cost), what
  waits under it. At once for the same reason as the rail: the card is how one reads the graph. **Where**: under the
  node, over it, or beside it at its top or its bottom, whichever covers the least area of the nodes in view
  (`swarm_card_place`), never on the node, so never on the pointer. A node between siblings has them under and over
  it; beside it, its parent's column or its children's often has room. Found again only when the pointer, the view,
  the graph or the card's size moved. The toolkit places a card beside a box only: Tower gives it a box whose right
  edge and middle put the card there (toolkit request: a tooltip at a rectangle).
- **Click** selects (the widget's); **double-click or Enter** drills down into a session (`drill_down`), opens a
  shell's output, or opens the session a wait is in.
- **The detail** under the graph: the node selected, its title, its lamp and state, its report (a sub-agent's
  answer, a job's report or the tail of its output, the words of a wait). With none selected, what runs and waits now,
  a row each; a click on a row selects its node.
- **Right click**: the acts that exist already: Stop (a session: `interrupt_session`; a shell: its `DELETE`; a
  script or a generation: its job's cancel), Push to the background (a session that runs), Answer (opens the session
  where the wait shows), Open in a pane (the aside panel, `btw_open`), Open its output (a shell), Copy the ID.
  The menu is built at the end of its window's build (`window_overlays`), as the conversation's: built in the panel,
  its rows were a part of the panel's column.
- **Moves** of nodes are kept; links cannot be drawn or deleted: the graph is a view of what runs.

## The view

- **A panel at the conversation's right** (`SWARM_VIEW`, 44 em when it opens first), a tab of the stack of the Preview, the Statistics and the
  media: the conversation beside it is where a drill-down goes. A person can put it in a window of its own for a
  large tree.
- **The command** `swarm.open` (Ctrl+Shift+W), its button in the session's header while the tree has more than the
  session (a sub-agent or a job), a line in the program's menu.
- **The program's state says it is open** (`Swarm_View.open`), as the Statistics'.

## Waits for the toolkit

- `Graph_View.hover_node`: the node under the pointer. Tower finds it itself, when the pointer or the view moved.
- Ports on the top and the bottom, for a top-down tree.
- A style per link (a colour, a dash), not only the out port's kind.
- A node title of two lines in the header.
- A tooltip placed at a rectangle (under, over, beside), not only beside a box's right edge.
- The minimap's size and corner: at its fixed 200 × 130 it covers the nodes of a narrow panel's bottom right.
