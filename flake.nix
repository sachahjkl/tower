{
  description = "Tower: run and follow your opencode sessions, on this computer or on a server";

  # The binary cache that the CI fills: nix run and nix develop download what it already built.
  nixConfig = {
    extra-substituters = ["https://cache.froment.software"];
    extra-trusted-public-keys = ["homelab-cache-1:ZaUHSv8slKsAKc9kd0AGI8p1HUjUumfho7ShgUVlnUg="];
  };

  inputs = {
    # The toolkit, at the submodule's commit: a flake fetched from GitHub is a tarball without submodules
    # (gui_toolkit docs/toolbox.md, "The flake's toolkit").
    gui_toolkit = {
      url = "github:sachahjkl/gui_toolkit/3338549b29a417a27b38b028047c5923e9046de7";
      flake = false;
    };
    nixpkgs.url = "https://flakehub.com/f/NixOS/nixpkgs/0.1";
    git-hooks = {
      url = "https://flakehub.com/f/cachix/git-hooks.nix/0.1";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = {
    nixpkgs,
    git-hooks,
    gui_toolkit,
    ...
  }: let
    system = "x86_64-linux";
    inherit (nixpkgs) lib;
    pkgs = nixpkgs.legacyPackages.${system};

    # The compiler of odin.version (statically linked: nothing to patch).
    odin = pkgs.stdenv.mkDerivation {
      pname = "odin";
      version = "dev-2026-11";
      src = pkgs.fetchurl {
        url = "https://github.com/odin-lang/Odin/releases/download/dev-2026-11/odin-linux-amd64-dev-2026-11.tar.gz";
        sha256 = "65c9f6e97d6f8a30930e151f270ce5aeaa98fe8b2ba49fe067394e2af04f7618";
      };
      nativeBuildInputs = [pkgs.makeWrapper];
      dontBuild = true;
      dontStrip = true;
      dontPatchELF = true;
      installPhase = ''
        mkdir -p $out/lib/odin $out/bin
        cp -r . $out/lib/odin
        makeWrapper $out/lib/odin/odin $out/bin/odin --set-default ODIN_ROOT $out/lib/odin/ \
          --prefix PATH : ${lib.makeBinPath [pkgs.clang pkgs.lld]}
      '';
    };

    # Ghostty's terminal emulation (libghostty-vt), as tools/towertool/build.odin builds it: the commit of its tag vt-1.0.0.
    ghosttyCommit = "0fa3d577a5614150ff8e2c152de5fb9d5c6d2dec";
    ghosttySrc = pkgs.fetchFromGitHub {
      owner = "ghostty-org";
      repo = "ghostty";
      rev = ghosttyCommit;
      hash = "sha256-XHatB+PU7Os1/inapleBdUThGCAGhRnqT0o0EWpNa3s=";
    };
    zig = pkgs.zig_0_17;
    # the packages of its build.zig.zon, fetched once: the build makes no request
    ghosttyDeps = zig.fetchDeps {
      pname = "ghostty";
      version = "vt-1.0.0";
      src = ghosttySrc;
      fetchAll = true;
      hash = "sha256-FCYhIMDe9KNa1Qz2iZ5cfK1U+QwDGt6DdP1Wa3DpiEI=";
    };
    libghosttyVt = pkgs.stdenvNoCC.mkDerivation {
      pname = "libghostty-vt";
      version = "1.0.0";
      src = ghosttySrc;
      nativeBuildInputs = [zig];
      dontConfigure = true;
      buildPhase = ''
        runHook preBuild
        # the fetched packages as Zig's own cache has them (archives it unpacks itself)
        export ZIG_GLOBAL_CACHE_DIR="$TMPDIR/zig-cache"
        mkdir -p "$ZIG_GLOBAL_CACHE_DIR"
        cp -r ${ghosttyDeps} "$ZIG_GLOBAL_CACHE_DIR/p"
        chmod -R u+w "$ZIG_GLOBAL_CACHE_DIR"
        # (ReleaseFast: a debug build of it is very slow. The target: the ABI of the linker Odin uses)
        zig build -Demit-lib-vt=true -Doptimize=ReleaseFast -Dtarget=x86_64-linux-gnu
        runHook postBuild
      '';
      installPhase = ''
        runHook preInstall
        install -Dm644 "$(find zig-out/lib -name '*.a' | head -1)" "$out/lib/libghostty-vt.a"
        runHook postInstall
      '';
    };

    # The client's Rust library (tower_native + gui_toolkit's mermaid, webp, text crates), built in its own
    # cached derivation so Odin-only commits skip Cargo completely.
    towerNative = pkgs.stdenv.mkDerivation {
      pname = "tower-native";
      version = "0.1.0";
      src = lib.fileset.toSource {
        root = ./.;
        fileset = ./native;
      };
      postUnpack = ''
        mkdir -p $sourceRoot/ext/gui_toolkit
        cp -r ${gui_toolkit}/native $sourceRoot/ext/gui_toolkit/native
        chmod -R u+w $sourceRoot/ext/gui_toolkit
      '';
      cargoDeps = pkgs.rustPlatform.importCargoLock {lockFile = ./native/Cargo.lock;};
      nativeBuildInputs = [
        pkgs.cargo
        pkgs.rustc
      ];
      buildInputs = [pkgs.fontconfig pkgs.freetype];
      configurePhase = ''
        runHook preConfigure
        export HOME="$TMPDIR"
        # the crates of native/Cargo.lock, vendored: cargo makes no request
        mkdir -p "$HOME/.cargo"
        cat > "$HOME/.cargo/config.toml" <<EOF
        [source.crates-io]
        replace-with = "vendored-sources"
        [source.vendored-sources]
        directory = "$cargoDeps"
        EOF
        export CARGO_NET_OFFLINE=true
        runHook postConfigure
      '';
      buildPhase = ''
        runHook preBuild
        cargo build --manifest-path native/Cargo.toml --profile dist --locked --target-dir build/native/target
        runHook postBuild
      '';
      installPhase = ''
        runHook preInstall
        install -Dm644 build/native/target/dist/libtower_native.a "$out/lib/libtower_native.a"
        runHook postInstall
      '';
    };

    # What the client opens at run time (dlopen): nothing is in a standard path on NixOS. (curl: libcurl.so.4, gt:http's
    # client for every call to the server.)
    runtime = with pkgs; [
      vulkan-loader
      libxkbcommon
      wayland
      libx11
      libxcb
      libxcursor
      libxrandr
      libxi
      libxext
      libxcb-cursor
      fontconfig
      freetype
      dbus
      # (its library is in `out`: getLib of curl gives its first output, `bin`, which has no lib folder)
      curl.out
    ];

    # APP_VERSION of src/setup.odin
    version = let
      line = lib.findFirst (lib.hasPrefix "APP_VERSION ::") "" (lib.splitString "\n" (builtins.readFile ./src/setup.odin));
    in
      builtins.head (builtins.match ''APP_VERSION :: "([^"]+)".*'' line);

    # The client, built from this tree as the release is: towertool build release.
    tower = pkgs.stdenv.mkDerivation {
      pname = "tower";
      inherit version;
      src = lib.fileset.toSource {
        root = ./.;
        # (the site stays out, but the vendor's mark the setup screen #loads from it comes along)
        fileset = lib.fileset.union ./site/img/froment-software-64.png (lib.fileset.difference ./. (lib.fileset.unions (map lib.fileset.maybeMissing [./site ./docs ./build ./ext/gui_toolkit])));
      };
      # (the toolkit from its input, where the submodule goes)
      postUnpack = ''
        mkdir -p $sourceRoot/ext
        cp -r ${gui_toolkit} $sourceRoot/ext/gui_toolkit
        chmod -R u+w $sourceRoot/ext/gui_toolkit
      '';

      nativeBuildInputs = [
        odin
        pkgs.clang
        pkgs.lld
        pkgs.autoPatchelfHook
        pkgs.copyDesktopItems
      ];
      buildInputs = [pkgs.fontconfig pkgs.freetype pkgs.stdenv.cc.cc.lib];
      # the libraries it opens with dlopen go in its RUNPATH: no LD_LIBRARY_PATH, which the shells of its terminals would
      # inherit. The Vulkan driver is the system's (/run/opengl-driver).
      runtimeDependencies = runtime;
      # each folder of that RUNPATH holds libraries: a dependency whose library is in another output (curl's) gave a
      # folder that does not exist, and the client found no libcurl, so no request left (0.63.0 to 0.64.0)
      doInstallCheck = true;
      installCheckPhase = ''
        for d in ${lib.concatMapStringsSep " " (p: "${lib.getLib p}/lib") runtime}; do
          ls "$d"/*.so* > /dev/null 2>&1 || { echo "no library in $d"; exit 1; }
        done
      '';
      dontStrip = true;
      # Odin links a foreign library as -l:<absolute path> with -L/, which the purity check of the linker wrapper drops
      NIX_ENFORCE_PURITY = 0;

      configurePhase = ''
        runHook preConfigure
        export HOME="$TMPDIR"
        # tower_native, built above in its own cached derivation: towertool skips Cargo
        mkdir -p build/native
        cp ${towerNative}/lib/libtower_native.a build/native/libtower_native.a
        export TOWER_PREBUILT_NATIVE=1
        # libghostty-vt, built above: the stamp towertool writes when it builds it, so it does not fetch Zig and Ghostty
        mkdir -p build/vt
        cp ${libghosttyVt}/lib/libghostty-vt.a build/vt/libghostty-vt.a
        echo "${ghosttyCommit} 0.17.0 linux" > build/vt/STAMP
        runHook postConfigure
      '';

      buildPhase = ''
        runHook preBuild
        odin run tools/towertool -collection:gt=ext/gui_toolkit/src -out:build/towertool -- build release
        runHook postBuild
      '';

      desktopItems = [
        (pkgs.makeDesktopItem {
          name = "tower";
          desktopName = "Tower";
          genericName = "opencode client";
          comment = "Coding agent client";
          exec = "tower %U";
          icon = "tower";
          categories = ["Development"];
          startupWMClass = "tower";
        })
      ];

      installPhase = ''
        runHook preInstall
        install -Dm755 build/tower $out/bin/tower
        for size in 16 32 64 256; do
          install -Dm644 assets/logo_$size.png "$out/share/icons/hicolor/''${size}x''${size}/apps/tower.png"
        done
        install -Dm644 -t $out/share/doc/tower LICENSE assets/GHOSTTY-LICENSE.txt
        runHook postInstall
      '';

      meta = {
        description = "Coding agent client";
        homepage = "https://tower.froment.software/";
        license = lib.licenses.mit;
        platforms = [system];
        mainProgram = "tower";
      };
    };

    preCommit = git-hooks.lib.${system}.run {
      src = ./.;
      package = pkgs.prek;
      hooks = {
        alejandra.enable = true;
        deadnix.enable = true;
        statix.enable = true;
      };
    };
  in {
    packages.${system} = {
      inherit odin tower towerNative libghosttyVt;
      default = tower;
    };

    apps.${system}.default = {
      type = "app";
      program = lib.getExe tower;
      meta.description = "Tower, built from this tree";
    };

    checks.${system} = {
      inherit tower;
      pre-commit = preCommit;
    };

    formatter.${system} = pkgs.alejandra;

    # nix develop: the compilers of ./build.sh and the libraries the client opens at run time.
    devShells.${system}.default = pkgs.mkShell {
      # (sway: towertool live and shots start the program on a headless desktop of its own, never on the person's)
      packages = [odin zig] ++ (with pkgs; [clang lld cargo rustc git curl libwebp sway]) ++ preCommit.enabledPackages;
      buildInputs = [pkgs.fontconfig];
      # (nix develop clears LD_LIBRARY_PATH if set as an attribute)
      # (the hooks' setup first: it runs the system's nix-store, which must not load this nixpkgs' libraries through
      # LD_LIBRARY_PATH. With a newer glibc here than the system's, it failed and left no .pre-commit-config.yaml)
      shellHook =
        preCommit.shellHook
        + ''
          export LD_LIBRARY_PATH=${lib.makeLibraryPath (runtime ++ [pkgs.mesa])}
          # Mesa's lavapipe, where towertool's live tests and pictures draw (toolbox.program_session_start finds it by
          # XDG_DATA_DIRS's vulkan/icd.d): on the CPU, never on the machine's graphics card, NixOS or not
          export XDG_DATA_DIRS=${pkgs.mesa}/share''${XDG_DATA_DIRS:+:$XDG_DATA_DIRS}
          export FONTCONFIG_FILE=${pkgs.makeFontsConf {fontDirectories = [pkgs.noto-fonts-color-emoji];}}
        '';
    };
  };
}
