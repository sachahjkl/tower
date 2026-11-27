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

## The layouts

The person had to scroll a lot: one layout, left to right, set once, kept its places, and a wide tree ran out of any
panel. A layout now is a function of the tree shown, the place's size and the person's choice, made on a change.

- **Right**: a column per depth, children stacked down from their parent; a leaf a row, a node at its first child's
  row (the tidy tree of rounds 1 to 3). Many siblings make it tall: it suits a tall panel.
- **Down**: a row per depth, children side by side under their parent, the parent centred over them. Many siblings
  make it wide: it suits a wide panel, the bottom one. A deep chain makes it tall.
- **Up**: Down upside down, the root at the bottom: for a panel at the top, or a person who reads from the composer
  up. Auto never picks it: its size is Down's.
- **Radial**: the root at the centre, each depth on a ring; each leaf has an equal angle, a node the angles of its
  leaves. The rings are ellipses in a box's proportion, in units of a box and its gap (`unit`): in that space, two
  places √2 units apart differ by a whole box across or down, so they do not overlap. The first ring is at the larger
  of √2 and `1 / (√2 sin(π / leaves))` units (neighbouring leaves apart), each next ring √2 further. Round 4's circles
  used the box's diagonal both ways: as wide as tall, a ring took twice the height it needs.
- **Grid**: the nodes in depth-first order, wrapping at the place's width: the most nodes at zoom 1 when the shape does
  not matter (a long flat list of sub-agents); its links cross.
- **Auto** (the default): of Right, Down and Radial, the one that shows the whole tree at the largest zoom, if one
  reads (`SWARM_ZOOM_LEAST`, 0.85). When none does, Grid joins them, and the one that shows the most nodes at that
  zoom wins (the share of its width and of its height that fits, times the nodes; a whole tree first); the grid only
  when it shows a quarter more nodes than the best tree (`SWARM_GRID_MARGIN`). Ties go in that order. The grid is a
  fallback: its links cross, and a tree read as a tree is worth a few nodes off the place. Computed when the tree, the
  place's size (by 8 px) or the choice changes, never per frame.
- **Ports**: on a node's sides (`flowgraph.Side` is In or Out): in Down and Up a child left of its parent's right edge
  has a link that loops round. The toolkit's node-graph branch adds ports at the top and the bottom; at its release,
  Down and Up take them (follow-up, ROADMAP).
- **One size per node** (one row of ports, a body of fixed height): the layouts place equal boxes, and a layout's
  estimate of a node is its size.
- **The choice** is a preference (`swarm.layout`, Behaviour page) and the menu in the view's bar; the bar says the
  layout Auto chose ("Auto · Down"), once.
- **A change of layout keeps the selection** and moves the nodes to their new places in `SWARM_ANIM_MS` (260 ms,
  eased out from the time of the change; each node between its old place and its new one; none when the animations are
  off). Not `ui.tween`: it keeps a state per key, and each move would need keys of its own. Only while it moves is
  each node's place set per frame.
- **Refused: stable places** (rounds 1 to 3: a node kept its place, a new one went under the lowest of its column). A
  layout that fills the place must move nodes when the tree grows; the move is animated instead. A node the person
  drags stays where they put it until the next layout.

## The fit

- **On open, on a change of root, of layout or of the place's size, and when the tree is laid out again**, as long as
  the person did not move the view since the last fit (`Swarm_View.fit`): their pan and zoom are theirs.
- **The whole tree, always**: centred, zoom 1 at most, as small as it must (the toolkit's least, 0.2). No node is
  cut by the box's edges on open. The readable zoom (`SWARM_ZOOM_LEAST`) is Auto's rule for choosing: Auto picks a
  layout that reads; a layout the person chose that does not read whole shows whole, smaller.
- **Refused: at the least zoom that reads, from the root** (round 4): Radial in a short main view had its outer ring
  cut at the top and the bottom, and the test checked a room large enough to hide it. The window's test now checks every
  node on the frame shown, the move over, with the widget's own rectangles. Refused before it (round 2): Right's columns
  that tile the box, which cut a tall column at the bottom.
- **The graph and the pane share the height by the toolkit's split** (`ui.pane_split`): the pane opens at 45 % of
  the room, the person moves the handle.
- **The minimap only while some of the tree is out of the box** (two corners compared, by the last layout).
- The width is read when the box's width is the same two builds in a row: the panel glides open.

## Hide finished

Agents that ended long ago clutter the tree. The bar's "Hide finished" checkbox (`swarm.hide_finished`, on by
default) hides a finished, failed or stopped node **when it ended more than `swarm.hide_after` minutes ago (5 by
default) and its result was read**. It stays when:

- it is the root;
- it runs or waits, or one of its descendants does (the path to live work), or any node under it stays;
- it is selected;
- its result is unread: news stays. A session's is read when the person saw its end (`viewed` ≥ `idle`: it was
  opened in the main view or the swarm's pane, by Tower or another client). A job's when its report or its output was
  shown: selected in the swarm, or opened in the activity tray (`Swarm_View.read`, for the program's run);
- it ended less than `swarm.hide_after` ago: a node that just finished does not vanish under the person's eyes. Five
  minutes, not two: long enough to come back to it after reading something else; a preference for those who want less.

A finished node whose end time is not known counts as old. When the next kept node passes its time, the tree is made
again then (`Swarm_Kept.next_hide`: one comparison per frame, the window woken at that time), not per frame.
The bar says "12 hidden" once; a click shows them (it unchecks the box). The hidden nodes are left out of the model the
graph and the keys read: the arrows walk what shows.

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
