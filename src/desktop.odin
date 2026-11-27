// What Tower is to the toolkit's desktop and setup packages (gt:desktop, gt:setup; ext/gui_toolkit/docs/desktop.md
// and setup.md): its identity, and the Config of the Setup dialog (setup.odin shows it). The packages write and remove every
// file and key; the per-system files (desktop_windows.odin, desktop_linux.odin) keep the words of each system, and on Linux
// the removal of the copy of the menu entry on the Desktop that Setup up to 0.30 wrote.
//
// The installed copy:
//   Windows  %LOCALAPPDATA%\Programs\FromentSoftware\Tower\tower.exe (or the folder the Settings > Apps
//            record names), Start menu\Programs\Tower.lnk (and one on the Desktop) with the AppUserModelID,
//            HKCU\...\CurrentVersion\Uninstall\Tower, the Settings > Apps entry
//   Linux    ~/.local/opt/FromentSoftware/Tower/tower, ~/.local/share/applications/tower.desktop,
//            ~/.local/share/icons/hicolor/256x256/apps/tower.png
// and in the install folder the manifest (tower_install.txt, the toolkit's name): the version and the files placed, which the uninstall removes.
package tower

import "base:runtime"
import "core:fmt"
import "core:path/filepath"
import desktop "gt:desktop"
import "gt:platform"
import process "gt:process"
import setup "gt:setup"
import i18n "gt:i18n"

// The name a person reads: the window, the menu entry, the shortcuts, the about page, the setup. APP_SLUG stays the
// technical name.
APP_TITLE     :: "Tower"
// (said wherever this program presents itself: their README asks it of a project with "opencode" in its name, and it is the truth)
APP_NOT_THEIRS := i18n.later("An independent project: not built by the OpenCode team, and not affiliated with them.")
APP_PUBLISHER :: "Froment Software"
APP_PUBLISHER_URL :: "https://froment.software"   // (the setup's "By" line opens it)
APP_PUBLISHER_MARK :: #load("../site/img/froment-software-64.png")
// (the vendor's key as a constant: APP_FOLDER is one, and desktop.identity_of makes the identity's at run time)
APP_VENDOR_KEY :: "FromentSoftware"
// The program's folder in its vendor's: its settings, its state and its cache (APP_FOLDER), and its install folder. The
// title without its space: a path a person types in a terminal.
APP_FOLDER_NAME :: "Tower"
// Its folders (gui_toolkit's src/md/features/folders.md): %APPDATA%\FromentSoftware\Tower,
// ~/.config/FromentSoftware/Tower, and the same under the data, state and cache folders.
APP_FOLDER :: APP_VENDOR_KEY + platform.USER_DIR_SEPARATOR + APP_FOLDER_NAME

APP_SLUG :: "tower"   // the .desktop file, the icon, the windows' class, the executable

// What the program does for its user: the menu entry's comment, Settings > Apps, the command line's summary.
APP_DESCRIPTION :: "Run and follow your opencode sessions, on this computer or on a server."

// The earlier identity, Opencode Native (0.88.0 and before): what its installs and folders carry on people's machines.
// The first Tower moves them over once (src/md/features/rename-to-tower.md).
EARLIER_TITLE         :: "Opencode Native"
EARLIER_SLUG          :: "opencode-native"
EARLIER_FOLDER_NAME   :: "OpencodeNative"
EARLIER_FOLDER        :: APP_VENDOR_KEY + platform.USER_DIR_SEPARATOR + EARLIER_FOLDER_NAME
EARLIER_MANIFEST_NAME :: "opencode-native-install.txt"

// What Tower needs from the system on NixOS, by nixpkgs attribute: what it links (glibc; libgcc_s is in
// stdenv.cc.cc) and what it opens with dlopen, which is `runtime` in flake.nix without mesa (the Vulkan driver is the
// system's). The test nixos_libraries_follow_the_flake keeps the two in step.
NIXOS_LIBRARIES := [?]string{
	"glibc", "stdenv.cc.cc",
	"vulkan-loader", "libxkbcommon", "wayland", "libx11", "libxcb", "libxcursor", "libxrandr", "libxi", "libxext", "libxcb-cursor",
	"fontconfig", "freetype", "dbus", "curl",
}

// The names and marks of Tower on the desktop. They are what an install carries on users' machines: changing one
// leaves those files and keys behind, unrecognised, unless the next release takes them over (tower_adopt_earlier). The
// toolkit derives the key (Tower, the AppUserModelID's part), the vendor's key, the marks and the manifest's name
// (tower_install.txt) from the vendor, the title and the slug.
identity :: proc() -> desktop.Identity { return the_identity }

// (made once for the process: identity_of allocates, and the setup's jobs share its strings for as long as they run)
@(private = "file") the_identity: desktop.Identity

