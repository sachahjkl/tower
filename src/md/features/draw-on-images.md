# Draw on images

A person marks a detail of a picture before they ask about it: a box around a button, an arrow to a line, a word, a
hidden password (`src/draw_images.fm`). The editor is the toolkit's (`ui.mark_editor_dialog`, its intent: the
toolkit's `src/md/features/mark-editor.md`). Tower writes no drawing code; it decides which picture, where the result
goes, and the editor's first tools and colours.

## Where it starts

- **An image attached in the composer**: a Draw button over its thumbnail while the pointer is on it, and "Draw on the
  image" in its right-click menu. Done replaces that attachment; Cancel leaves it.
- **The viewer** (an image from the conversation, the Files panel or the composer): a Draw button in its bar. Done closes
  the viewer and puts the result in the composer of the viewer's pane (`Image_Viewer.walk_pane`; the main view's for a
  picture shown alone), the keyboard in its prompt: the person asks their question there.
- **A conversation image's right-click menu**: "Draw on the image", as the viewer's button.
- **The palette** ("Draw on the image"): the picture of the viewer when it is open, else the last image attached in the
  main view's composer. Nothing else is "the image" a command can mean without a pointer. Disabled when neither exists.

## One rule for where the result goes

The picture is looked for among the attachments of the target pane's composer, by its key. Found: the result replaces
it (its name, its bytes). Not found: the result is a new attachment, named after the picture ("<name>-marked.png").
So the viewer opened on an attachment replaces it too, and never doubles it. An attachment removed while the person
draws is not looked for again: the result comes as a new one, and the drawing is not lost.

## The threads

- **The picture's pixels are decoded on the chores** (`image_bytes`, then `trame:image`): a screenshot of several MiB
  takes longer than a frame. The editor opens when they come, in the window's dialog. Meanwhile the button that asked
  shows busy, and a second ask waits for nothing: one decode at a time (`Draw.asking`).
- **The result is encoded on the chores**: PNG, then the data URL. The editor's flattening is the toolkit's, on its own
  chores. Nothing reads or writes a pixel on the interface's thread.
- **A picture that cannot be decoded says why once** (a toast), and no editor opens.
- **A pane whose session changed while the person drew**: the result goes to the session the picture was asked from
  (`composer_take`: that session's draft when no pane shows it).

## The editor's choices

- **Every tool** (select, rectangle, ellipse, arrow, line, pen, highlighter, text, pixelate, blur, crop): a person who
  marks a detail needs a box or an arrow; one who hides a secret needs pixelate or blur; one who shows a part needs
  crop. The rectangle is chosen first: to show a detail is to frame it.
- **The theme's accent first among the colours**, then the toolkit's. It stands out from most screenshots of the
  program, which are drawn in the theme.
- **Scale 1**: the picture's pixels are taken as logical pixels. The program does not know at which scale a tool took a
  screenshot.

## Refused

- **The editor in the viewer itself** (the embeddable `mark_editor` in the viewer's body): the viewer would hold two
  modes, its zoom and its marks, and its steps through the media would have to ask what becomes of a drawing left.
  The dialog is one place with one end (Done, Cancel).
- **The result in the conversation's message**: a message is the server's. The composer is where a picture goes to be
  sent.
