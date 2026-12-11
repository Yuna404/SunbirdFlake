{
  description = "Independent NixOS packaging for Sunbird and Discord Phoenix";

  inputs.nixpkgs.url = "tarball+https://releases.nixos.org/nixos/unstable/nixos-27.05pre1133805.c555305170f8/nixexprs.tar.zst";

  outputs =
    { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      packages = import ./nix/packages.nix { inherit pkgs; };
      app = name: {
        type = "app";
        program = "${packages.${name}}/bin/${
          if name == "default" then "sunbird-phoenix" else "sunbird-${name}"
        }";
        meta.description = packages.${name}.meta.description;
      };
    in
    {
      packages.${system} = packages;
      apps.${system} = nixpkgs.lib.genAttrs [
        "default"
        "install"
        "update"
        "rollback"
        "stable"
        "beta"
        "doctor"
        "memory"
      ] app;
      formatter.${system} = pkgs.nixfmt;
      devShells.${system}.default = pkgs.mkShellNoCC {
        packages = [
          packages.default
          packages.doctor
          packages.memory
          pkgs.nixfmt
          pkgs.shellcheck
        ];
      };
      checks.${system} = {
        inherit (packages) default test;
      };
      nixosModules.default = import ./nix/module.nix { inherit self; };
    };
}
