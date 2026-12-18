# The swarm

The graph and its detail pane meet at one rule. Flat toolbar rules keep the same weight as the
splitter in both themes. The wider pointer target belongs to Trame and takes no layout space.

The reading column owns both page margins for reports and activity. Its heading, empty state
and live rows share one text origin. Conversations and terminals own their own layout.

A session that launches sub-agents, which launch their own, which run shells and scripts in the background and ask
for permissions, is a tree that the conversation shows one card at a time. The Swarm view shows that tree whole, as a
live graph (`src/swarm.fm`, `src/swarm_view.fm`): what runs, what waits, what ended, and how it hangs together.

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

Keep the graph controls on one line. When the pane narrows, replace the level selector
with a list and show the layout and filter as icons. Keep the hidden count in the filter tip.
Wrap the requested operation in the inspector so the action remains visible before approval.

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
- **Ports**: Right, Radial and Grid have them on a node's sides; Down and Up on its top and bottom edges
  (`Graph_Options.direction = .Down`, trame 0.365): a link leaves a parent at its bottom and enters a child at
  its top, and none loops round. Up has the toolkit's top-to-bottom ports too: its links go from a child's bottom down
  to its parent's top (the child's out port), so none climbs back over its node.
- **One room per node**: the widget's header at its tallest (a title of two lines and a subtitle) and a body of fixed
  height (`swarm_node_h`). A title of one line leaves its node shorter; the layouts place every node in that room.
- **The choice** is a preference (`swarm.layout`, Behaviour page) and the menu in the view's bar; the bar says the
  layout Auto chose ("Auto · Down"), once.
- **A change of layout keeps the selection** and moves the nodes to their new places in `SWARM_ANIM_MS` (260 ms,
  eased out from the time of the change; each node between its old place and its new one; none when the animations are
  off). Not `ui.tween`: it keeps a state per key, and each move would need keys of its own. Only while it moves is
  each node's place set per frame.
- **Manual** (dragging a node, choosing Manual, or `swarm_move_nodes`): freezes every node at its current displayed
  coordinates in `Swarm_Kept.manual_pos` (keyed by `nodeID`) and keeps the active port direction so links do not jump.
  State machine:
  - `Auto | Right | Down | Up | Radial | Grid` → `Manual` when the user drags a node (`Graph_Moved`), calls
    `swarm_move_nodes`, or selects `Manual`. Transitioning seeds `manual_pos` fresh from the displayed positions and
    stops any active layout animation.
  - While in `Manual`, tree rebuilds and panel resizes never overwrite existing nodes' coordinates and do not trigger an
    automatic camera fit.
  - A newly arrived node absent from `manual_pos` is placed beside its parent (or below it when the kept port direction
    is `.Down`), stepped past any overlapping node without moving existing nodes, and stored in `manual_pos`.
  - On a cold start with `swarm.layout = manual` and an empty `manual_pos`, the first sync seeds `manual_pos` from
    `swarm_auto` and fits the view once.
  - `Manual` → `Auto | Right | Down | Up | Radial | Grid` when the user or a tool picks another layout; nodes animate
    from their manual places into the new layout and the view fits.
- **Refused: keeping a node's drag inside Auto without switching mode.** Rebuilding the tree or resizing the panel
  clobbered the drag or produced a hybrid layout whose rules were opaque. Switching explicitly into `Manual` makes the
  freeze visible in the bar and reversible in one click.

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
- **The graph and the session pane share the Swarm area according to `swarm.pane_mode`** (`.Side`, `.Bottom`, or
  `.Overlap`), persisted as a preference and switched from three compact icon buttons in the bar.
- **The minimap only while some of the tree is out of the box** (two corners compared, by the last layout).
- The width is read when the box's width is the same two builds in a row: the panel glides open.

## Hide finished

The main zone belongs to the window, but the choice to replace a conversation belongs to its server and session.
Remember that choice in memory. Restore it when returning, and keep the exit button even on a single-node graph.

Limit finished sub-agents by end time, including unread results. Keep at most `swarm.finished_limit` (default 10)
after the age and read filters below. Live paths and the selection always survive. Jobs have their own age filter.
Turning off Hide finished reveals the full tree.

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

- **A card at the panel's size at zoom 1** (17 em). The widget's header: the kind's icon, the title on two lines at
  most then "…" (whole in its tooltip), and under it "agent · model" (a job's or a wait's kind and folder). The body:
  the lamp and the state with its run time on one line; the last activity. Rounds 2 to 4 drew the title in the body,
  the widget's header holding one line; trame 0.365's header has two.
