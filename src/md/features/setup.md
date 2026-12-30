# Setup: the toolkit's screen with Tower's content

The install's screen, the settings' Installation page and `--install`, `--uninstall`, `--status`, `--quit`, `--setup`
are trame:setup's, held by `prefs_page.Install` (`app.install`). The program gives only its content, through
`setup_options` (desktop.fm) and the `Install` fields:

- its identity: the name and the description the screen shows under it;
- its logo, painted in the accent (setup.fm `logo_load`, also the title bar's), passed each frame by `setup_frame`;
- its vendor: `Identity.vendor`, `Setup_Options.vendor_url` (the vendor's site) and `Install.vendor_mark` (the site's
  mark, `site/img/froment-software-64.png`): the screen's "By" line;
- its backdrop (the window blurred behind it as a dialog) and what an install does besides the toolkit's parts
  (`setup_prepare`: the record of the Setup before 0.20 goes).

## Decisions

- **An install of the earlier identity, Opencode Native, becomes Tower's** at the start (`tower_adopt_earlier`,
  desktop.fm): `Setup_Options.earlier` and `program_folder`, and the toolkit's `setup.adopt_earlier`
  ([rename-to-tower.md](rename-to-tower.md)).

- **No note.** `Setup_Options.note` stays empty: the new screen does not show it, and the description already says
  what the program does. The same fact twice on one screen is refused.
- **No screen of the program's own.** A program draws its own only for another layout (`setup.start`); Tower
  needs none.
- Keep a command-line Setup request until the main build. This gives the dialog the active view set when it opens,
  even when the initial command line arrives before the first build.
- **About modal.** "About Tower" (app menu and palette command `app.about`) opens the toolkit's `ui.about_modal`
  (`about_frame` in `src/setup.fm`) with the accented logo, version, toolkit version, MIT licence, built-in
  "What's new" action (jumping to the settings Changelog page), website and release notes links (routed through
  `system_open`), and copyable version and diagnostics.
