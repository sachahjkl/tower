# Reports of background jobs

The harness tells a session that a background job ended with a synthetic message whose text is markup. Since opencode
2.4 it is one envelope, `<background-result kind=".." id state ...>body</background-result>`, whose `kind` is the job's:
`shell` (with `command`), `subagent` (with `sessionID`, `description`), `codemode` (a script moved to the
background), `image` and `video` (`generate_image`, `generate_video`). Before, it was
`<shell id state command>output</shell>` or `<subagent sessionID state description>report</subagent>`; both are still
read. One or several in a row. Each report is one card (`src/job_reports.odin`).

## Decisions

- **Read once, at load.** `jobs_parse` runs in `chat_load` and keeps the reports in the chat's arena (`Message.jobs`).
  A build reads no markup. The open card's wells keep their cut text in the report (`Well_Kept`).
- **All or nothing.** The text must be only reports, with whitespace between them. Any other text, an unclosed quote or
  an opening tag without its end makes the message keep its plain line. A wrong card hides text; a plain line hides none.
- **A missing closing tag** makes the body run to the end of the text. A report after it is then read as part of that body.
- **Entities** are read in attribute values only. The body is the job's own output, shown as given.
- **State.** The tag's word goes through `state_of_word`, plus the shell words `exited`, `killed`, `timeout`. A non-zero
  exit code means failed. A failed sub-agent's title carries its reason: the `error` or `reason` attribute, else the
  first line of its report.
- **A metadata sub-agent result stays `subagent_result`.** A synthetic message with `metadata.source = "subagent"` names
  its child and opens it. A harness report has no such link, so its card has no Open button.
- **Folded, a card is its header alone**, so several reports in a row take one line each. The header shows the command's
  first line; its tooltip shows the whole command.
- **A kind this client does not know** keeps the message's plain line, as any text that is not only reports.
- **A generation's files come from its words.** The server says them only in its body ("Saved video: <path>.",
  "Saved 2 videos: <a>, <b>.", "Saved image: <path> (<model>)."): `saved_paths` reads them at load. A video's card is
  the video: its folded line names the file and has Play (the session's media opens it: the system's player, downloaded
  first from a remote server). The video is also a file of the message (`Message.files`), so the session's media lists
  it. An image is not added: it comes back with its bytes in the call that made it inside a script, or that read it.
- **A blob is never named in a message.** The server inlines a message's stored media when it reads it, and a blob
  deleted after its week reads as the text "[media unavailable: <name> (<mime>)]". A client meets
  `/api/experimental/blob/:blobID/content` (2.4.4; `/api/experimental/blob/:id` before) only through
  `experimental.generate.video.get`, which Tower does not use: the saved file
  outlives the blob.
- **The term is "sub-agent"**, as everywhere else in Tower.
