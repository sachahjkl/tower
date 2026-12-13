# Diagrams

An equation belongs to its sentence. Let Trame place it in the paragraph and keep its LaTeX for copy.
Use the same renderer for answers and reports. The diagram viewer is for diagrams with their own controls.

A ```mermaid block is drawn as its diagram (`src/diagrams.fm`) with the toolkit's `trame:mermaid` and `trame:svg` (their
intent: the toolkit's `docs/diagrams.md`). A click opens it in the viewer, `DIAGRAM_VIEW`. This program decides when a
layout runs, what the viewer offers and what it remembers.

## Decisions

- **The conversation shows the diagram as its text says.** The layout of the text runs on the interface's thread at the
  block's first build: the block is closed, the layout takes milliseconds, and a block that jumps from text to diagram a
  frame later reads worse. Another direction runs as a task (`diagram_laid_out`), because only the viewer asks for it.
- **The viewer's choice of placement is the four directions.** Top to bottom, left to right, bottom to top, right to
  left: what `mermaid.Direction` offers. The choice shows only for a diagram that takes a direction
  (`mermaid.takes_direction`: a flowchart, a class, state, ER or requirement diagram). The choice that equals the text's
  own direction is `.Text`: the layout already made for the conversation, no second one.
- **A dropdown, not a segmented control.** The four words are long; four segments take the header's width from the
  title and the tools.
- **A new layout fits the view again.** The old layout stays shown, with "Laying out…", until the new one is ready;
  then the zoom and the pan reset. A zoom kept across a change of shape points at an empty part of a picture that turned
  90 degrees.
- **A diagram's theme is the toolkit's setting, Appearance › Diagrams** (`ui.diagram_theme`). "As the program" lays
  it out in the program's lightness, on the conversation's own background. A chosen theme (light, dark, neutral,
  forest) is drawn on that theme's background (`markdown.DIAGRAM_BACKGROUND`, with `DIAGRAM_PAD_EM` around it), so
  a light diagram stays readable in a dark program; Copy as PNG uses the same background. A layout's key holds the
  theme and whether it has its background: the program's dark and a chosen dark are two layouts.
- **The viewer has its own theme** (`Diagram_Viewer.theme`, the toolkit's `diagram_theme_dropdown` in its bar). It
  starts at the setting each time the viewer opens; it is a way to look, not a preference.
- **The choice is remembered per diagram, for the program's run.** `Diagram_Viewer.chosen` maps the hash of a
  diagram's text to its direction. The viewer opens a diagram again in the direction chosen for it, in the conversation
  where it was chosen or in another one. Choosing the text's own direction forgets the entry.

## Refused

- **A global direction (a preference).** A diagram's best direction depends on its shape: a long chain reads left to
  right, a deep tree top to bottom. One direction for all diagrams overrides each author's choice to fix one of them.
- **A direction per session.** A session holds diagrams of many shapes; the same reason applies.
- **A choice kept on disk.** It is a viewing aid; a diagram's text, which a model writes again and again with
  differences, is a poor key to keep for weeks. The map grows only with the person's own choices.
- **The conversation's drawing in the chosen direction.** The conversation shows what the answer says; the viewer is
  where a person looks at it another way. Copy as PNG copies what the place shows.
- **Other layout engines.** Since trame 0.371.0, merman (Mermaid's own parser and layouts) lays diagrams out;
  `trame:mermaid` offers no engine to choose.
