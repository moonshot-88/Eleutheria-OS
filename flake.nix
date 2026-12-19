{
  description = "EleutheriaOS — hardened NixOS 26.05 flake: liberation from backdoors, spyware and tracking; macOS polish, Windows 10 ergonomics, deep OpSec";

  # --------------------------------------------------------------------
  # Inputs. `nix flake lock` pins every one of these into flake.lock on
  # the first build, which makes the tree fully reproducible afterwards.
  # --------------------------------------------------------------------
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

    home-manager = {
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # UEFI Secure Boot (signed UKIs) for NixOS. Pinned by flake.lock.
    lanzaboote = {
      url = "github:nix-community/lanzaboote";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Ephemeral-root bind mounts. The module is imported for every host
    # (so `environment.persistence` always exists); storage.nix activates
    # it only when aegis.storage.impermanence = true.
    impermanence.url = "github:nix-community/impermanence";
  };

  outputs =
    inputs@{
      self,
      nixpkgs,
      home-manager,
      lanzaboote,
      impermanence,
    }:
    let
      system = "x86_64-linux";
      lib = nixpkgs.lib;

      # Shared module list for every host that carries a full desktop.
      commonModules = [
        ./modules/system/options.nix
        ./modules/system/storage.nix
        ./modules/security/kernel-hardening.nix
        ./modules/security/network-opsec.nix
        ./modules/security/sandboxing.nix
        ./modules/security/anti-tracking.nix
        ./modules/security/compartments.nix
        ./modules/desktop/hyprland.nix
        ./modules/desktop/menubar-and-dock.nix
        ./modules/desktop/apps-and-theming.nix
        ./modules/desktop/file-manager.nix
        ./modules/desktop/aegisd.nix
        ./modules/desktop/experience.nix
        ./modules/desktop/utilities.nix
        ./modules/desktop/shell-layout.nix
        ./modules/boot/splash.nix
        ./modules/performance
        ./modules/compat/windows-apps.nix
        home-manager.nixosModules.home-manager
        # Imported for every host so `environment.persistence` always
        # exists; storage.nix only *activates* it when
        # aegis.storage.impermanence = true.
        impermanence.nixosModules.impermanence
        {
          # Enabled by default for every full desktop host, including the live
          # ISO and QEMU VM. Individual hosts can still override this option.
          eleutheria.desktop.fileManager.enable = lib.mkDefault true;
          eleutheria.boot.splash.enable = lib.mkDefault true;
          eleutheria.boot.preflight.enable = lib.mkDefault true;
          home-manager.useGlobalPkgs = true;
          home-manager.useUserPackages = true;
          home-manager.backupFileExtension = "hm-backup";
          # Give HM modules access to flake inputs (e.g. for extensions).
          home-manager.extraSpecialArgs = { inherit inputs; };
        }
      ];

      mkHost =
        {
          hostModule,
          extraModules ? [ ],
        }:
        lib.nixosSystem {
          inherit system;
          specialArgs = { inherit inputs; };
          modules = commonModules ++ [ hostModule ] ++ extraModules;
        };
    in
    {
      nixosConfigurations = {
        # Bare-metal dual-boot workstation (sits on its own NVMe drive,
        # systemd-boot + Lanzaboote Secure Boot, Windows untouched).
        aegis-desktop = mkHost {
          hostModule = ./hosts/aegis-desktop;
          extraModules = [
            lanzaboote.nixosModules.lanzaboote
          ];
        };

        # QEMU/KVM test target with VirtIO graphics and SPICE clipboard.
        aegis-vm = mkHost {
          hostModule = ./hosts/aegis-vm;
        };

        # Bootable live ISO pre-loaded with the full desktop + OpSec kit.
        aegis-iso = mkHost {
          hostModule = ./hosts/aegis-iso;
          extraModules = [
            "${nixpkgs}/nixos/modules/installer/cd-dvd/installation-cd-base.nix"
          ];
        };
      };

      # Convenience flake outputs so users can run:
      #   nix build .#iso          -> bootable ISO image
      #   nix run   .#vm           -> throwaway QEMU VM of aegis-vm
      packages.${system} = {
        iso = self.nixosConfigurations.aegis-iso.config.system.build.isoImage;
        vm = self.nixosConfigurations.aegis-vm.config.system.build.vm;
        default = self.nixosConfigurations.aegis-iso.config.system.build.isoImage;
      };

      # `nix flake check` evaluates every configuration — cheap CI gate.
      checks.${system} = {
        desktop-toplevel = self.nixosConfigurations.aegis-desktop.config.system.build.toplevel;
        vm-toplevel = self.nixosConfigurations.aegis-vm.config.system.build.toplevel;
      };

      formatter.${system} = nixpkgs.legacyPackages.${system}.nixfmt;
    };
}
