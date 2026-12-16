# Tower

Tower runs and follows a person's opencode sessions, on their computer or on a server: a desktop client for the
opencode v2 server, in Formula, for Windows and Linux (Opencode Native until 0.88.0). The UI comes from the `ext/trame`
submodule (Trame; its modules are in `ext/trame/src`, the collection `trame`); a small Rust library (`native/tower_native`)
provides WebView2 on Windows (Linux links Trame's prebuilt `libtrame_native.a`); the terminal's emulation is the toolkit's
`trame:vt` (libghostty-vt, prebuilt by the toolkit).

Read first: [README.md](README.md) (what it does, the command line, the files), [docs/updates.md](docs/updates.md),
[docs/performance.md](docs/performance.md).

## Build and test

Every step is a command of `tools/towertool` (`help` lists them), on Windows and Linux. Build `tools/towertool` once:

    formula build --emit obj --collection trame=ext/trame/src --collection vendor=ext/trame/vendor tools/towertool -o build/towertool.o
    cc -no-pie build/towertool.o -lm -ldl -lpthread -o build/towertool && rm -f build/towertool.o
    ./build/towertool <command>

- `build [dev|release|debug] [--force]` builds the program into `build/tower` (`build.bat` and `./build.sh` are its
  shortcuts): dev with no word. `TRAME=<folder>` builds against another toolkit checkout.
- `test` runs the tests of the program, of `src/update` and of the tool. Use `test <filter>` for program tests whose names contain the filter.
- `test --release-regressions` runs only the two optimized headless UI tests from `check`.
- `ci` compiles the program tests, runs the update and tool tests, builds the release and checks the Windows launcher.
- `check` runs the changelog, the scopes, the catalogues, the notices, the flake pin and `formula check` for both targets and the tool.
  It runs the regular tests and the release regressions before it builds and replaces the program.
- When a test count changes, update `.github/test-totals` (Linux: update, tool, application).
- Set the signing key prefix with `git config --local trame.testSigningKey /absolute/path/to/key-prefix`.
- `ship <version>` runs the full check in isolation on Linux. It signs the result and pushes its Git note
  with `release/<version>`. CI and the tag verify the note against `TEST_PROOF_PUBLIC_KEY`.
- Linux: `nix develop` first (`flake.nix`).

## Key prompts

Apply these to every task, before you write code:

- "Exercise abstract thinking when considering this task."
- "Reduce this problem to its irreducible constraints and rebuild it from zero."
- "What would a principal architect immediately rewrite before even starting this?"
- "Design the single test that breaks this design on day one."
- "What higher-level abstraction would make this entire problem disappear?"
- "Find all of the implicit state machines in my app."

## Rules

- What another program could use goes in trame, generic and configurable (the update package, config.Search...).
- Platform code goes in files with a system suffix (`*_windows.fm`, `*_linux.fm`).
- A preference is a `config.Def` in `src/settings.fm`, with its control on a settings page.
- Tests with a window (`testkit/session`) run sequentially headless on Mesa lavapipe (Linux) or WARP (Windows).
- `ext/trame` points only to tagged commits that are pushed to its own repository.
- Automation is a command of `tools/towertool`, never a shell, batch, PowerShell, Python or Node script.
- Comments and commit messages are in English. Comments say why.
- Commits: author and committer `sachahjkl <sacha@sacha.house>`, no attribution trailer, no session link.

## Changelog

- `CHANGELOG.md` follows Keep a Changelog and semantic versioning. It is never edited by hand.
- A change a user can see is one fragment in `changelog.d/` (its README says the format), written by
  `towertool changelog new <type> <text>` in the same commit as the change.
- `towertool prepare <version>` assembles the fragments into the version's section and writes the version; `ship` then
  publishes it. `towertool check` checks the fragments and the file.

## Intent

This project follows https://srcmd.org: the intent of a feature, a data model or an API is Markdown in `src/md`, near the
code. Read [src/md/README.md](src/md/README.md) first. Change the intent first, then the code and the tests; a change of
design changes its intent file in the same commit.

## Roadmap

- `ROADMAP.md`, next to `CHANGELOG.md`, holds the planned work of Tower; no global to-do file keeps it. A work that
  touches several programs goes in the roadmap of trame.
- Plain Markdown: the title `# Roadmap`, then `## Now`, `## Next` and `## Later` in this order, each a list. No front matter,
  no metadata, no dates.
- An entry starts with a short bold summary, then one or two sentences on what it gives the user; continuation lines are
  indented. If its design exists, it links its intent file in `src/md`.
- When a work is done, its entry is removed in the same commit as its changelog fragment.
- `towertool check` checks the format: the toolkit's changelog check reads `ROADMAP.md` beside `CHANGELOG.md`.
