# Folders, install place and title

Tower follows the toolkit's per-publisher layout (gui_toolkit's `src/md/features/folders.md`). This file says
what it chose on top of it.

## Decisions

- **`APP_FOLDER` is `FromentSoftware` + `platform.USER_DIR_SEPARATOR` + `Tower`.** Every folder of the program
  is in it: the configuration (`config_dir`: settings, servers, pins, drafts, views, licence, the palette's memory), the
  state (the log and the crash reports: `host.program_start` in `main` gives their folders, their files are named
  `tower`). The folder name is the title without a space: a path a person types in a terminal.
- **The earlier identity's folders move once** (`folders_move`, `platform.user_dirs_move(EARLIER_FOLDER, APP_FOLDER)`:
  `FromentSoftware/OpencodeNative` → `FromentSoftware/Tower`, every kind), first in `main`, before `--status`, the
  single instance and the log read anything. It is the toolkit's move: a rename of each folder, nothing read or
  rewritten. A folder of Tower's already there is never overwritten. A failure is said on the standard error.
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
- Windows renames a folder only when no process holds a file in it. If the old copy still holds its log when the new one
  starts, the move fails, Tower starts with empty settings, and the old folder stays beside it (gui_toolkit's ROADMAP: a
  bounded wait in `user_dirs_move`).