- **One lamp**: the body's (`swarm_lamp`: running breathes yellow, waiting breathes in the accent, an end its sign).
  The widget draws no state of its own but a failure's red and a stop's fade (`swarm_graph_state`).
- **The session shown has the accent** on its header. A waiting node uses yellow.
  Other nodes use the faint text colour. Mix each tint with the panel first so the model stays readable.
- **Links by kind** (`Graph_Options.link_looks`, `SWARM_LINK_LOOKS`): parent to child solid in the primary hue, a
  session to its job dashed in the success hue, a session to what waits dotted in the warning hue. The hues are the
  theme's intents: they follow the theme.

## Interactions

- **Hover**: the card at once (the rail's style): the task, what it does now, the counts (tools, tokens, cost), what
  waits under it. At once for the same reason as the rail: the card is how one reads the graph. The node under the
  pointer is the widget's (`Graph_View.hover_node`), the card's place the toolkit's (`ui.tooltip_near` about the
  node: below, above or beside it, the side that covers the least of it), so never on the pointer. Rounds 1 to 4 found
  both by hand: a hit test when the pointer or the view moved, six places scored by the nodes they covered.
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

- **The main view is the toolkit's main zone** of the session's space (`show_main`, views.md): the swarm's view takes
  the content's place (the messages and the composer, under the session's header), the content laid out at no size and
  its state kept; the header, the sidebar and the panels stay around it. Its tab says "Swarm". The session's header button, Ctrl+Shift+W and the palette's
  "Swarm" toggle it (`swarm_main_toggle`); Escape with the keyboard on the graph, or the same key, closes the view and
  the conversation comes back. Whether it is there is the toolkit's to say (`main_view`, `swarm_in_main`).
- **Why the main zone, not a stack's Maximise.** `ui.views_space_maximise` with kept zones fills the space with a
  docked stack: the swarm would take the terminal's and the preview's place too, and it is the content's place that it
  takes. The main zone is meant for a view in place of the content; its place is remembered with the layout.
- **Refused: the main area choosing what it builds** (round 3): the swarm built in place of the conversation by Tower's
  own state, under the session's header. It duplicated what the toolkit's views know (where a view is, its focus, F6),
  and the panel and the main view were two modes of Tower's.
- **The panel** (`SWARM_VIEW`, 44 em when it opens first, a tab of the stack of the Preview, the Statistics and the
  media; "Swarm in a panel" in the palette and the program's menu) stays for those who want the conversation beside
  it. The view is one: from the main zone it goes home (`ui.view_reattach`).
- **One build for both** (`swarm_area`): the graph, the toolkit's split, the pane under it. One `Graph_View`, one
  selection: a move between the two keeps the pan, the zoom and the selection.

## Working from the swarm: the session pane

- **Beside, under, or over the graph, the selected node's session** in a `Chat_Pane` of its own (`Swarm_View.pane`, a
  slot as /btw's): the same conversation build, live from the events, its dock with its waits (a permission's Allow and
  Reject, a form) and the same composer, whose prompts go to that session. No second renderer: refused, every feature of
  the conversation would need its swarm copy (chat-panes.md says why).
- **Three pane modes** (`Swarm_Pane_Mode`, preference `swarm.pane_mode`, default `.Side`):
  - **Side by side (`.Side`, default)**: the graph on the left and the session pane on the right, divided by a
    horizontal `ui.pane_split` (`.X`). With nothing selected, the right pane shows the "Running now" list so clicking
    a node does not jump the graph's width; the user can fold the pane to its strip at any time.
  - **Top and bottom (`.Bottom`)**: the graph on top and the session pane below, divided by a vertical
    `ui.pane_split` (`.Y`), matching the earlier stacked layout.
  - **Overlay drawer (`.Overlap`)**: the graph always fills 100 % of the Swarm body. Selecting a node opens a floating
    drawer (`.Plate`, shadow, border, `.Press_Stop`) overlapping the right side of the graph without shrinking it.
    Clicking its `×` button, clicking empty graph background, or pressing Escape dismisses the drawer by clearing the
    selection.
- **Refused: a separate `drawer_open` boolean beside the selection.** Keeping a selected node with a hidden drawer
  creates two states that look identical to "nothing selected" and lets a hidden composer keep a pane slot. Tying the
  drawer to `swarm_selected(app) != nil` keeps one state machine: selecting opens the drawer, dismissing clears the
  selection and frees the pane slot.
