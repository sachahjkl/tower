# Session media

One place to browse every image, video, audio file, file and web link of the session shown (`src/media.fm`,
`src/media_view.fm`), and an image viewer that walks them (`src/images.fm`).

## The list

The header, menu, keys and palette use the same command IDs. Keep the widget keys `media` and `figures`
independent of labels and counters. Queue a normal action until the frame ends. Check its availability
again before running it: an earlier action can remove the session. A palette form submits its values directly.

- **What counts.** A prompt's files (its attachments and the files it mentions: `files` of a user message), the files
  a tool hands back (`content` of type `file`: screenshots, images read, a PDF), and the web addresses
  (`ui.web_address_len`, the toolkit's rule for a link) in a prompt's text, an answer's text, and a tool's input and
  output (a `webfetch`'s URL is in its input). The reasoning is not read: it is the model's draft, and the answer says
  again the links that matter.
- **A video a job saved**: the report of `generate_video` names its files (job-reports.md); they are the synthetic
  message's files, listed from it as the tool "generate_video".
- **The kind is the file's.** By its mime, else by its name's extension: `image/*` an Image, `video/*` a Video,
  `audio/*` an Audio, the rest a File. A web address is a Link.
- **The order is the conversation's.** Message by message; in each, the prompt's files, then the parts in their order;
  in each part, its files, then its links. The viewer walks the same order.
- **A link is listed once**, at its first place: a `webfetch` names its URL in its input and its output, and an answer
  repeats it. A file or an image is listed at each place it was given: two attachments of the same bytes are two
  messages a person may look for.
- **Where it appeared** is the message's time and what said it: "Prompt", "Reply" (the model's text), or the tool's
  name.

## Kept per session, made again by message

- The list lives in the conversation (`Chat.media`) and goes with it (`chat_reset`): it is the session shown's.
- **Nothing is done on a frame where the messages did not change.** `media_sync` compares `Chat.changes` with the
  count it was made at, and returns. The count moves with every event of the stream and every page read.
- **A change reads again only the messages that changed.** Each message has a record (`Media_Record`, by its id) with
  a fingerprint of what the scan reads: its parts' count and kinds, the place and length of each text, output and
  input, the number of files. A record whose fingerprint did not move gives its items as they are; another is scanned
  again. A page read above shifts the messages and reads nothing again: records go by id, not by place. A text that
  streams is one message scanned again per change.
- **The items own nothing of the conversation's text that can move.** A part's text is a growing buffer, so a link is
  a copy (the record's, freed when the record is scanned again or dropped). An image's or a file's data is a string of
  the conversation's arena, which never moves while the conversation lives: it is not copied.
- **Lazy.** `media_sync` runs where something reads the list: the header's button, the panel, the viewer.
- Refused: **a list made at each event** (a text's delta would scan its message per event, many a frame); **a list made
  in full at each change** (a long session's text read again at each delta of the stream).

## The panel

- **A panel at the conversation's right** (`MEDIA_VIEW`, home Panel right, a tab in the stack of the Preview and the
  Statistics). Go to message scrolls the conversation, which must be seen beside it; the viewer and the Preview open
  beside it or over it, and it stays. Put in a dialog by the person, Go to message closes it first: a dialog's scrim
  hides the conversation.
- **The program's state says it is open** (`Media_View.open`), as the Statistics': the user's close comes back in
  `views_answers`. Its command and its button close it only when it is seen (`Media_View.built`, cleared at each build
  of the main window). Open under another tab of its stack, they bring its tab to the front (`ui.view_open`, which
  shows a docked view's tab since trame 0.355). The Statistics' command and pills do the same.
- **A link opened from it brings the Preview in front of it**, in their stack: the person asked to read that page. The
  panel stays open; its tab, its command or the header's button bring it back, even when a strip too narrow for its
  tabs has scrolled its tab out of sight.
- **Whether a Preview exists is the web host's** (`Web_Host.available`, read once when the host is made): a test's host
  says it as Windows does, so the path where a link goes to the Preview runs in the tests of every system.
  Refused: a home of its own by rank (`View_Place.stack`): the toolkit compacts the ranks of a zone, so the panel open
  alone takes rank 0 and the Preview opened next joins it all the same. A home beside another view is the toolkit's to
  give.
- **The kinds are a segmented control**, each label with its count once ("Images 4"): the panel does not say the counts
  again. Only the kinds that have items are shown. With none, the toolkit's empty state.
- **Images: a grid of square tiles** from the picture cache, each asked at the tile's size: a long session's images cost
  their thumbnails, not their pixels. **The rest: rows** with an icon, the name (a link's address), and where it
  appeared.
- **A click acts on the item:**
  - an image or a video opens the viewer on it;
  - an audio file or a file opens with the system's program. When its bytes are in the message, a worker writes them to
    a temp file first (`media_open`). A file of the server's computer opens where it is when the server is this
    computer; else it is downloaded (the Save dialog, `download_ask`);
  - a link opens in the Preview; a middle click, Ctrl+click, or Open in the browser in its menu, opens it in the
    system's browser, as a browser opens a link elsewhere. Without a Preview on this system, the system's browser. The
    row keeps the middle button (`.Middle_Click`): in the list that scrolls, it starts no autoscroll.
  - The conversation's links are the toolkit's rich text, which says no middle click: they keep one path
    (`link_open`) until it does.
- **A right click**: Go to message, then copy (the link, the path, the image).
- **Go to message** goes to the message's top (`Scroll_Restore`, as a mark of the prompts' rail). The part's place in
  the message is not known before the message is built. Refused: a second scroll, to the part, after the first.
- **The command** "Session media" in the palette, its button in the session's header beside the sub-agents' (shown when
  the list has items), and a line in the program's menu.

## The viewer walks the media

- **Images and videos together**, in the list's order. An audio file is not walked: a card with Play at each step of a
  list of songs is a list, and the panel is one.
- **The viewer opened from a thumbnail starts at that item**: the image is found by its key in the list of the pane
  shown. Two images of the same bytes give the first. An image in no list (`--image=`, an attachment still in the
  composer) is shown alone: no counter, no steps.
- **Steps**: Left and Right, Home and End, the buttons at the picture's sides, a horizontal swipe of the touchpad, and
  Shift+wheel. The keys step while the picture is at its fit; zoomed in, the arrows move the picture, as before.
  - **A swipe is one step** (`ui.swipe_step` over the viewer's body): the toolkit ends a gesture when the fingers lift
    or after a pause, and a wheel's notches never count. Its direction is the content's: fingers to the left bring the
    next, as a page of photos.
  - **Shift+wheel steps once per notch** (`Preview_Options.shift_wheel_free`, then `ui.wheel_free`): the wheel down is
    the next, as Shift+wheel scrolls a page to the right. Over the viewer only: the pointer in its body.
- **Side buttons**: the whole column beside the picture takes the click. Only the centred chevron needs a round background.
  The pointer can stay near either edge as the picture changes shape. Keep both columns outside the picture so they
  never take a pan gesture or change the fit. Use the same targets on video and error cards.
- **The ends stop.** No wrap: in a conversation the first and the last are its start and its end, and a wrap reads as a
  jump in time. The button at an end is disabled.
- **The counter** ("3 / 12") is in the bar, once; the header keeps the name.
- **The neighbours are asked ahead**: each build asks the cache for the previous and the next pictures whole, so a step
  shows at once. It costs two pictures more of the cache's budget.
- **A video is a card**: its name and Play, which opens it with the system's program, as the panel does. The toolkit has
  no video decoder and no player (`render/video.fm` converts planes only). Inline playback of a video or an audio
  file waits for a player in the toolkit; then the card becomes the player.
- **A picture that cannot be read is a card too** (its reason) while the viewer walks: a step onto it must not close the
  viewer. Alone, it closes as before.

## Waits for the toolkit

- **Video and audio played inline**: a player in the toolkit.
- **A middle click on a link of rich text** (`ui.Rich_Result` says a click only): then the conversation's links open in
  the system's browser with it too.
