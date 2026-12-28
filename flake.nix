{
  description = "Multi-host NixOS + Home-Manager (one user)";

  inputs = {
    microvm = {
      url = "github:microvm-nix/microvm.nix/2439516f8a0021296b2ffc10d5cd67f984263ae8";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    pi-nix = {
      url = "github:sadjow/pi-nix/689c2a67743baa32e2d670437ee21244799bc9fa"; # 1.12.0
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

    nixos-wsl.url = "github:nix-community/NixOS-WSL/main";

    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    mangowc = {
      url = "github:DreamMaoMao/mangowc";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    dankMaterialShell = {
      url = "github:AvengeMedia/DankMaterialShell/stable";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # DMS greeter moved out of DankMaterialShell into its own repo
    dank-greeter = {
      url = "github:AvengeMedia/dank-greeter";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    forgejo-mcp-src = {
      url = "git+https://codeberg.org/goern/forgejo-mcp";
      flake = false;
    };

    impermanence.url = "github:nix-community/impermanence";

    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    { self, nixpkgs, nixos-wsl, home-manager, ... }@inputs:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      mkHost = name: extra: nixpkgs.lib.nixosSystem {
        inherit system;
        specialArgs = { inherit inputs; };
        modules = extra ++ [
          ./hosts/${name}/configuration.nix
          ./modules/common
          { system.autoUpgrade.flake = "github:s-frick/nixos#${name}"; }
        ];
      };
    in
    {
      nixosConfigurations = {
        fuji = mkHost "fuji" [ ./hosts/fuji/hardware.nix ];
        silverback = mkHost "silverback" [ ./hosts/silverback/hardware.nix ];
        wsl = mkHost "wsl" [ nixos-wsl.nixosModules.default ];
      };
      # Standalone Home-Manager (Nix Package Manager auf Ubuntu/WSL, kein NixOS)
      homeConfigurations."sebi@ubuntu" = home-manager.lib.homeManagerConfiguration {
        pkgs = import nixpkgs {
          inherit system;
          config.allowUnfree = true;
        };
        extraSpecialArgs = { inherit inputs; };
        modules = [
          ./hosts/ubuntu/home.nix
        ];
      };

      packages.${system} = {
        pi = inputs.pi-nix.packages.${system}.default;
        pi-microvm-workspace = import ./modules/pi/microvm { inherit pkgs inputs system; workspaceFS = true; };
        pi-microvm = import ./modules/pi/microvm { inherit pkgs inputs system; workspaceFS = true; storeFS = true; };
        pi-microvm-9p = import ./modules/pi/microvm { inherit pkgs inputs system; };
        pi-web = import ./modules/pi/web.nix { inherit pkgs; };
        pi-shell = import ./modules/pi/shell.nix { inherit pkgs; };
        # === Add custom build target ===
        buildAll =
          let
            systems = builtins.attrValues self.nixosConfigurations;
            toplevels = map (cfg: cfg.config.system.build.toplevel) systems;
          in
          pkgs.runCommand "build-all"
            {
              buildInputs = toplevels;
            }
            ''
              mkdir -p $out
            '';
      };
    };
}
