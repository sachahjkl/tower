# The logo

The program's logo is drawn by its tool (`towertool logo`, `tools/towertool/logo.fm`, `logo_tower.fm`) with trame:paint,
in the suite's machined family: a dark tile with a lit rim, brushed silver, one warm peach accent. The files every
program makes of its logo (the sizes, the `.ico`, the project's picture) are the toolkit's (`toolbox.write_logo`);
`site/img/logo.png` is a copy of `assets/logo.png`. Use a 1024-pixel master for the 512-point Retina icon.
Keep the same drawing resolution for the smaller icons so their edges stay unchanged.

## Tower

Tower is a control tower, from which a person follows and directs many agents at once. Three designs were drawn for it
(`logo --design A|B|C`); the person chose A, and A ships (`LOGO_DESIGN`).

![The three designs at 256, 64, 32 and 16 px, on dark and on light](logo-tower-proposals.png)

- **A, the control tower (shipped):** a cab of outward-slanted glass on a tapering shaft, its middle window lit in peach.
  It reads at 16 px, and it is the name itself.
- **B, the signal (kept):** a mast with a ball and two peach arcs each side. Refused: it reads as radio or Wi-Fi, and at
  16 px as a network icon.
- **C, the swarm (kept):** a round cab on a slim shaft, a small peach graph inside (a hub and three agents). Refused: at
  16 px the graph is a peach glow, and the shape reads as a magnifier.

B and C stay in the tool, for the record: a design is code, and drawn again it gives the same files. The bolt of
Opencode Native left the tool with the rename.

## Subtle points

- Each design is drawn for the size it is shown at: below 64 px, B's mast is a solid triangle and C's cab grows.
