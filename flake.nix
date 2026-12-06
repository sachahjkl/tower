{
  description = "Tower: run and follow your opencode sessions, on this computer or on a server";

  # The binary cache that the CI fills: nix run and nix develop download what it already built.
  nixConfig = {
    extra-substituters = ["https://cache.froment.software"];
    extra-trusted-public-keys = ["homelab-cache-1:ZaUHSv8slKsAKc9kd0AGI8p1HUjUumfho7ShgUVlnUg="];
  };

  inputs = {
    # The toolkit, at the submodule's commit: a flake fetched from GitHub is a tarball without submodules
    # (gui_toolkit docs/toolbox.md, "The flake's toolkit"). Keeping it as a flake lets us reuse its prebuilt
    # `formula` and `native` (libtrame_native.a + libghostty-vt.a) derivations directly from cache.froment.software.
    gui_toolkit = {
      url = "github:sachahjkl/trame/7e015d13ec38b4b402ef8a7a60d50c25f6a52d08";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.git-hooks.follows = "git-hooks";
    };
    nixpkgs.url = "https://flakehub.com/f/NixOS/nixpkgs/0.2605";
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

    inherit (gui_toolkit.packages.${system}) formula vt;
    trameNative = gui_toolkit.packages.${system}.native;

    # What the client opens at run time (dlopen): nothing is in a standard path on NixOS. (curl: libcurl.so.4, trame:http's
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

    # APP_VERSION of src/setup.fm
    version = let
      line = lib.findFirst (lib.hasPrefix "APP_VERSION ::") "" (lib.splitString "\n" (builtins.readFile ./src/setup.fm));
    in
      builtins.head (builtins.match ''APP_VERSION +:: "([^"]+)".*'' line);

    # The client, built from this tree as the release is: towertool build release.
    tower = pkgs.stdenv.mkDerivation {
      pname = "tower";
      inherit version;
      src = lib.fileset.toSource {
        root = ./.;
        # (the site stays out, but the vendor's mark the setup screen #loads from it comes along)
        fileset = lib.fileset.union ./site/img/froment-software-64.png (lib.fileset.difference ./. (lib.fileset.unions (map lib.fileset.maybeMissing [./site ./docs ./build ./ext/gui_toolkit ./src/md])));
      };
      # (the toolkit from its input, where the submodule goes)
      postUnpack = ''
        mkdir -p $sourceRoot/ext
        cp -r ${gui_toolkit} $sourceRoot/ext/gui_toolkit
        chmod -R u+w $sourceRoot/ext/gui_toolkit
      '';

      TRAME_NATIVE_PREBUILT = trameNative;

      nativeBuildInputs = [
        formula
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
      NIX_ENFORCE_PURITY = 0;

      configurePhase = ''
        runHook preConfigure
        export HOME="$TMPDIR"
        runHook postConfigure
      '';

      buildPhase = ''
        runHook preBuild
        mkdir -p build
        formula build --emit-obj \
          --collection trame=ext/gui_toolkit/src \
          --collection vendor=ext/gui_toolkit/vendor \
          tools/towertool -o build/towertool.o
        cc -no-pie build/towertool.o -lm -ldl -lpthread -o build/towertool
        rm -f build/towertool.o
        ./build/towertool build release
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
      inherit formula tower vt;
      trame-native = trameNative;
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
      # (sway: towertool live and shots start the program on a headless desktop of its own, never on the person's;
      # cargo: metadata only for towertool notices --check; trame_native and libghostty-vt come prebuilt from gui_toolkit)
      packages = [formula] ++ (with pkgs; [clang lld cargo rustc git curl libwebp sway]) ++ preCommit.enabledPackages;
      buildInputs = [pkgs.fontconfig];
      # (nix develop clears LD_LIBRARY_PATH if set as an attribute)
      # (the hooks' setup first: it runs the system's nix-store, which must not load this nixpkgs' libraries through
      # LD_LIBRARY_PATH. With a newer glibc here than the system's, it failed and left no .pre-commit-config.yaml)
      shellHook =
        preCommit.shellHook
        + ''
          export TRAME_NATIVE_PREBUILT=${trameNative}
          export LD_LIBRARY_PATH=${lib.makeLibraryPath (runtime ++ [pkgs.mesa])}
          # Mesa's lavapipe, where towertool's live tests and pictures draw (toolbox.program_session_start finds it by
          # XDG_DATA_DIRS's vulkan/icd.d): on the CPU, never on the machine's graphics card, NixOS or not
          export XDG_DATA_DIRS=${pkgs.mesa}/share''${XDG_DATA_DIRS:+:$XDG_DATA_DIRS}
          export TRAME_TEST_LAVAPIPE=${pkgs.mesa}/share/vulkan/icd.d/lvp_icd.x86_64.json
          export FONTCONFIG_FILE=${pkgs.makeFontsConf {fontDirectories = [pkgs.noto-fonts-color-emoji];}}
        '';
    };
  };
}
