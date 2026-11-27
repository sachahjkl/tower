# The logo

The program's logo is drawn by its tool (`ocntools logo`, `tools/ocntools/logo.odin`, `logo_tower.odin`) with gt:paint,
in the suite's machined family: a dark tile with a lit rim, brushed silver, one warm peach accent. The files every
program makes of its logo (the sizes, the `.ico`, the project's picture) are the toolkit's (`toolbox.write_logo`).

## Tower

The program is to be renamed Tower: a control tower, from which a person follows and directs many agents at once.
Three designs were drawn for it (`logo --design A|B|C`); the person chose A.

![The three proposals at 256, 64, 32 and 16 px, on dark and on light](logo-tower-proposals.png)

- **A, the control tower (chosen):** a cab of outward-slanted glass on a tapering shaft, its middle window lit in peach.
  It reads at 16 px, and it is the name itself.
- **B, the signal (kept):** a mast with a ball and two peach arcs each side. Refused: it reads as radio or Wi-Fi, and at
  16 px as a network icon.
- **C, the swarm (kept):** a round cab on a slim shaft, a small peach graph inside (a hub and three agents). Refused: at
  16 px the graph is a peach glow, and the shape reads as a magnifier.

B and C stay in the tool, for the record: a design is code, and drawn again it gives the same files.

## Subtle points

- The bolt stays the default until the rename's release: the program does not carry Tower's logo under its old name.
- Each design is drawn for the size it is shown at: below 64 px, B's mast is a solid triangle and C's cab grows.
