# Images

The images of a conversation (attached to prompts, handed back by tools), the projects' logos and the viewer show
textures of the toolkit's picture cache, `trame:pictures` (its intent: the toolkit's
`src/md/features/picture-cache.md`). `app.pictures` is the one cache of the program. This program decides only which
bytes an image is and how it is shown.

## Decisions

- **The key is `Image_Ref.key`.** A hash of the first and last 4 KiB of the image's text and of its length: a page
  read again gives the same key without reading megabytes. The cache adds the size class.
- **The server's text stays text.** An image arrives as base64 or as a data URL. `Image_Ref` keeps that text, not its
  bytes: most images of a long session are never shown, and decoding them all at read time costs the same work for
  nothing.
- **The base64 is decoded on the cache's chores.** `picture` gives the cache the text and a `prepare` of its encoding
  (base64 or data URL); the cache copies the text at a miss only and makes the file on its worker before the decode. A
  screenshot of several MiB costs the interface's thread nothing, and a thumbnail shown for minutes decodes once.
- **SVG project logos use the same picture cache.** The worker renders the embedded SVG to a bounded PNG before
  the raster decoder runs. Tower uses `trame:svg` on all platforms so gradients, clips, and shadows use the same
  rendering path. The renderer reads the embedded bytes from memory without loading external resources.
- **Text that is no base64 is no picture.** Its prepare refuses it, and the cache fails it as `Unknown_Format`: the
  thumbnail says so. No second failure path.
- **`frame` runs before the builds** (the main host's `before_input`): the views' windows are built inside the main
  frame, so one call a frame covers them.
- **The viewer asks for the whole picture** (`need_px` 0, mipmapped) at each build. It holds `Image_Ref`, never a
  `^Picture`: the cache's pointer is valid for one frame.
- **The zoom label sets the minimum width.** While its measurements are provisional, keep the opening
  dialog in its bounded measurement phase. The next layout uses the measured width of the whole bar.
- **Copy is not the cache's.** Ctrl+C and Copy image decode the file again whole on the chores: the textures are
  scaled down and the GPU's pixels are not read back.

## Refused

- **Tower's own cache** (its eviction, its decode queue, its texture bookkeeping): a copy of `trame:pictures` with its own
  bugs.
- **The base64 decoded at a miss on the interface's thread**, before the cache had `prepare`: a few milliseconds a
  screenshot, in a frame.
