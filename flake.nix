{
  description = "Write NIFs in Blood";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
    blood-nix = {
      url = "github:grisetio/blood-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { nixpkgs, flake-utils, blood-nix, ... }:
    flake-utils.lib.eachSystem [ "x86_64-linux" "aarch64-linux" "aarch64-darwin" ] (system:
      let
        pkgs = nixpkgs.legacyPackages.${system};
        beam = pkgs.beamMinimal29Packages;

        # The version that workspace.blood pins (`just update-blood`).
        blood = blood-nix.lib.${system}.selectBlood { src = ./.; };

        basePackages = with pkgs; [
          git
          just
          curl
          nixpkgs-fmt
          beam.erlang
          beam.elixir_1_20

          blood
        ];

        devPackages = [
          beam.elixir-ls
        ];

        env = {
          LANG = "C.UTF-8";
          BLOODLET_CLANG = "${pkgs.clang}/bin/clang";
        };

        # Mix and Hex keep their archives and caches in the repository, so
        # they match this shell's Elixir and OTP. `just deps` installs them.
        shellHook = ''
          export MIX_HOME="$PWD/.nix-mix"
          export HEX_HOME="$PWD/.nix-hex"
          export PATH="$MIX_HOME/bin:$MIX_HOME/escripts:$PATH"
        '';

      in
      {
        packages = { inherit blood; };

        devShells = {

          ci = pkgs.mkShell {
            packages = basePackages;
            inherit env shellHook;
          };

          default = pkgs.mkShell {
            packages = basePackages ++ devPackages
              ++ pkgs.lib.optionals pkgs.stdenv.hostPlatform.isLinux
              (with pkgs; [ inotify-tools libnotify ])
              ++ pkgs.lib.optionals pkgs.stdenv.hostPlatform.isDarwin [ pkgs.terminal-notifier ];

            inherit env shellHook;
          };

        };
      });
}
