# Context menus

Right-click menus use trame's `ui.menu` and `ui.menu_submenu`. Primary actions stay one click away at the top level. Related variants of one verb group into a submenu when they crowd the menu.

## Rules

- **Primary actions stay flat.** Open, Pin or Unpin, Rename, Regenerate the title, Fork, Archive or Unarchive, and Delete stay at the top level of a session's menu. Go to message, Inspect the output, Show in the folder, Download, Open in the viewer, and Draw stay at the top level of their menus.
- **Repeated Copy variants group into a Copy submenu.** When a menu has three or more Copy items, place them in a `Copy` submenu (`ui.menu_submenu` with `lucide.COPY` and `icon_font = ui.lucide_icons()`). Single and pair Copy items stay flat.
- **Secondary export variants group into an Export submenu.** When a session supports export, `Export…` and `Export without the text…` sit under an `Export` submenu (`lucide.DOWNLOAD`).
- **Type-to-filter still reaches submenu items.** trame lifts submenu items into the parent menu's fuzzy search, so keyboard users reach nested items without opening the submenu first.
- **Always use `if ui.menu_submenu(...)`.** The call closes its popup level via `deferred_none`, so its items stay inside the `if` block.

## Menus

- **Session menu (`session_menu`, `src/sidebar_rows.fm`)**:
  - A shortcut acts on the session that opened the menu, even when another session is on screen.
    Use the command's effective key. Give actions without a default a menu-only key so typing still filters the menu.
    Pass all available actions to Trame's `ui.menu_commands` before drawing the rows.
    Copy and Export shortcuts work from the root as well as inside the submenu. A personal binding takes precedence.
  - `Copy` submenu: `Title` (session title, disabled when empty), `Session ID` (`ses_…`), `Project name` (folder base name, when the session has a folder), and `Folder path` (full folder path, when present). Each copies the string to the clipboard and announces it.
  - `Export` submenu: `Export…` and `Export without the text…`.
  - Folder actions (`Show the folder`, `Open a terminal here`) appear when the session has a folder.
  - `Regenerate the title` follows `Rename…` (opencode 2.4.4's desktop has it there). The server writes the title from the
    conversation when it receives an empty one (`PATCH /api/session/:id` `{"title":""}`); 2.4.4 has no route of its own for
    it. The palette's command `session.title_generate` and `/rename` with no title do the same.
- **Tool call menu (`tool_menu`, `src/context_menus.fm`)**:
  - A tool call always offers Output and Input, plus optional Diff, Command, and Path. When three or more Copy variants are present, they group into a `Copy` submenu (`Output`, `Diff`, `Command`, `Path`, `Input`). With only Output and Input, both stay flat.
- **Message, media, image, diagram, and folder menus (`src/context_menus.fm`)**:
  - Each has one or two Copy items and few total actions, so all stay flat.
- **Servers menu (`server_menu`, `src/servers.fm`)**:
  - Keeps its `Terminal shell` submenu with `icon_font = ui.lucide_icons()`.

## Refused

- **An Actions or More submenu for primary session acts.** Rename, Pin, Fork, Archive, and Delete are frequent acts; burying them adds a click without clarifying the menu.
- **Submenus for one or two items.** A Copy submenu with one or two entries adds pointer travel for no gain.
