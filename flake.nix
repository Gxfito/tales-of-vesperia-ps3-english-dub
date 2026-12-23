{
  description = "Tales of Vesperia PS3 English dub patcher";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs =
    { nixpkgs, flake-utils, ... }:
    flake-utils.lib.eachSystem [ "x86_64-linux" ] (
      system:
      let
        pkgs = nixpkgs.legacyPackages.${system};
        runtimeDeps = with pkgs; [
          dbus
          fontconfig
          libice
          libsm
          libx11
          libxcursor
          libxext
          libxfixes
          libxi
          libxrandr
          openssl
        ];

        patch = pkgs.buildDotnetModule {
          pname = "vesperia-dub";
          version = "1.0.0";
          src = ./src;
          projectFile = "Patch.csproj";
          dotnet-sdk = pkgs.dotnetCorePackages.sdk_10_0;
          nugetDeps = ./deps.json;
          selfContainedBuild = true;
          # Keep native libraries accessible to the AppImage loader.
          dotnetFlags = [
            "-p:PublishSingleFile=false"
            "-p:EnableCompressionInSingleFile=false"
          ];
          inherit runtimeDeps;
          executables = [ "Patch" ];
          meta.mainProgram = "Patch";
        };
      in
      {
        packages.default = patch;
        packages.appimage =
          let
            runtime = pkgs.fetchurl {
              url = "https://github.com/AppImage/type2-runtime/releases/download/20251108/runtime-x86_64";
              hash = "sha256-L8qLRDySUQ8Ug6iD9gBhrQm0a5eLJjHIB82HOkfsJg0=";
            };
          in
          pkgs.runCommand "${patch.name}-x86_64.AppImage"
            {
              allowedReferences = [ ];
              nativeBuildInputs = with pkgs; [
                imagemagick
                nukeReferences
                squashfs-tools
              ];
            }
            ''
              mkdir -p AppDir/usr/lib
              cp -r ${patch}/lib/${patch.pname}/. AppDir/usr/lib/
              chmod u+w AppDir/usr/lib

              # Avalonia and .NET load these libraries dynamically. Include their dependencies too.
              for dir in ${pkgs.lib.concatMapStringsSep " " (dep: "${pkgs.lib.getLib dep}/lib") runtimeDeps}; do
                cp -L "$dir"/*.so.[0-9] AppDir/usr/lib/
              done
              export LD_LIBRARY_PATH="$PWD/AppDir/usr/lib:${pkgs.lib.makeLibraryPath [ pkgs.stdenv.cc.cc ]}"
              ${pkgs.glibc.bin}/bin/ldd AppDir/usr/lib/{Patch,*.so*} > libraries
              if grep 'not found' libraries; then exit 1; fi
              awk '$2 == "=>" && $3 ~ /^\/nix\/store\// {print $3}' libraries | sort -u |
                xargs -r cp -L -t AppDir/usr/lib/
              unset LD_LIBRARY_PATH
              nuke-refs AppDir/usr/lib/{Patch,createdump,*.so*}

              cat > AppDir/AppRun <<'SCRIPT'
              #!/bin/sh
              lib="''${APPDIR:-''${0%/*}}/usr/lib"
              export FONTCONFIG_FILE="''${FONTCONFIG_FILE:-/etc/fonts/fonts.conf}"
              exec "$lib/ld-linux-x86-64.so.2" --inhibit-rpath "" --library-path "$lib" "$lib/Patch" "$@"
              SCRIPT
              chmod +x AppDir/AppRun

              cat > AppDir/vesperia-dub.desktop <<'DESKTOP'
              [Desktop Entry]
              Type=Application
              Name=Tales of Vesperia PS3 - English Dub
              Exec=AppRun
              Icon=vesperia-dub
              Categories=Game;Utility;
              DESKTOP
              magick '${./src/icono.ico}[6]' AppDir/vesperia-dub.png
              ln -s vesperia-dub.png AppDir/.DirIcon

              mkdir -p "$out"
              image="$out/${patch.name}-x86_64.AppImage"
              mksquashfs AppDir filesystem -noappend -all-root -comp zstd -processors "$NIX_BUILD_CORES"
              cat ${runtime} filesystem > "$image"
              chmod +x "$image"
            '';
        apps.default = {
          type = "app";
          program = pkgs.lib.getExe patch;
          meta.description = "Tales of Vesperia PS3 English dub patcher";
        };
      }
    );
}
