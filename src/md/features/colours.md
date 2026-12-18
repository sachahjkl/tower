# Colours

Tower draws in the colours of the theme the person chose, by role and by hue, as the toolkit's own widgets
do. Its own colours are one thing: the theme `OpenCode` (`THEME_OPENCODE` in `src/theme.fm`), a `ui.Theme_Def` like
the toolkit's themes. No other file holds a raw colour, except the session lamps (below).

## How a view asks for a colour

- `ui.theme_color(name)`: an entry of the toolkit's theme by its name, with no tag of the place where it is asked, as
  `ui.hue` does. It works while a view is built and in a custom draw. A view asks by role: `"text"`, `"soft text"`,
  `"weak text"`, `"faint text"`, `"bright text"`, `"background"`, `"bar background"`, `"card background"`,
  `"button background"`, `"border"`, `"well"`, `"bad text"`, the diff's entries.
- `ui.hue(.Accent)`, `ui.hue(.Green)`...: a colour by meaning (peach is the accent of `OpenCode`).
- `between(from, to, t)`: a shade `t` of the way from one entry to another, in sRGB steps (`ui.srgb_step`). A bar's
  gradient, a tinted plate. A shade between two steps of the theme keeps its place in every theme, dark or light;
  `ui.lighten` and `ui.darken` do not (a share toward white or black is a large step on a light page).
- `theme_colors()`: the `ui.Theme_Colors` of the version shown, for what is not drawn by the interface: the window's
  clear colour, the terminal's palette, the logo's tint, the background of a copied diagram. Before a theme is shown
  (a test, the first frame) it is `OpenCode` dark.

## The entries the program adds

The toolkit's palette has the five texts of every theme: `faint text`, `weak text`, `soft text` (weak 70 % of the way
to text, `ui.SOFT_STEP`: tool output, quiet labels), `text`, `bright text`. Tower registers in the toolkit's theme, from
the version shown (`theme_entries` in `src/style.fm`), only what the palette lacks:

- `link` (blue), `selection` (the accent, translucent), `selection text` (bright); a theme's own text selection
  (`Theme_Look.selections[.Text]`, Old Head's white on navy) replaces both;
- the diff's entries: tints of green and red over the page, the line numbers between the line and the faint text.

They are added ahead of the palette's (ties go to the first). When the toolkit's palette gets them, the program's
entries go.

## The rows Tower selects itself

A row Tower draws itself and shows as selected (the session shown in the sidebar and on its rail: `.Nav`; the row the
keys are on in the activity tray, the `@` and `/` lists, What you missed's list: `.List`) is built by `chosen_box`:
`.Chosen` under its role's tags, as the toolkit's rows are. The theme's selection then reaches it:

- its fill (`chosen_fill`): the theme's when it gives one, else Tower's own ground (`chosen_ground`, a well, or a card).
  The box receives that ground as `bg` (without `.Draw_Background`, since `custom` paints it), so the toolkit computes
  the selection's inks (`Box.ink`, `Box.ink_weak`) against the face actually drawn;
- its words: Tower's give their own colour (`mod.fg`), which `build_box` keeps over the row's ink, so each asks
  `inked(row, colour)` (`ui.ink_for`): titles take `row.ink`, quiet text (`weak`, `faint`, `soft`) takes `row.ink_weak`,
  and semantic hues keep their hue at 4.5:1 contrast against the row's ground.

Every theme therefore reads at 4.5:1 on Tower's selected rows, while themes that give no fill (OpenCode) keep Tower's own
ground. The servers' tabs are not rows: they are the toolkit's tabs (`ui.tabs_ex`, `.Underline`), on the sidebar's ground.

## Reading a session

Use the selected ground and a bold name to distinguish the active session.
Navigation rows share the controls' radius. Keep the accent tint low so the
selected label and icon retain the normal text colour on a dark surface.
Do not add vertical accent bars to headings, navigation or list selections.
Keep the session lamps for work and permissions. Only a streaming reply
needs a live indicator beside the speaker's name.
Use the same heading weight in the main window and a detached conversation.
Give the draft the same horizontal breathing room as a sent prompt. Its text
inset and corners scale with the interface font, independently of the palette.

## Decisions

- **No recolouring.** Before, every view drew with opencode's hex constants and `theme_recolor` moved each to the theme
  shown (a grey to the same place on its greys, a colour to its nearest hue). It made ~90 constants a second theme
  beside the toolkit's, and one-off greys (`0xd8d8d8` for a name, `0xdadada` for a value) that no theme could name. Each
  one-off grey now takes the nearest role; a surface between two steps is a shade `between` them.
- **The palette is the toolkit's.** `ui.theme_palette` of the theme shown: its page is the theme's bg0, its text on
  the accent `ui.theme_on_accent`, its blue, purple, cyan and rose the theme's (before, they were 0: the toolkit fell
  back to the accent, and `ui.hue(.Blue)`, an Info intent, was peach).
- **The toolkit's surfaces.** What floats (menus, dialogs) and the ground of inline code take the toolkit's colours
  (bg3, the line): Tower's were a grey or two off.
- **The reading text is the theme's text.** The answers were `0xdcdcdc`, a step under the text; code `0xd4d4d4`. They
  take `text` and `soft text`: a shade of their own in every view is what made the second theme.
- **The texts are the toolkit's.** Tower registered faint, soft and bright text itself; the toolkit's palette now has them
  in every theme, the same values (soft: the same step from the same weak and text), so OpenCode looks the same.
  `ui.theme_color` replaces Tower's own reader of an entry (`themed`).
- **Raised cards are `ui.card` with their look.** A permission, a form, the person's prompt and a sub-agent's card give
  `ui.Card_Options` (a face from a top colour to a bottom one, an edge, a rim, a shadow: `warm_card`, `calm_card`).
  Tower's own `plate` drew the same in a custom draw; the toolkit's card also says the group to a screen reader and puts
  `CARD_PAD` on its four sides.
- **Session lamps stay raw.** `LAMP_*` are signals (works, at rest, waits), the same in every theme, drawn with
  `draw.hex`.

## Settings

Start with the conversation. Separate how the agent's work appears from
navigation and sending. Keep server controls in a distinct group: they act
on the connected service, not on this copy of Tower. Keep the same setting
names for search, direct links and restoration. Use compact rows so related
decisions fit together without hiding their controls.
Give controls a common radius above the renderer's three-pixel cutoff at
normal size. Let the user's rounding preference flatten all of them together.

Dialog backdrops blur six logical pixels. Start the reduced blur at six
physical pixels so that a full window at 100% or 125% avoids two full-size
Gaussian passes. Keep the radius in logical pixels. Respect an explicit
`rendering.blur_sigma_limit` when the user prefers a different threshold.

Disable partial redraw by default only when Windows Vulkan reports the exact
hardware adapter name `AMD Radeon(TM) Graphics`. Full redraw stopped flickering
regions and stutters on the reported setup. Read the stored adapter information
after renderer initialization, before the preference watcher starts.
Change the registry default so Reset returns to it. Keep saved and command-line
values. Detached windows follow the main window's effective preference.

While a dialog covers the window, keep the two connection lamps steady.
Pulsing either halo changes the input of the full-window blur on every frame.
Keep reading the connection state so a real change still invalidates the backdrop.
Resume the pulse when the last dialog closes.
