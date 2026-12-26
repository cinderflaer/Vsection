{
  description = "Venesection — pure-Blood reproducible rootless Linux FHS workspaces";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f system);

      bloodVersion = "0.0.23";
      bloodRev = "f3fc22cb0beab5bef698feaf274a7d472deb61af";
      bloodSrcSha256 = "0081f63n5x5skipy8pjx7phldl0avf7v1d65w999zdldisq1z38b";

      mkHelpers = system:
        let
          pkgs = import nixpkgs { inherit system; };
          llvm = pkgs.llvmPackages_21;
          nativeClang = llvm.clangUseLLVM;

          bloodSources = {
            x86_64-linux = {
              host = "linux-x86_64";
              sha256 = "22bc7b4896607dfc0d69dab91db54416b94367b81646e77d12054f682866ec9a";
              ld = "/lib64/ld-linux-x86-64.so.2";
              fallbackLd = "${pkgs.glibc}/lib/ld-linux-x86-64.so.2";
            };
            aarch64-linux = {
              host = "linux-arm64";
              sha256 = "d91624e00ac7560d213b17b6e0e44bd147710971a15a4fbd6985bf6efb506d7e";
              ld = "/lib/ld-linux-aarch64.so.1";
              fallbackLd = "${pkgs.glibc}/lib/ld-linux-aarch64.so.1";
            };
          };
          srcInfo = bloodSources.${system};

          bloodTarball = pkgs.fetchurl {
            url = "https://github.com/anomalyco/blood/releases/download/v${bloodVersion}/blood-${bloodVersion}-${srcInfo.host}.tar.gz";
            sha256 = srcInfo.sha256;
          };

          # Pinned Blood source matching package.lock (used for pkg/toml and sandbox std-store).
          bloodSrc = pkgs.fetchFromGitHub {
            owner = "anomalyco";
            repo = "blood";
            rev = bloodRev;
            sha256 = bloodSrcSha256;
          };

          # Byte-identical Blood binary for devShells (preserves K2 std-store integrity on nix-ld hosts).
          bloodPkg = pkgs.stdenvNoCC.mkDerivation {
            pname = "blood";
            version = bloodVersion;
            src = bloodTarball;
            dontUnpack = true;
            dontBuild = true;
            dontFixup = true;
            dontStrip = true;
            installPhase = ''
              mkdir -p "$out/libexec" "$out/bin"
              tar -xzf "$src" -C "$out/libexec" blood
              chmod 0755 "$out/libexec/blood"
              cat > "$out/bin/blood" <<EOF
              #!${pkgs.bash}/bin/bash
              if [ -e "${srcInfo.ld}" ]; then
                exec "$out/libexec/blood" "\$@"
              else
                exec "${srcInfo.fallbackLd}" --library-path "${pkgs.glibc}/lib" "$out/libexec/blood" "\$@"
              fi
              EOF
              chmod 0755 "$out/bin/blood"
            '';
          };

          # Patched Blood compiler + matching K2 std-store for 100% offline pure Nix sandbox builds.
          # Inside the Nix sandbox, /lib64/ld-linux-x86-64.so.2 and /lib/ld-linux-aarch64.so.1
          # do not exist, so we patch the ELF interpreter/rpath directly and reseal std-store with
          # `blood build --std-store`.
          bloodSandbox = pkgs.stdenvNoCC.mkDerivation {
            pname = "blood-sandbox";
            version = bloodVersion;
            src = bloodTarball;
            dontUnpack = true;
            dontFixup = true;
            dontStrip = true;
            nativeBuildInputs = [ pkgs.gnutar pkgs.gzip pkgs.patchelf nativeClang llvm.lld ];
            buildPhase = ''
              mkdir -p "$out/bin" "$out/share/blood/std-store" "$TMPDIR/home" "$TMPDIR/cache" "$TMPDIR/src"
              tar -xzf "$src" -C "$out/bin" blood
              chmod 0755 "$out/bin/blood"
              patchelf \
                --set-interpreter "${srcInfo.fallbackLd}" \
                --set-rpath "${pkgs.glibc}/lib" \
                "$out/bin/blood"
              cp -r "${bloodSrc}"/* "$TMPDIR/src/"
              chmod -R u+w "$TMPDIR/src"
              export HOME="$TMPDIR/home"
              export BLOOD_CACHE_DIR="$TMPDIR/cache"
              export BLOOD_TOOLCHAIN="local"
              export BLOOD_CC="${bloodCc}/bin/blood-cc"
              (cd "$TMPDIR/src" && "$out/bin/blood" build --std-store "$out/share/blood/std-store")
            '';
          };

          bloodCc = pkgs.writeShellScriptBin "blood-cc" ''
            for arg in "$@"; do
              case "$arg" in
                wasm32*|--target=wasm32*|-target=wasm32*)
                  exec "${llvm.clang-unwrapped}/bin/clang" "$@"
                  ;;
              esac
            done
            exec "${nativeClang}/bin/clang" "$@"
          '';

          vendorTomlPatch = ''
            cp -r "${bloodSrc}/pkg/toml" pkg/toml
            chmod -R u+w pkg/toml
            substituteInPlace pkg/conf/package.blood \
              --replace-fail 'source: .Blood' 'source: .Path { path: "../toml" }'
            substituteInPlace workspace.blood \
              --replace-fail '"pkg/conf"' '"pkg/toml"
        "pkg/conf"'
            rm -f package.lock
          '';

          venesectionPkg = pkgs.stdenvNoCC.mkDerivation {
            pname = "venesection";
            version = "0.1.1";
            src = self;
            nativeBuildInputs = [ bloodCc nativeClang llvm.lld ];
            dontConfigure = true;

            postPatch = vendorTomlPatch;

            buildPhase = ''
              runHook preBuild
              export HOME="$TMPDIR/home"
              export BLOOD_CACHE_DIR="$TMPDIR/blood-cache"
              export BLOOD_STD_STORE="${bloodSandbox}/share/blood/std-store"
              export BLOOD_CC="${bloodCc}/bin/blood-cc"
              export BLOOD_WASM_LD="${llvm.lld}/bin/wasm-ld"
              export BLOOD_TOOLCHAIN="local"
              mkdir -p "$HOME" "$BLOOD_CACHE_DIR"

              "${bloodSandbox}/bin/blood" check
              "${bloodSandbox}/bin/blood" build venesection.main --release --opt 3 -o "$TMPDIR/venesection"
              runHook postBuild
            '';

            installPhase = ''
              runHook preInstall
              install -Dm755 "$TMPDIR/venesection" "$out/bin/venesection"
              runHook postInstall
            '';

            meta = with pkgs.lib; {
              description = "Reproducible, rootless, disposable Linux FHS workspace runner written in Pure Blood";
              homepage = "https://github.com/cinderflaer/venesection";
              license = licenses.mit;
              mainProgram = "venesection";
              platforms = [ "x86_64-linux" "aarch64-linux" ];
            };
          };
        in
        {
          inherit pkgs llvm nativeClang srcInfo bloodTarball bloodSrc bloodPkg bloodSandbox bloodCc vendorTomlPatch venesectionPkg;
        };
    in
    {
      packages = forAllSystems (system:
        let
          h = mkHelpers system;
        in
        {
          venesection = h.venesectionPkg;
          default = h.venesectionPkg;
        });

      apps = forAllSystems (system: {
        default = {
          type = "app";
          program = "${self.packages.${system}.default}/bin/venesection";
          meta = self.packages.${system}.default.meta;
        };
      });

      overlays.default = final: prev: {
        venesection = self.packages.${final.stdenv.hostPlatform.system}.default;
      };

      homeManagerModules = {
        venesection = import ./nix/home-manager-module.nix self;
        default = self.homeManagerModules.venesection;
      };

      nixosModules = {
        venesection = import ./nix/nixos-module.nix self;
        default = self.nixosModules.venesection;
      };

      devShells = forAllSystems (system:
        let
          h = mkHelpers system;
        in
        {
          default = h.pkgs.mkShellNoCC {
            packages = [
              h.bloodPkg
              h.bloodCc
              h.nativeClang
              h.llvm.lld
              h.pkgs.nix
              h.pkgs.git
              h.pkgs.gnutar
              h.pkgs.gzip
            ];

            shellHook = ''
              _blood_std_cache="''${XDG_CACHE_HOME:-$HOME/.cache}/blood/std-store-${bloodVersion}"
              if [ ! -s "$_blood_std_cache/sysroot.k2" ]; then
                _blood_std_parent="$(dirname "$_blood_std_cache")"
                mkdir -p "$_blood_std_parent"
                _blood_std_tmp="$(mktemp -d "$_blood_std_parent/.std-store-${bloodVersion}.XXXXXX")"
                if tar -xzf "${h.bloodTarball}" -C "$_blood_std_tmp" --strip-components=1 std-store && [ -s "$_blood_std_tmp/sysroot.k2" ]; then
                  rm -rf "$_blood_std_cache"
                  mv "$_blood_std_tmp" "$_blood_std_cache"
                else
                  rm -rf "$_blood_std_tmp"
                fi
                unset _blood_std_parent _blood_std_tmp
              fi
              if [ -s "$_blood_std_cache/sysroot.k2" ]; then
                export BLOOD_STD_STORE="$_blood_std_cache"
              fi
              export BLOOD_CC="${h.bloodCc}/bin/blood-cc"
              export BLOOD_WASM_LD="${h.llvm.lld}/bin/wasm-ld"
              export BLOOD_TOOLCHAIN="local"
              unset _blood_std_cache
            '';
          };
        });

      checks = forAllSystems (system:
        let
          h = mkHelpers system;
          pkgs = h.pkgs;
          lib = pkgs.lib;
        in
        {
          venesection-build = pkgs.runCommand "venesection-build-check" { } ''
            "${self.packages.${system}.default}/bin/venesection" --version | tee "$TMPDIR/version.txt"
            grep -q "venesection " "$TMPDIR/version.txt"
            "${self.packages.${system}.default}/bin/venesection" --help | grep -q "cache prune"
            mkdir -p "$out"
            cp "$TMPDIR/version.txt" "$out/version.txt"
          '';

          unit-tests = pkgs.stdenvNoCC.mkDerivation {
            pname = "venesection-unit-tests";
            version = "0.1.1";
            src = self;
            nativeBuildInputs = [ h.bloodCc h.nativeClang h.llvm.lld ];
            dontConfigure = true;

            postPatch = h.vendorTomlPatch;

            buildPhase = ''
              export HOME="$TMPDIR/home"
              export BLOOD_CACHE_DIR="$TMPDIR/blood-cache"
              export BLOOD_STD_STORE="${h.bloodSandbox}/share/blood/std-store"
              export BLOOD_CC="${h.bloodCc}/bin/blood-cc"
              export BLOOD_WASM_LD="${h.llvm.lld}/bin/wasm-ld"
              export BLOOD_TOOLCHAIN="local"
              mkdir -p "$HOME" "$BLOOD_CACHE_DIR" "$out"

              "${h.bloodSandbox}/bin/blood" test pkg/conf pkg/nixgen pkg/state | tee "$out/test.log"
            '';
          };

          nixos-module-eval =
            let
              eval = nixpkgs.lib.nixosSystem {
                inherit system;
                modules = [
                  self.nixosModules.default
                  {
                    system.stateVersion = "26.05";
                    boot.loader.grub.enable = false;
                    fileSystems."/" = {
                      device = "none";
                      fsType = "tmpfs";
                    };
                    programs.venesection = {
                      enable = true;
                      autoPrune = {
                        enable = true;
                        interval = "weekly";
                      };
                    };
                  }
                ];
              };
              svc = eval.config.systemd.user.services.venesection-cache-prune;
              tmr = eval.config.systemd.user.timers.venesection-cache-prune;
            in
            assert lib.elem self.packages.${system}.default eval.config.environment.systemPackages;
            assert svc.serviceConfig.ExecStart == "${self.packages.${system}.default}/bin/venesection cache prune";
            assert tmr.timerConfig.OnCalendar == "weekly";
            pkgs.writeText "nixos-module-eval-ok" "ok\n";

          hm-module-eval =
            let
              hmStub = { lib, ... }: {
                options = {
                  home.packages = lib.mkOption {
                    type = lib.types.listOf lib.types.package;
                    default = [ ];
                  };
                  home.sessionVariables = lib.mkOption {
                    type = lib.types.attrsOf lib.types.str;
                    default = { };
                  };
                  xdg.configHome = lib.mkOption {
                    type = lib.types.str;
                    default = "/home/user/.config";
                  };
                  xdg.configFile = lib.mkOption {
                    type = lib.types.attrsOf (lib.types.submodule {
                      options.text = lib.mkOption {
                        type = lib.types.nullOr lib.types.lines;
                        default = null;
                      };
                    });
                    default = { };
                  };
                  systemd.user.services = lib.mkOption {
                    type = lib.types.attrsOf lib.types.attrs;
                    default = { };
                  };
                  systemd.user.timers = lib.mkOption {
                    type = lib.types.attrsOf lib.types.attrs;
                    default = { };
                  };
                };
              };
              eval = lib.evalModules {
                modules = [
                  hmStub
                  { _module.args = { inherit pkgs; }; }
                  self.homeManagerModules.default
                  {
                    programs.venesection = {
                      enable = true;
                      defaultConfig = ''
                        [sandbox]
                        net = true
                      '';
                      autoPrune = {
                        enable = true;
                        interval = "hourly";
                        randomizedDelaySec = "5m";
                        persistent = false;
                      };
                      environment = {
                        stateDir = "/tmp/v-state";
                        cacheDir = "/tmp/v-cache";
                      };
                    };
                  }
                ];
              };
              svc = eval.config.systemd.user.services.venesection-cache-prune;
              tmr = eval.config.systemd.user.timers.venesection-cache-prune;
            in
            assert lib.elem self.packages.${system}.default eval.config.home.packages;
            assert eval.config.home.sessionVariables.VENESECTION_STATE_DIR == "/tmp/v-state";
            assert eval.config.home.sessionVariables.VENESECTION_CACHE_DIR == "/tmp/v-cache";
            assert eval.config.xdg.configFile."venesection/default.conf".text != null;
            assert svc.Service.ExecStart == "${self.packages.${system}.default}/bin/venesection cache prune";
            assert tmr.Timer.OnCalendar == "hourly";
            assert tmr.Timer.RandomizedDelaySec == "5m";
            assert tmr.Timer.Persistent == false;
            pkgs.writeText "hm-module-eval-ok" "ok\n";
        });
    };
}
