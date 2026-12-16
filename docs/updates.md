# Updates

The toolkit's Updater (`trame:update`, its docs/update.md, "Channels"), started by `prefs_page.updates_start` as in every
program of the toolkit (`src/updates.fm`). With `update.auto` on, the installed copy looks for a new version a while
after the start, then every day, and installs it (a copy that was not installed, run from where it was unpacked, only
says that one exists): the new
program runs at the next start, or at once from "Restart now". The palette's "Check for updates" and the settings' Check
now ask at any time. The settings' Updates page is the toolkit's: `update.auto`, `update.channel` (Stable or Beta: followed
at once) and `update.base_url`, the state and the buttons under them. Windows and Linux. A Nix package (a program that
runs from `/nix/store`) never updates itself: Nix updates it.

| Channel | Reads | Gets |
|---|---|---|
| `stable` | `releases/latest/download/` | releases `vX.Y.Z` |
| `beta` | `releases/download/channel-beta/` (a rolling pre-release) | betas `vX.Y.Z-beta.N`, and every release |

Each channel publishes `update-<platform>-<channel>.json` (`windows-x64`, `linux-x64`), its `.sig` and the program: on Linux the
program alone, `tower-<version>-linux-x64`, beside the archive. Each release also writes the earlier feed, for the copies of
Opencode Native: the same program as `opencode-native-<version>-<platform>` with that product's manifests
(`EARLIER_PRODUCT`, its own signing context, the same key), published by `towertool release publish` to the repository
`sachahjkl/opencode_native` (`$EARLIER_GH_TOKEN`), where those copies read
([src/md/features/rename-to-tower.md](../src/md/features/rename-to-tower.md)). The check (`update.check_release` with
this program's `PRODUCT`, `src/update/product.fm`) refuses, in this order: a signature that is not the built-in key's (the
product's signing context + the manifest's bytes, Ed25519; the manifest is read only once it is signed), another channel (it is in what is signed: a beta's
manifest served to stable is refused), another platform, a version that is not strictly newer, a file name that is not the
release's. After the download: the length, then the SHA-256 of the signed manifest. `update.base_url`, a folder that holds
every channel's files, moves where they are read from, not what is trusted.

Putting it in place (`update.place`, called by the Updater): written beside the program as `.update`, read back and checked, then the
running program renamed to `.old` and the new one to its name. If the second rename fails the first is undone. `.old` is
removed at the next start (`update.remove_leftovers`). On Linux the new file is made executable and renamed over the program: the running process keeps
its open file.

## Release check

`towertool check` reruns two headless UI tests with Formula's release optimization before it builds the release.
The tests cover navigation from About to What's new and sidebar commands at wide and narrow widths.
Use `towertool test --release-regressions` to run these two tests on their own.
The signed proof totals count the update, tool and regular application suites.

## The key

Ed25519, its own pair. Public half: `PRODUCT.public_key` in `src/update/product.fm`. Private half: `secrets/production.yaml` (SOPS, age: `.sops.yaml`)
and the repository's secret `UPDATE_SIGNING_KEY`, which the release workflow signs with. Changing the key orphans every copy
already out: they would refuse what the new key signs.

The commands are the toolkit's (`toolbox.update_command`), as in every program:

    towertool update keygen <file outside the repository>
    towertool update pubkey                                          (key: $UPDATE_SIGNING_KEY)
    towertool update manifest <exe> <version> <channel> <out.json>   (key: $UPDATE_SIGNING_KEY)
    towertool update verify <file.json> <channel>
