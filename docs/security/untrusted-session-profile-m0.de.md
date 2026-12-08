# Minimalprofil für nicht vertrauenswürdige Sitzungen · M0

**Status:** Additiver Implementierungsvorschlag; wartet auf CI und Review.
**Umfang:** Host-Capability-Richtlinie. Contract 12.0, GC-Vertrag und produktive Wertdarstellung bleiben unverändert.

## API

Für nicht vertrauenswürdigen Quelltext verwenden Sie `Environment::untrusted()`. Standardmäßig werden registrierte und exakte Host-Capabilities, Prozessstart, Datei-Lese-/Schreibzugriffe, TCP-Verbindungen und TCP-Listening verweigert.

Dies ist eine Sitzungsrichtlinie, keine OS-Sandbox: Der einbettende Prozess behält die Rechte seines Benutzers. Nicht vertrauenswürdiger Code benötigt zusätzlich OS-Isolation und CPU-/RAM-Grenzen.

`Environment::untrusted_tcp(allowed_processes)` bleibt als Kompatibilitätsprofil mit einer exakten Prozess-Allowlist erhalten. Ressourcenbudgets werden separat aktiviert, und zwar erst nach abgeschlossenem vertrauenswürdigem Bootstrap:

    environment.activate_untrusted_runtime_limits();

Implementierungsbudgets: +100.000 cons-Allokationen, 500.000 Evaluator-Dispatches, 4.096 Bit für exakte Zahlen, 256 Transcript-Zeilen und 4 MiB Transcript-Daten. Dies sind keine gemessenen Obergrenzen für RSS, Laufzeit oder Energie; nicht vertrauenswürdiger Code benötigt zusätzlich OS-seitige Quoten.

## Kosten

Der Konstruktor kombiniert vorhandene Allowlist-Felder. Er fügt keine Metadaten pro Value, keine GC-Arbeit und keine Prüfungen für vertrauenswürdige Sitzungen hinzu. Die Richtlinienprüfung erfolgt an der vorhandenen Host-Capability-Dispatch-Grenze.

In `crates/sens` und `crates/sens-host` ist `deny(unsafe_op_in_unsafe_fn)` aktiviert: Unsichere Operationen innerhalb einer `unsafe fn` müssen in einem expliziten `unsafe { ... }`-Block stehen. Dies ist ein Compile-Time-Lint ohne Laufzeitkosten; es beweist nicht die Korrektheit bestehender Unsafe-Blöcke.

`Environment::root()` bleibt unverändert. Es werden keine neuen Sprachkonstrukte, semantischen Identitäten oder Änderungen an Contract 12.0/GC eingeführt.