- **What a node shows there**: a session (the root, a sub-agent at any depth) its conversation; a wait its session's,
  where the wait is answered; a shell its output as the output view shows it (`output_view_embed`: the same grid,
  read as the dialog reads it; the dialog of the same command shares it); a script, an image or a video the report
  the detail showed. With nothing selected (in `.Side` and `.Bottom`), what runs and waits now, a row each.
- **Selecting another node switches the pane** (`swarm_select`, the one door: a click, the arrows, a row of the
  list). Enter or a double click still drills down into the full conversation.
- **Slim action mini-bar**: when a node is selected, a single compact row at the top of the pane shows its elided title
  (not repeating agent, model, state, or duration) and action icons to extract the view: "Open in side panel" opens the
  session in `BTW_VIEW` (Aside) so it can be docked, floated, or popped out to its own window independently of Swarm;
  "Open in the main view" uses the left-panel icon, as in /btw, and drills into that session in the main view.
  A shell shows "Show the output". In `.Overlap`, a `×` button closes the drawer.
- **The split is the toolkit's** (`ui.pane_split`, `Swarm_View.split`): `ui.Pane` stores an independent size per
  axis (`.X` for `.Side` and `.Overlap` width, `.Y` for `.Bottom` height), kept while Tower runs; folded to its
  strip, the graph alone.
- **The pane closes** with the swarm, at a root's change, and when no session node is selected: its slot is freed,
  its composer's text waits in its session's draft.

## Keys

- **Arrows on the graph move the selection** along the tree (`swarm_step`): Left the parent, Right the first child,
  Up and Down the sibling before and after; nothing selected, the root. They are taken before the widget's, which
  would move the nodes.
- **Tab** from the graph goes to the pane's composer; **Tab** or **Escape** from that composer comes back to the
  graph, unless a list of the composer (a mention, a command) takes them. In `.Overlap`, Escape also dismisses the
  drawer. The pane's run is stopped from the node's menu: its composer's Escape is the way back.
- **Escape on the graph**: in `.Overlap` with a node selected, dismisses the drawer first. Otherwise, in the main
  zone, returns to the conversation with the selection kept (the widget's Escape, which clears it, is taken first).

## The node's body: aligned

- **Ports beside the body** (trame 0.365): on the sides, the ports are spread over the node's edges, and the body
  starts right under the header; on the top and the bottom, they stand outside the edges. Rounds 2 to 4 had a row of
  ports between the header and the body, a band above every body.
- **One in port and one out port** per node, links styled one by one (`link_looks`): a port per kind of link is no
  longer needed for their colours.
- **One inset above the body and under it, the same** (`SWARM_INSET_EM`, `ui.SPACE_2`): the widget leaves half a pad
  above and below a body (`node_graph.fm`, `GRAPH_BODY_GAP_PAD`); the body adds the rest at its top and its end, in
  exact lengths, its whole height a whole number of pixels (the widget reads it back from its snapped box). Then
  top-down: the state line, the activity line when it says something (none for a finished agent: round 4's empty line
  was the "empty space at the bottom"), the card ends. Nothing centred.
- **The test measures the frame shown** (`swarm_aligned`): in every node in view, the state line one inset under the
  header (a title of one or two lines), the card ending one inset under the last line, within two pixels.

## The minimap

- The toolkit's (`Graph_Minimap`): shown while some of the tree is out of the box, a quarter of the area's width (100
  to 200 px), in the corner that covers the fewest nodes (`swarm_minimap`, chosen again when the view or the graph
  moved). The fit shows the whole tree, so it shows after the person zooms in or pans.

## Levels

- **What the swarm shows is a choice in its bar** (`swarm.level`, a segmented control, Behaviour page): **Agents** (the
  default) shows the sessions and the sub-agents and what waits on them: a permission or a question is something to act
  on. A job (a shell, a script, an image, a video) is no node there: its session's activity line counts its running
  ones ("2 commands"). **Agents and jobs** shows the jobs as nodes (rounds 1 to 4). Showing every script by default
  buried the sub-agents, which are what a person follows.
- **Two levels**: beyond the jobs nothing is a node of its own, so no "Everything".
- **The level comes before Hide finished** (`swarm_level_filter`, then `swarm_visible`): the count "N hidden" says
  what Hide finished hides, not what the level leaves out; the level is a choice, not news.
- **A selected job the level leaves out gives its selection to its session** (`Swarm_View.level_parent`); its pane
  follows. A change of level lays the tree out again (Auto too: fewer nodes).

## Waits for the toolkit

- A node's box and its body's snapped to whole pixels together (`node_graph_draw.fm`, the node's `fixed_h`), and
  the same inset above a node's body as under it (`node_graph_geometry`: half a pad above, 0.7 of one under).
