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
- **The graph and the pane share the height by the toolkit's split** (`ui.pane_split`): the pane opens at 45 % of
  the room, the person moves the handle. Refused: the graph filling the place (round 1: a strip of nodes in a tall
  empty canvas); a height computed from the fit (round 2: the pane under it changes with the selection, the split is
  the person's).
- **The minimap only while some of the tree is out of the box** (two corners compared, by the last layout). For six
  nodes that fit, it was a third of the canvas. "Back to content" is the toolkit's.
- The width is read when the box's width is the same two builds in a row: the panel glides open.

## A node

- **A card at the panel's size at zoom 1** (17 em). The widget's header: the kind's icon, "agent · model" (a job's or
  a wait's kind and folder). The body: the title, bold, two lines at most then "…" (`rich_paragraph`'s
  `max_lines`); the lamp and the state with its run time on one line; the last activity. The widget's header holds
  one line, so the title is the body's (toolkit request: a two-line title). The header's icon and words are the
  widget's, as on its other cards.
- **One lamp**: the body's (`swarm_lamp`: running breathes yellow, waiting breathes in the accent, an end its sign).
  The widget draws no state of its own but a failure's red and a stop's fade (`swarm_graph_state`).
- **The session shown has the accent** on its header: it says where the main view is. The others' headers are quiet
  (the faint text's colour): the toolkit tints every header with the accent by default, which would mark none. A
  waiting one's header is yellow.
- **Links**: one colour, the out port's (see "The node's body: aligned"). A colour and a dash per kind of link wait
  for links styled by the toolkit (request).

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
- **Under the graph**: the session pane of the node selected ("Working from the swarm"). Round 2's detail (a title, a
  state, a report) became it: the report of a sub-agent is the end of its conversation there.
- **Right click**: the acts that exist already: Stop (a session: `interrupt_session`; a shell: its `DELETE`; a
  script or a generation: its job's cancel), Push to the background (a session that runs), Answer (opens the session
  where the wait shows), Open in a pane (the aside panel, `btw_open`), Open its output (a shell), Copy the ID.
  The menu is built at the end of its window's build (`window_overlays`), as the conversation's: built in the panel,
  its rows were a part of the panel's column.
- **Moves** of nodes are kept; links cannot be drawn or deleted: the graph is a view of what runs.

## The view: two places, one build

- **The main view** (`Swarm_View.main`): the graph takes the conversation's place under the session's header, which
  stays (the session's title and acts, its Swarm button held down). The header's button, Ctrl+Shift+W and the
  palette's "Swarm" toggle it; Escape with the keyboard on the graph, or the same key, returns to the conversation.
  The conversation's pane is not reset: it is not built meanwhile.
- **The panel** (`SWARM_VIEW`, 44 em when it opens first, a tab of the stack of the Preview, the Statistics and the
  media; "Swarm in a panel" in the palette and the program's menu) stays for those who want the conversation beside
  it. One place at a time: the main view closes the panel, the panel ends the main view.
- **One build for both** (`swarm_area`): the graph, the toolkit's split, the pane under it. One `Graph_View`, one
  selection: a move between the two keeps the pan, the zoom and the selection. The fit runs at the first opening of a
  root, not at each change of place.
- **Why not the toolkit's views for the main view.** The toolkit has no presentation in a window's content: a panel
  docks at an edge, floats, or has a window of its own. A docked stack's Maximise fills the dock space, but only from
  its strip's button (no call of the program sets it), and it hides the sidebar with the conversation. A view
  presentation of the content (or a public stack Maximise that keeps chosen zones) is a toolkit request; until then
  the main area chooses what it builds, from the program's state.

## Working from the swarm: the session pane

- **Under the graph, the selected node's session** in a `Chat_Pane` of its own (`Swarm_View.pane`, a slot as /btw's):
  the same conversation build, live from the events, its dock with its waits (a permission's Allow and Reject, a
  form) and the same composer, whose prompts go to that session. No second renderer: refused, every feature of the
  conversation would need its swarm copy (chat-panes.md says why).
- **What a node shows there**: a session (the root, a sub-agent at any depth) its conversation; a wait its session's,
  where the wait is answered; a shell its output as the output view shows it (`output_view_embed`: the same grid,
  read as the dialog reads it; the dialog of the same command shares it); a script, an image or a video the report
  the detail showed. With nothing selected, what runs and waits now, a row each.
- **Selecting another node switches the pane** (`swarm_select`, the one door: a click, the arrows, a row of the
  list). Enter or a double click still drills down into the full conversation.
- **No header of its own**: the node card beside it says the title, the agent, the model, the state. The pane is the
  conversation and its composer alone (each fact once).
- **The split is the toolkit's** (`ui.pane_split`, `Swarm_View.split`): the pane's height, kept while Tower runs;
  folded to its strip, the graph alone.
- **The pane closes** with the swarm, at a root's change, and when no session node is selected: its slot is freed,
  its composer's text waits in its session's draft.

## Keys

- **Arrows on the graph move the selection** along the tree (`swarm_step`): Left the parent, Right the first child,
  Up and Down the sibling before and after; nothing selected, the root. They are taken before the widget's, which
  would move the nodes.
- **Tab** from the graph goes to the pane's composer; **Tab** or **Escape** from that composer comes back to the
  graph, unless a list of the composer (a mention, a command) takes them. The pane's run is stopped from the node's
  menu: its composer's Escape is the way back.
- **Escape on the graph**: in the main view, back to the conversation; the selection stays (the widget's Escape,
  which clears it, is taken first).

## The node's body: aligned

- **One in port and one out port** per node: every node has one row of ports, so every body starts at the same
  height. Round 2 gave a port per kind of link: a node with children and jobs had two rows, its title floated under a
  band one row taller than its neighbours'. The colour of a link by its kind goes with it, until links can be styled
  one by one (toolkit request).
- **The body is laid out top-down** from the widget's inset: the title (two lines, its room held), `SPACE_1`, the
  state line, the activity line. Each part has its height: the same offsets in every node, the body as tall as its
  content, nothing centred.
- **The row of ports is the widget's**: the body starts under it (`node_graph.odin` `node_graph_geometry`,
  `body_top` after `ports_top + rows * row`). Ports beside the body, with no band of their own, is a toolkit request.

## Waits for the toolkit

- A presentation of a view in the window's content (the main area), or a stack Maximise the program can set and
  that keeps chosen zones (the sidebar).
- Ports beside a node's body, with no band of rows of their own (`src/ui/node_graph.odin`, `node_graph_geometry`,
  around lines 302-313).

- `Graph_View.hover_node`: the node under the pointer. Tower finds it itself, when the pointer or the view moved.
- Ports on the top and the bottom, for a top-down tree.
- A style per link (a colour, a dash), not only the out port's kind.
- A node title of two lines in the header.
- A tooltip placed at a rectangle (under, over, beside), not only beside a box's right edge.
- The minimap's size and corner: at its fixed 200 × 130 it covers the nodes of a narrow panel's bottom right.
