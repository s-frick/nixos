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
fehlende Hostvariable und Nix-Daemon-Socket sowie Dateiaustausch über den Projektmount.

## Entwicklung

Vor dem Wechsel ins Projekt den absoluten Launcher-Pfad festhalten.

```bash
launcher=$(realpath ./result/bin/pi-microvm)
cd /pfad/zum/projekt
nix develop -c "$launcher" --dev-path --codex .
```

- Standardmäßig hat der Gast keine Netzwerkkarte. `--network` aktiviert
  QEMU User Networking ohne Domainfilter und erlaubt auch Zugriffe auf LAN
  und Hostdienste. Nur mit vertrauenswürdigem Code verwenden.
- `--dev-path` ergänzt den Gast-PATH um aufgelöste /nix/store/.../bin-Pfade.
  Das reicht für eigenständige Tools. Shell-Hooks laufen beim obigen
  Aufruf auf dem Host. Andere Variablen, Compiler-Flags, Daemon-Sockets
  und Profile werden nicht weitergereicht. Keine fremden devShells laden.
- Das Gast-Home ist flüchtig. Host-Tokens, Extensions und Einstellungen
  werden nicht importiert. Für Codex den unten beschriebenen Proxy nutzen.
- Das gesamte Projekt inklusive .git und lokaler Secrets ist schreibbar.
  Einen bereinigten Projektordner verwenden. Bei Git-Worktrees fehlt ggf.
  das außerhalb liegende Git-Verzeichnis. Der gesamte Nix Store ist
  lesbar und darf keine vertraulichen Inhalte enthalten.

## VirtioFS und Vergleich mit 9p

Der Standard in diesem Branch nutzt zwei lokale virtiofsd-Prozesse im
Namespace-Modus, ohne sudo. Jeder Start verwendet ein eigenes temporäres
Socket-Verzeichnis außerhalb des Projekts. Das Projekt nutzt den Cache-Modus
`auto`, der schreibgeschützte Store `always`. Bei gleichzeitigen Änderungen
vom Host kann die VM kurzzeitig alte Dateiinhalte sehen. Für den getesteten
Host gelten UID 1000 und GID 100. Rootless User Namespaces sind erforderlich.
Falls sie fehlen, explizit den 9p-Launcher wählen.

| Flake-Paket | Projekt | Store |
|---|---|---|
| pi-microvm | VirtioFS | VirtioFS |
| pi-microvm-workspace | VirtioFS | 9p |
| pi-microvm-9p | 9p | 9p |

Aus dem Flake-Verzeichnis mit Git, Python 3 und einer Nix-Toolchain
(cargo, rustc und cc in Store-bin-Verzeichnissen im PATH) ausführen.

```bash
for package in pi-microvm-9p pi-microvm-workspace pi-microvm; do
  out=$(nix build --no-link --print-out-paths ".#$package") || exit 1
  echo "$package"
  bash modules/pi/microvm/benchmark.sh "$out/bin/pi-microvm" || exit 1
done
```

Jede Variante erhält ein temporäres Git-Repo mit 300 Rust-Modulen.
Pi führt offline in derselben VM zwei Runden aus. Die Messung umfasst
je 100 Bash-Aufrufe, 10 grep-Suchen, 20 Schreib-/Editier-/Lesezyklen,
5 Git-Status/Diff-Paare und einen Cargo-Test. Der zweite Cargo-Test
verwendet unveränderte Quellen und bereits gebaute Artefakte. Die Zeit
für Boot, Shutdown und Modellaufrufe geht nicht in die Messung ein.
Der Host-Dateicache wird zwischen den Tests nicht geleert.

## Mehrere Agents in einem Gast

Ein primäres Git-Checkout mit eigenem .git-Verzeichnis und mindestens einem
Commit mounten. Ein externer verlinkter Worktree allein reicht nicht aus.
Host und Gast benötigen Git ab 2.48. Beim Anlegen mit --relative-paths
aktiviert Git die Repository-Erweiterung worktreeRelativePaths. Ältere
Git-Clients können dieses Repository anschließend nicht mehr öffnen.

Im Gast zwei unabhängige Pi-Prozesse starten und einen davon anzeigen.

```bash
pi-agent start api
pi-agent start tests
pi-agent list
pi-agent attach api
```

Mit Ctrl-g, dann d zur Gast-Shell zurückkehren. Beide Agents laufen weiter.
Mit `pi-agent attach tests` wechseln. Die Tastenkombination gilt im Gast,
der Host behält seinen eigenen tmux-Prefix. Die VM in einem Host-tmux-Fenster
laufen lassen, wenn das äußere Terminal geschlossen werden soll.

- `start api` erstellt den Branch pi/api vom aktuellen Commit des
  Haupt-Checkouts. Optional beim ersten Start einen anderen Startpunkt
  angeben, etwa `pi-agent start api main`. Uncommittete Dateien und
  .env-Dateien des Haupt-Checkouts werden nicht kopiert.
- Jeder Agent arbeitet in /workspace/.pi-worktrees/NAME. Build-Ausgaben
  wie target/ liegen im jeweiligen Worktree. XDG_CACHE_HOME zeigt auf
  /workspace/.pi-worktrees/.cache/NAME. Tools mit eigenen Cache-Pfaden
  können weiterhin Ressourcen teilen.
