# bog11.cloud veröffentlichen

## Ablauf

1. Im Pull Request prüft GitHub Actions die Angular-Tests, 80 Spielverläufe und zusätzliche Tests für kurze Sprünge, Gegner und Levelwechsel, die Veröffentlichung in einem temporären Git-Repository und den Produktionsbuild.
2. Nach dem Merge in `main` wiederholt Actions die Prüfungen. Ein separater Job mit Schreibrecht für den Repository-Inhalt veröffentlicht ausschließlich den Build aus `dist/bog11-cloud/browser` auf `site-dist`. Dieser Zweig wird automatisch verwaltet. Auch direkte Pushes nach `main` lösen den Ablauf aus. Für verbindliche Reviews die Branch-Regeln in GitHub aktivieren.
3. Der VPS fragt GitHub alle zwei Minuten ab. Nur wenn die in `revision.txt` angegebene Revision zur Spitze von `main` passt, übernimmt er eine neue Version. Der Dienst verarbeitet normale Dateien aus dem öffentlichen Repository, führt keine Build-Skripte aus und braucht weder Docker-Zugriff noch einen GitHub- oder SSH-Schlüssel.
4. Nginx liest die Dateien über einen schreibgeschützten Mount. Der Dienst tauscht den relativen Link `www/html` atomar aus. Er prüft die Revision, die Startseite und die ausgelieferte Datei unter `/santa/` per HTTPS. Bei einem Fehler stellt er die vorherige Version wieder her und sperrt den fehlgeschlagenen Build lokal.

Der Branch `site-dist` enthält die vollständige öffentliche Website. Änderungen an Docker, Traefik, Nginx und dem VPS-Dienst brauchen weiterhin einen separaten Administrationsschritt. Ein grüner GitHub-Lauf bestätigt den Build. Den Live-Stand zeigt [revision.txt](https://bog11.cloud/revision.txt).

## Einmalige Einrichtung auf dem VPS

Voraussetzungen sind Linux mit systemd, Bash, git, Docker Compose v2, curl, tar, flock und runuser. Der bestehende Container muss als Compose-Projekt und Dienst `bog11-landing-page` mit der geprüften `docker-compose.yml` laufen. Das lokale Image muss dem laufenden Container entsprechen. Der VPS muss seine eigene HTTPS-Adresse erreichen.

Zuerst den PR prüfen, mergen und auf einen erfolgreichen `publish`-Job warten. Danach im geprüften Checkout auf dem VPS ausführen. Die Datei kann auch einzeln mit festem Commit heruntergeladen werden.

```bash
sudo bash deploy/landing.sh check
sudo bash deploy/landing.sh install
```

Der erste Aufruf liest nur die Docker-Metadaten und prüft die Compose-Datei. Der zweite legt das Systemkonto `bog11-publish`, den gleichnamigen Dienst und Timer, `/usr/local/sbin/bog11-publish` und `/var/lib/bog11-publish` an. Das Skript findet das Compose-Verzeichnis anhand der Container-Labels. Es legt dort die lokale Datei `docker-compose.override.yml` an und erstellt ausschließlich den Landingpage-Container mit dem vorhandenen Image neu. Kurzzeitig kann die Landingpage dabei ausfallen. Vorhandene Overrides oder abweichende Konfigurationen führen zum Abbruch. Den lokalen Override nicht committen.

Die Ausgabe muss mit `Ready: https://bog11.cloud/santa/` enden. Bei einem fehlgeschlagenen ersten Live-Test stellt das Skript die alte Compose-Konfiguration wieder her. Ein unverändertes Skript lässt sich nach einer Korrektur erneut mit `install` aufrufen.

## Prüfen und wiederherstellen

```bash
systemctl list-timers bog11-publish.timer
sudo journalctl -u bog11-publish.service -n 40 --no-pager
curl -fsS https://bog11.cloud/revision.txt
sudo systemctl start bog11-publish.service
```

Bei einer gesperrten Version den Fehler beheben und einen neuen Build auf `main` starten. Ein erneuter Lauf über *Actions → Landing page → Run workflow* erzeugt auch beim selben Quellstand einen neuen Build-Commit. Bei inhaltlichen Fehlern den verursachenden Commit per Pull Request zurücknehmen.

Um den vor der Einrichtung verwendeten Betrieb wiederherzustellen, im laufenden Compose-Projekt `sudo /usr/local/sbin/bog11-publish rollback` aufrufen. Das stoppt den Timer und den Dienst, entfernt den unveränderten verwalteten Override und startet die Landingpage aus dem lokalen Image ohne den Mount. Benutzer, Unit-Dateien und lokale Builds bleiben für die Diagnose erhalten.
