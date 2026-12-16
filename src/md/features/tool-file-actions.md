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