- Nach dem Beenden von Pi kann derselbe Name erneut gestartet werden.
  Worktrees, Branches und Cache bleiben auch nach dem Herunterfahren
  bestehen. Die Gast-Shell mit exit zu beenden stoppt alle Agents.
  Chatverlauf wird nicht gespeichert. Die VM bleibt standardmäßig offline.
- Vor dem Aufräumen Pi beenden, Änderungen sichern und aus dem Haupt-Checkout
  etwa `git worktree remove .pi-worktrees/api` ausführen. Branch und Cache
  bleiben dabei erhalten.
- Alle Agents teilen Gastbenutzer, Git-Objekte, Refs, Home, Ports und
  Netzwerk. Sie können auch in andere Worktrees schreiben. Für getrennte
  Vertrauensbereiche separate VMs mit getrennten Klonen verwenden.

Integrationstest mit temporärem Repository und zwei VM-Starts aus dem
Flake-Verzeichnis nach `nix build .#pi-microvm` ausführen.

```bash
bash modules/pi/microvm/agents-test.sh ./result/bin/pi-microvm
```

## Codex mit Host-Anmeldung

Im Haupt-Checkout des vertrauenswürdigen Projekts den absoluten Launcher
verwenden. Vorher im Flake-Verzeichnis bauen und den Login prüfen.

```bash
nix build .#pi-microvm
launcher=$(realpath ./result/bin/pi-microvm)
pi auth check --provider openai-codex --no-refresh
# Bei fehlendem Login einmal auf dem Host: pi auth login openai-codex
"$launcher" --codex /pfad/zum/projekt
```

Im Gast startet `pi` mit openai-codex/gpt-6-sol. Weitere Codex-Modelle
sind unter /model auswählbar. Auch `pi-agent start api` nutzt den Proxy.

- `--codex` aktiviert QEMU User Networking mit restrict=on, IPv6 aus
  und einem einzigen guestfwd für 10.0.2.100:8080. Auf dem Host wird
  kein Port geöffnet. Der Modus schließt `--network` aus.
- Der Gast verwendet für Pi 1.12.0 einen lokalen Platzhalter und SSE.
  Der Host startet pro Verbindung einen Python-Prozess. Dieser akzeptiert
  POST /codex/responses mit stream=true, store=false und maximal 32 MiB
  komprimiert und entpackt. Er ruft Pi zum Auflösen und ggf. Erneuern
  der OAuth-Anmeldung auf, setzt eigene Auth-Header und spricht über TLS
  ausschließlich mit chatgpt.com/backend-api/codex/responses.
- Alle Prozesse im Gast können über diesen Zugang Daten an OpenAI
  senden und das Kontingent verbrauchen. Es gibt keine Freigabe pro
  Anfrage oder Agent. Nur für vertrauenswürdige Projekte aktivieren.
  Andere Provider, direkte Seitenabrufe und allgemeine Downloads werden damit
  nicht freigeschaltet. Eine echte Anmeldung im Gast ist unnötig.
- Keine Modellkosten für den Test. `--codex --smoke` verwendet einen
  separaten Launcher mit lokaler Antwort und ohne Host-Anmeldung. Der
  Test prüft zwei parallele Pi-Anfragen, einen gesperrten Pfad und
  die fehlende Standardroute. Er prüft außerdem alle neun Skill-Dateien,
  den Agentflow-Kanal und eine simulierte Websuche über die echte
  Pi-Erweiterung. Die Unit-Tests ersetzen HTTPS und Login
  durch Testobjekte. Ein erfolgreicher Test bestätigt keinen Live-Login.

```bash
./result/bin/pi-microvm --codex --smoke
python3.14 -B modules/pi/microvm/test_codex.py
```

## Websuche, Skills und Agentflow

- Offline wird keine Web-Erweiterung geladen.
- Mit `--codex` nutzt `web_search` in pi-web-access 0.49.0 den vorhandenen
  Codex-Proxy. Suchbegriffe gehen an OpenAI. Die VM erhält keinen direkten
  Webzugriff. `fetch_content` und `source_check` sind deaktiviert.
- Mit `--network` läuft die Web-Erweiterung mit ihren Standardeinstellungen.
  Dabei sind externe Suchanbieter und direkte Seitenabrufe möglich. Der
  Codex-Proxy ist in diesem Modus aus.
- Alle Profile bekommen dieselben acht gepinnten Matt-Pocock-Skills wie
  Home Manager sowie den Ponytail-Skill. Die Dateien stammen aus dem
  Nix Store. Persönliche Skills, Claude-Hooks und andere Host-Konfigurationen
  werden nicht importiert.
- Den Launcher in einem Host-tmux-Fenster starten. Wenn
  `~/.local/scripts/agent-hook` installiert ist, erhält dieses Fenster
  den zusammengefassten Status aller Pi-Prozesse des Gasts. Der erste
  laufende Auftrag setzt ●. Erst wenn alle fertig sind, meldet der
  Host ✓ und benachrichtigt bei inaktivem Fenster. Rasch aufeinanderfolgende
  Meldungen werden gedrosselt. Das Beenden der VM löscht den Status.
- Ein separater VirtIO-Port sendet ausschließlich Statusmeldungen der
  Gast-Erweiterung. Der Monitor akzeptiert nur numerische Prozess-IDs und
  drei definierte Ereignisse. Weder tmux-Socket noch Host-Home sind
  dafür eingebunden. Der Gast kann diesen Status beeinflussen. Bei einem
  abrupt beendeten Agent kann er bis zum VM-Ende veraltet bleiben.
