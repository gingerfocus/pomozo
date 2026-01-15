{
  description = "fish game";

  inputs = {
    nixpkgs.url = "nixpkgs-unstable"; # use the system nixpkgs if not locked
  };

  outputs = {
    self,
    nixpkgs,
  }: let
    lib = nixpkgs.lib;
    systems = ["aarch64-linux" "x86_64-linux"];
    eachSystem = f:
      lib.foldAttrs lib.mergeAttrs {}
      (map (s: lib.mapAttrs (_: v: {${s} = v;}) (f s)) systems);
  in
    eachSystem (system: let
      pkgs = import nixpkgs { inherit system; };
    in {
      packages = rec {
        default = pomozo;
        pomozo = pkgs.stdenv.mkDerivation {
          pname = "pomozo";
          version = "0.1.0";

          src = ./.;

          buildInputs = with pkgs; [alsa-lib];

          nativeBuildInputs = with pkgs; [zig.hook];
          zigBuildFlags = [ "--system" "${ pkgs.callPackage ./build.zig.zon.nix { } }" ];

          # buildPhase = ''
          #   mkdir -p $out/build/global-cache/p
          #   ln -s ${pkgs.callPackage ./build.zig.zon.nix {}} $out/build/global-cache/p
          #   ${pkgs.zig}/bin/zig build --prefix $out --cache-dir /build/zig-cache --global-cache-dir /build/global-cache -Doptimize=ReleaseSafe
          # '';
        };
      };

      devShells.default = pkgs.mkShell {
        # inputsFrom = with self.packages."${system}"; [ pomozo ];

        packages = with pkgs; [zig zls gdb alsa-lib strace zon2nix];
      };
    });
}
