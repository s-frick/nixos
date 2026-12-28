# Pi mit microvm.nix

Der Launcher startet einen flüchtigen NixOS-Gast über QEMU/KVM (x86_64,
2 vCPUs, 3 GiB). Die normale Pi-Installation bleibt unverändert.
Voraussetzungen sind ein les- und schreibbares /dev/kvm und ein
Projektverzeichnis, das UID 1000 im Gast nutzen kann.

Im Flake-Verzeichnis bauen und mit einem temporären Projekt offline prüfen.

```bash
nix build .#pi-microvm
./result/bin/pi-microvm --smoke
./result/bin/pi-microvm /pfad/zum/projekt
```

Der Gast startet eine Shell in /workspace. Dort prüft `pi --version`
die Installation, `pi` öffnet den Agenten und `exit` beendet die VM.
Der Smoke-Test prüft Pi 1.12.0, UID, Loopback als einziges Interface,
fehlende Hostvariable und Nix-Daemon-Socket sowie Dateiaustausch über 9p.

## Entwicklung

Vor dem Wechsel ins Projekt den absoluten Launcher-Pfad festhalten.

```bash
launcher=$(realpath ./result/bin/pi-microvm)
cd /pfad/zum/projekt
nix develop -c "$launcher" --dev-path --network .
```

- Ohne `--network` hat der Gast keine Netzwerkkarte. Das Flag aktiviert
  QEMU User Networking ohne Domainfilter und erlaubt auch Zugriffe auf LAN
  und Hostdienste. Nur mit vertrauenswürdigem Code verwenden.
- `--dev-path` ergänzt den Gast-PATH um aufgelöste /nix/store/.../bin-Pfade.
  Das reicht für eigenständige Tools. Shell-Hooks laufen beim obigen
  Aufruf auf dem Host. Andere Variablen, Compiler-Flags, Daemon-Sockets
  und Profile werden nicht weitergereicht. Keine fremden devShells laden.
- Das Gast-Home ist flüchtig. Host-Tokens, Extensions und Einstellungen
  werden nicht importiert. Für Online-Betrieb im Gast etwa
  `pi auth login openai-codex --no-browser` verwenden. Der OAuth-Flow
  ist ungetestet. Neue Gast-Tokens sind für Code desselben Gastbenutzers
  zugänglich. Ein Credential-Proxy fehlt noch.
- Das gesamte Projekt inklusive .git und lokaler Secrets ist schreibbar.
  Einen bereinigten Projektordner verwenden. Bei Git-Worktrees fehlt ggf.
  das außerhalb liegende Git-Verzeichnis. Der gesamte Nix Store ist
  lesbar und darf keine vertraulichen Inhalte enthalten.
