# The rename: Opencode Native becomes Tower

Up to 0.88.0 the program was Opencode Native. The first release of Tower renames everything a person sees and every
internal name, and moves each existing copy over by itself: through its own updater, with its settings, and with its
install. This file records what moved, how an installed copy crosses, and what still waits for the toolkit.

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

## What stays for one release: the update name

An installed copy of Opencode Native checks a manifest by its product (`"product"`, `.Wrong_Product`), its signature
over the product's context (`.Bad_Signature`), and the file it names (`<product>-<version>-<platform>`,
`.Bad_File_Name`). The manifest's own name carries no product, so one release cannot publish a manifest for each.

- **The first Tower keeps the update name `opencode-native`** (`tower_update.UPDATE_NAME`), its context and its key.
  Its manifests and its files (`opencode-native-<version>-windows-x64.exe`, `-linux-x64`, `-linux-x64.tar.gz`) are
  named after it: the release tool, the site's links and the site's test read the constant. An old copy takes the update
  as any other, and puts Tower in place of its own file.
- **The next release switches it to `tower`** (ROADMAP, Now). From then on a copy that did not update in between sees a
  bad signature and must be downloaded by hand.
- Refused: a bridge release whose program is named `tower` but whose manifests are signed with the old product. Tower's
  own check would then read the old product's manifest and fail until the next release; with the one constant, both
  the old copies and the first Tower read the same manifests.
- Refused: keeping `opencode-native` forever as the update name. Every release file would carry the old name.
- The old repository's URLs redirect to the renamed one, so the channels that old copies have compiled in still answer.
  A new repository named `opencode_native` would end the redirect: never make one.

## The person's folders and passwords

- **The folders move once at the first start** (`folders_move`), before anything reads them: settings, servers, pins,
  drafts, themes and logs come along unchanged. It replaces the move of the layout before toolkit 0.282.0.
- **Linux passwords are typed once more.** The Secret Service items are found by the app's name, which is now `tower`
  ([server-passwords.md](server-passwords.md)). Refused: reading the old items and sealing them again, a migration that
  would stay in the code for one use. Windows (DPAPI) is not affected.
- A licence file of the old extension (`licence.ocnlicence`) is not read: none was sold.

## The install: what waits for the toolkit

The old updater writes the new program over the running file: after the update, Tower runs as
`...\FromentSoftware\OpencodeNative\opencode-native.exe`, under the old shortcuts and the old Settings > Apps record
(`Uninstall\OpencodeNative`, mark `OpencodeNativeIntegration`). On Linux the old copy is
`~/.local/opt/FromentSoftware/OpencodeNative/opencode-native` with `opencode-native.desktop` (mark
`X-OpencodeNative-Integration`) and `hicolor/*/apps/opencode-native.png`; on NixOS a runtime profile
`opencode-native-runtime`.

`tower_adopt_earlier` (desktop.odin) is the one place that takes that install over, with the old identity's facts in
`earlier_identity` (`EARLIER_*`: title, slug, folder, the manifest `opencode-native-install.txt`, the cleanup batch
`opencode-native-uninstall`). It waits for gt:setup's `Setup_Options.earlier` and `setup.adopt_earlier`: install Tower
with the same scope and shortcuts, remove the old install, delete the running file later, start the new copy. Until the
toolkit has them, the procedure does nothing and Tower runs from the old install.

- A taskbar pin of the old shortcut belongs to the old AppUserModelID: no API moves it, and the person pins Tower again.
- The Nix package has no install to take over: `nix profile remove opencode_native`, then `nix profile add
  git+https://github.com/sachahjkl/tower`.

## Later

Once no copy below Tower's first release is known, a release removes `EARLIER_*`, `earlier_identity`,
`tower_adopt_earlier` and the folders' move.
