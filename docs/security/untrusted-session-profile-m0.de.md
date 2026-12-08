# Minimalprofil für nicht vertrauenswürdige Sitzungen · M0

**Status:** Additive Implementierung; vollständige CI und Review stehen aus.
**Umfang:** Sitzungsrichtlinie für Host-Capabilities und Compile-Time-Kontrolle
von Unsafe-Operationen. Contract 12.0, Sprachsemantik, GC-Vertrag und
Value-Repräsentation bleiben unverändert.

## Geschlossenes Profil

Verwenden Sie Environment::untrusted() für nicht vertrauenswürdige Quellen.
Standardmäßig verweigert es alle registrierten und exakten Host-Capabilities,
Prozessstart, Datei-Lese-/Schreibzugriffe sowie TCP connect und listen.
Berechtigungen werden nur über explizite Allowlist-Builder erteilt; eine leere
Allowlist verweigert alles.

Environment::root() behält das bisherige Verhalten für vertrauenswürdige
Sitzungen. Environment::untrusted_tcp(allowed_processes) bleibt als
Kompatibilitätsmodus mit einer exakten Prozess-Allowlist erhalten, gewährt aber
keine Datei- oder Netzwerkrechte.

Dies ist eine Sitzungsrichtlinie, KEINE OS-Sandbox: Der einbettende Prozess
behält die Rechte seines Benutzers. Feindlicher Code benötigt zusätzlich OS-Isolation.

## Ressourcenlimits

Nach Abschluss des vertrauenswürdigen Core-Bootstraps ruft der Host separat
environment.activate_untrusted_runtime_limits() auf. Der Profil-Konstruktor
aktiviert die Budgets nicht vorzeitig.

Aktuelle Implementierungskonstanten: +100.000 cons-Allokationen, 500.000
Evaluator-Dispatches, 4.096 Bit für exakte Zahlen, 256 Transcript-Zeilen und
4 MiB Transcript-Daten. Dies sind keine gemessenen Grenzen für RSS, Laufzeit oder
Energie und kein Ersatz für OS-seitige Quoten.

## Rust-Compile-Time-Schutz

crates/sens und crates/sens-host aktivieren
deny(unsafe_op_in_unsafe_fn): Jede Unsafe-Operation innerhalb einer Unsafe-
Funktion muss in einem expliziten Unsafe-Block stehen. Dieses Compile-Time-Lint
hat keinen Runtime-Overhead. Es beweist nicht die Soundness bestehender
Unsafe-Blöcke und ersetzt Miri nicht.

## Prüfungen

Unit-Tests stellen sicher, dass verweigerte Raw-/Evaluated-Host-Handler vor
Aritätsprüfung oder Argumentauswertung nicht aufgerufen werden. Integrationstests
prüfen deny-by-default an den Host-Grenzen, die exakte Prozess-Allowlist,
untrusted_tcp und Sitzungs-Ressourcenlimits.
