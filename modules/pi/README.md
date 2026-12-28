# Pi unter Home Manager

Der Commit von sadjow/pi-nix in flake.nix liefert Pi 1.12.0. Bei einem
Update auch die Versionsprüfung in default.nix und smoke.sh anpassen.
pi-web-access 0.49.0 wird separat mit npm-Lockfile und Nix-Hash gebaut.

Nach der Home-Manager-Aktivierung einmal im Terminal anmelden.

    pi auth login openai-codex
    pi

Unter /model ein openai-codex-Modell wählen. Die Einstellungen bleiben
beschreibbar. Bei der Aktivierung werden shellPath und +codemode gesetzt.
OAuth-Daten bleiben im Benutzerverzeichnis. MCP-Server mit
`pi mcp add` registrieren und mit `/mcp` prüfen. Standardmäßig ist
kein Server vorkonfiguriert. pi-web-access läuft auf dem Host und kann
Suchanfragen an externe Anbieter übermitteln.

Für einzelne Projekte eine .tmux-layout mit diesen Zeilen verwenden,
um über Agentflow Pi statt Claude zu starten.

    agent pi
    edit nvim
    shell

## Grenzen

Pi im Projektverzeichnis starten. Bash erhält dieses Verzeichnis
schreibbar, /nix/store lesbar und ein leeres Home. Die Shell hat kein
Netzwerk, keinen SSH-Agent und keinen Nix-Daemon. Push, Downloads und
Nix-Builds mit Daemon daher im normalen Terminal ausführen. Aus einer
devShell werden PATH-Einträge im Nix Store übernommen. Andere Variablen
werden verworfen. Git-Worktrees mit externem Git-Verzeichnis benötigen
für Git-Befehle das Host-Terminal.

Bubblewrap schützt nur die konfigurierte Shell. Pi, Dateiwerkzeuge,
MCP-Server und Extensions laufen auf dem Host. Projektkonfiguration kann
die Shell überschreiben. Nur vertrauenswürdige Projekte freigeben.
Der Guard erkennt typische Befehle und Pfade. Er kann beliebigen Code
und indirekte Zugriffe nicht zuverlässig klassifizieren. Auch bei
maskierten .env-Dateien im Projektstamm können andere Projektdateien
Secrets enthalten. Keine fremden Projekte mit sensiblen Daten öffnen.

## Test ohne Aktivierung

    generation=$(nix build --no-link --print-out-paths .#nixosConfigurations.silverback.config.home-manager.users.sebi.home.activationPackage)
    bash modules/pi/smoke.sh "$generation"
