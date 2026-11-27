# Folders, install place and title

Tower follows the toolkit's per-publisher layout (gui_toolkit's `src/md/features/folders.md`). This file says
what it chose on top of it.

## Decisions

- **`APP_FOLDER` is `FromentSoftware` + `platform.USER_DIR_SEPARATOR` + `Tower`.** Every folder of the program
  is in it: the configuration (`config_dir`: settings, servers, pins, drafts, views, licence, the palette's memory), the
  state (the log and the crash reports: `host.program_start` in `main` gives their folders, their files are named
  `tower`). The folder name is the title without a space: a path a person types in a terminal.
- **The earlier identity's folders move once** with its install (`tower_adopt_earlier`, `setup.adopt_earlier`:
  `FromentSoftware/OpencodeNative` → `FromentSoftware/Tower`, every kind), first in `main`, before `--status`, the
  single instance and the log read anything. One rename per folder, nothing read or rewritten. A folder of Tower's
  already there is never overwritten. A folder that cannot move ends the start, so that no settings stay behind.
  [rename-to-tower.md](rename-to-tower.md) says why and for how long.
- **The single instance follows.** Its name is a hash of `config_dir()` (single-instance.md), so a copy before the move
  and a copy after it do not meet. One person runs one version at a time; refused: a second name kept for the old one.
- **The install is the toolkit's default place**, in the vendor's folder: `%LOCALAPPDATA%\Programs\FromentSoftware\
  Tower`, `~/.local/opt/FromentSoftware/Tower`. `Setup_Options.install_folder` is `Tower`, the same as the default
  today; it is said so that a later title with a space does not move the install. An install Windows recorded stays
  where it is (the toolkit reads the record).
- **The title a person reads is `APP_TITLE`, "Tower"**: the window, the menu entry and the shortcuts
  (`Identity.name`), the about page, the setup, the licence file, the executable's description. The command, the
  package, the `.desktop` file, the icon and the window class are `tower` (`APP_SLUG`).

## Subtle points

- The move of the layout before toolkit 0.282.0 (`~/.config/opencode-native`, kept apart from its install in the data
  folder) is gone: a person who has not started any version since then starts with empty settings.
- Windows renames a folder only when no process holds a file in it. The adoption waits for the old program to end and
  tries a rename again for a bounded time; if it still fails, the start ends and the next one tries again, then copies.