@(init)
@(private = "file")
identity_init :: proc "contextless" () {
	context = runtime.default_context()
	id := desktop.identity_of(APP_PUBLISHER, APP_TITLE, APP_SLUG, runtime.heap_allocator())
	id.description = APP_DESCRIPTION + " Not affiliated with the OpenCode team."
	id.manifest_header = "Written by Tower's Setup: the files it placed in this folder. Uninstalling removes exactly these."
	id.uninstall_arguments = "--setup"   // (Settings > Apps: the install's dialog, its Uninstall)
	id.generic_name, id.categories = "opencode client", "Development;"
	id.nix_runtime_name, id.nixos_libraries = "tower-runtime", NIXOS_LIBRARIES[:]
	id.cleanup_name = "tower-uninstall"
	the_identity = id
}

// This copy is a Nix package: it runs from the store, and Nix installs and updates it.
nix_package :: proc() -> bool { return desktop.in_nix_store(process.executable_path()) }

// What the install is given: the identity, this version, the install folder, the icons, the line under the version. On
// NixOS a classic install makes its copy run by itself: nix-build makes a profile of NIXOS_LIBRARIES, and patchelf points
// the copy at it (the toolkit's NixOS adaptation).
setup_options :: proc() -> setup.Setup_Options {
	return setup.Setup_Options{
		// (the install folder is the toolkit's default place, in the vendor's folder, under APP_FOLDER_NAME: the default
		// names it after the title, whose space a person would have to quote in a terminal; no note: the identity's
		// description already says the project is not the OpenCode team's)
		identity = identity(), version = APP_VERSION, install_folder = APP_FOLDER_NAME, icons = desktop_icons(),
		vendor_url = APP_PUBLISHER_URL,
		running = instance_running, quit = instance_quit,   // (--status, --quit: the single instance, single_instance.odin)
		// (the dialog in opencode's look: its blurred backdrop, behind it as a dialog only)
		backdrop = view_backdrop,
	}
}

// The windows of this process group under the shortcuts' AppUserModelID (Windows), and say they are Tower: the
// Wayland app_id and X11 WM_CLASS, by which the desktop finds tower.desktop, for the icon and the name in a task
// bar (Linux). Before the first window.
set_app_id :: proc() {
	id := identity()
	desktop.set_process_identity(id)
	platform.set_app_id(APP_SLUG)
	platform.notify_set_app({name = APP_TITLE, aumid = desktop.identity_aumid(id)})   // (notifications of the system: under this name, grouped with its windows)
}

// At the start, before anything reads the folders and before the log: the earlier identity's folders move once into
// APP_FOLDER (the toolkit's move: a rename of each folder, nothing read or rewritten), so the person's settings, servers,
// pins, drafts and logs come along. A failure is said on the standard error: the log is not open yet.
folders_move :: proc() {
	if _, why := platform.user_dirs_move(EARLIER_FOLDER, APP_FOLDER); why != "" { say("tower: %s\n", why) }
}

// The earlier identity as gt:desktop knows an identity: its shortcuts, its Settings > Apps record and its marks, its
// manifest, its NixOS profile and its cleanup batch, and its install folder.
earlier_identity :: proc(allocator := context.temp_allocator) -> (id: desktop.Identity, install_folder: string) {
	id = desktop.identity_of(APP_PUBLISHER, EARLIER_TITLE, EARLIER_SLUG, allocator)
	id.manifest_name = EARLIER_MANIFEST_NAME
	id.uninstall_arguments = "--setup"
	id.nix_runtime_name = EARLIER_SLUG + "-runtime"
	id.cleanup_name = EARLIER_SLUG + "-uninstall"
	return id, EARLIER_FOLDER_NAME
}

// At the start, after folders_move and before the single instance: an install of the earlier identity becomes Tower's.
// The old updater put this program in place of opencode-native(.exe), under the old shortcuts and the old Settings > Apps
// record; the takeover installs Tower beside it with the same scope and shortcuts, removes the old install, deletes the
// running file later, starts the new copy and quits.
//
// WAITS FOR THE TOOLKIT: gt:setup's Setup_Options.earlier and setup.adopt_earlier (not released yet; ROADMAP.md, Now).
// When they are, give setup_options() its earlier = earlier_identity(), call setup.adopt_earlier, and on a move run
// setup.launch(the new copy) and exit. Until then an earlier install stays as it is: this copy runs from it.
tower_adopt_earlier :: proc() {}

// A path made of `parts` (temp memory).
pjoin :: proc(parts: []string) -> string {
	s, _ := filepath.join(parts, context.temp_allocator)
	return s
}

// The client's own files (preferences, servers): the toolkit's configuration folder, %APPDATA%\FromentSoftware\Tower
// on Windows, $XDG_CONFIG_HOME/FromentSoftware/Tower (~/.config/...) on Linux (temp memory).
config_dir :: proc() -> string { return platform.user_dir(.Config, APP_FOLDER, context.temp_allocator) }

// The command line's report: the standard output, or the console of the process that started a Windows program with a window.
say :: proc(format: string, args: ..any) {
	process.console_write(fmt.tprintf(format, ..args))
}
