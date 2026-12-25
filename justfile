os := `. /etc/os-release; echo $ID`
hostname := `hostname`
# hosts/wsl setzt keinen hostName, dort gilt der NixOS-Default "nixos"
host := if hostname == "nixos" { "wsl" } else { hostname }

_default:
    @just --list

# Bauen und sofort aktivieren (Ubuntu: Home-Manager)
switch:
    {{ if os == "nixos" { "sudo nixos-rebuild switch --flake .#" + host } else { "home-manager switch --flake .#sebi@ubuntu" } }}

# Bauen, erst ab nächstem Boot aktiv (nur NixOS)
boot:
    {{ if os == "nixos" { "sudo nixos-rebuild boot --flake .#" + host } else { error("boot gibt es nur auf NixOS, hier: just switch") } }}
