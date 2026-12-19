# Context in Statistics

The Context section reads OpenCode's experimental session context usage. The server measures the context against the
model's limit and reports the compaction threshold when it knows one. Its buckets attribute tokens to contributors.
Bucket totals can differ from measured usage. Keep both sets of figures as reported.

## Reading the panel

Put the current context before cumulative session statistics. First answer how much space remains before compaction.
Use a circular gauge for measured usage against the model limit. Mark the compaction threshold on the same scale.
Draw the percentage directly on the panel background. An inner border competes with the gauge arc.
Keep the threshold marker on the arc only. Align all three labels so readers can scan the figures.
Show one decimal for a fractional percentage. Reserve 100% for when usage reaches the model limit.
Show the remaining token count as text. If usage reaches the threshold, say so without predicting when the server will compact.
If the server omits the threshold, show space to the model limit instead. An unknown limit has no percentage or fill.
If the panel narrows, stack the gauge above the same figures.

Use the largest category as the shared scale for horizontal bars. Show the server's estimated total when it differs from measured usage.
Use stable theme colours and labels so the order can change without changing the meaning of a colour.
Expand a row to compare contributors. Wrap long contributor names and align token counts through the list.
Keep controls usable at narrow widths and with keyboard navigation. Reserve the lower section for session activity,
including the input history, so a cumulative token count cannot be mistaken for context usage.

The route takes a session ID and has no location parameter. The reading belongs to the Statistics pane's session
and workspace on its connection. When any of these changes, discard the previous reading and its pending replies.
Refresh after a step, a compaction, or a reconnect. While a refresh is pending, keep the same session's last reading.
Show a read error with a retry. If the route is unavailable, the panel has no context breakdown.

Prepare the bucket order and the bounded lists of top contributors on the request worker. Request labels and counts
without prompt or tool bodies. This avoids rereading the transcript or estimating tokens from text in Tower.
