{
  description = "hypr-seam: Hyprland plugin for seamless tiled-window corners";

  inputs.nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAll = nixpkgs.lib.genAttrs systems;

      # Built with mkHyprlandPlugin against the given Hyprland. Hyprland refuses
      # a plugin built against a different commit, so the compositor you run
      # and the one passed here must be the same package.
      mkSeam = pkgs: hyprland: pkgs.hyprlandPlugins.mkHyprlandPlugin {
        pluginName = "hypr-seam";
        version = "0.1";
        inherit hyprland;

        src = pkgs.lib.fileset.toSource {
          root = ./.;
          fileset = pkgs.lib.fileset.unions [ ./meson.build ./src ];
        };

        nativeBuildInputs = with pkgs; [ meson ninja ];
        buildInputs = [ pkgs.pixman ];

        # meson.build sets install: false (hyprpm copies the .so itself).
        installPhase = ''
          runHook preInstall
          install -Dm755 libhypr-seam.so $out/lib/libhypr-seam.so
          runHook postInstall
        '';

        meta = {
          description = "Per-corner window rounding with a book-seam adjacency flag";
          homepage = "https://github.com/misaid/hypr-seam";
          license = pkgs.lib.licenses.gpl3Only;
          platforms = pkgs.lib.platforms.linux;
        };
      };
    in
    {
      packages = forAll (system:
        let pkgs = nixpkgs.legacyPackages.${system}; in rec {
          hypr-seam = mkSeam pkgs pkgs.hyprland;
          default = hypr-seam;
        });

      # CI: fails when the plugin stops compiling against nixpkgs' Hyprland.
      checks = forAll (system: { build = self.packages.${system}.default; });

      # pkgs.hyprlandPlugins.hypr-seam
      overlays.default = final: prev: {
        hyprlandPlugins = prev.hyprlandPlugins // {
          hypr-seam = mkSeam final final.hyprland;
        };
      };

      # NixOS: `programs.hypr-seam.enable = true;` builds the plugin against
      # programs.hyprland.package and loads it into every Hyprland session.
      nixosModules.default = { config, lib, pkgs, ... }:
        let cfg = config.programs.hypr-seam; in
        {
          options.programs.hypr-seam = {
            enable = lib.mkEnableOption "the hypr-seam Hyprland plugin";

            package = lib.mkOption {
              type = lib.types.package;
              default = mkSeam pkgs config.programs.hyprland.package;
              defaultText = lib.literalMD "hypr-seam built against `programs.hyprland.package`";
              description = "The hypr-seam plugin package.";
            };

            autoLoad = lib.mkOption {
              type = lib.types.bool;
              default = true;
              description = ''
                Load the plugin when the graphical session starts and reload
                the config afterwards, so plugin:seam:* keys set in the config
                are applied. Turn off to load it yourself with
                `hyprctl plugin load ''${config.programs.hypr-seam.package}/lib/libhypr-seam.so`.
              '';
            };
          };

          config = lib.mkIf cfg.enable {
            environment.systemPackages = [ cfg.package ];

            systemd.user.services.hypr-seam = lib.mkIf cfg.autoLoad {
              description = "Load the hypr-seam Hyprland plugin";
              wantedBy = [ "graphical-session.target" ];
              after = [ "graphical-session.target" ];
              serviceConfig = {
                Type = "oneshot";
                RemainAfterExit = true;
                ExecStart = pkgs.writeShellScript "hypr-seam-load" ''
                  export PATH=${lib.makeBinPath [ config.programs.hyprland.package pkgs.coreutils pkgs.gnugrep ]}
                  # The user manager may not carry the instance signature; use the newest one.
                  if [ -z "''${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
                    sig=$(ls -t "$XDG_RUNTIME_DIR/hypr" 2>/dev/null | head -n1)
                    [ -n "$sig" ] || { echo "no running Hyprland instance" >&2; exit 1; }
                    export HYPRLAND_INSTANCE_SIGNATURE="$sig"
                  fi
                  hyprctl plugin list | grep -q 'hypr-seam' \
                    || hyprctl plugin load ${cfg.package}/lib/libhypr-seam.so
                  hyprctl reload
                '';
              };
            };
          };
        };

      devShells = forAll (system:
        let pkgs = nixpkgs.legacyPackages.${system}; in {
          default = pkgs.mkShell {
            inputsFrom = [ self.packages.${system}.default ];
            packages = [ pkgs.gdb ];
          };
        });
    };
}
