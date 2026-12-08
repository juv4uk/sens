# Minimalprofil für nicht vertrauenswürdige Sitzungen · M0

**Status:** Additiver Vorschlag, wartet auf CI und Review.
**Umfang:** Nur die Host-Capability-Richtlinie. Contract 12.0, GC-Vertrag und
Production-Darstellung/Speicherung von Werten bleiben unverändert.

## API

Für eine Sitzung, die nicht vertrauenswürdigen Quelltext ausführt, verwenden Sie
`Environment::untrusted()`. Standardmäßig werden folgende Zugriffe verweigert:

- alle registrierten Host-Capabilities;
- exakte Host-Capabilities;
- Prozessstart;
- Datei-Lese- und Schreibzugriffe;
- TCP-Verbindungen und TCP-Listen.

Dies ist eine **Richtlinie pro Sitzung**, keine Betriebssystem-Sandbox. Der
einbettende Prozess behält die Rechte seines Benutzers. Feindartiger Code benötigt
zusätzlich Betriebssystem-Isolation sowie CPU- und Speichergrenzen.

`Environment::untrusted_tcp(allowed_processes)` bleibt erhalten. Die Funktion
basiert nun auf dem Deny-all-Profil und erlaubt nur die exakt übergebenen
Prozessnamen.

## Ressourcenbudgets

Capability-Verweigerung und Ressourcenbudgets sind getrennte Schritte. Laden Sie
zuerst die vertrauenswürdigen Core-Bibliotheken und rufen Sie danach auf:

```rust
environment.activate_untrusted_runtime_limits();
```

Die bestehenden Grenzen:

| Dimension | Grenze |
|---|---:|
| Zusätzliche `cons`-Allokationen | 100.000 |
| Evaluator-Dispatches | 500.000 |
| Breite exakter numerischer Ergebnisse | 4.096 Bit |
| Gespeicherte Transcript-Zeilen | 256 |

Dies sind Implementierungskonstanten, keine gemessenen Obergrenzen für RSS,
Laufzeit oder Energieverbrauch. Sie ersetzen keine OS-seitigen Quoten.

## Kosten und Garantien

Der Konstruktor verwendet bestehende Allowlist-Felder. Er fügt keine Metadaten pro
Wert, keine GC-Arbeit und keine Prüfungen für vertrauenswürdige Sitzungen hinzu.
Die Richtlinie wird an den bestehenden Host-Capability-Grenzen geprüft. Eine leere
Allowlist bedeutet Deny-all.

Das Verhalten von `Environment::root()` für vertrauenswürdige Sitzungen bleibt
unverändert. Es werden weder neue Syntax noch semantische Identitäten, Primitive,
Änderungen an Contract 12.0 oder GC-Regeln eingeführt.

## Tests

- Negative Tests: Prozesse, Dateien, TCP sowie generische/exakte Host-Capabilities
  werden standardmäßig verweigert.
- Positiver Test: Ein explizit erlaubter Prozessname wird akzeptiert, andere nicht.
- Regression: Bestehende `untrusted_tcp`-Tests bleiben bestehen.

Diese Tests prüfen die konfigurierte Richtlinie. End-to-End-Tests realer
Host-Operationen und OS-Isolation bleiben separate Aufgaben.

## Grenze für unsafe-Code

In `crates/sens` ist `deny(unsafe_op_in_unsafe_fn)` aktiviert: unsichere Operationen innerhalb von `unsafe fn` müssen in einem expliziten `unsafe`-Block stehen. Dies ist eine reine Compiler-Prüfung ohne Runtime-Overhead. Sie verbietet weder bestehende FFI-/Packed-Bit-/iterative-Drop-Blöcke noch beweist sie deren Korrektheit.
