# Minimalprofil für nicht vertrauenswürdige Sitzungen · M0

**Status:** Additiver Implementierungsvorschlag, wartet auf CI und Review.
**Umfang:** Host-Capability-Richtlinie. Contract 12.0, GC-Vertrag und Production-
Darstellung von Werten bleiben unverändert.

## API

Für nicht vertrauenswürdigen Quelltext verwenden Sie Environment::untrusted().
Standardmäßig werden alle registrierten und exakten Host-Capabilities,
Prozessstart, Datei-Lese-/Schreibzugriffe sowie TCP-Verbindungen und TCP-Listen
verweigert.

Dies ist eine Sitzungsrichtlinie, keine OS-Sandbox: Der einbettende Prozess behält
die Rechte seines Benutzers. Feindartiger Code benötigt zusätzlich OS-Isolation
sowie CPU-/RAM-Grenzen.

Environment::untrusted_tcp(allowed_processes) bleibt erhalten und erlaubt nur die
exakt übergebenen Prozessnamen.

## Ressourcenlimits

Nach dem Laden vertrauenswürdiger Core-Bibliotheken rufen Sie separat auf:

    environment.activate_untrusted_runtime_limits();

Bestehende Grenzen: +100.000 cons-Allokationen, 500.000 Evaluator-Dispatches,
4.096 Bit für exakte numerische Ergebnisse und 256 Transcript-Zeilen. Dies sind
Implementierungskonstanten, keine gemessenen Obergrenzen für RSS, Zeit oder Energie;
sie ersetzen keine OS-seitigen Quoten.

## Kosten

Der Konstruktor nutzt bestehende Allowlist-Felder. Er fügt keine Metadaten pro Value,
keine GC-Arbeit und keine Prüfungen für vertrauenswürdige Sitzungen hinzu. Die
Prüfung läuft an der bestehenden Host-Capability-Dispatch-Grenze.

In crates/sens und crates/sens-host ist deny(unsafe_op_in_unsafe_fn) aktiviert: Unsafe-Operationen innerhalb von unsafe fn müssen in expliziten unsafe-Blöcken stehen. Dies ist ein Compile-Time-Lint ohne Runtime-Overhead und beweist nicht die Korrektheit der Blöcke.
von unsafe fn müssen in expliziten unsafe-Blöcken stehen. Dies ist ein Compile-Time-
Lint ohne Runtime-Overhead und beweist nicht die Korrektheit der Blöcke.

Environment::root() bleibt unverändert. Keine neuen Sprachkonstrukte, semantischen
Identitäten oder Änderungen an Contract 12.0/GC.
