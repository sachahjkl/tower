# The rename: Opencode Native becomes Tower

Up to 0.88.1 the program was Opencode Native. Tower (0.89.0 on) renames everything a person sees and every internal
name, and moves each existing copy over by itself: through its own updater, with its settings, and with its install.
This file records what moved and how an installed copy crosses.

## What moved

- **What a person reads**: "Tower" (`APP_TITLE`), the window, the menus, the setup, the licence card, the site
  (`tower.froment.software`), the logo (design A, [logo.md](logo.md)). The name is not translated. The wordmark
  beside the logo (the title bar, the home page) is `APP_TITLE` in the mono face, one word: the old one spelled
  "open" "code" "native" in three colours, which "Tower" has no parts for.
- **The technical names**: `tower` (`APP_SLUG`) for the program, the `.desktop` file, the icon, the window class and
  the Wayland app_id, the Nix package; `tower.exe`, `tower.com`, `assets/tower.ico`; the Windows key and AppUserModelID
  `Tower`, `FromentSoftware.Tower` (from `desktop.identity_of`); the install manifest `tower_install.txt`;
  `TOWER_NO_SETUP`; the repository `github.com/sachahjkl/tower`.
- **The folders**: `FromentSoftware/Tower` under each of the person's folders, and the install's
  ([folders.md](folders.md)).
- **The code**: the packages `tower`, `tower_update`, `tower_product`; the tool `tools/towertool` (the suite's
  `<name>tool`); the Rust crate `native/tower_native`.
- **The licence**: product `tower`, tag `TWR1`, signing context `tower-licence-v1`, file `.towerlicence`, the same
  key pair. Nothing was sold under the old fields, so no issued licence breaks.

## The updates: the earlier feed is frozen

An installed copy of Opencode Native checks a manifest by its product (`"product"`, `.Wrong_Product`), its signature
over the product's context (`.Bad_Signature`), and the file it names (`<product>-<version>-<platform>`,
`.Bad_File_Name`), at the URLs compiled into it (`github.com/sachahjkl/opencode_native/releases/...`). It takes only a
newer version. The toolkit's design is trame's `src/md/features/identity-change.md`.

- **Tower's own product is `tower`** (`tower_update.PRODUCT`, context `tower-update-v1`), its files
  `tower-<version>-<platform>`, its channels on `github.com/sachahjkl/tower`.
- **The earlier feed remains at `sachahjkl/opencode_native`.** It serves the last Tower downloads published under the
  Opencode Native product. Its manifests have a separate signing context. The current pipeline leaves those releases
  and downloads intact.
- An Opencode Native install reaches Tower in two hops. The published bridge first takes over the earlier install and
  adopts it. Tower then checks its own feed.
- Refused: one release under the old product only (a bridge). It is the frozen feed from its first day, and Tower's own
  check would read the old product's manifest until the next release.
- Refused: keeping `opencode-native` forever as the update name. Every release file would carry the old name.

## The adoption at the start

`tower_adopt_earlier` (desktop.fm) calls `setup.adopt_earlier` first in `main`, before `--status`, the single instance,
the log and the settings, with `Setup_Options.earlier` (`earlier()`: the old identity's facts in `earlier_identity` and
`EARLIER_*`) and `program_folder` (`APP_FOLDER`). One mechanism moves the folders and the install: the toolkit's.

- **The folders** (`FromentSoftware/OpencodeNative` → `FromentSoftware/Tower`, every kind) move by one rename per kind:
  settings, servers, pins, drafts, themes and logs come along unchanged. A folder of Tower's already there stays, and the
  result names the earlier one. A folder that cannot move ends the start (`stop`): the words are said on the console
  and the next start tries again; after a few such starts the folder is copied.
- **The install** moves only from the copy that the update placed in the earlier install's folder: Tower is installed
  with the same choices and desktop shortcut, the old shortcuts, Settings > Apps entry (`Uninstall\OpencodeNative`, mark
  `OpencodeNativeIntegration`), menu entry (`opencode-native.desktop`, `X-OpencodeNative-Integration`), icons and
  install folder go, and the result names the adopted copy (`relaunch`): this copy starts it with its arguments and
  ends. Another copy (a download) installs nothing; the setup offers the install, and the old install goes after.
- **The news is said once**, in the window, as a toast (`tower_adopt_announce`): what came along, a folder left, the new
  command, a taskbar pin to make again (Windows).
- A test adopts no real install: the start's decisions are tested with fakes (`adopt_test.fm`), and the folders' move
  with the real adoption in test folders on Linux (`app_folders_linux_test.fm`).
- When the words of a `stop` are said, a start from a menu has no console to show them: the person sees no window and
  starts Tower again. The toolkit gives no message box before a window.

## The person's passwords

- **Linux passwords are typed once more.** The Secret Service items are found by the app's name, which is now `tower`
  ([server-passwords.md](server-passwords.md)). Refused: reading the old items and sealing them again, a migration that
  would stay in the code for one use. Windows (DPAPI) is not affected.
- A licence file of the old extension (`licence.ocnlicence`) is not read: none was sold.
- A taskbar pin of the old shortcut belongs to the old AppUserModelID: no API moves it; the adoption's words ask for a
  new pin.
- The Nix package has no install to adopt: `nix profile remove opencode_native`, then `nix profile add
  git+https://github.com/sachahjkl/tower`. Its folders are adopted at its first start.

## Later

Keep `earlier_identity` and adoption so the bridge can still carry old installs forward.
