{
  description = "Venesection — pure-Blood reproducible rootless Linux FHS workspaces";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f system);
    in
    {
      devShells = forAllSystems (system:
        let
          pkgs = import nixpkgs { inherit system; };
          llvm = pkgs.llvmPackages_21;
          nativeClang = llvm.clangUseLLVM;

          bloodVersion = "0.0.23";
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
        in
        {
          default = pkgs.mkShellNoCC {
            packages = [
              bloodPkg
              bloodCc
              nativeClang
              llvm.lld
              pkgs.nix
              pkgs.git
              pkgs.gnutar
              pkgs.gzip
            ];

            shellHook = ''
              _blood_std_cache="''${XDG_CACHE_HOME:-$HOME/.cache}/blood/std-store-${bloodVersion}"
              if [ ! -s "$_blood_std_cache/sysroot.k2" ]; then
                _blood_std_parent="$(dirname "$_blood_std_cache")"
                mkdir -p "$_blood_std_parent"
                _blood_std_tmp="$(mktemp -d "$_blood_std_parent/.std-store-${bloodVersion}.XXXXXX")"
                if tar -xzf "${bloodTarball}" -C "$_blood_std_tmp" --strip-components=1 std-store && [ -s "$_blood_std_tmp/sysroot.k2" ]; then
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
              export BLOOD_CC="${bloodCc}/bin/blood-cc"
              export BLOOD_WASM_LD="${llvm.lld}/bin/wasm-ld"
              export BLOOD_TOOLCHAIN="local"
              unset _blood_std_cache
            '';
          };
        });
    };
}
