# Composer attachments

The attachment list packs rows together and starts a new line when the next row does not fit.
Only the name can give up width. Keep the file size and remove button at their natural widths.
Let Trame fit the name to the space left by the current layout, including after a resize.

Hovering a shortened name shows the full name in a wrapped tooltip, including names with no spaces.
Limit the tooltip to the window width because Trame's default limit grows with the font size.
Place the tooltip outside the name rows when there is room, so the file sizes and remove buttons stay visible.
Truncation affects only the label. The attachment keeps its original name for sending.
