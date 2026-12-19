# File actions on tool calls

The tool input and structured patch metadata identify a file even if the operation fails. Use these paths for file actions.
Use file headers for patches with no explicit path. Do not infer a path from an error, a line inside a hunk or a title.
For a patch with several targets, each file keeps its own action.

Resolve relative paths in the directory in use when the tool ran. Keep the pane and connection that supplied the call.
An explicit file action can open a local file outside the project. Turn diffs still use exact paths inside the turn's directory.

Right-click a path, its source, or its diff for the file menu. The full view keeps the same target.
Keep the tool menu on the rest of the call.
Keep primary clicks for folding, selecting source and opening diffs where those controls already have a primary action.
Give a path-only call a primary action that opens the current file.

OpenCode 2.6.4 puts a bracketed cut note on its own line between the retained ends of tool and shell output.
The note gives the cut size and, when known, the line range. A successful save names the retained file.
Use the structured output path when OpenCode supplies one. Recognize the cut note when only text is available.
Keep the path when decoding the result. Ignore malformed notes, failed saves, and paths the reader cannot address.

Offer **Open full output** in the tool menu only when a retained file is known. Capture its connection when
the menu opens. Open it on request in the file reader. Keep the reader's bounded preview and Download action
because a retained file can be much larger than the transcript. A file can expire before the person opens it.
