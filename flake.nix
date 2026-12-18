{
  description = "Sandia Dakota 7.x (optimization & UQ toolkit)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{ flake-parts, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];

      flake.overlays.default = final: prev: {
        dakota = final.callPackage ./dakota.nix { };
      };

      perSystem =
        { pkgs, self', ... }:
        let
          dakota = pkgs.callPackage ./dakota.nix { };
        in
        {
          packages = {
            inherit dakota;
            default = dakota;
          };

          apps.default = {
            type = "app";
            program = "${dakota}/bin/dakota";
          };

          devShells.default = pkgs.mkShell {
            packages = [
              dakota
              dakota.passthru.python
              pkgs.mpi
            ];
            shellHook = ''
              export PYTHONPATH="${dakota}/share/dakota/Python''${PYTHONPATH:+:$PYTHONPATH}"
            '';
          };

          checks.dakota-version = pkgs.runCommand "dakota-version" { } ''
            ${self'.packages.dakota}/bin/dakota -version | tee $out
          '';
        };
    };
}
